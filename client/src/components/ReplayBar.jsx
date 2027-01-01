import { useEffect, useEffectEvent, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { LocateFixed, Pause, Play, RotateCcw, Video, X } from 'lucide-react';
import { useUnits } from '../context/UnitsContext';
import { buildTimeline, momentAt, photoMoments } from '../utils/replay';
import { hasPoster, isVideo, thumbUrl } from '../utils/media';
import './ReplayBar.css';

const RATES = [0.25, 0.5, 1, 2, 4];
const RATE_KEY = 'replayRate';
// 1× plays the timeline at half speed, so a replay takes one to two minutes.
const BASE_PACE = 0.5;
const PHOTO_MS = 2500;
// A hidden tab stops drawing; carry on from where it was instead of jumping ahead.
const MAX_FRAME_MS = 500;
const CHART_POINTS = 300;
const CHART_HEIGHT = 40;
const FLAT_ELEVATION_M = 8;

function readRate() {
  try {
    const saved = Number(localStorage.getItem(RATE_KEY));
    return RATES.includes(saved) ? saved : 1;
  } catch {
    return 1;
  }
}

function saveRate(rate) {
  try {
    localStorage.setItem(RATE_KEY, String(rate));
  } catch {
    // Private windows can refuse storage; the choice just won't persist.
  }
}

const hasThumb = (photo) => !isVideo(photo) || hasPoster(photo);

function chartValues(timeline, key) {
  return Array.from({ length: CHART_POINTS + 1 }, (_, i) => timeline.at((timeline.duration * i) / CHART_POINTS)[key] ?? 0);
}

function chartPath(values, floor) {
  const low = floor ?? Math.min(...values);
  const range = Math.max(...values) - low || 1;
  const points = values.map((v, i) => `${i},${(CHART_HEIGHT - 2 - ((v - low) / range) * (CHART_HEIGHT - 6)).toFixed(2)}`);
  return `M0,${CHART_HEIGHT}L${points.join('L')}L${CHART_POINTS},${CHART_HEIGHT}Z`;
}

function buildCharts(timeline) {
  const charts = {};
  if (timeline.hasElevation) {
    const values = chartValues(timeline, 'elevationM');
    charts.elevation = { path: chartPath(values), flat: Math.max(...values) - Math.min(...values) < FLAT_ELEVATION_M };
  }
  if (timeline.hasSpeed) charts.speed = { path: chartPath(chartValues(timeline, 'speedMph'), 0) };
  return charts;
}

export default function ReplayBar({
  route,
  replayRef,
  popupElement,
  reduceMotion,
  following,
  onFollowingChange,
  tilted,
  tiltedReady,
  onToggleTilted,
  onClose,
  onViewPhoto,
}) {
  const { convertDistance, convertElevation, convertSpeed, distanceUnit, elevationUnit, speedUnit } = useUnits();
  const [playing, setPlaying] = useState(!reduceMotion);
  const [ended, setEnded] = useState(false);
  const [rate, setRate] = useState(readRate);
  const pace = rate * BASE_PACE;
  const [chosenChart, setChosenChart] = useState(null);
  const [moment, setMoment] = useState(null);

  const timeline = useMemo(() => buildTimeline(route), [route]);
  const moments = useMemo(() => photoMoments(route.photos, timeline), [route.photos, timeline]);
  const charts = useMemo(() => buildCharts(timeline), [timeline]);
  const chart = charts[chosenChart] ? chosenChart
    : charts.elevation && !(charts.elevation.flat && charts.speed) ? 'elevation'
      : charts.speed ? 'speed' : null;

  const positionRef = useRef({ timeline, elapsed: 0, timeMs: timeline.startMs });
  const scrubbingRef = useRef(false);
  const playRef = useRef(null);
  const stripRef = useRef(null);
  const rangeRef = useRef(null);
  const clockRef = useRef(null);
  const speedRef = useRef(null);
  const distanceRef = useRef(null);
  const elevationRef = useRef(null);

  // The full track replaces the preview mid-replay, so the place is kept by time.
  const currentElapsed = () => {
    const { timeline: previous, elapsed, timeMs } = positionRef.current;
    if (previous === timeline) return elapsed;
    if (elapsed >= previous.duration) return timeline.duration;
    return elapsed === 0 ? 0 : timeline.elapsedAt(timeMs);
  };

  const moveTo = (target, snap) => {
    const elapsed = Math.min(timeline.duration, Math.max(0, target));
    const sample = timeline.at(elapsed);
    positionRef.current = { timeline, elapsed, timeMs: sample.timeMs };

    const nextMoment = momentAt(moments, elapsed, PHOTO_MS * pace);
    setMoment(nextMoment);
    setEnded(elapsed >= timeline.duration);
    replayRef.current?.show({ timeline, sample, moment: nextMoment, following, snap });

    const readings = [
      [clockRef, timeline.hasClock ? new Date(sample.timeMs).toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }) : ''],
      [speedRef, convertSpeed(sample.speedMph)?.toFixed(0) ?? '--'],
      [distanceRef, convertDistance(sample.miles)?.toFixed(1) ?? '--'],
      [elevationRef, convertElevation(sample.elevationM)?.toFixed(0) ?? '--'],
    ];
    for (const [ref, text] of readings) {
      if (ref.current && ref.current.textContent !== text) ref.current.textContent = text;
    }
    stripRef.current?.style.setProperty('--replay-progress', `${(elapsed / timeline.duration) * 100}%`);
    if (rangeRef.current) {
      rangeRef.current.value = Math.round((elapsed / timeline.duration) * 1000);
      const spoken = `${readings[0][1]} ${readings[2][1]} ${distanceUnit}`.trim();
      if (rangeRef.current.getAttribute('aria-valuetext') !== spoken) rangeRef.current.setAttribute('aria-valuetext', spoken);
    }
    return elapsed;
  };

  const redraw = useEffectEvent(() => moveTo(currentElapsed(), !playing));
  const advance = useEffectEvent((ms) => {
    if (scrubbingRef.current) return;
    if (moveTo(currentElapsed() + ms * pace, false) >= timeline.duration) setPlaying(false);
  });

  const aimCamera = useEffectEvent(() => {
    if (following) replayRef.current?.startFollowing(timeline.at(currentElapsed()));
    else replayRef.current?.fitRoute();
  });

  useEffect(() => {
    redraw();
  }, [timeline, moments, convertDistance, tiltedReady]);

  useEffect(() => {
    aimCamera();
  }, [tiltedReady]);

  useEffect(() => {
    if (!playing) return undefined;
    let last = performance.now();
    let frame = requestAnimationFrame(function tick(now) {
      frame = requestAnimationFrame(tick);
      const ms = Math.min(MAX_FRAME_MS, Math.max(0, now - last));
      last = now;
      advance(ms);
    });
    return () => cancelAnimationFrame(frame);
  }, [playing]);

  useEffect(() => {
    playRef.current?.focus({ preventScroll: true });
  }, []);

  useEffect(() => {
    const next = moment ? moments[moments.indexOf(moment) + 1] : moments[0];
    const photo = next?.photos[0];
    if (photo && hasThumb(photo)) new Image().src = thumbUrl(photo);
  }, [moment, moments]);

  const togglePlaying = () => {
    if (!playing && currentElapsed() >= timeline.duration) moveTo(0, true);
    setPlaying(!playing);
  };

  const onKeyDown = useEffectEvent((e) => {
    if (document.querySelector('.photo-viewer-overlay.active, .modal-overlay.active')) return;
    if (e.key === 'Escape') onClose();
    else if (e.key === ' ' && !e.target.closest?.('button, a, input, textarea, select, video, [contenteditable]')) {
      e.preventDefault();
      togglePlaying();
    }
  });

  useEffect(() => {
    // Capture, so an open photo or dialog is still open when Escape gets here.
    const listener = (e) => onKeyDown(e);
    document.addEventListener('keydown', listener, true);
    return () => document.removeEventListener('keydown', listener, true);
  }, []);

  const scrubTo = (e) => {
    const { left, width } = stripRef.current.getBoundingClientRect();
    moveTo(((e.clientX - left) / width) * timeline.duration, true);
  };

  const toggleFollowing = () => {
    if (following) replayRef.current?.fitRoute();
    else replayRef.current?.startFollowing(timeline.at(currentElapsed()));
    onFollowingChange(!following);
  };

  const photo = moment?.photos[0];
  const playLabel = playing ? 'Pause' : ended ? 'Play again' : 'Play';

  return (
    <div className="replay-bar" role="group" aria-label="Journey replay">
      <button ref={playRef} type="button" className="replay-play" onClick={togglePlaying} aria-label={playLabel} title={`${playLabel} (Space)`}>
        {playing ? <Pause size={18} fill="currentColor" /> : ended ? <RotateCcw size={18} /> : <Play size={18} fill="currentColor" />}
      </button>

      <div className="replay-stats">
        {timeline.hasClock && <span ref={clockRef} className="replay-clock" />}
        {timeline.hasSpeed && <span><b ref={speedRef} /> {speedUnit}</span>}
        <span><b ref={distanceRef} /> {distanceUnit}</span>
        {timeline.hasElevation && <span className="replay-elevation"><b ref={elevationRef} /> {elevationUnit}</span>}
      </div>

      <div className="replay-tools">
        {charts.elevation && charts.speed && (
          <button
            type="button"
            className="replay-tool"
            onClick={() => setChosenChart(chart === 'elevation' ? 'speed' : 'elevation')}
            title="Switch between elevation and speed"
          >
            {chart === 'elevation' ? 'Elevation' : 'Speed'}
          </button>
        )}
        <div className="replay-rates" role="group" aria-label="Playback speed">
          {RATES.map((value) => (
            <button key={value} type="button" className="replay-tool" aria-pressed={rate === value} onClick={() => { setRate(value); saveRate(value); }}>
              {value}×
            </button>
          ))}
        </div>
        {onToggleTilted && (
          <button
            type="button"
            className="replay-tool"
            aria-pressed={tilted}
            aria-busy={tilted && !tiltedReady}
            onClick={onToggleTilted}
            aria-label="3D view"
            title={tilted ? 'Back to the flat map' : 'Fly along in 3D'}
          >
            3D
          </button>
        )}
        {!reduceMotion && (
          <button
            type="button"
            className="replay-tool"
            aria-pressed={following}
            onClick={toggleFollowing}
            aria-label="Follow the marker"
            title={following ? 'Show the whole route' : 'Follow the marker'}
          >
            <LocateFixed size={16} />
          </button>
        )}
      </div>

      <button type="button" className="replay-close" onClick={onClose} aria-label="Close replay" title="Close replay (Esc)">
        <X size={16} />
      </button>

      <div
        ref={stripRef}
        className="replay-strip"
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          e.currentTarget.setPointerCapture(e.pointerId);
          scrubbingRef.current = true;
          scrubTo(e);
        }}
        onPointerMove={(e) => { if (scrubbingRef.current) scrubTo(e); }}
        onLostPointerCapture={() => { scrubbingRef.current = false; }}
      >
        {['replay-chart', 'replay-chart replay-chart-done'].map((className) => (
          <svg key={className} className={className} viewBox={`0 0 ${CHART_POINTS} ${CHART_HEIGHT}`} preserveAspectRatio="none" aria-hidden="true">
            <path d={chart ? charts[chart].path : `M0,${CHART_HEIGHT}V24H${CHART_POINTS}V${CHART_HEIGHT}Z`} />
          </svg>
        ))}
        {moments.map(({ at, photos }) => (
          <span key={photos[0].id} className="replay-photo-mark" style={{ left: `${(at / timeline.duration) * 100}%` }} />
        ))}
        <span className="replay-playhead" />
        <input
          ref={rangeRef}
          type="range"
          min="0"
          max="1000"
          step="10"
          defaultValue="0"
          aria-label="Position in the journey"
          onChange={(e) => moveTo((Number(e.target.value) / 1000) * timeline.duration, true)}
        />
      </div>

      {createPortal(photo && (
        <button
          key={photo.id}
          type="button"
          className="replay-photo"
          onClick={() => { setPlaying(false); onViewPhoto?.(photo.id); }}
          aria-label={isVideo(photo) ? 'Open video' : 'Open photo'}
        >
          {hasThumb(photo) && <img src={thumbUrl(photo)} alt="" />}
          {isVideo(photo) && <span className="replay-photo-video"><Video size={18} /></span>}
          {moment.photos.length > 1 && <span className="replay-photo-count">+{moment.photos.length - 1}</span>}
        </button>
      ), popupElement)}
    </div>
  );
}
