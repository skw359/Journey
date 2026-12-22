import { fromLonLat } from 'ol/proj.js';
import { buildTrack } from './routeMeasure.js';
import { isViewable } from './media.js';

const MIN_DURATION_MS = 30_000;
const MAX_DURATION_MS = 60_000;
const FULL_LENGTH_MOVING_MS = 2 * 3_600_000;

const STOP_RADIUS_M = 40;
const STOP_MIN_MS = 60_000;
const GAP_MIN_MS = 120_000;
const GAP_MEDIAN_RATIO = 10;
// Shares of the moving time: the most one stop or gap may take, and all of them together.
const IDLE_SHARE = 0.02;
const IDLE_TOTAL_SHARE = 0.25;

// Same grace the server gives photos taken just before or after the recording.
const PHOTO_GRACE_MS = 10 * 60_000;
const PHOTO_MAX_DISTANCE_M = 1600;
const PHOTO_GROUP_MS = 1500;

const lerp = (a, b, f) => a + (b - a) * f;

function finiteSeries(series, n) {
  if (!Array.isArray(series) || series.length !== n) return null;
  const values = series.map((v) => (v == null || v === '' ? NaN : Number(v)));
  return values.some(Number.isFinite) ? values : null;
}

function pointTimes(route, n) {
  const recorded = finiteSeries(route.profileTimeMs, n);
  if (recorded?.every(Number.isFinite)) {
    for (let i = 1; i < n; i++) recorded[i] = Math.max(recorded[i], recorded[i - 1]);
    if (recorded[n - 1] > recorded[0]) return { times: recorded, hasClock: true };
  }
  const start = Date.parse(route.startTime);
  const end = Date.parse(route.endTime);
  const hasClock = end > start;
  const span = hasClock ? end - start : (n - 1) * 1000;
  const from = hasClock ? start : 0;
  return { times: Array.from({ length: n }, (_, i) => from + (span * i) / (n - 1)), hasClock };
}

// Mercator stretches distances by 1/cos(latitude).
function metersBetween(track, i, x, y) {
  return Math.hypot(track.xs[i] - x, track.ys[i] - y) * Math.cos(track.lats[i] * Math.PI / 180);
}

// Stretches where nothing happens, as [first, last] point indices.
function findIdleSpans(track, times) {
  const { n, xs, ys } = track;
  const steps = times.slice(1).map((t, i) => t - times[i]).sort((a, b) => a - b);
  const gapMs = Math.max(GAP_MIN_MS, steps[steps.length >> 1] * GAP_MEDIAN_RATIO);
  const spans = [];
  let i = 0;
  while (i < n - 1) {
    let j = i;
    while (j + 1 < n && metersBetween(track, i, xs[j + 1], ys[j + 1]) <= STOP_RADIUS_M) j++;
    if (times[j] - times[i] >= STOP_MIN_MS) {
      spans.push([i, j]);
      i = j;
      continue;
    }
    if (times[i + 1] - times[i] > gapMs) spans.push([i, i + 1]);
    i++;
  }
  return spans;
}

function replayClock(track, times) {
  const { n } = track;
  const spans = findIdleSpans(track, times);
  const idleMs = spans.map(([a, b]) => times[b] - times[a]);
  const moving = times[n - 1] - times[0] - idleMs.reduce((sum, ms) => sum + ms, 0);

  const factors = new Float64Array(n - 1).fill(1);
  if (moving > 0) {
    const capped = idleMs.map((ms) => Math.min(ms, moving * IDLE_SHARE));
    const total = capped.reduce((sum, ms) => sum + ms, 0);
    const fit = Math.min(1, (moving * IDLE_TOTAL_SHARE) / (total || 1));
    spans.forEach(([a, b], s) => factors.fill((capped[s] * fit) / idleMs[s], a, b));
  }

  const length = moving > 0 ? moving : times[n - 1] - times[0];
  const duration = lerp(MIN_DURATION_MS, MAX_DURATION_MS, Math.min(1, length / FULL_LENGTH_MOVING_MS));
  const elapsed = new Float64Array(n);
  for (let i = 1; i < n; i++) elapsed[i] = elapsed[i - 1] + (times[i] - times[i - 1]) * factors[i - 1];
  const scale = duration / elapsed[n - 1];
  for (let i = 1; i < n; i++) elapsed[i] *= scale;
  elapsed[n - 1] = duration;
  return { elapsed, duration };
}

