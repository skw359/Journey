import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { ChevronDown, Download, Share2, ImageOff, Volume2, VolumeX } from 'lucide-react';
import apiFetch from '../api/apiFetch';
import { useUnits } from '../context/UnitsContext';
import { useToast } from '../context/ToastContext';
import USStateMap from '../components/USStateMap';
import EarthMoon from '../components/EarthMoon';
import { RollingNumber, SplitText } from '../components/ReviewMotion';
import { MODE_CONFIG } from '../utils/travelModes';
import { formatCompactDurationMs } from '../utils/formatters';
import { buildStory, formatCount, distanceDigits, monthName, plural, modePhrase } from '../utils/yearReviewStory';
import { renderReviewPng } from '../utils/yearReviewExport';
import { createReviewSound } from '../utils/yearReviewSound';
import './YearInReview.css';

const TIME_ZONE = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
const photoSrc = (filename) => `/photos/thumb/${filename}`;
// Uploads stay "Journey - <date> - <time>" until renamed.
const isNamed = (name) => Boolean(name) && !/^Journey - /.test(name);
const SOUND_KEY = 'yearReviewSound';

function prefersReducedMotion() {
  return window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches ?? false;
}

function useReveal() {
  const ref = useRef(null);
  const [shown, setShown] = useState(prefersReducedMotion);
  useEffect(() => {
    if (shown || !ref.current) return undefined;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) {
        setShown(true);
        observer.disconnect();
      }
    }, { threshold: 0.25 });
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, [shown]);
  return [ref, shown];
}

const SceneShown = createContext(false);
const Sound = createContext(null);

function Scene({ id, hue, className = '', label, onShow, children }) {
  const [ref, shown] = useReveal();
  const sound = useContext(Sound);
  const wasShown = useRef(shown);
  useEffect(() => {
    if (!shown || wasShown.current) return;
    wasShown.current = true;
    sound?.whoosh();
    onShow?.(sound);
  }, [shown, sound, onShow]);
  return (
    <section
      ref={ref}
      id={id}
      aria-label={label}
      className={`yir-scene ${className}${shown ? ' is-shown' : ''}`}
      style={{ '--hue': hue }}
    >
      <SceneShown.Provider value={shown}>
        <div className="yir-scene-inner">{children}</div>
      </SceneShown.Provider>
    </section>
  );
}

function Roll({ value, digits = 0, quiet = false, duration }) {
  const active = useContext(SceneShown);
  const sound = useContext(Sound);
  const onRoll = useCallback((ms) => { if (!quiet) sound?.roll(ms); }, [quiet, sound]);
  return <RollingNumber value={value} digits={digits} active={active} reduced={prefersReducedMotion()} duration={duration} onRoll={onRoll} />;
}

function SoundToggle({ on, onToggle }) {
  return (
    <button
      type="button"
      className={`yir-sound${on ? ' is-on' : ''}`}
      aria-pressed={on}
      aria-label={on ? 'Turn sound off' : 'Turn sound on'}
      onClick={onToggle}
    >
      {on ? <Volume2 size={18} aria-hidden="true" /> : <VolumeX size={18} aria-hidden="true" />}
      <span className="yir-sound-bars" aria-hidden="true"><i /><i /><i /></span>
    </button>
  );
}

function YearPicker({ years, year, onPick, always = false }) {
  if (years.length < (always ? 1 : 2)) return null;
  return (
    <nav className="yir-years" aria-label="Choose a year">
      {years.slice().sort((a, b) => a.year - b.year).map((y) => (
        <button
          key={y.year}
          type="button"
          className={`yir-year${y.year === year ? ' is-current' : ''}`}
          aria-current={y.year === year ? 'true' : undefined}
          onClick={() => onPick(y.year)}
        >
          {y.year}
        </button>
      ))}
    </nav>
  );
}

