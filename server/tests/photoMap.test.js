'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const h = require('./helpers');

const START = Date.UTC(2025, 9, 29, 9, 26, 40);
const LAT = 40.748817;
const LON = -73.985428;
const STEP = 0.0001;

function exifTime(ms) {
    return new Date(ms).toISOString().slice(0, 19).replace('T', ' ').replace(/-/g, ':');
}

async function jpeg(exif) {
    let image = require('sharp')({ create: { width: 32, height: 24, channels: 3, background: '#2266aa' } }).jpeg();
    if (exif) image = image.withExif(exif);
    return image.toBuffer();
}

function clip(file, metadata) {
    const args = ['-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=320x240:rate=10', '-t', '1', '-c:v', 'mpeg4'];
    for (const [key, value] of Object.entries(metadata)) args.push('-metadata', `${key}=${value}`);
    args.push('-f', 'mov', file);
    return new Promise((resolve, reject) => {
        execFile('ffmpeg', args, (err) => (err ? reject(err) : resolve(fs.readFileSync(file))));
    });
}

const near = (actual, expected, label) => assert.ok(Math.abs(actual - expected) < 1e-6, `${label}: ${actual} vs ${expected}`);

test('photo map: capture time and place', { skip: h.skipReason() }, async (t) => {
    const env = await h.setupTestServer();
    t.after(env.teardown);
    const { origin, pool } = env;
    const owner = await h.registerAdmin(origin);
    const other = await h.registerInvited(origin, owner, 'other');
    const schema = require('../db').tenantSchemaForUser(owner.user.id);

    const journey = (await h.uploadJourney(owner, h.journeyZip(h.lineRows({ start: START, lat: LAT, lon: LON, stepDeg: STEP })))).data;
    const upload = async (name, bytes, type = 'image/jpeg') => {
        const form = new FormData();
        form.append('photos', new Blob([bytes], { type }), name);
        const res = await owner.post(`/api/routes/${journey.id}/photos`, { body: form });
        assert.equal(res.status, 200, res.text);
        return res.data.photos[0];
    };
    const photoNamed = async (name) => (await owner.get(`/api/routes/${journey.id}/photos`)).data.photos.find((p) => p.originalName === name);

    await t.test('a photo with its own GPS keeps that position', async () => {
        await upload('gps.jpg', await jpeg({
            IFD2: { DateTimeOriginal: exifTime(START + 30_000), OffsetTimeOriginal: '+00:00' },
            IFD3: { GPSLatitudeRef: 'N', GPSLatitude: '41/1 0/1 0/1', GPSLongitudeRef: 'W', GPSLongitude: '74/1 30/1 0/1' },
        }));
        const photo = await photoNamed('gps.jpg');
        assert.equal(photo.takenAt, new Date(START + 30_000).toISOString());
        assert.equal(photo.location.source, 'exif');
        near(photo.location.lat, 41, 'lat');
        near(photo.location.lon, -74.5, 'lon');
    });

    await t.test('a photo with only a time is placed along the journey', async () => {
        await upload('timed.jpg', await jpeg({
            IFD2: { DateTimeOriginal: exifTime(START + 100_000), OffsetTimeOriginal: '-05:00', SubSecTimeOriginal: '500' },
        }));
        // -05:00 moves the instant five hours later, past the recording.
        assert.equal((await photoNamed('timed.jpg')).location, null);

        await upload('timed-utc.jpg', await jpeg({
            IFD2: { DateTimeOriginal: exifTime(START + 100_000), OffsetTimeOriginal: '+00:00', SubSecTimeOriginal: '500' },
        }));
        const photo = await photoNamed('timed-utc.jpg');
        assert.equal(photo.location.source, 'route');
        near(photo.location.lat, LAT + 100.5 * STEP, 'lat');
        near(photo.location.lon, LON + 100.5 * STEP, 'lon');
    });

    await t.test('photos just outside the recording snap to its ends; others are left off the map', async () => {
        await upload('early.jpg', await jpeg({ IFD2: { DateTimeOriginal: exifTime(START - 5 * 60_000), OffsetTimeOriginal: '+00:00' } }));
        await upload('bare.jpg', await jpeg());
        const early = await photoNamed('early.jpg');
        near(early.location.lat, LAT, 'lat');
        near(early.location.lon, LON, 'lon');
        const bare = await photoNamed('bare.jpg');
        assert.equal(bare.takenAt, null);
        assert.equal(bare.location, null);
    });

    await t.test('a video is placed from its container tags', async () => {
        const file = path.join(os.tmpdir(), `photomap-${process.pid}.mov`);
        t.after(() => fs.rmSync(file, { force: true }));
        const video = await upload('clip.mov', await clip(file, {
            location: '+40.7500-073.9800/',
            creation_time: new Date(START + 60_000).toISOString(),
        }), 'video/quicktime');
        const deadline = Date.now() + 60_000;
        let ready;
        while (!(ready = (await photoNamed('clip.mov')))?.status || ready.status === 'processing') {
            if (Date.now() > deadline) assert.fail(`${video.id} still processing`);
            await new Promise((resolve) => setTimeout(resolve, 100));
        }
        assert.equal(ready.status, 'ready');
        assert.equal(ready.takenAt, new Date(START + 60_000).toISOString());
        assert.deepEqual(ready.location, { lat: 40.75, lon: -73.98, source: 'exif' });
    });

    await t.test('the photo map lists placed media and counts the rest', async () => {
        const res = await owner.get('/api/photo-map');
        assert.equal(res.status, 200, res.text);
        const names = res.data.photos.map((p) => p.originalName).sort();
        assert.deepEqual(names, ['clip.mov', 'early.jpg', 'gps.jpg', 'timed-utc.jpg']);
        assert.equal(res.data.unplaced, 2);
        const gps = res.data.photos.find((p) => p.originalName === 'gps.jpg');
        assert.equal(gps.routeId, journey.id);
        assert.equal(gps.routeName, journey.name);
        assert.deepEqual((await other.get('/api/photo-map')).data, { photos: [], unplaced: 0 });
    });

    await t.test('a changed track moves route-placed photos but not GPS ones', async () => {
        await pool.query(`
            UPDATE ${schema}.routes
            SET coordinates = (SELECT jsonb_agg(jsonb_set(c, '{0}', to_jsonb((c->>0)::float8 + 1))) FROM jsonb_array_elements(coordinates) c)
            WHERE id = $1
        `, [journey.id]);
        const photos = (await owner.get('/api/photo-map')).data.photos;
        const timed = photos.find((p) => p.originalName === 'timed-utc.jpg');
        near(timed.location.lat, LAT + 1 + 100.5 * STEP, 'moved lat');
        near(photos.find((p) => p.originalName === 'gps.jpg').location.lat, 41, 'gps lat');
    });

    await t.test('existing photos are read by the backfill', async () => {
        await pool.query(`UPDATE ${schema}.photos SET taken_at = NULL, lat = NULL, lon = NULL, geo_source = NULL, capture_read = FALSE`);
        const { backfillPhotoCapture } = require('../utils/photoCaptureBackfill');
        assert.equal(await backfillPhotoCapture(), 5, 'the video is read from its kept original');
        const { rows } = await pool.query(`SELECT original_name, geo_source, capture_read FROM ${schema}.photos ORDER BY original_name COLLATE "C"`);
        assert.deepEqual(rows.map((r) => [r.original_name, r.geo_source, r.capture_read]), [
            ['bare.jpg', null, true],
            ['clip.mov', 'exif', true],
            ['early.jpg', 'route', true],
            ['gps.jpg', 'exif', true],
            ['timed-utc.jpg', 'route', true],
            ['timed.jpg', null, true],
        ]);
        assert.equal(await backfillPhotoCapture(), 0, 'nothing left to read');
    });

    await t.test('capture data survives Trash and restore', async () => {
        const trashed = await owner.delete(`/api/routes/${journey.id}`);
        assert.equal(trashed.status, 200, trashed.text);
        assert.equal((await owner.post(`/api/routes/trash/${trashed.data.trashId}/restore`)).status, 200);
        const photo = await photoNamed('gps.jpg');
        assert.equal(photo.location.source, 'exif');
        assert.equal(photo.takenAt, new Date(START + 30_000).toISOString());
    });

    await t.test('pin thumbnails are served', async () => {
        const photo = await photoNamed('gps.jpg');
        assert.equal((await owner.get(`/photos/thumb-160/${photo.filename}`)).status, 200);
        assert.equal((await other.get(`/photos/thumb-160/${photo.filename}`)).status, 404);
    });
});