// The segment holding `value` in an ascending series, and how far along it.
function locate(series, value) {
  let lo = 0;
  let hi = series.length - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (series[mid] <= value) lo = mid;
    else hi = mid;
  }
  const span = series[hi] - series[lo];
  const f = span > 0 ? (value - series[lo]) / span : 0;
  return { i: lo, f: Math.min(1, Math.max(0, f)) };
}

function readSeries(series, i, f) {
  if (!series) return null;
  const a = series[i];
  const b = series[i + 1];
  if (!Number.isFinite(a)) return Number.isFinite(b) ? b : null;
  return Number.isFinite(b) ? lerp(a, b, f) : a;
}

export function canReplay(route) {
  return Array.isArray(route?.coordinates) && route.coordinates.length > 1;
}

export function buildTimeline(route) {
  const track = buildTrack(route);
  const { n, xs, ys, cum } = track;
  const { times, hasClock } = pointTimes(route, n);
  const { elapsed, duration } = replayClock(track, times);
  const elevation = finiteSeries(route.profileElevM, n);
  const speed = finiteSeries(route.profileSpeedMph, n);

  const at = (ms) => {
    const { i, f } = locate(elapsed, ms);
    return {
      index: i,
      x: lerp(xs[i], xs[i + 1], f),
      y: lerp(ys[i], ys[i + 1], f),
      timeMs: lerp(times[i], times[i + 1], f),
      miles: lerp(cum[i], cum[i + 1], f) - cum[0],
      elevationM: readSeries(elevation, i, f),
      speedMph: readSeries(speed, i, f),
    };
  };

  const elapsedAt = (timeMs) => {
    const { i, f } = locate(times, timeMs);
    return lerp(elapsed[i], elapsed[i + 1], f);
  };

  return {
    track,
    duration,
    hasClock,
    hasElevation: Boolean(elevation),
    hasSpeed: Boolean(speed),
    startMs: times[0],
    endMs: times[n - 1],
    elapsed,
    at,
    elapsedAt,
  };
}

function photoElapsed(photo, timeline) {
  const taken = Date.parse(photo.takenAt);
  if (timeline.hasClock && taken >= timeline.startMs - PHOTO_GRACE_MS && taken <= timeline.endMs + PHOTO_GRACE_MS) {
    return timeline.elapsedAt(taken);
  }
  if (photo.location?.lat == null || photo.location?.lon == null) return null;
  const [x, y] = fromLonLat([photo.location.lon, photo.location.lat]);
  let nearest = -1;
  let best = PHOTO_MAX_DISTANCE_M;
  for (let i = 0; i < timeline.track.n; i++) {
    const meters = metersBetween(timeline.track, i, x, y);
    if (meters < best) { best = meters; nearest = i; }
  }
  return nearest < 0 ? null : timeline.elapsed[nearest];
}

// Photos taken close together share one moment.
export function photoMoments(photos, timeline) {
  const placed = (photos || [])
    .filter(isViewable)
    .map((photo) => ({ photo, at: photoElapsed(photo, timeline) }))
    .filter(({ at }) => at != null)
    .sort((a, b) => a.at - b.at);

  const moments = [];
  for (const { photo, at } of placed) {
    const last = moments[moments.length - 1];
    if (last && at - last.at < PHOTO_GROUP_MS) last.photos.push(photo);
    else moments.push({ at, photos: [photo] });
  }
  return moments;
}

export function momentAt(moments, elapsed, windowMs) {
  for (let i = moments.length - 1; i >= 0; i--) {
    if (moments[i].at <= elapsed) return elapsed - moments[i].at < windowMs ? moments[i] : null;
  }
  return null;
}