function Opener({ story, review, onPick, soundOn, onSound }) {
  return (
    <Scene id="yir-open" hue={152} className="yir-open" label={`${story.year} in review`}>
      <YearPicker years={review.years} year={review.year} onPick={onPick} />
      <p className="yir-kicker">Your year in Journey</p>
      <h1 className="yir-year-title" aria-label={String(story.year)}>
        {String(story.year).split('').map((digit, i) => (
          <span key={i} style={{ '--i': i }} aria-hidden="true">{digit}</span>
        ))}
      </h1>
      {story.partial && <p className="yir-partial">{story.partial}</p>}
      <SplitText
        as="p"
        className="yir-lede"
        delay={650}
        step={45}
        text={`${plural(story.journeys, 'journey')} across ${plural(story.activeDays, 'day')}. Here’s how ${story.year} moved.`}
      />
      <div className="yir-open-actions">
        <a className="yir-scroll-cue" href="#yir-distance" aria-label="Start the review">
          <ChevronDown size={28} aria-hidden="true" />
        </a>
        {!soundOn && (
          <button type="button" className="yir-button yir-sound-cta" onClick={onSound}>
            <Volume2 size={18} aria-hidden="true" /> Play with sound
          </button>
        )}
      </div>
    </Scene>
  );
}

function DistanceScene({ story }) {
  const digits = distanceDigits(story.distance.value);
  return (
    <Scene id="yir-distance" hue={152} className="yir-distance" label="Total distance">
      <p className="yir-kicker">All told, you covered</p>
      <p className="yir-mega">
        <Roll value={story.distance.value} digits={digits} duration={2400} />
        <span className="yir-mega-unit">{story.distance.unit}</span>
      </p>
      <svg className="yir-trail" viewBox="0 0 1000 120" preserveAspectRatio="none" aria-hidden="true">
        <path d="M0,90 C160,10 300,110 470,60 S780,0 1000,40" pathLength="1" />
      </svg>
      <p className="yir-body">
        Over {plural(story.journeys, 'journey')}
        {story.movingTimeMs > 0 && <> and {formatCompactDurationMs(story.movingTimeMs)} on the move</>}.
      </p>
    </Scene>
  );
}

const chimeOnShow = (sound) => sound?.chime(76);

function ComparisonScene({ comparison }) {
  if (!comparison) return null;
  // A full lap or more is the Earth scene's.
  if (comparison.kind === 'earth') return null;
  return (
    <Scene id="yir-compare" hue={205} className="yir-compare" label="Distance comparison" onShow={chimeOnShow}>
      <p className="yir-kicker">That’s the distance from</p>
      <SplitText
        as="h2"
        className="yir-headline"
        text={`${comparison.from} to ${comparison.to}`}
        dim={[comparison.from.split(' ').length]}
      />
      <svg className="yir-arc" viewBox="0 0 600 220" aria-hidden="true">
        <path className="yir-arc-ghost" d="M60,180 Q300,-20 540,180" />
        <path className="yir-arc-line" d="M60,180 Q300,-20 540,180" pathLength="1" />
        <circle cx="60" cy="180" r="9" />
        <circle className="yir-arc-end" cx="540" cy="180" r="9" />
      </svg>
      {comparison.times && <p className="yir-body yir-times">…{comparison.times}.</p>}
      <p className="yir-note">{comparison.note}</p>
    </Scene>
  );
}

const earthOnShow = (sound) => sound?.chime(72);

function EarthScene({ earth }) {
  if (!earth) return null;
  return (
    <Scene id="yir-earth" hue={218} className="yir-earth yir-space" label="Around the world" onShow={earthOnShow}>
      <div className="yir-earth-grid">
        <div>
          <p className="yir-kicker">Seen from space</p>
          <h2 className="yir-headline yir-earth-headline">
            <span className="yir-earth-figure"><Roll value={earth.around.value} digits={earth.around.digits} duration={2600} />{earth.around.percent ? '%' : ''}</span>
            {' '}
            <SplitText text={earth.around.suffix.replace(/^% /, '')} delay={400} />
          </h2>
          <SplitText as="p" className="yir-body" text={earth.moon} delay={900} step={40} />
          <p className="yir-note">{earth.note}</p>
        </div>
        <EarthStage laps={earth.laps} />
      </div>
    </Scene>
  );
}