test('capture parsing', async () => {
    const { exifDate, iso6709, captureFromExif, videoCapture } = require('../utils/mediaCapture');
    assert.equal(exifDate('2026:10:14 17:20:47', '-04:00', '774').toISOString(), '2026-10-14T21:20:47.774Z');
    assert.equal(exifDate('0000:00:00 00:00:00'), null);
    assert.equal(exifDate('garbage'), null);
    assert.deepEqual(iso6709('+26.0720-080.1453+003.123/'), { lat: 26.072, lon: -80.1453 });
    assert.equal(iso6709('+00.0000+000.0000/'), null);
    assert.deepEqual(captureFromExif({
        DateTimeOriginal: '2026:10:14 17:20:47', GPSDateStamp: '2026:10:14', GPSTimeStamp: [21, 20, 43.04],
        GPSLatitude: [26, 4, 19.19], GPSLatitudeRef: 'S', GPSLongitude: [80, 8, 43.2], GPSLongitudeRef: 'E',
    }), { takenAt: new Date('2026-10-14T21:20:43.040Z'), lat: -26.071997222222222, lon: 80.14533333333334 });
    assert.equal(captureFromExif({ Make: 'Apple' }), null);
    assert.equal(videoCapture({ format: { tags: {
        'com.apple.quicktime.creationdate': '2026-10-14T17:20:47-0400', creation_time: '2026-10-14T21:20:00.000000Z',
    } } }).takenAt.toISOString(), '2026-10-14T21:20:47.000Z');
});

test('route interpolation', () => {
    const { positionAt, trackOf, GRACE_MS } = require('../utils/photoPlacement');
    const track = trackOf({ id: 'r', coordinates: [[0, 0], [1, 2], [null, null], [2, 4]], profile_time_ms: [0, 1000, 1500, 2000] });
    assert.equal(track.length, 3);
    assert.deepEqual(positionAt(track, 500), [0.5, 1]);
    assert.deepEqual(positionAt(track, 1750), [1.75, 3.5]);
    assert.deepEqual(positionAt(track, -GRACE_MS), [0, 0]);
    assert.equal(positionAt(track, -GRACE_MS - 1), null);
    assert.equal(positionAt(track, 2000 + GRACE_MS + 1), null);
    assert.equal(positionAt([], 0), null);
});
