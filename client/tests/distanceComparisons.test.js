import test from 'node:test';
import assert from 'node:assert/strict';
import { CITY_PAIRS, greatCircleMiles, pickComparison, timesPhrase, EARTH_CIRCUMFERENCE_MILES } from '../src/utils/distanceComparisons.js';

const near = (actual, expected, tolerance) => assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} vs ${expected}`);

test('city distances are real straight-line distances', () => {
  const byName = (from, to) => CITY_PAIRS.find((p) => p.from.name === from && p.to.name === to).miles;
  // Published great-circle distances between city centres.
  near(byName('New York', 'Los Angeles'), 2445, 15);
  near(byName('London', 'Paris'), 213, 5);
  near(byName('London', 'New York'), 3459, 20);
  near(byName('London', 'Sydney'), 10560, 40);
  near(greatCircleMiles({ lat: 0, lon: 0 }, { lat: 0, lon: 180 }), EARTH_CIRCUMFERENCE_MILES / 2, 20);
  for (let i = 1; i < CITY_PAIRS.length; i++) assert.ok(CITY_PAIRS[i].miles >= CITY_PAIRS[i - 1].miles);
});

test('the comparison is the longest pair the total covers', () => {
  assert.equal(pickComparison(0), null);
  assert.equal(pickComparison(10), null, 'shorter than every pair');
  const ny = pickComparison(2500);
  assert.equal(ny.kind, 'cities');
  assert.deepEqual([ny.from, ny.to], ['New York', 'Los Angeles']);
  assert.ok(ny.times >= 1 && ny.times < 1.1);
  const laps = pickComparison(EARTH_CIRCUMFERENCE_MILES * 2.5);
  assert.equal(laps.kind, 'earth');
  near(laps.times, 2.5, 1e-9);
});

test('times over reads naturally', () => {
  assert.equal(timesPhrase(1.05), null);
  assert.equal(timesPhrase(1.42), '1.4 times over');
  assert.equal(timesPhrase(2.01), 'twice over');
  assert.equal(timesPhrase(3.79), '3.7 times over');
});