function EarthStage({ laps }) {
  const shown = useContext(SceneShown);
  return <EarthMoon laps={laps} active={shown} reduced={prefersReducedMotion()} />;
}

function LongestDayScene({ day, longestJourney, distText }) {
  if (!day) return null;
  const [, month, date] = day.date.split('-');
  return (
    <Scene id="yir-day" hue={36} className="yir-day" label="Longest day">
      <div className="yir-day-grid">
        <div className="yir-calendar" aria-hidden="true">
          <div className="yir-calendar-head">{monthName(`2000-${month}`, 'short')}</div>
          <div className="yir-calendar-day">{Number(date)}</div>
        </div>
        <div>
          <p className="yir-kicker">Your biggest day</p>
          <SplitText as="h2" className="yir-headline" text={`${day.weekday}, ${day.label}`} />
          <p className="yir-stat-line"><Roll value={day.value} digits={distanceDigits(day.value)} /> {day.unit} in one day</p>
          <p className="yir-body">
            {day.journeys > 1 ? `Spread over ${day.journeys} journeys.` : 'All in a single journey.'}
            {longestJourney && longestJourney.distanceMiles > 0 && (isNamed(longestJourney.name)
              ? <> Your longest single journey this year: <strong>{longestJourney.name}</strong>, {distText(longestJourney.distanceMiles)}.</>
              : <> Your longest single journey this year covered {distText(longestJourney.distanceMiles)}.</>)}
          </p>
        </div>
      </div>
    </Scene>
  );
}

const monthsOnShow = (sound) => sound?.chime(74);

function MonthsScene({ review, busiest, distText }) {
  if (!busiest) return null;
  const peak = Math.max(...review.months.map((m) => m.distanceMiles));
  return (
    <Scene id="yir-months" hue={268} className="yir-months" label="Busiest month" onShow={monthsOnShow}>
      <p className="yir-ghost-word" aria-hidden="true">{busiest.name}</p>
      <p className="yir-kicker">Your biggest month</p>
      <SplitText as="h2" className="yir-headline" text={busiest.name} by="letter" step={55} />
      <p className="yir-body">
        {busiest.distance} across {plural(busiest.journeys, 'journey')} on {plural(busiest.activeDays, 'day')}
        {busiest.share >= 0.05 && <> — {Math.round(busiest.share * 100)}% of your year’s distance</>}.
      </p>
      <ol className="yir-bars" aria-label="Distance by month">
        {review.months.map((m, i) => (
          <li
            key={m.month}
            className={`${m.month === busiest.month ? 'is-peak' : ''}${m.future ? ' is-future' : ''}`}
            style={{ '--h': peak > 0 ? m.distanceMiles / peak : 0, '--i': i }}
          >
            <span className="yir-bar" />
            <span className="yir-bar-label" aria-hidden="true">{monthName(m.month, 'narrow')}</span>
            <span className="yir-sr">{monthName(m.month)}: {m.future ? 'still to come' : distText(m.distanceMiles)}</span>
          </li>
        ))}
      </ol>
      <p className="yir-note">Busiest is measured by distance traveled.</p>
    </Scene>
  );
}

