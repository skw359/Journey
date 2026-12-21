import { useEffect, useState, useRef, useMemo, useCallback } from 'react';
import { createPortal } from 'react-dom';
import { useUnits } from '../context/UnitsContext';
import { formatCompactDurationMs } from '../utils/formatters';
import { reverseGeocode } from '../api/geocode';
import { Bar } from 'react-chartjs-2';
import { Chart as ChartJS, LineElement, PointElement, LinearScale, CategoryScale, Tooltip, Filler, Legend, BarElement } from 'chart.js';
import zoomPlugin from 'chartjs-plugin-zoom';
import USStateMap from '../components/USStateMap';
import YearReviewBanner from '../components/YearReviewBanner';
import TemperatureChart, { TemperatureLegend } from '../components/TemperatureChart';
import { useTemperatureSeries } from '../hooks/useTemperatureSeries';
import Modal from '../components/Modal';
import { Check, RefreshCw } from 'lucide-react';
import './Settings.css';
import './FunStats.css';

ChartJS.register(LineElement, PointElement, LinearScale, CategoryScale, Tooltip, Filler, Legend, BarElement, zoomPlugin);

// The server counts days, weekdays and hours in this zone.
const FUN_STATS_URL = `/api/fun-stats?tz=${encodeURIComponent(Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC')}`;
const TRAVEL_MODES = ['drive', 'scooter', 'foot', 'train', 'metro', 'flight'];
const EVEREST_M = 8849;

function formatHour(h) {
  if (h === 0) return '12 AM';
  if (h < 12) return `${h} AM`;
  if (h === 12) return '12 PM';
  return `${h - 12} PM`;
}

function formatMonth(monthStr) {
  const [y, m] = monthStr.split('-');
  const date = new Date(Number(y), Number(m) - 1);
  return date.toLocaleDateString(undefined, { month: 'long', year: 'numeric' });
}

function formatMonthName(monthStr) {
  const date = new Date(Number(monthStr.slice(0, 4)), Number(monthStr.slice(5, 7)) - 1);
  return date.toLocaleDateString(undefined, { month: 'short' });
}

// Round the axis top up to 1, 2, 2.5 or 5 × 10^n so ticks land on readable values.
function niceAxis(max, tickCount = 4) {
  if (!(max > 0)) return { top: 1, step: 1 };
  const rough = max / tickCount;
  const pow = 10 ** Math.floor(Math.log10(rough));
  const step = [1, 2, 2.5, 5, 10].map(f => f * pow).find(s => s >= rough);
  return { top: Math.ceil(max / step) * step, step };
}

function formatAxisValue(v) {
  if (v >= 1000) return `${Number((v / 1000).toFixed(1))}k`;
  return String(Number(v.toFixed(1)));
}

