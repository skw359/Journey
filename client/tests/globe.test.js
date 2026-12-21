import test from 'node:test';
import assert from 'node:assert/strict';
import { fibonacciSphere, toLatLon, orient } from '../src/utils/globe.js';

const near = (a, b, tol = 1e-6) => assert.ok(Math.abs(a - b) <= tol, `${a} vs ${b}`);

test('lattice points sit on the unit sphere and cover both hemispheres evenly', () => {
  const n = 4000;
  const points = fibonacciSphere(n);
  let north = 0;
  for (let i = 0; i < n; i++) {
    near(Math.hypot(points[i * 3], points[i * 3 + 1], points[i * 3 + 2]), 1, 1e-5);
    if (points[i * 3 + 1] > 0) north++;
  }
  assert.equal(north, n / 2);
});

test('latitude and longitude come back from sphere points', () => {
  near(toLatLon(0, 1, 0)[0], 90);
  near(toLatLon(0, 0, 1)[1], 0);
  near(toLatLon(1, 0, 0)[1], 90);
  near(toLatLon(0, 0, -1)[1], 180);
});

test('turning the globe keeps points on the sphere and brings the far side round', () => {
  const [x, y, depth] = orient(0, 0, -1, Math.PI, 0);
  near(x, 0);
  near(y, 0);
  near(depth, 1, 1e-9);
  const tilted = orient(0.3, 0.4, Math.sqrt(1 - 0.25), 1.1, 0.41);
  near(Math.hypot(...tilted), 1, 1e-9);
  // The north pole leans left by the tilt.
  const pole = orient(0, 1, 0, 0, 0.41);
  near(pole[0], -Math.sin(0.41));
  near(pole[1], Math.cos(0.41));
});

test('longitudes across the antimeridian are made continuous', async () => {
  const { unwrap } = await import('../src/utils/globe.js');
  assert.deepEqual(unwrap([178, 179.5, -179.5, -178]), [178, 179.5, 180.5, 182]);
  assert.deepEqual(unwrap([-170, 170]), [-170, -190]);
  assert.deepEqual(unwrap([10, 20, 30]), [10, 20, 30]);
});

test('looking down from above brings the north pole toward the viewer', () => {
  const pole = orient(0, 1, 0, 0, 0, 0.3);
  near(pole[2], Math.sin(0.3));
  near(Math.hypot(...orient(0.6, 0, 0.8, 0.7, 0.4, 0.3)), 1, 1e-9);
});