function ModeScene({ review, topMode, distText }) {
  if (!topMode) return null;
  const Icon = MODE_CONFIG[topMode.mode]?.icon;
  const total = review.modes.reduce((sum, m) => sum + m.distanceMiles, 0);
  return (
    <Scene id="yir-mode" hue={172} className="yir-mode" label="Top transportation mode" onShow={chimeOnShow}>
      <div className="yir-mode-grid">
        <div className="yir-mode-badge" aria-hidden="true">{Icon && <Icon size={96} strokeWidth={1.6} />}</div>
        <div>
          <p className="yir-kicker">How you got around</p>
          <SplitText as="h2" className="yir-headline" text={topMode.headline} />
          <p className="yir-body">
            <strong className="yir-inline-roll"><Roll value={Math.round(topMode.share * 100)} quiet duration={1600} />%</strong> of your distance, over {plural(topMode.journeys, 'journey')}.
          </p>
        </div>
      </div>
      {review.modes.length > 1 && (
        <ul className="yir-modes">
          {review.modes.map((m, i) => (
            <li key={m.mode} style={{ '--w': total > 0 ? m.distanceMiles / total : 0, '--i': i }}>
              <span className="yir-modes-label">{modePhrase(m.mode).short}</span>
              <span className="yir-modes-track"><span /></span>
              <span className="yir-modes-value">{distText(m.distanceMiles)}</span>
            </li>
          ))}
        </ul>
      )}
      {review.unknownModeJourneys > 0 && (
        <p className="yir-note">
          {plural(review.unknownModeJourneys, 'journey')} had no travel mode recorded and {review.unknownModeJourneys === 1 ? 'is' : 'are'} counted as driving, as in Fun Stats.
        </p>
      )}
    </Scene>
  );
}

function PlacesScene({ review, discoveries }) {
  const usStates = review.states.visited;
  if (!discoveries && usStates.length === 0) return null;
  const shownNames = discoveries?.names.slice(0, 24) || [];
  const hiddenNames = (discoveries?.names.length || 0) - shownNames.length + (discoveries?.more || 0);
  return (
    <Scene id="yir-places" hue={328} className="yir-places" label="New places">
      {discoveries && (
        <>
          <p className="yir-kicker">{review.hasHistoryBefore ? 'New on your map' : 'On your map'}</p>
          <p className="yir-mega yir-mega-sm">
            <Roll value={discoveries.count} />
            <span className="yir-mega-unit">{discoveries.label}</span>
          </p>
          <p className="yir-body">{discoveries.sub}</p>
          {shownNames.length > 0 && (
            <ul className="yir-names" aria-label={discoveries.shortLabel}>
              {shownNames.map((name, i) => <li key={name} style={{ '--i': i }}>{name}</li>)}
              {hiddenNames > 0 && <li className="yir-names-more">and {formatCount(hiddenNames)} more</li>}
            </ul>
          )}
          {discoveries.caveats.map((c) => <p key={c} className="yir-note">{c}</p>)}
        </>
      )}
      {usStates.length > 0 && (
        <div className="yir-states">
          <p className="yir-body">
            <strong>{plural(usStates.length, 'state')}</strong>
            {review.hasHistoryBefore && review.states.newStates.length > 0 && <>, {formatCount(review.states.newStates.length)} of them new this year</>}.
          </p>
          <USStateMap visitedStates={usStates} />
        </div>
      )}
    </Scene>
  );
}

function PhotosScene({ review }) {
  const [failed, setFailed] = useState(() => new Set());
  const photos = review.photos.filter((p) => !failed.has(p.filename));
  if (photos.length === 0) return null;
  return (
    <Scene id="yir-photos" hue={20} className="yir-photos" label="Photos by month" onShow={(sound) => sound?.shutters(photos.length)}>
      <p className="yir-kicker">The year in pictures</p>
      <SplitText as="h2" className="yir-headline" text={photos.length === 1 ? 'One month, one frame' : `${photos.length} months, ${photos.length} frames`} />
      <ul className="yir-film">
        {photos.map((p, i) => (
          <li key={p.month} style={{ '--i': i }}>
            <figure>
              <img
                src={photoSrc(p.filename)}
                alt={`A photo from ${monthName(p.month)}`}
                loading="lazy"
                decoding="async"
                onError={() => setFailed((prev) => new Set(prev).add(p.filename))}
              />
              <figcaption>
                {monthName(p.month, 'short')}
                {p.monthPhotoCount > 1 && <span> · 1 of {p.monthPhotoCount}</span>}
              </figcaption>
            </figure>
          </li>
        ))}
      </ul>
      <p className="yir-note">From each month’s longest journey with photos.</p>
    </Scene>
  );
}

