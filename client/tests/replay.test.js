import test from 'node:test';
import assert from 'node:assert/strict';
import { register } from 'node:module';

register('./resolve-ol.mjs', import.meta.url);
const { buildHeadings, buildReadings, buildTimeline, canReplay, keptUpTo, momentAt, photoMoments, photoReading, thinTrack } = await import('../src/utils/replay.js');

const START = Date.parse('2026-06-01T15:00:00Z');
const MINUTE = 60_000;
const close = (actual, expected, tolerance, label = '') =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${label} ${actual} vs ${expected}`);

// One point every `stepMs`, heading north about 111 m at a time.
function drive(points, { stepMs = 10_000 } = {}) {
  return {
    coordinates: Array.from({ length: points }, (_, i) => [40 + i * 0.001, -74]),
    profileTimeMs: Array.from({ length: points }, (_, i) => START + i * stepMs),
    profileDistMi: Array.from({ length: points }, (_, i) => i * 0.069),
    profileElevM: Array.from({ length: points }, (_, i) => 100 + i),
    profileSpeedMph: Array.from({ length: points }, () => 25),
  };
}

function thin(route, every) {
  const keep = (series) => series.filter((_, i) => i % every === 0 || i === series.length - 1);
  return Object.fromEntries(Object.entries(route).map(([key, series]) => [key, keep(series)]));
}

test('a replay lasts 30 to 60 seconds however long the journey was', () => {
  close(buildTimeline(drive(7)).duration, 30_000, 500, 'one minute');
  close(buildTimeline(drive(361)).duration, 45_000, 1, 'one hour');
  assert.equal(buildTimeline(drive(5000)).duration, 60_000);
});

test('steady travel plays back evenly', () => {
  const timeline = buildTimeline(drive(361));
  const start = timeline.at(0);
  assert.equal(start.timeMs, START);
  assert.equal(start.miles, 0);
  const middle = timeline.at(timeline.duration / 2);
  close(middle.timeMs, START + 30 * MINUTE, 1);
  close(middle.miles, 180 * 0.069, 1e-6);
  close(middle.elevationM, 280, 1e-6);
  assert.equal(middle.speedMph, 25);
  const end = timeline.at(timeline.duration);
  close(end.timeMs, START + 60 * MINUTE, 1e-3);
  close(end.miles, 360 * 0.069, 1e-6);
  close(timeline.at(timeline.duration + 5000).timeMs, end.timeMs, 1e-3);
});

test('long stops are shortened and the travel around them keeps its pace', () => {
  const route = drive(121);
  const stopMs = 3 * 60 * MINUTE;
  const parked = Array.from({ length: 60 }, (_, i) => i);
  route.coordinates.splice(61, 0, ...parked.map((i) => [40.06 + (i % 3) * 0.00005, -74]));
  route.profileTimeMs = [
    ...route.profileTimeMs.slice(0, 61),
    ...parked.map((i) => START + 600_000 + ((i + 1) * stopMs) / 60),
    ...route.profileTimeMs.slice(61).map((t) => t + stopMs),
  ];
  delete route.profileDistMi;
  const timeline = buildTimeline(route);
  const stop = timeline.elapsedAt(START + 600_000 + stopMs) - timeline.elapsedAt(START + 600_000);
  assert.ok(stop > 0 && stop < timeline.duration * 0.03, `stop took ${stop}`);
  const before = timeline.elapsedAt(START + 500_000) - timeline.elapsedAt(START);
  const after = timeline.elapsedAt(START + stopMs + 1_200_000) - timeline.elapsedAt(START + stopMs + 700_000);
  close(before, after, 1);
});

test('a recording gap is shortened, but evenly sparse points are not a gap', () => {
  const route = drive(120);
  route.profileTimeMs = route.profileTimeMs.map((t, i) => (i < 60 ? t : t + 5 * 60 * MINUTE));
  const timeline = buildTimeline(route);
  assert.ok(timeline.elapsed[60] - timeline.elapsed[59] < timeline.duration * 0.03);

  const sparse = buildTimeline(drive(50, { stepMs: 6 * MINUTE }));
  close(sparse.elapsed[1], sparse.duration / 49, 1);
});

test('many stops together stay a small part of the replay', () => {
  const route = { coordinates: [], profileTimeMs: [] };
  let t = START;
  for (let i = 0; i < 80; i++) {
    route.coordinates.push([40 + i * 0.001, -74], [40 + i * 0.001, -74]);
    route.profileTimeMs.push(t, t + 5 * MINUTE);
    t += 5 * MINUTE + 10_000;
  }
  const { elapsed, duration } = buildTimeline(route);
  let stopped = 0;
  for (let i = 0; i < 160; i += 2) stopped += elapsed[i + 1] - elapsed[i];
  assert.ok(stopped <= duration * 0.21, `${stopped} of ${duration}`);
});

test('a journey that never moved still has a timeline', () => {
  const coordinates = Array.from({ length: 10 }, () => [40, -74]);
  const timeline = buildTimeline({ coordinates, profileTimeMs: coordinates.map((_, i) => START + i * MINUTE) });
  close(timeline.at(timeline.duration / 2).timeMs, START + 4.5 * MINUTE, 1);
});

test('missing or unusable times are spread from start to end', () => {
  const { coordinates } = drive(11);
  const range = { startTime: new Date(START).toISOString(), endTime: new Date(START + 10 * MINUTE).toISOString() };
  for (const profileTimeMs of [undefined, [], [1, 2], coordinates.map(() => null), coordinates.map(() => START)]) {
    const timeline = buildTimeline({ coordinates, profileTimeMs, ...range });
    assert.equal(timeline.hasClock, true);
    close(timeline.at(timeline.duration / 2).timeMs, START + 5 * MINUTE, 1);
  }
  const undated = buildTimeline({ coordinates });
  assert.equal(undated.hasClock, false);
  assert.equal(undated.at(0).speedMph, null);
  assert.ok(undated.at(undated.duration).miles > 0);
});

test('times that run backwards never move the replay backwards', () => {
  const route = drive(20);
  route.profileTimeMs[10] = START;
  const { elapsed } = buildTimeline(route);
  for (let i = 1; i < elapsed.length; i++) assert.ok(elapsed[i] >= elapsed[i - 1]);
});

test('the same moment is found again after the full track replaces the preview', () => {
  const full = buildTimeline(drive(1001));
  const preview = buildTimeline(thin(drive(1001), 10));
  for (const share of [0, 0.31, 0.77, 1]) {
    const seen = preview.at(preview.duration * share);
    const resumed = full.at(full.elapsedAt(seen.timeMs));
    close(resumed.timeMs, seen.timeMs, 1);
    close(resumed.y, seen.y, 1);
  }
});

test('gaps in a reading use the nearest value or none', () => {
  const route = drive(4);
  route.profileElevM = [null, 50, null, null];
  const timeline = buildTimeline(route);
  assert.equal(timeline.at(0).elevationM, 50);
  assert.equal(timeline.at(timeline.duration).elevationM, null);
});

test('photos are placed by time, then by location, or left out', () => {
  const timeline = buildTimeline(drive(361));
  const at = (ms) => new Date(START + ms).toISOString();
  const moments = photoMoments([
    { id: 'middle', takenAt: at(30 * MINUTE) },
    { id: 'just-before', takenAt: at(-5 * MINUTE) },
    { id: 'wrong-clock', takenAt: at(-600 * MINUTE), location: { lat: 40.09, lon: -74.001 } },
    { id: 'far-away', location: { lat: 41, lon: -75 } },
    { id: 'unplaced' },
    { id: 'converting', status: 'processing', takenAt: at(20 * MINUTE) },
  ], timeline);
  assert.deepEqual(moments.map((m) => m.photos.map((p) => p.id)), [['just-before'], ['wrong-clock'], ['middle']]);
  assert.equal(moments[0].at, 0);
  close(moments[1].at, timeline.duration / 4, 1);
  close(moments[2].at, timeline.duration / 2, 1);
  assert.deepEqual(photoMoments(undefined, timeline), []);
});

test('photos taken together share a moment, shown for a limited time', () => {
  const timeline = buildTimeline(drive(361));
  const at = (ms) => new Date(START + ms).toISOString();
  const moments = photoMoments([
    { id: 'b', takenAt: at(10 * MINUTE + 5000) },
    { id: 'a', takenAt: at(10 * MINUTE) },
    { id: 'c', takenAt: at(40 * MINUTE) },
  ], timeline);
  assert.deepEqual(moments.map((m) => m.photos.map((p) => p.id)), [['a', 'b'], ['c']]);
  const [first, second] = moments;
  assert.equal(momentAt(moments, first.at - 1, 2500), null);
  assert.equal(momentAt(moments, first.at, 2500), first);
  assert.equal(momentAt(moments, first.at + 2499, 2500), first);
  assert.equal(momentAt(moments, first.at + 2500, 2500), null);
  assert.equal(momentAt(moments, second.at + 100, 2500), second);
  assert.equal(momentAt([], 0, 2500), null);
});

test('only journeys with a line can be replayed', () => {
  assert.equal(canReplay(null), false);
  assert.equal(canReplay({ coordinates: [[40, -74]] }), false);
  assert.equal(canReplay({ coordinates: [[40, -74], [40, -73]] }), true);
});

// A track through [east, north] metres near the equator, a point every 10 seconds.
function path(points) {
  return {
    coordinates: points.map(([east, north]) => [north / 111_320, east / 111_320]),
    profileTimeMs: points.map((_, i) => START + i * 10_000),
  };
}

const leg = (from, to, count) => Array.from({ length: count }, (_, i) => [
  from[0] + ((to[0] - from[0]) * i) / count,
  from[1] + ((to[1] - from[1]) * i) / count,
]);

const turnsBetweenFrames = (heading, duration) => {
  let most = 0;
  for (let ms = 100; ms <= duration; ms += 100) most = Math.max(most, Math.abs(heading(ms) - heading(ms - 100)));
  return most;
};

test('the camera heading follows the direction of travel and turns gradually', () => {
  const timeline = buildTimeline(path([...leg([0, 0], [0, 20_000], 100), ...leg([0, 20_000], [20_000, 20_000], 101)]));
  const heading = buildHeadings(timeline);
  close(heading(0), 0, 0.5, 'north');
  close(heading(timeline.duration), 90, 0.5, 'east');
  close(heading(timeline.duration / 2), 45, 8, 'mid-turn');
  assert.ok(turnsBetweenFrames(heading, timeline.duration) < 9);
});

test('turning past south does not spin the camera the long way round', () => {
  const timeline = buildTimeline(path([...leg([0, 0], [4000, -20_000], 100), ...leg([4000, -20_000], [0, -40_000], 101)]));
  const heading = buildHeadings(timeline);
  close(heading(timeline.duration) - heading(0), 22.6, 1);
});

test('a stop with wandering GPS holds the heading', () => {
  const stop = Array.from({ length: 120 }, (_, i) => [10_000 + (i % 3) * 8, (i % 5) * 6]);
  const timeline = buildTimeline(path([...leg([0, 0], [10_000, 0], 100), ...stop, ...leg([10_000, 0], [20_000, 0], 100)]));
  const heading = buildHeadings(timeline);
  for (let ms = 0; ms <= timeline.duration; ms += 100) close(heading(ms), 90, 5, `at ${ms}`);
});

test('running laps does not whirl the camera', () => {
  const laps = Array.from({ length: 1500 }, (_, i) => [Math.sin(i / 8) * 64, Math.cos(i / 8) * 64]);
  const timeline = buildTimeline(path(laps));
  assert.ok(turnsBetweenFrames(buildHeadings(timeline), timeline.duration) <= 9);
});

test('a journey that never moves still has a heading', () => {
  const timeline = buildTimeline(path([[0, 0], [0, 0], [0, 0]]));
  assert.equal(buildHeadings(timeline)(timeline.duration), 0);
});

test('thinning keeps both ends and spaces out the rest', () => {
  const { track } = buildTimeline(drive(101));
  const { flat, indices } = thinTrack(track, 500);
  assert.equal(indices[0], 0);
  assert.equal(indices.at(-1), 100);
  assert.equal(flat.length, indices.length * 2);
  assert.ok(indices.length > 10 && indices.length < 50);
  assert.equal(keptUpTo(indices, 0), 1);
  assert.equal(keptUpTo(indices, indices[3]), 4);
  assert.equal(keptUpTo(indices, 100), indices.length);
});

test('a photo reads the journey at the moment it was taken', () => {
  const readings = buildReadings(drive(361));
  const at = (ms, extra) => photoReading({ takenAt: new Date(START + ms).toISOString(), ...extra }, readings);

  const during = at(30 * MINUTE);
  close(during.miles, 180 * 0.069, 1e-6);
  close(during.elevationM, 280, 1e-6);
  assert.equal(during.speedMph, 25);
  assert.equal(during.sinceStartMs, 30 * MINUTE);
  assert.equal(during.when, 'during');

  const before = at(-5 * MINUTE);
  assert.deepEqual([before.when, before.miles, before.speedMph], ['before', 0, null]);
  const after = at(65 * MINUTE);
  assert.equal(after.when, 'after');
  assert.equal(after.speedMph, null);
  close(after.miles, 360 * 0.069, 1e-6);
  assert.equal(at(24 * 60 * MINUTE), null);
});

test('a photo with only a position has a distance but no time or speed', () => {
  const readings = buildReadings(drive(361));
  const reading = photoReading({ location: { lat: 40.1, lon: -74 } }, readings);
  close(reading.miles, 100 * 0.069, 1e-6);
  assert.deepEqual([reading.speedMph, reading.sinceStartMs, reading.when], [null, null, null]);
  const last = photoReading({ location: { lat: 40.36, lon: -74 } }, readings);
  close(last.miles, 360 * 0.069, 1e-6);
  assert.equal(photoReading({ location: { lat: 41, lon: -74 } }, readings), null);
  assert.equal(photoReading({}, readings), null);
});