function DistanceChart({ months, convert, unit }) {
  const scrollRef = useRef(null);
  const [activeIdx, setActiveIdx] = useState(null);

  const now = new Date();
  const currentMonth = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
  const values = months.map(m => convert(m.distanceMiles) ?? 0);
  const peak = Math.max(0, ...values);
  const peakIdx = peak > 0 ? values.indexOf(peak) : -1;
  const { top, step } = niceAxis(peak);
  const ticks = [];
  for (let v = 0; v <= top + step / 2; v += step) ticks.push(v);

  const years = [];
  months.forEach((m, i) => {
    const y = m.month.slice(0, 4);
    if (years.at(-1)?.year === y) years.at(-1).span++;
    else years.push({ year: y, start: i, span: 1 });
  });

  // Newest months are the interesting ones; start scrolled to the end.
  useEffect(() => {
    const el = scrollRef.current;
    if (el) el.scrollLeft = el.scrollWidth;
  }, [months.length]);

  const shownIdx = activeIdx ?? months.length - 1;
  const shown = months[shownIdx];
  const shownPartial = shown?.month === currentMonth;
  const fmt = (v) => Math.round(v).toLocaleString();

  return (
    <div className="funstats-dist">
      <div className="funstats-dist-readout" aria-live="polite">
        <span className="funstats-dist-readout-month">{shown && formatMonth(shown.month)}{shownPartial ? ' (so far)' : ''}</span>
        <span className="funstats-dist-readout-value">{fmt(values[shownIdx] ?? 0)} <span className="unit">{unit}</span></span>
      </div>
      <div className="funstats-dist-body">
        <div className="funstats-dist-yaxis" aria-hidden="true">
          {ticks.map(t => (
            <span key={t} style={{ bottom: `${(t / top) * 100}%` }}>{formatAxisValue(t)}</span>
          ))}
        </div>
        <div className="funstats-dist-scroll" ref={scrollRef} onPointerLeave={() => setActiveIdx(null)}>
          <div className="funstats-dist-grid" style={{ gridTemplateColumns: `repeat(${months.length}, minmax(32px, 1fr))` }}>
            <div className="funstats-dist-gridlines" aria-hidden="true">
              {ticks.map(t => <span key={t} style={{ bottom: `${(t / top) * 100}%` }} />)}
            </div>
            {months.map((m, i) => {
              const isYearStart = i > 0 && m.month.endsWith('-01');
              const cls = ['funstats-dist-col'];
              if (isYearStart) cls.push('is-year-start');
              if (i === activeIdx) cls.push('is-active');
              if (m.month === currentMonth) cls.push('is-partial');
              return (
                <div
                  key={m.month}
                  className={cls.join(' ')}
                  style={{ gridColumn: i + 1 }}
                  onPointerEnter={() => setActiveIdx(i)}
                  onClick={() => setActiveIdx(i)}
                  aria-label={`${formatMonth(m.month)}: ${fmt(values[i])} ${unit}`}
                  role="img"
                >
                  {values[i] > 0 && (
                    <div className="funstats-dist-bar" style={{ height: `${(values[i] / top) * 100}%` }}>
                      {i === peakIdx && <span className="funstats-dist-peak">{fmt(peak)}</span>}
                    </div>
                  )}
                </div>
              );
            })}
            {months.map((m, i) => (
              <span
                key={m.month}
                className={`funstats-dist-month${i === activeIdx ? ' is-active' : ''}`}
                style={{ gridColumn: i + 1 }}
              >
                {formatMonthName(m.month)}
              </span>
            ))}
            {years.map(y => (
              <span key={y.year} className="funstats-dist-year" style={{ gridColumn: `${y.start + 1} / span ${y.span}` }}>
                <span className="funstats-dist-year-label">{y.year}</span>
              </span>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}

function formatDate(dateStr) {
  const d = new Date(dateStr + 'T00:00:00');
  return d.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
}

function formatSigned(value, digits = 1) {
  if (!Number.isFinite(value)) return '--';
  if (value > 0) return `+${value.toFixed(digits)}`;
  return value.toFixed(digits);
}

function getAccentRgba(alpha = 1) {
  const raw = getComputedStyle(document.documentElement).getPropertyValue('--accent-primary').trim();
  const ctx = document.createElement('canvas').getContext('2d');
  ctx.fillStyle = raw;
  const hex = ctx.fillStyle; // normalised to #rrggbb
  const r = parseInt(hex.slice(1, 3), 16);
  const g = parseInt(hex.slice(3, 5), 16);
  const b = parseInt(hex.slice(5, 7), 16);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

const STATE_NAMES = {
  AL:'Alabama',AK:'Alaska',AZ:'Arizona',AR:'Arkansas',CA:'California',CO:'Colorado',
  CT:'Connecticut',DE:'Delaware',DC:'D.C.',FL:'Florida',GA:'Georgia',HI:'Hawaii',
  ID:'Idaho',IL:'Illinois',IN:'Indiana',IA:'Iowa',KS:'Kansas',KY:'Kentucky',
  LA:'Louisiana',ME:'Maine',MD:'Maryland',MA:'Massachusetts',MI:'Michigan',MN:'Minnesota',
  MS:'Mississippi',MO:'Missouri',MT:'Montana',NE:'Nebraska',NV:'Nevada',NH:'New Hampshire',
  NJ:'New Jersey',NM:'New Mexico',NY:'New York',NC:'North Carolina',ND:'North Dakota',
  OH:'Ohio',OK:'Oklahoma',OR:'Oregon',PA:'Pennsylvania',RI:'Rhode Island',SC:'South Carolina',
  SD:'South Dakota',TN:'Tennessee',TX:'Texas',UT:'Utah',VT:'Vermont',VA:'Virginia',
  WA:'Washington',WV:'West Virginia',WI:'Wisconsin',WY:'Wyoming',
};

const BACKFILL_POLL_MS = 3000;

// The backfill job lives on the server; this only mirrors it, so a reload or a
// second tab picks up a run already in progress.
function useGeoBackfill(kind, onFinished) {
  const [status, setStatus] = useState(null);
  const running = Boolean(status?.job);
  const onFinishedRef = useRef(onFinished);
  const wasRunningRef = useRef(false);

  useEffect(() => { onFinishedRef.current = onFinished; }, [onFinished]);

  const request = useCallback((path, method = 'GET') => (
    fetch(`/api/routes/${path}`, { method, credentials: 'include' })
      .then(r => (r.ok ? r.json() : null))
      .then(s => { if (s && typeof s.total === 'number') setStatus(s); })
      .catch(() => {})
  ), []);

  useEffect(() => { request(`${kind}-status`); }, [kind, request]);

  useEffect(() => {
    if (!running) return undefined;
    const timer = setInterval(() => request(`${kind}-status`), BACKFILL_POLL_MS);
    return () => clearInterval(timer);
  }, [kind, running, request]);

  useEffect(() => {
    if (wasRunningRef.current && !running) onFinishedRef.current?.();
    wasRunningRef.current = running;
  }, [running]);

  const start = useCallback(() => request(`backfill-${kind}`, 'POST'), [kind, request]);
  const stop = useCallback(() => request(`backfill-${kind}/stop`, 'POST'), [kind, request]);
  const reindex = useCallback(async () => {
    const r = await fetch(`/api/routes/reindex-${kind}`, { method: 'POST', credentials: 'include' });
    if (!r.ok) throw new Error(`Couldn't start the reindex (${r.status}).`);
    await start();
  }, [kind, start]);

  return { status, running, start, stop, reindex };
}

function GeoPanel({ kind, title, count, countLabel, backfill }) {
  const { status, running, stop, reindex } = backfill;
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const indexed = status && !running && status.remaining === 0;

  const openConfirm = () => { setError(null); setConfirmOpen(true); };
  const closeConfirm = () => { if (!busy) setConfirmOpen(false); };
  const confirmReindex = async () => {
    setBusy(true);
    setError(null);
    try {
      await reindex();
      setConfirmOpen(false);
    } catch (e) {
      setError(e.message || "Couldn't start the reindex.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className="funstats-panel">
      <h2 className="funstats-panel-title">{title}</h2>
      {count > 0 && (
        <div className="funstats-states-count">{count} <span>{countLabel}</span></div>
      )}
      {indexed && (
        <div className="funstats-backfill-done">
          <Check size={14} aria-hidden="true" />
          All {status.total.toLocaleString()} journeys geocoded
        </div>
      )}
      <GeoBackfillStatus kind={kind} backfill={backfill} />
      {(indexed || (running && !status.job?.stopping)) && (
        <div className="settings-btn-row">
          {indexed && (
            <button type="button" className="settings-btn settings-btn-secondary" onClick={openConfirm}>
              Reindex {kind === 'cities' ? 'Cities' : 'Places'}
            </button>
          )}
          {running && (
            <button type="button" className="settings-btn settings-btn-secondary" onClick={stop}>
              Stop
            </button>
          )}
        </div>
      )}

      <Modal open={confirmOpen} onClose={closeConfirm}>
        <div className="modal-header rename-header">
          <RefreshCw size={24} />
          <h3>Reindex {kind}?</h3>
        </div>
        <div className="modal-body">
          <p>
            This clears the {kind} saved for all {status?.total.toLocaleString()} journeys and geocodes them again
            from scratch. It runs in the background and you can stop it at any time.
          </p>
          {error && <div className="funstats-modal-error">{error}</div>}
        </div>
        <div className="modal-buttons">
          <button className="modal-btn modal-btn-cancel" onClick={closeConfirm} disabled={busy}>Cancel</button>
          <button className={`modal-btn modal-btn-confirm${busy ? ' loading' : ''}`} onClick={confirmReindex} disabled={busy}>
            <span className="btn-text">Reindex</span>
            <span className="btn-loader" />
          </button>
        </div>
      </Modal>
    </section>
  );
}

function GeoBackfillStatus({ kind, backfill }) {
  const { status, running, start } = backfill;
  if (!status || (!running && status.remaining === 0)) return null;
  const label = kind === 'cities' ? 'Cities' : 'Places';
  const { job } = status;

  const current = job?.current;
  const partial = current?.points > 0 ? current.pointsDone / current.points : 0;
  const pct = status.total > 0 ? Math.min(100, (status.processed + partial) / status.total * 100) : 0;

  let detail = null;
  if (job?.stopping) {
    detail = 'Stopping…';
  } else if (job?.retryInMs != null) {
    detail = `Geocoder unreachable, retrying in ${Math.max(1, Math.ceil(job.retryInMs / 1000))}s`;
  } else if (current) {
    detail = `${current.name || 'Untitled journey'} · ${current.pointsDone.toLocaleString()} / ${current.points.toLocaleString()} points`;
  }

  return (
    <div className="funstats-backfill">
      <div className="funstats-backfill-status">
        {running && <span className="funstats-backfill-spinner" />}
        {running
          ? `Geocoding ${kind}: ${status.processed.toLocaleString()} / ${status.total.toLocaleString()} routes processed`
          : `${status.remaining.toLocaleString()} route${status.remaining !== 1 ? 's' : ''} not yet geocoded`
        }
      </div>
      <div className="funstats-challenge-bar-wrap">
        <div className="funstats-challenge-bar" style={{ width: `${pct}%` }} />
      </div>
      {running && detail && <div className="funstats-backfill-detail">{detail}</div>}
      {!running && (
        <div className="settings-btn-row">
          <button type="button" className="settings-btn settings-btn-primary" onClick={start}>
            Compute {label}
          </button>
        </div>
      )}
    </div>
  );
}

// Journeys per temperature range, in the viewer's unit.
function ComfortChart({ timeline, unit }) {
  const [activeIdx, setActiveIdx] = useState(null);

  const metric = unit === '°C';
  const step = metric ? 5 : 10;
  const temps = timeline.map(t => (metric ? ((t.temp - 32) * 5) / 9 : t.temp));
  const lo = Math.floor(Math.min(...temps) / step) * step;
  const hi = Math.floor(Math.max(...temps) / step) * step;
  const buckets = [];
  for (let b = lo; b <= hi; b += step) buckets.push({ start: b, count: 0 });
  for (const t of temps) buckets[Math.floor((t - lo) / step)].count++;

  const total = temps.length;
  const counts = buckets.map(b => b.count);
  const peak = Math.max(...counts);
  const peakIdx = counts.indexOf(peak);
  const { top, step: tickStep } = niceAxis(peak);
  const ticks = [];
  for (let v = 0; v <= top + tickStep / 2; v += tickStep) ticks.push(v);

  const n = buckets.length;
  const shownIdx = activeIdx ?? peakIdx;
  const shown = buckets[shownIdx];
  const range = (b) => `${b.start}° to ${b.start + step}${unit}`;
  const pct = (c) => (c > 0 && c / total < 0.005 ? '<1%' : `${Math.round((c / total) * 100)}%`);

  return (
    <div className="funstats-dist funstats-dist--hist">
      <div className="funstats-dist-readout" aria-live="polite">
        <span className="funstats-dist-readout-month">{activeIdx == null ? 'Most journeys' : 'Journeys'} at {range(shown)}</span>
        <span className="funstats-dist-readout-value">
          {shown.count.toLocaleString()} <span className="unit">{pct(shown.count)} of all</span>
        </span>
      </div>
      <div className="funstats-dist-body">
        <div className="funstats-dist-yaxis" aria-hidden="true">
          {ticks.map(t => (
            <span key={t} style={{ bottom: `${(t / top) * 100}%` }}>{formatAxisValue(t)}</span>
          ))}
        </div>
        <div className="funstats-dist-scroll" onPointerLeave={() => setActiveIdx(null)}>
          <div className="funstats-dist-grid" style={{ gridTemplateColumns: `repeat(${n}, minmax(0, 1fr))` }}>
            <div className="funstats-dist-gridlines" aria-hidden="true">
              {ticks.map(t => <span key={t} style={{ bottom: `${(t / top) * 100}%` }} />)}
            </div>
            {buckets.map((b, i) => (
              <div
                key={b.start}
                className={`funstats-dist-col${i === activeIdx ? ' is-active' : ''}`}
                style={{ gridColumn: i + 1 }}
                onPointerEnter={() => setActiveIdx(i)}
                onClick={() => setActiveIdx(i)}
                role="img"
                aria-label={`${range(b)}: ${b.count} journeys`}
              >
                {b.count > 0 && (
                  <div className="funstats-dist-bar" style={{ height: `${(b.count / top) * 100}%` }} />
                )}
              </div>
            ))}
            {/* Labels sit on the edges between bars, where each range starts. */}
            <div className="funstats-comfort-edges" aria-hidden="true">
              {[...buckets.map(b => b.start), lo + n * step].map((edge, i) => (
                <span
                  key={edge}
                  className={i % 2 ? 'is-minor' : undefined}
                  style={{ left: `calc(${(i / n) * 100}% + ${(i / n - 0.5) * 4}px)` }}
                >
                  {edge}&deg;
                </span>
              ))}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

export default function FunStats() {
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [isTempChartExpanded, setIsTempChartExpanded] = useState(false);
  const [tempChartClosing, setTempChartClosing] = useState(false);
  const { convertDistance, convertSpeed, convertTemperature, convertElevation, distanceUnit, speedUnit, temperatureUnit, elevationUnit } = useUnits();

  const openTempChart = () => { setTempChartClosing(false); setIsTempChartExpanded(true); };
  const closeTempChart = useCallback(() => {
    setTempChartClosing(true);
    setTimeout(() => { setIsTempChartExpanded(false); setTempChartClosing(false); }, 250);
  }, []);
  const handleTempChartKeyDown = (event) => {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      openTempChart();
    }
  };

  const [geoLabels, setGeoLabels] = useState(new Map());
  const geoCacheRef = useRef(new Map());
  const expandedTempChartRef = useRef(null);

  useEffect(() => {
    fetch(FUN_STATS_URL, { credentials: 'include' })
      .then(r => { if (!r.ok) throw new Error('Failed to load stats'); return r.json(); })
      .then(setData)
      .catch(e => setError(e.message))
      .finally(() => setLoading(false));
  }, []);

  const reloadStats = useCallback(() => {
    fetch(FUN_STATS_URL, { credentials: 'include' })
      .then(r => (r.ok ? r.json() : null))
      .then(stats => { if (stats) setData(stats); })
      .catch(() => {});
  }, []);

  const citiesBackfill = useGeoBackfill('cities', reloadStats);
  const placesBackfill = useGeoBackfill('places', reloadStats);

  useEffect(() => {
    if (!data) return;

    const coords = [];
    if (data.furthestPointCoord) coords.push(data.furthestPointCoord);
    if (data.extremePoints) {
      for (const key of ['north', 'south', 'east', 'west']) {
        if (data.extremePoints[key]) coords.push(data.extremePoints[key]);
      }
    }
    if (data.clusters) {
      for (const c of data.clusters) coords.push([c.lat, c.lon]);
    }

    if (coords.length === 0) return;

    const unique = new Map();
    for (const [lat, lon] of coords) {
      const key = `${lat},${lon}`;
      if (!unique.has(key) && !geoCacheRef.current.has(key)) unique.set(key, [lat, lon]);
    }

    if (unique.size === 0) {
      setGeoLabels(new Map(geoCacheRef.current));
      return;
    }

    Promise.allSettled(
      [...unique.entries()].map(async ([key, [lat, lon]]) => {
        const geo = await reverseGeocode(lat, lon);
        return [key, geo];
      })
    ).then(results => {
      for (const r of results) {
        if (r.status === 'fulfilled') {
          const [key, geo] = r.value;
          geoCacheRef.current.set(key, geo);
        }
      }
      setGeoLabels(new Map(geoCacheRef.current));
    });
  }, [data]);

  useEffect(() => {
    if (!isTempChartExpanded) return undefined;

    const handleKeyDown = (event) => {
      if (event.key === 'Escape') {
        closeTempChart();
      }
    };

    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    window.addEventListener('keydown', handleKeyDown);

    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener('keydown', handleKeyDown);
    };
  }, [isTempChartExpanded, closeTempChart]);

  const ct = (f) => convertTemperature(f);
  const tempTimeline = useMemo(() => data?.weather?.tempTimeline ?? [], [data]);

  const tempSeries = useTemperatureSeries(tempTimeline);

  if (loading) {
    return (
      <div id="main-app" className="settings-page">
        <main className="funstats-main">
          <div className="funstats-container">
            <div className="funstats-loading"><div className="funstats-spinner" /></div>
          </div>
        </main>
      </div>
    );
  }

  if (error) {
    return (
      <div id="main-app" className="settings-page">
        <main className="funstats-main">
          <div className="funstats-container">
            <div className="funstats-empty"><h2>Error</h2><p>{error}</p></div>
          </div>
        </main>
      </div>
    );
  }

  if (!data || data.empty) {
    return (
      <div id="main-app" className="settings-page">
        <main className="funstats-main">
          <div className="funstats-container">
            <div className="funstats-empty"><h2>No Data Yet</h2><p>Record some journeys to see your fun stats!</p></div>
          </div>
        </main>
      </div>
    );
  }

  const cd = (miles) => convertDistance(miles);
  const cs = (mph) => convertSpeed(mph);
  const seasonLabel = (s) => s.charAt(0).toUpperCase() + s.slice(1);
  // Elevation arrives in metres.
  const elev = (meters) => Math.round(convertElevation(meters) ?? 0).toLocaleString();
  const modeLabel = (m) => m === 'drive' ? 'Driving' : m === 'scooter' ? 'Scooter' : m === 'train' ? 'Train' : m === 'metro' ? 'Metro' : m === 'flight' ? 'Flying' : 'Walking';
  const habitInsights = data.habitInsights || {};
  const routineExplorerIndex = habitInsights.routineExplorer?.index;
  const routineExplorerLabel = !Number.isFinite(routineExplorerIndex)
    ? 'Balanced'
    : routineExplorerIndex >= 10
      ? 'Routine'
      : routineExplorerIndex <= -10
        ? 'Explorer'
        : 'Balanced';
  const predictableWeekdayHour = Number.isFinite(habitInsights.mostPredictableWeekday?.avgStartHour)
    ? ((Math.round(habitInsights.mostPredictableWeekday.avgStartHour) % 24) + 24) % 24
    : null;

  const geoName = (lat, lon) => {
    const geo = geoLabels.get(`${lat},${lon}`);
    if (!geo) return null;
    const place = geo.place_name && geo.place_name !== 'unknown' ? geo.place_name : null;
    const city = geo.city && geo.city !== 'unknown' ? geo.city : null;
    const sc = geo.state_code || geo.country_code || null;
    if (place && city) return `${place}, ${city}`;
    if (city && sc) return `${city}, ${sc}`;
    if (city) return city;
    if (place) return place;
    return null;
  };

  const geoCity = (lat, lon) => {
    const geo = geoLabels.get(`${lat},${lon}`);
    if (!geo) return null;
    const city = geo.city && geo.city !== 'unknown' ? geo.city : null;
    const sc = geo.state_code || geo.country_code || null;
    if (city && sc) return `${city}, ${sc}`;
    if (city) return city;
    return null;
  };

  // Up to 4 locked achievements in progress, closest to done first.
  const nextAchievements = (data.achievementProgress || [])
    .filter(a => !a.unlocked && a.current > 0)
    .sort((a, b) => (b.current / b.target) - (a.current / a.target))
    .slice(0, 4);

  return (
    <div id="main-app" className="settings-page">
      <main className="funstats-main">
        <div className="funstats-container">
          <YearReviewBanner activityDays={data.activityHeatmap} />

          {/* Level & Spirit Animal header */}
          <section className="funstats-panel funstats-hero">
            <div className="funstats-hero-row">
              {data.spiritAnimal && (
                <div className="funstats-spirit">
                  <span className="funstats-spirit-icon">{
                    { hawk: '\uD83E\uDD85', fox: '\uD83E\uDD8A', bear: '\uD83D\uDC3B', dolphin: '\uD83D\uDC2C',
                      wolf: '\uD83D\uDC3A', owl: '\uD83E\uDD89', eagle: '\uD83E\uDD85', hummingbird: '\uD83D\uDC26' }[data.spiritAnimal.key]
                  }</span>
                  <div className="funstats-spirit-info">
                    <span className="funstats-spirit-name">{data.spiritAnimal.name}</span>
                    <span className="funstats-spirit-trait">{data.spiritAnimal.trait}</span>
                  </div>
                </div>
              )}
              {data.level && (
                <div className="funstats-level">
                  <div className="funstats-level-header">
                    <span className="funstats-level-name">{data.level.name}</span>
                    <span className="funstats-level-xp">{data.level.xp.toLocaleString()} XP</span>
                  </div>
                  {data.level.nextLevelXp && (
                    <div className="funstats-level-bar-wrap">
                      <div className="funstats-level-bar"
                        style={{ width: `${Math.min(100, ((data.level.xp - data.level.currentLevelXp) / (data.level.nextLevelXp - data.level.currentLevelXp)) * 100)}%` }}
                      />
                    </div>
                  )}
                  {data.level.nextLevelName && (
                    <span className="funstats-level-next">Next: {data.level.nextLevelName}</span>
                  )}
                </div>
              )}
            </div>
          </section>

          <section className="funstats-panel">
            <h2 className="funstats-panel-title">Travel Profile</h2>
            <div className="funstats-profile-grid">
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Total Distance</span>
                <span className="funstats-profile-value">{cd(data.totalDistance)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Total Journeys</span>
                <span className="funstats-profile-value">{data.totalRoutes.toLocaleString()}</span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Time Traveled</span>
                <span className="funstats-profile-value">{data.totalTimeMs > 0 ? formatCompactDurationMs(data.totalTimeMs) : '--'}</span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Avg Speed</span>
                <span className="funstats-profile-value">{cs(data.avgSpeed)?.toFixed(1) ?? '--'}<span className="unit">{speedUnit}</span></span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Top Speed</span>
                <span className="funstats-profile-value">{cs(data.topSpeed)?.toFixed(0) ?? '--'}<span className="unit">{speedUnit}</span></span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Avg Journey</span>
                <span className="funstats-profile-value">{cd(data.avgJourneyDistanceMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></span>
              </div>
              <div className="funstats-profile-item">
                <span className="funstats-profile-label">Per Week</span>
                <span className="funstats-profile-value">{data.journeysPerWeek.toFixed(1)}<span className="unit">journeys</span></span>
              </div>
            </div>
          </section>

          <section className="funstats-panel">
            <h2 className="funstats-panel-title">How Far Is That?</h2>
            <div className="funstats-stat-grid">
              <div className="funstats-stat-card">
                <h4>Around the Earth</h4>
                <div className="value">{data.funComparisons.earthLaps >= 1 ? `${data.funComparisons.earthLaps.toFixed(1)}x` : `${(data.funComparisons.earthLaps * 100).toFixed(1)}%`}</div>
                <div className="sub">of Earth's circumference</div>
              </div>
              <div className="funstats-stat-card">
                <h4>To the Moon</h4>
                <div className="value">{data.funComparisons.moonPercent.toFixed(2)}%</div>
                <div className="sub">of the way there</div>
              </div>
              <div className="funstats-stat-card">
                <h4>Data Points</h4>
                <div className="value">{data.totalDataPoints.toLocaleString()}</div>
                <div className="sub">GPS coordinates recorded</div>
              </div>
            </div>
          </section>

          {data.statesVisited?.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">States Visited</h2>
              <div className="funstats-states-count">{data.statesVisited.length} <span>/ 50 states</span></div>
              <USStateMap visitedStates={data.statesVisited} />
            </section>
          )}

          {(data.citiesPassed?.length > 0 || citiesBackfill.running || citiesBackfill.status?.remaining > 0) && (
            <GeoPanel
              kind="cities"
              title="Cities Passed Through"
              count={data.citiesPassed?.length}
              countLabel="cities"
              backfill={citiesBackfill}
            />
          )}

          {(data.uniquePlaces?.length > 0 || placesBackfill.running || placesBackfill.status?.remaining > 0) && (
            <GeoPanel
              kind="places"
              title="Unique Places"
              count={data.uniquePlaces?.length}
              countLabel="unique places you've visited"
              backfill={placesBackfill}
            />
          )}

          {data.monthlyChart?.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Distance Over Time</h2>
              {data.yoyComparison && (
                <div className="funstats-yoy">
                  {data.yoyComparison.changePercent >= 0
                    ? <span className="funstats-yoy-up">+{data.yoyComparison.changePercent}% vs last year</span>
                    : <span className="funstats-yoy-down">{data.yoyComparison.changePercent}% vs last year</span>
                  }
                </div>
              )}
              {data.monthlyChallenge && (
                <div className="funstats-challenge">
                  <span className="funstats-challenge-label">Monthly challenge: beat last month's {cd(data.monthlyChallenge.targetMiles)?.toFixed(0)} {distanceUnit}</span>
                  <div className="funstats-challenge-bar-wrap">
                    <div className="funstats-challenge-bar" style={{ width: `${data.monthlyChallenge.percent}%` }} />
                  </div>
                  <span className="funstats-challenge-pct">{data.monthlyChallenge.percent}%{data.monthlyChallenge.beatLastMonth ? ' — Done!' : ''}</span>
                </div>
              )}
              <DistanceChart months={data.monthlyChart} convert={cd} unit={distanceUnit} />
            </section>
          )}

          {tempSeries && tempTimeline.length > 2 && (
            <section className="funstats-panel">
              <div className="funstats-panel-heading">
                <h2 className="funstats-panel-title">Temperature Over Time</h2>
                <button
                  type="button"
                  className="funstats-chart-expand-button"
                  onClick={openTempChart}
                >
                  Expand
                </button>
              </div>
              <div
                className="funstats-temp-chart-wrap funstats-temp-chart-wrap--interactive"
                role="button"
                tabIndex={0}
                onClick={openTempChart}
                onKeyDown={handleTempChartKeyDown}
                aria-label="Open a larger view of the temperature graph"
              >
                <TemperatureChart series={tempSeries} />
              </div>
              <TemperatureLegend series={tempSeries} />
              <div className="funstats-temp-chart-hint">
                {tempSeries.hiddenCount === 1 && `One earlier journey (${formatMonth(tempSeries.hiddenUntil)}) is in the larger view. `}
                {tempSeries.hiddenCount > 1 && `${tempSeries.hiddenCount} earlier journeys (up to ${formatMonth(tempSeries.hiddenUntil)}) are in the larger view. `}
                Tap or click the graph for a larger view.
              </div>
            </section>
          )}

          {data.weather && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Weather</h2>
              <div className="funstats-weather-summary">
                {data.weather.journeysWithWeather} of {data.totalRoutes} journeys have weather data
              </div>
              <div className="funstats-stat-grid">
                <div className="funstats-stat-card">
                  <h4>Avg Temperature</h4>
                  <div className="value">{ct(data.weather.avgTemp)?.toFixed(1) ?? '--'}<span className="unit">{temperatureUnit}</span></div>
                </div>
                {data.weather.hottestJourney && (
                  <div className="funstats-stat-card">
                    <h4>Hottest Journey</h4>
                    <div className="value">{ct(data.weather.hottestJourney.temp)?.toFixed(1) ?? '--'}<span className="unit">{temperatureUnit}</span></div>
                    <div className="sub">{data.weather.hottestJourney.name || formatDate(data.weather.hottestJourney.date)}</div>
                  </div>
                )}
                {data.weather.coldestJourney && (
                  <div className="funstats-stat-card">
                    <h4>Coldest Journey</h4>
                    <div className="value">{ct(data.weather.coldestJourney.temp)?.toFixed(1) ?? '--'}<span className="unit">{temperatureUnit}</span></div>
                    <div className="sub">{data.weather.coldestJourney.name || formatDate(data.weather.coldestJourney.date)}</div>
                  </div>
                )}
                <div className="funstats-stat-card">
                  <h4>Temperature Range</h4>
                  <div className="value">{ct(data.weather.tempRange.min)?.toFixed(0)}° – {ct(data.weather.tempRange.max)?.toFixed(0)}°</div>
                  <div className="sub">{(ct(data.weather.tempRange.max) - ct(data.weather.tempRange.min))?.toFixed(0)}° spread</div>
                </div>
                {data.weather.biggestFeelsLikeDiff && (
                  <div className="funstats-stat-card">
                    <h4>Biggest Feels-Like Gap</h4>
                    <div className="value">{ct(data.weather.biggestFeelsLikeDiff.temp)?.toFixed(0)}° felt like {ct(data.weather.biggestFeelsLikeDiff.feelsLike)?.toFixed(0)}°</div>
                    <div className="sub">{data.weather.biggestFeelsLikeDiff.name || formatDate(data.weather.biggestFeelsLikeDiff.date)}</div>
                  </div>
                )}
                {data.weather.avgWindSpeed != null && (
                  <div className="funstats-stat-card">
                    <h4>Avg Wind Speed</h4>
                    <div className="value">{data.weather.avgWindSpeed}<span className="unit">mph</span></div>
                  </div>
                )}
                {data.weather.windiestJourney && data.weather.windiestJourney.windSpeed > 0 && (
                  <div className="funstats-stat-card">
                    <h4>Windiest Journey</h4>
                    <div className="value">{data.weather.windiestJourney.windSpeed.toFixed(1)}<span className="unit">mph</span></div>
                    <div className="sub">{data.weather.windiestJourney.name || formatDate(data.weather.windiestJourney.date)}</div>
                  </div>
                )}
              </div>
            </section>
          )}


          {data.weather?.conditions?.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Weather Conditions</h2>
              <div className="funstats-conditions-list">
                {data.weather.conditions.map(c => (
                  <div key={c.condition} className="funstats-condition-row">
                    <span className="funstats-condition-label">{c.condition}</span>
                    <div className="funstats-condition-bar-wrap">
                      <div
                        className="funstats-condition-bar"
                        style={{ width: `${(c.count / data.weather.conditions[0].count) * 100}%` }}
                      />
                    </div>
                    <span className="funstats-condition-count">{c.count}</span>
                  </div>
                ))}
              </div>
            </section>
          )}

          {tempTimeline.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Comfort Zone</h2>
              <ComfortChart timeline={tempTimeline} unit={temperatureUnit} />
            </section>
          )}

          {data.weather?.seasonAvgTemps && Object.values(data.weather.seasonAvgTemps).some(v => v != null) && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Temperature by Season</h2>
              <div className="funstats-stat-grid">
                {[['Spring', 'spring'], ['Summer', 'summer'], ['Fall', 'fall'], ['Winter', 'winter']].map(([label, key]) => {
                  const avg = data.weather.seasonAvgTemps[key];
                  if (avg == null) return null;
                  return (
                    <div key={key} className="funstats-stat-card">
                      <h4>{label}</h4>
                      <div className="value">{ct(avg)?.toFixed(1) ?? '--'}<span className="unit">{temperatureUnit}</span></div>
                      <div className="sub">avg temperature</div>
                    </div>
                  );
                })}
              </div>
            </section>
          )}

          <section className="funstats-panel">
            <h2 className="funstats-panel-title">Exploration</h2>
            <div className="funstats-stat-grid">
              <div className="funstats-stat-card">
                <h4>Exploration Score</h4>
                <div className="value">{data.explorationScore.toFixed(1)}%</div>
                <div className="sub">Unique area coverage</div>
              </div>
              <div className="funstats-stat-card">
                <h4>Coverage Radius</h4>
                <div className="value">{cd(data.coverageRadiusMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                <div className="sub">Max range from home</div>
              </div>
              <div className="funstats-stat-card">
                <h4>Furthest Point</h4>
                <div className="value">{cd(data.furthestPointMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                {data.furthestPointCoord && <div className="sub">{geoCity(data.furthestPointCoord[0], data.furthestPointCoord[1]) || `${data.furthestPointCoord[0].toFixed(4)}, ${data.furthestPointCoord[1].toFixed(4)}`}</div>}
              </div>
              <div className="funstats-stat-card">
                <h4>Route Diversity</h4>
                <div className="value">{data.routeDiversity.toFixed(1)}%</div>
                <div className="sub">Unique route pairs</div>
              </div>
              {data.favoriteDirection && (
                <div className="funstats-stat-card">
                  <h4>Favorite Direction</h4>
                  <div className="value">{data.favoriteDirection.direction}</div>
                  <div className="sub">{data.favoriteDirection.count} journeys headed this way</div>
                </div>
              )}
              {data.newTerritory && data.newTerritory.newCellsThisMonth > 0 && (
                <div className="funstats-stat-card">
                  <h4>New Territory</h4>
                  <div className="value">{data.newTerritory.newCellsThisMonth}</div>
                  <div className="sub">New locations this month</div>
                </div>
              )}
            </div>
          </section>

          {data.extremePoints && (data.extremePoints.north || data.extremePoints.south) && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Extreme Points</h2>
              <div className="funstats-stat-grid">
                {[['Northernmost', 'north'], ['Southernmost', 'south'], ['Easternmost', 'east'], ['Westernmost', 'west']].map(([label, key]) => {
                  const pt = data.extremePoints[key];
                  if (!pt) return null;
                  const name = geoCity(pt[0], pt[1]);
                  return (
                    <div key={key} className="funstats-stat-card">
                      <h4>{label}</h4>
                      <div className="value" style={{ fontSize: '1rem' }}>{name || `${pt[0].toFixed(4)}, ${pt[1].toFixed(4)}`}</div>
                    </div>
                  );
                })}
              </div>
            </section>
          )}

          {data.speedPercentiles && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Speed Distribution</h2>
              <div style={{ height: 220, position: 'relative' }}>
                <Bar
                  data={{
                    labels: ['25th %ile', 'Median', '75th %ile', '95th %ile'],
                    datasets: [{
                      label: `Avg Speed (${speedUnit})`,
                      data: ['p25', 'p50', 'p75', 'p95'].map(k => cs(data.speedPercentiles[k])?.toFixed(1) ?? 0),
                      backgroundColor: [
                        getAccentRgba(0.4),
                        getAccentRgba(0.6),
                        getAccentRgba(0.8),
                        getAccentRgba(1),
                      ],
                      borderColor: getAccentRgba(1),
                      borderWidth: 1,
                      borderRadius: 4,
                    }],
                  }}
                  options={{
                    responsive: true,
                    maintainAspectRatio: false,
                    plugins: {
                      legend: { display: false },
                      tooltip: {
                        callbacks: {
                          label: (ctx) => `${ctx.parsed.y} ${speedUnit}`,
                        },
                      },
                    },
                    scales: {
                      x: {
                        ticks: { color: 'rgba(255,255,255,0.5)', font: { size: 11 } },
                        grid: { display: false },
                      },
                      y: {
                        ticks: {
                          color: 'rgba(255,255,255,0.5)',
                          font: { size: 11 },
                          callback: (v) => `${v} ${speedUnit}`,
                        },
                        grid: { color: 'rgba(255,255,255,0.06)' },
                        beginAtZero: true,
                      },
                    },
                  }}
                />
              </div>
            </section>
          )}

          <section className="funstats-panel">
            <h2 className="funstats-panel-title">Habits & Patterns</h2>
            <div className="funstats-stat-grid">
              {data.timeOfDay?.[0]?.count > 0 && (
                <div className="funstats-stat-card">
                  <h4>Time of Day</h4>
                  <div className="value">{data.timeOfDay[0].name}</div>
                  <div className="sub">{data.timeOfDay.filter(t => t.count > 0).map(t => `${t.name}: ${t.count}`).join(', ')}</div>
                </div>
              )}
              <div className="funstats-stat-card">
                <h4>Weekday vs Weekend</h4>
                <div className="value">{data.weekendPercent}% weekend</div>
                <div className="sub">{data.weekdayCount} weekday, {data.weekendCount} weekend</div>
              </div>
              {data.peakDayOfWeek && (
                <div className="funstats-stat-card">
                  <h4>Most Active Day</h4>
                  <div className="value">{data.peakDayOfWeek.day}</div>
                  <div className="sub">{data.peakDayOfWeek.count} journeys</div>
                </div>
              )}
              {data.peakHour && (
                <div className="funstats-stat-card">
                  <h4>Peak Hour</h4>
                  <div className="value">{formatHour(data.peakHour.hour)}</div>
                  <div className="sub">{data.peakHour.count} journeys</div>
                </div>
              )}
              {data.favoriteSeason?.count > 0 && (
                <div className="funstats-stat-card">
                  <h4>Favorite Season</h4>
                  <div className="value">{seasonLabel(data.favoriteSeason.season)}</div>
                  <div className="sub">{data.favoriteSeason.count} journeys, {cd(data.favoriteSeason.distanceMiles)?.toFixed(0) ?? '--'} {distanceUnit}</div>
                </div>
              )}
              {data.longestStreak > 0 && (
                <div className="funstats-stat-card">
                  <h4>Longest Streak</h4>
                  <div className="value">{data.longestStreak} days</div>
                  <div className="sub">{data.longestStreakStart && data.longestStreakEnd ? `${formatDate(data.longestStreakStart)} – ${formatDate(data.longestStreakEnd)}` : ''}</div>
                </div>
              )}
              {data.currentStreak > 0 && (
                <div className="funstats-stat-card">
                  <h4>Current Streak</h4>
                  <div className="value">{data.currentStreak} days</div>
                  <div className="sub">Keep it going!</div>
                </div>
              )}
              {data.busiestDay && (
                <div className="funstats-stat-card">
                  <h4>Busiest Day</h4>
                  <div className="value">{data.busiestDay.count} journeys</div>
                  <div className="sub">{formatDate(data.busiestDay.date)}</div>
                </div>
              )}
              {data.longestBreak && (
                <div className="funstats-stat-card">
                  <h4>Longest Break</h4>
                  <div className="value">{formatCompactDurationMs(data.longestBreak.durationMs)}</div>
                  <div className="sub">Your longest hiatus</div>
                </div>
              )}
              {habitInsights.startTimeConsistencyHours != null && (
                <div className="funstats-stat-card">
                  <h4>Start-Time Consistency</h4>
                  <div className="value">{habitInsights.startTimeConsistencyHours.toFixed(1)}h</div>
                  <div className="sub">Lower means more routine start times</div>
                </div>
              )}
              {habitInsights.commuteWindow && (
                <div className="funstats-stat-card">
                  <h4>Commute Window</h4>
                  <div className="value">{habitInsights.commuteWindow.percent}%</div>
                  <div className="sub">{habitInsights.commuteWindow.count} weekday journeys in 6-9 AM or 4-7 PM</div>
                </div>
              )}
              {habitInsights.routineExplorer && (
                <div className="funstats-stat-card">
                  <h4>Routine vs Explorer</h4>
                  <div className="value">{routineExplorerLabel}</div>
                  <div className="sub">
                    {`Index ${formatSigned(habitInsights.routineExplorer.index)} (${habitInsights.routineExplorer.repeatedRouteRate}% repeat vs ${habitInsights.routineExplorer.newTerritoryRate}% new territory)`}
                  </div>
                </div>
              )}
              {habitInsights.activeDays30 && (
                <div className="funstats-stat-card">
                  <h4>Active Days / 30</h4>
                  <div className="value">{habitInsights.activeDays30.current} / 30</div>
                  <div className="sub">{`${formatSigned(habitInsights.activeDays30.delta, 0)} vs previous 30 days`}</div>
                </div>
              )}
              {habitInsights.burstiness && (
                <div className="funstats-stat-card">
                  <h4>Burstiness Score</h4>
                  <div className="value">{habitInsights.burstiness.percent}%</div>
                  <div className="sub">{habitInsights.burstiness.top10JourneyCount} journeys on your top 10 busiest days</div>
                </div>
              )}
              {habitInsights.medianGapDays != null && (
                <div className="funstats-stat-card">
                  <h4>Median Gap</h4>
                  <div className="value">{habitInsights.medianGapDays.toFixed(1)} days</div>
                  <div className="sub">Typical gap between active days</div>
                </div>
              )}
              {habitInsights.modeSwitch?.transitions > 0 && (
                <div className="funstats-stat-card">
                  <h4>Mode Switch Rate</h4>
                  <div className="value">{habitInsights.modeSwitch.percent}%</div>
                  <div className="sub">{habitInsights.modeSwitch.switches} switches across {habitInsights.modeSwitch.transitions} transitions</div>
                </div>
              )}
              {habitInsights.weekendDistanceBias && (
                <div className="funstats-stat-card">
                  <h4>Weekend Distance Bias</h4>
                  <div className="value">{formatSigned(habitInsights.weekendDistanceBias.biasPercent)}%</div>
                  <div className="sub">{habitInsights.weekendDistanceBias.distancePercent}% weekend distance vs {habitInsights.weekendDistanceBias.tripPercent}% weekend trips</div>
                </div>
              )}
              {habitInsights.mostPredictableWeekday && (
                <div className="funstats-stat-card">
                  <h4>Most Predictable Weekday</h4>
                  <div className="value">{habitInsights.mostPredictableWeekday.day}</div>
                  <div className="sub">
                    {predictableWeekdayHour != null
                      ? `${formatHour(predictableWeekdayHour)} starts, spread ${habitInsights.mostPredictableWeekday.stdDevHours.toFixed(1)}h`
                      : `${habitInsights.mostPredictableWeekday.sampleCount} journeys`}
                  </div>
                </div>
              )}
            </div>
          </section>

          {data.modeCounts && TRAVEL_MODES.some(m => data.modeCounts[m] > 0) && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Travel Modes</h2>
              <div className="funstats-stat-grid">
                {TRAVEL_MODES.filter(m => data.modeCounts[m] > 0).map(m => (
                  <div key={m} className="funstats-stat-card">
                    <h4>{modeLabel(m)}</h4>
                    <div className="value">{data.modeCounts[m]}</div>
                    <div className="sub">{cd(data.modeDistances[m])?.toFixed(1) ?? '--'} {distanceUnit} · {((data.modeCounts[m] / data.totalRoutes) * 100).toFixed(0)}%</div>
                  </div>
                ))}
              </div>
            </section>
          )}

          {data.elevation && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Elevation</h2>
              <div className="funstats-stat-grid">
                <div className="funstats-stat-card">
                  <h4>Total Gain</h4>
                  <div className="value">{elev(data.elevation.totalGainM)}<span className="unit">{elevationUnit}</span></div>
                </div>
                <div className="funstats-stat-card">
                  <h4>Total Loss</h4>
                  <div className="value">{elev(data.elevation.totalLossM)}<span className="unit">{elevationUnit}</span></div>
                </div>
                {data.elevation.peakElevationM != null && (
                  <div className="funstats-stat-card">
                    <h4>Peak Elevation</h4>
                    <div className="value">{elev(data.elevation.peakElevationM)}<span className="unit">{elevationUnit}</span></div>
                  </div>
                )}
                {data.elevation.totalGainM > 0 && (
                  <div className="funstats-stat-card">
                    <h4>Everests Climbed</h4>
                    <div className="value">{(data.elevation.totalGainM / EVEREST_M).toFixed(1)}x</div>
                    <div className="sub">{elev(EVEREST_M)} {elevationUnit} each</div>
                  </div>
                )}
              </div>
            </section>
          )}

          {data.superlatives?.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Journey Superlatives</h2>
              <div className="funstats-stat-grid">
                {data.superlatives.map((s, i) => (
                  <div key={i} className="funstats-stat-card">
                    <h4>{s.title}</h4>
                    <div className="value" style={{ fontSize: '0.95rem' }}>{s.desc}</div>
                    <div className="sub">{s.detail}</div>
                  </div>
                ))}
              </div>
            </section>
          )}

          {nextAchievements.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Next Up</h2>
              <div className="funstats-progress-list">
                {nextAchievements.map(a => {
                  const pct = Math.min(100, (a.current / a.target) * 100);
                  return (
                    <div key={a.key} className="funstats-progress-item">
                      <div className="funstats-progress-header">
                        <span className="funstats-progress-title">{a.title}</span>
                        <span className="funstats-progress-nums">{Math.round(a.current)} / {a.target} {a.unit}</span>
                      </div>
                      <div className="funstats-progress-bar-wrap">
                        <div className="funstats-progress-bar" style={{ width: `${pct}%` }} />
                      </div>
                    </div>
                  );
                })}
              </div>
            </section>
          )}

          <section className="funstats-panel">
            <h2 className="funstats-panel-title">Records</h2>
            <div className="funstats-stat-grid">
              {data.longestByDistance && (
                <div className="funstats-stat-card">
                  <h4>Longest Journey</h4>
                  <div className="value">{cd(data.longestByDistance.distanceMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                  <div className="sub">{data.longestByDistance.name || data.longestByDistance.date}</div>
                </div>
              )}
              {data.shortestByDistance && (
                <div className="funstats-stat-card">
                  <h4>Shortest Journey</h4>
                  <div className="value">{cd(data.shortestByDistance.distanceMiles)?.toFixed(2) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                  <div className="sub">{data.shortestByDistance.name || data.shortestByDistance.date}</div>
                </div>
              )}
              {data.longestByTime && (
                <div className="funstats-stat-card">
                  <h4>Longest by Time</h4>
                  <div className="value">{formatCompactDurationMs(data.longestByTime.durationMs)}</div>
                  <div className="sub">{data.longestByTime.name || data.longestByTime.date}</div>
                </div>
              )}
              {data.fastestByAvgSpeed && (
                <div className="funstats-stat-card">
                  <h4>Fastest Avg Speed</h4>
                  <div className="value">{cs(data.fastestByAvgSpeed.avgSpeedMph)?.toFixed(1) ?? '--'}<span className="unit">{speedUnit}</span></div>
                  <div className="sub">{data.fastestByAvgSpeed.name || data.fastestByAvgSpeed.date}</div>
                </div>
              )}
              {data.mostProductiveDay && (
                <div className="funstats-stat-card">
                  <h4>Best Day</h4>
                  <div className="value">{cd(data.mostProductiveDay.distanceMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                  <div className="sub">{formatDate(data.mostProductiveDay.date)}</div>
                </div>
              )}
              {data.mostProductiveMonth && (
                <div className="funstats-stat-card">
                  <h4>Best Month</h4>
                  <div className="value">{cd(data.mostProductiveMonth.distanceMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                  <div className="sub">{formatMonth(data.mostProductiveMonth.month)}</div>
                </div>
              )}
              {data.mostProductiveWeek && (
                <div className="funstats-stat-card">
                  <h4>Best Week</h4>
                  <div className="value">{cd(data.mostProductiveWeek.distanceMiles)?.toFixed(1) ?? '--'}<span className="unit">{distanceUnit}</span></div>
                  <div className="sub">{formatDate(data.mostProductiveWeek.startDate)} – {formatDate(data.mostProductiveWeek.endDate)}</div>
                </div>
              )}
            </div>
          </section>


          {data.clusters?.length > 0 && (
            <section className="funstats-panel">
              <h2 className="funstats-panel-title">Most Visited Locations</h2>
              <ul className="funstats-cluster-list">
                {data.clusters.map((c, i) => {
                  const name = geoName(c.lat, c.lon);
                  return (
                    <li key={i} className="funstats-cluster-item">
                      <span className="funstats-cluster-rank">{i + 1}</span>
                      <div className="funstats-cluster-info">
                        <div className="funstats-cluster-coord">{name || `${c.lat.toFixed(4)}, ${c.lon.toFixed(4)}`}</div>
                        <div className="funstats-cluster-visits">{c.visitCount} departure{c.visitCount !== 1 ? 's' : ''}</div>
                      </div>
                    </li>
                  );
                })}
              </ul>
            </section>
          )}

          {/* Portaled so it covers the app header instead of sitting under it. */}
          {isTempChartExpanded && tempSeries && createPortal(
            <div
              className={`funstats-chart-modal-backdrop${tempChartClosing ? ' funstats-chart-modal-backdrop--closing' : ''}`}
              role="presentation"
              onClick={closeTempChart}
            >
              <div
                className="funstats-chart-modal"
                role="dialog"
                aria-modal="true"
                aria-labelledby="funstats-temp-chart-title"
                onClick={(event) => event.stopPropagation()}
              >
                <div className="funstats-chart-modal-header">
                  <div>
                    <h2 id="funstats-temp-chart-title" className="funstats-chart-modal-title">
                      Temperature Over Time
                    </h2>
                    <p className="funstats-chart-modal-subtitle">
                      Scroll or pinch to zoom, drag to pan, Shift+drag to pick a range.
                      {tempSeries.hiddenCount > 0 && ' Pan left for earlier journeys.'}
                    </p>
                  </div>
                  <div className="funstats-chart-modal-actions">
                    <button
                      type="button"
                      className="funstats-chart-modal-close"
                      onClick={() => expandedTempChartRef.current?.resetZoom()}
                    >
                      Reset Zoom
                    </button>
                    <button
                      type="button"
                      className="funstats-chart-modal-close"
                      onClick={closeTempChart}
                      aria-label="Close expanded temperature graph"
                    >
                      Close
                    </button>
                  </div>
                </div>
                <div className="funstats-chart-modal-body">
                  <TemperatureChart series={tempSeries} expanded chartRef={expandedTempChartRef} />
                </div>
                <TemperatureLegend series={tempSeries} />
              </div>
            </div>,
            document.body,
          )}

        </div>
      </main>
    </div>
  );
}