const finaleOnShow = (sound) => sound?.sparkle();

function Finale({ story, review, onPick }) {
  const toast = useToast();
  const sound = useContext(Sound);
  const [includePhotos, setIncludePhotos] = useState(review.photos.length > 0);
  const [busy, setBusy] = useState(false);
  const canShareFiles = typeof navigator.canShare === 'function';

  const exportPng = useCallback(async (share) => {
    setBusy(true);
    try {
      const blob = await renderReviewPng(story, review, { includePhotos, photoSrc });
      const name = `journey-${story.year}-in-review.png`;
      const file = new File([blob], name, { type: 'image/png' });
      if (share && navigator.canShare?.({ files: [file] })) {
        await navigator.share({ files: [file], title: `My ${story.year} in Journey` });
        sound?.sparkle();
      } else {
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = name;
        a.click();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
        sound?.sparkle();
      }
    } catch (err) {
      if (err?.name !== 'AbortError') toast.error('Could not create the image');
    } finally {
      setBusy(false);
    }
  }, [story, review, includePhotos, toast, sound]);

  const cells = [
    { number: story.distance.value, digits: distanceDigits(story.distance.value), unit: story.distance.unit, label: 'traveled' },
    { number: story.journeys, label: story.journeys === 1 ? 'journey' : 'journeys' },
    { number: story.activeDays, label: 'days on the move' },
    story.discoveries && { number: story.discoveries.count, label: story.discoveries.label },
    story.topMode && { value: story.topMode.short, label: 'top mode' },
    review.streak && { number: review.streak.days, unit: review.streak.days === 1 ? 'day' : 'days', label: 'longest streak' },
  ].filter(Boolean);

  return (
    <Scene id="yir-finale" hue={152} className="yir-finale" label="Summary" onShow={finaleOnShow}>
      <p className="yir-kicker">That was {story.year}</p>
      <SplitText as="h2" className="yir-headline" text={story.partial ? 'And the year isn’t over yet.' : 'What a year.'} />
      {review.spiritAnimal && (
        <p className="yir-body yir-spirit">
          You traveled like a <strong>{review.spiritAnimal.name}</strong>. {review.spiritAnimal.trait}.
        </p>
      )}
      <dl className="yir-summary">
        {cells.map((c, i) => (
          <div key={c.label} style={{ '--i': i }}>
            <dt>{c.label}</dt>
            <dd>
              {c.number != null ? <><Roll value={c.number} digits={c.digits || 0} quiet duration={1500 + i * 150} />{c.unit ? ` ${c.unit}` : ''}</> : c.value}
            </dd>
          </div>
        ))}
      </dl>
      <div className="yir-export">
        <div className="yir-export-actions">
          {canShareFiles && (
            <button type="button" className="yir-button yir-button-primary" onClick={() => exportPng(true)} disabled={busy}>
              <Share2 size={18} aria-hidden="true" /> Share image
            </button>
          )}
          <button type="button" className={`yir-button${canShareFiles ? '' : ' yir-button-primary'}`} onClick={() => exportPng(false)} disabled={busy}>
            <Download size={18} aria-hidden="true" /> {busy ? 'Creating…' : 'Save PNG'}
          </button>
        </div>
        {review.photos.length > 0 && (
          <label className="yir-toggle">
            <input type="checkbox" checked={includePhotos} onChange={(e) => setIncludePhotos(e.target.checked)} />
            Include photos
          </label>
        )}
        <p className="yir-note">
          The image shows totals{includePhotos && review.photos.length > 0 ? ' and your monthly photos' : ''} only: no maps, places or journey names.
        </p>
      </div>
      <YearPicker years={review.years} year={review.year} onPick={onPick} />
      <Link to="/funstats" className="yir-back">Back to Fun Stats</Link>
    </Scene>
  );
}

function Shell({ children }) {
  return <div id="main-app" className="yir"><main className="yir-main">{children}</main></div>;
}

