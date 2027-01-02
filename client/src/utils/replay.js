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

const HEADING_STEP_MS = 100;
const HEADING_REACH_STEPS = 12;
const HEADING_BLUR_STEPS = 12;
const MAX_TURN_PER_STEP = 9;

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

// What was recorded along the track, read at a spot: a segment and how far along it.
export function buildReadings(route) {
  const track = buildTrack(route);
  const { n, xs, ys, cum } = track;
  const { times, hasClock } = pointTimes(route, n);
  const elevation = finiteSeries(route.profileElevM, n);
  const speed = finiteSeries(route.profileSpeedMph, n);
  return {
    track,
    times,
    hasClock,
    hasElevation: Boolean(elevation),
    hasSpeed: Boolean(speed),
    startMs: times[0],
    endMs: times[n - 1],
    read: ({ i, f }) => ({
      x: lerp(xs[i], xs[i + 1], f),
      y: lerp(ys[i], ys[i + 1], f),
      timeMs: lerp(times[i], times[i + 1], f),
      miles: lerp(cum[i], cum[i + 1], f) - cum[0],
      elevationM: readSeries(elevation, i, f),
      speedMph: readSeries(speed, i, f),
    }),
  };
}

export function buildTimeline(route) {
  const { read, times, ...readings } = buildReadings(route);
  const { elapsed, duration } = replayClock(readings.track, times);

  const at = (ms) => {
    const spot = locate(elapsed, ms);
    return { elapsed: ms, index: spot.i, ...read(spot) };
  };

  const elapsedAt = (timeMs) => {
    const { i, f } = locate(times, timeMs);
    return lerp(elapsed[i], elapsed[i + 1], f);
  };

  return { ...readings, times, duration, elapsed, at, elapsedAt };
}

// Skips points closer than `gap` to the last one kept, so long tracks stay cheap to draw.
export function thinTrack({ n, xs, ys }, gap) {
  const flat = [xs[0], ys[0]];
  const indices = [0];
  for (let i = 1; i < n; i++) {
    const last = flat.length - 2;
    if (i < n - 1 && Math.hypot(xs[i] - flat[last], ys[i] - flat[last + 1]) < gap) continue;
    flat.push(xs[i], ys[i]);
    indices.push(i);
  }
  return { flat, indices };
}

export function keptUpTo(indices, index) {
  let lo = 0;
  let hi = indices.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (indices[mid] <= index) lo = mid + 1;
    else hi = mid;
  }
  return lo;
}

export function trackLength({ n, xs, ys }) {
  let length = 0;
  for (let i = 1; i < n; i++) length += Math.hypot(xs[i] - xs[i - 1], ys[i] - ys[i - 1]);
  return length;
}

function blur(values, reach) {
  const last = values.length - 1;
  return values.map((_, i) => {
    let sum = 0;
    for (let j = i - reach; j <= i + reach; j++) sum += values[Math.min(last, Math.max(0, j))];
    return sum / (reach * 2 + 1);
  });
}

function smoothHeadings(places, reach, minMove) {
  const last = places.length - 1;
  const headings = [];
  let heading = null;
  for (let i = 0; i <= last; i++) {
    const a = places[Math.max(0, i - reach)];
    const b = places[Math.min(last, i + reach)];
    if (Math.hypot(b.x - a.x, b.y - a.y) >= minMove) {
      const next = Math.atan2(b.x - a.x, b.y - a.y) * 180 / Math.PI;
      if (heading === null) headings.fill(next);
      // Unwrapped, so turning past north doesn't spin the long way round.
      heading = heading === null ? next : heading + ((((next - heading) % 360) + 540) % 360) - 180;
    }
    headings.push(heading);
  }
  if (heading === null) return headings.fill(0);
  return blur(blur(headings, HEADING_BLUR_STEPS), HEADING_BLUR_STEPS);
}

// Degrees clockwise from north. Stops hold the last heading; tracks that keep circling are read over longer stretches.
export function buildHeadings(timeline) {
  const steps = Math.ceil(timeline.duration / HEADING_STEP_MS);
  const places = Array.from({ length: steps + 1 }, (_, i) => timeline.at(Math.min(timeline.duration, i * HEADING_STEP_MS)));
  const perStep = trackLength(timeline.track) / steps;
  let headings;
  for (let reach = HEADING_REACH_STEPS; reach < steps; reach *= 2) {
    headings = smoothHeadings(places, reach, Math.max(1, perStep * HEADING_REACH_STEPS * 0.25));
    if (headings.every((h, i) => i === 0 || Math.abs(h - headings[i - 1]) <= MAX_TURN_PER_STEP)) break;
  }
  return (ms) => {
    const at = Math.min(steps, Math.max(0, ms / HEADING_STEP_MS));
    const i = Math.min(steps - 1, Math.floor(at));
    return lerp(headings[i], headings[i + 1], at - i);
  };
}

// Where on the track a photo belongs: by its time, or failing that by its position.
function photoSpot(photo, { track, times, hasClock, startMs, endMs }) {
  const taken = Date.parse(photo.takenAt);
  if (hasClock && taken >= startMs - PHOTO_GRACE_MS && taken <= endMs + PHOTO_GRACE_MS) {
    return { ...locate(times, taken), takenMs: taken };
  }
  if (photo.location?.lat == null || photo.location?.lon == null) return null;
  const [x, y] = fromLonLat([photo.location.lon, photo.location.lat]);
  let nearest = -1;
  let best = PHOTO_MAX_DISTANCE_M;
  for (let i = 0; i < track.n; i++) {
    const meters = metersBetween(track, i, x, y);
    if (meters < best) { best = meters; nearest = i; }
  }
  if (nearest < 0) return null;
  const i = Math.min(nearest, track.n - 2);
  return { i, f: nearest - i, takenMs: null };
}

// How the journey was going when a photo was taken, or null if it can't be tied to the track.
export function photoReading(photo, readings) {
  const spot = photoSpot(photo, readings);
  if (!spot) return null;
  const { miles, elevationM, speedMph } = readings.read(spot);
  const { takenMs } = spot;
  const timed = takenMs != null;
  const during = timed && takenMs >= readings.startMs && takenMs <= readings.endMs;
  return {
    miles,
    elevationM,
    // Placed by position alone, or taken before or after: the speed there says nothing about the photo.
    speedMph: during ? speedMph : null,
    sinceStartMs: timed ? takenMs - readings.startMs : null,
    when: !timed ? null : during ? 'during' : takenMs < readings.startMs ? 'before' : 'after',
  };
}

function photoElapsed(photo, timeline) {
  const spot = photoSpot(photo, timeline);
  return spot && lerp(timeline.elapsed[spot.i], timeline.elapsed[spot.i + 1], spot.f);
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
