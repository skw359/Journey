import test from 'node:test';
import assert from 'node:assert/strict';
import { inTripOrder, smallThumbUrl } from '../src/utils/media.js';

const spot = { lat: 40, lon: -74, source: 'exif' };
const at = (minute) => new Date(Date.UTC(2026, 5, 1, 15, minute)).toISOString();

test('media runs in the order it was taken, with what can\'t be placed last', () => {
  const items = [
    { id: 'undated' },
    { id: 'other-day', takenAt: '2026-05-01T00:00:00Z' },
    { id: 'late', takenAt: at(30), location: spot },
    { id: 'placed-undated', location: spot },
    { id: 'undated-2' },
    { id: 'early', takenAt: at(5), location: spot },
  ];
  assert.deepEqual(inTripOrder(items).map((i) => i.id), ['early', 'late', 'placed-undated', 'other-day', 'undated', 'undated-2']);
  assert.equal(items[0].id, 'undated');
  assert.deepEqual(inTripOrder(undefined), []);
});

test('small thumbnails come from the photo or the video\'s poster', () => {
  assert.equal(smallThumbUrl({ kind: 'photo', filename: 'a.jpg' }), '/photos/thumb-160/a.jpg');
  assert.equal(smallThumbUrl({ kind: 'video', filename: 'a.mp4', posterFilename: 'a-poster.jpg' }), '/photos/thumb-160/a-poster.jpg');
  assert.equal(smallThumbUrl({ kind: 'video', filename: 'a.mp4', posterFilename: null }), null);
  assert.equal(smallThumbUrl({ kind: 'photo', urls: { thumb: '/t' } }), '/t');
  assert.equal(smallThumbUrl({ kind: 'video', urls: { thumb: '/t' }, hasPoster: false }), null);
});