export default function YearInReview() {
  const { year: yearParam } = useParams();
  const navigate = useNavigate();
  const units = useUnits();
  const [state, setState] = useState({ status: 'loading', review: null, key: null });
  const requestKey = yearParam || '';
  const [sound] = useState(createReviewSound);
  const [soundOn, setSoundOn] = useState(() => localStorage.getItem(SOUND_KEY) === 'on');

  // Browsers only start audio from a click or key press.
  useEffect(() => {
    if (!soundOn || sound.enabled) return undefined;
    const start = () => sound.enable();
    window.addEventListener('pointerdown', start, { once: true });
    window.addEventListener('keydown', start, { once: true });
    return () => {
      window.removeEventListener('pointerdown', start);
      window.removeEventListener('keydown', start);
    };
  }, [soundOn, sound]);

  useEffect(() => () => sound.dispose(), [sound]);

  const toggleSound = useCallback(() => {
    if (sound.enabled) {
      sound.disable();
      setSoundOn(false);
      localStorage.setItem(SOUND_KEY, 'off');
    } else if (sound.enable()) {
      setSoundOn(true);
      localStorage.setItem(SOUND_KEY, 'on');
    }
  }, [sound]);

  useEffect(() => {
    let cancelled = false;
    const params = new URLSearchParams({ tz: TIME_ZONE });
    if (yearParam) params.set('year', yearParam);
    apiFetch(`/api/year-in-review?${params}`, { credentials: 'include' })
      .then((res) => { if (!res.ok) throw new Error('Failed to load your year'); return res.json(); })
      .then((review) => { if (!cancelled) setState({ status: 'ready', review, key: requestKey }); })
      .catch((err) => { if (!cancelled) setState({ status: 'error', error: err.message, key: requestKey }); });
    return () => { cancelled = true; };
  }, [yearParam, requestKey]);

  const story = useMemo(
    () => (state.review && !state.review.empty ? buildStory(state.review, units) : null),
    [state.review, units],
  );

  const pickYear = useCallback((year) => {
    navigate(`/review/${year}`);
    document.querySelector('.yir-main')?.scrollTo({ top: 0, behavior: prefersReducedMotion() ? 'auto' : 'smooth' });
  }, [navigate]);

  if (state.status === 'loading' || (state.key !== requestKey && state.status !== 'error')) {
    return <Shell><div className="yir-status"><div className="yir-spinner" aria-label="Loading your year" /></div></Shell>;
  }
  if (state.status === 'error') {
    return <Shell><div className="yir-status"><h2>Couldn’t load your year</h2><p>{state.error}</p></div></Shell>;
  }

  const { review } = state;
  if (review.empty) {
    return (
      <Shell>
        <div className="yir-status">
          <ImageOff size={36} aria-hidden="true" />
          <h2>No journeys in {review.year}</h2>
          <p>{review.years.length > 0 ? 'Pick a year you traveled in:' : 'Record some journeys and your year in review will appear here.'}</p>
          <YearPicker years={review.years} year={review.year} onPick={pickYear} always />
        </div>
      </Shell>
    );
  }

  return (
    <div id="main-app" className="yir">
      <Sound.Provider value={sound}>
      <main className="yir-main" key={review.year}>
        <Opener story={story} review={review} onPick={pickYear} soundOn={soundOn} onSound={toggleSound} />
        <DistanceScene story={story} />
        <ComparisonScene comparison={story.comparison} />
        <EarthScene earth={story.earth} />
        <LongestDayScene day={story.longestDay} longestJourney={review.longestJourney} distText={story.distText} />
        <MonthsScene review={review} busiest={story.busiest} distText={story.distText} />
        <ModeScene review={review} topMode={story.topMode} distText={story.distText} />
        <PlacesScene review={review} discoveries={story.discoveries} />
        <PhotosScene review={review} />
        <Finale story={story} review={review} onPick={pickYear} />
      </main>
      <SoundToggle on={soundOn} onToggle={toggleSound} />
      </Sound.Provider>
    </div>
  );
}
