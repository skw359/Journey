'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const h = require('./helpers');

const START = Date.UTC(2025, 9, 29, 9, 26, 40);
const LAT = 40.748817;
const LON = -73.985428;
const STEP = 0.0001;
const COUNT = 600;
const at = (i) => [LAT + i * STEP, LON + i * STEP];

const exifTime = (ms) => new Date(ms).toISOString().slice(0, 19).replace('T', ' ').replace(/-/g, ':');
const degrees = (value) => `${Math.round(Math.abs(value) * 1e6)}/1000000 0/1 0/1`;

function jpeg({ position, time } = {}) {
    const exif = {
        ...(time ? { IFD2: { DateTimeOriginal: exifTime(time), OffsetTimeOriginal: '+00:00' } } : {}),
        ...(position ? {
            IFD3: { GPSLatitudeRef: 'N', GPSLatitude: degrees(position[0]), GPSLongitudeRef: 'W', GPSLongitude: degrees(position[1]) },
        } : {}),
    };
    let image = require('sharp')({ create: { width: 32, height: 24, channels: 3, background: '#2266aa' } }).jpeg();
    if (time || position) image = image.withExif(exif);
    return image.toBuffer();
}

function hasFfmpeg() {
    try {
        execFileSync('ffmpeg', ['-version'], { stdio: 'ignore' });
        return true;
    } catch {
        return false;
    }
}

test('share links', { skip: h.skipReason() }, async (t) => {
    const env = await h.setupTestServer();
    t.after(env.teardown);
    const { origin, pool, dataDir } = env;
    const { haversine } = require('../utils/geo');
    const { zoneAround } = require('../utils/shares');
    const meters = (a, b) => haversine(a[0], a[1], b[0], b[1]) * 1609.344;

    const owner = await h.registerAdmin(origin);
    const other = await h.registerInvited(origin, owner, 'other');
    const visitor = h.agent(origin);
    const rows = h.lineRows({ count: COUNT, start: START, lat: LAT, lon: LON, stepDeg: STEP });
    rows[5] = { ...rows[5], waypoint: true, note: 'Front door' };
    rows[300] = { ...rows[300], waypoint: true, note: 'Viewpoint' };
    const { id: routeId } = (await h.uploadJourney(owner, h.journeyZip(rows))).data;

    const share = async (options = {}, id = routeId) => {
        const res = await owner.post('/api/shares', { json: { routeId: id, ...options } });
        assert.equal(res.status, 201, res.text);
        return { ...res.data, api: `/api/shared/${res.data.url.split('/shared/')[1]}` };
    };
    const upload = async (name, bytes, type = 'image/jpeg') => {
        const form = new FormData();
        form.append('photos', new Blob([bytes], { type }), name);
        const res = await owner.post(`/api/routes/${routeId}/photos`, { body: form });
        assert.equal(res.status, 200, res.text);
        return res.data.photos[0].id;
    };

    await t.test('the hidden circle covers the endpoint but is not centred on it', () => {
        let furthest = 0;
        for (let i = 0; i < 500; i++) {
            const end = [-70 + (i * 0.2803), -179 + (i * 0.7163)];
            const zone = zoneAround(end, 400);
            const offset = meters(end, [zone.lat, zone.lon]);
            furthest = Math.max(furthest, offset);
            assert.ok(zone.miles * 1609.344 - offset >= 399, `covers 400 m around ${end}`);
        }
        assert.ok(furthest > 200);
    });

    await t.test('only the owner can create, list and turn off links, on the web or a paired phone', async () => {
        assert.equal((await visitor.post('/api/shares', { json: { routeId } })).status, 401);
        assert.equal((await visitor.get('/api/shares')).status, 401);
        assert.equal((await other.post('/api/shares', { json: { routeId } })).status, 404);

        const link = await share();
        assert.deepEqual((await other.get('/api/shares')).data, []);
        assert.equal((await other.delete(`/api/shares/${link.id}`)).status, 404);
        const { data: listed } = await owner.get(`/api/shares?routeId=${routeId}`);
        assert.deepEqual(listed.map((s) => [s.id, s.url]), [[link.id, link.url]]);

        assert.equal((await visitor.get(link.api)).status, 200);
        assert.equal((await owner.delete(`/api/shares/${link.id}`)).status, 200);
        assert.equal((await visitor.get(link.api)).status, 404);

        const pair = async (user) => {
            const { data } = await user.post('/api/pairing/tokens', { json: {} });
            return h.agent(origin, { bearer: data.token });
        };
        const phone = await pair(owner);
        const otherPhone = await pair(other);
        const made = await phone.post('/api/shares', { json: { routeId } });
        assert.equal(made.status, 201, made.text);
        const api = `/api/shared/${made.data.url.split('/shared/')[1]}`;
        assert.deepEqual((await phone.get(`/api/shares?routeId=${routeId}`)).data.map((s) => s.id), [made.data.id]);
        assert.equal((await otherPhone.post('/api/shares', { json: { routeId } })).status, 404);
        assert.deepEqual((await otherPhone.get('/api/shares')).data, []);
        assert.equal((await otherPhone.delete(`/api/shares/${made.data.id}`)).status, 404);
        assert.equal((await visitor.get(api)).status, 200);
        assert.equal((await phone.delete(`/api/shares/${made.data.id}`)).status, 200);
        assert.equal((await visitor.get(api)).status, 404);
    });

    await t.test('rejects bad options', async () => {
        for (const bad of [{ expiresInDays: 0 }, { expiresInDays: 1.5 }, { expiresInDays: 9999 }, { hideMeters: 5 }, { includePhotos: 'yes' }]) {
            const res = await owner.post('/api/shares', { json: { routeId, ...bad } });
            assert.equal(res.status, 400, JSON.stringify(bad));
        }
        const short = (await h.uploadJourney(owner, h.journeyZip(h.lineRows({ count: 100, start: START - 9e7 })))).data;
        const res = await owner.post('/api/shares', { json: { routeId: short.id, hideMeters: 1600 } });
        assert.equal(res.status, 409, res.text);
    });

    await t.test('a visitor gets the trimmed journey and nothing private', async () => {
        const link = await share();
        const res = await visitor.get(link.api);
        assert.equal(res.headers.get('set-cookie'), null);
        assert.equal(res.headers.get('x-robots-tag'), 'noindex');
        assert.equal(res.headers.get('cache-control'), 'no-store');
        const { journey } = res.data;
        assert.deepEqual(Object.keys(journey).sort(), [
            'avgElevation', 'avgSpeed', 'coordinates', 'date', 'distance', 'duration', 'elevationGain', 'elevationLoss',
            'endCoord', 'endTime', 'isFullResolution', 'lowestElevation', 'name', 'photos', 'profileDistMi', 'profileElevM',
            'profileSpeedMph', 'profileTimeMs', 'startCoord', 'startTime', 'topElevation', 'topSpeed', 'totalPoints',
            'travelMode', 'watchRecorded', 'waypoints', 'weather',
        ]);

        const ends = [at(0), at(COUNT - 1)];
        for (const point of [...journey.coordinates, journey.startCoord, journey.endCoord]) {
            for (const end of ends) assert.ok(meters(point, end) >= 399, `${point} is ${meters(point, end)} m from an end`);
        }
        assert.ok(new Date(journey.startTime).getTime() > START);
        assert.equal(journey.profileDistMi[0], 0);
        assert.equal(journey.profileTimeMs.length, journey.coordinates.length);
        const full = (await owner.get(`/api/routes/${routeId}`)).data;
        assert.ok(Number(journey.distance) < Number(full.distance));
        assert.deepEqual(journey.waypoints.map((wp) => wp.note), ['Viewpoint']);
        for (const secret of [routeId, owner.user.id, 'Front door']) assert.ok(!res.text.includes(secret), secret);
    });

    await t.test('a route that comes back past its start hides that part too', async () => {
        const out = h.lineRows({ count: 400, start: START + 9e7, lat: LAT, lon: LON, stepDeg: STEP });
        const back = [...out].reverse().map((row, i) => ({ ...row, ts: START + 9e7 + (400 + i) * 1000 }));
        const again = out.map((row, i) => ({ ...row, ts: START + 9e7 + (800 + i) * 1000 }));
        const loop = (await h.uploadJourney(owner, h.journeyZip([...out, ...back, ...again]))).data;
        const { data } = await visitor.get((await share({}, loop.id)).api);
        assert.ok(data.journey.coordinates.length > 100);
        for (const point of data.journey.coordinates) assert.ok(meters(point, at(0)) >= 399);
    });

    await t.test('the full route is shared only when asked for', async () => {
        const { data } = await visitor.get((await share({ hideMeters: 0 })).api);
        assert.equal(data.journey.coordinates.length, COUNT);
        assert.equal(data.journey.waypoints.length, 2);
    });

    await t.test('photos: hidden ones stay hidden, shared ones lose their metadata', async () => {
        const home = await upload('home.jpg', await jpeg({ position: at(2), time: START + 2000 }));
        const early = await upload('early.jpg', await jpeg({ time: START - 3600_000 }));
        const middle = await upload('middle.jpg', await jpeg({ position: at(300), time: START + 300_000 }));

        const without = await share({ includePhotos: false });
        assert.deepEqual((await visitor.get(without.api)).data.journey.photos, []);
        assert.equal((await visitor.get(`${without.api}/media/${middle}/image`)).status, 404);

        const link = await share({ includePhotos: true });
        const res = await visitor.get(link.api);
        assert.deepEqual(res.data.journey.photos, [{ id: middle, kind: 'photo', status: 'ready' }]);
        for (const id of [home, early, 'nope']) {
            for (const variant of ['thumb', 'image', 'video']) {
                assert.equal((await visitor.get(`${link.api}/media/${id}/${variant}`)).status, 404);
            }
        }

        const stored = fs.readdirSync(path.join(dataDir, 'photos'), { recursive: true }).filter((f) => /\.jpe?g$/.test(f) && !f.includes('thumbs'));
        assert.equal(stored.length, 3);
        const sharp = require('sharp');
        for (const variant of ['thumb', 'image']) {
            const file = await visitor.get(`${link.api}/media/${middle}/${variant}`, { raw: true });
            assert.equal(file.status, 200);
            const meta = await sharp(Buffer.from(await file.arrayBuffer())).metadata();
            assert.equal(meta.exif, undefined, `${variant} has no EXIF`);
        }
        assert.equal((await visitor.get(`${link.api}/media/${middle}/original`)).status, 401);

        const otherShare = await share({ includePhotos: true }, (await owner.get('/api/routes')).data.find((r) => r.id !== routeId).id);
        assert.equal((await visitor.get(`${otherShare.api}/media/${middle}/image`)).status, 404);
    });

    await t.test('videos are shared without their location', { skip: !hasFfmpeg() && 'ffmpeg not installed' }, async () => {
        const source = path.join(dataDir, 'clip.mov');
        execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=320x240:rate=10', '-t', '1',
            '-pix_fmt', 'yuv420p', '-c:v', 'libx264', '-metadata', `location=+${at(300)[0].toFixed(4)}${at(300)[1].toFixed(4)}/`, source]);
        const id = await upload('clip.mov', fs.readFileSync(source), 'video/quicktime');
        let video;
        for (let i = 0; i < 150 && video?.status !== 'ready'; i++) {
            await new Promise((resolve) => setTimeout(resolve, 100));
            video = (await owner.get(`/api/routes/${routeId}/photos`)).data.photos.find((p) => p.id === id);
        }
        assert.equal(video.status, 'ready');

        const tagsOf = (file) => execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format_tags', file]).toString();
        const save = async (client, url, name) => {
            const res = await client.get(url, { raw: true });
            assert.equal(res.status, 200, url);
            const file = path.join(dataDir, name);
            fs.writeFileSync(file, Buffer.from(await res.arrayBuffer()));
            return file;
        };
        assert.match(tagsOf(await save(owner, `/photos/${video.filename}`, 'own.mp4')), /location/);

        const link = await share({ includePhotos: true });
        assert.doesNotMatch(tagsOf(await save(visitor, `${link.api}/media/${id}/video`, 'shared.mp4')), /location/);
        assert.equal((await visitor.get(`${link.api}/media/${id}/image`, { raw: true })).status, 200);
        const range = await visitor.get(`${link.api}/media/${id}/video`, { raw: true, headers: { range: 'bytes=0-9' } });
        assert.equal(range.status, 206);

        assert.equal((await owner.delete(`/api/routes/${routeId}/photos/${id}`)).status, 200);
        const left = fs.readdirSync(path.join(dataDir, 'photos'), { recursive: true }).filter((f) => f.endsWith('.mp4'));
        assert.deepEqual(left, []);
    });

    await t.test('expired links stop working, links without expiry do not', async () => {
        const week = await share({ expiresInDays: 7 });
        const forever = await share({ expiresInDays: null });
        assert.equal(forever.expiresAt, null);
        await pool.query("UPDATE journey_shares SET expires_at = NOW() - interval '1 second' WHERE id = $1", [week.id]);
        assert.equal((await visitor.get(week.api)).status, 404);
        assert.equal((await visitor.get(forever.api)).status, 200);
        assert.ok(!(await owner.get('/api/shares')).data.some((s) => s.id === week.id));
    });

    await t.test('tokens stay out of the request log', async () => {
        const logger = require('../utils/logger');
        const lines = [];
        t.mock.method(logger, 'http', (line) => lines.push(line.url));
        const link = await share();
        await visitor.get(link.api);
        t.mock.restoreAll();
        assert.ok(lines.includes('/api/shared/***'));
        assert.ok(!lines.join().includes(link.api));
    });

    await t.test('deleting or combining a journey turns its links off for good', async () => {
        const link = await share();
        const { data: trashed } = await owner.delete(`/api/routes/${routeId}`);
        assert.equal((await visitor.get(link.api)).status, 404);
        assert.equal((await owner.post(`/api/routes/trash/${trashed.trashId}/restore`)).status, 200);
        assert.equal((await visitor.get(link.api)).status, 404);

        const second = (await h.uploadJourney(owner, h.journeyZip(h.lineRows({ count: COUNT, start: START + 2e8 })))).data;
        const links = [await share(), await share({}, second.id)];
        assert.equal((await owner.post('/api/routes/combine', { json: { journeyIds: [routeId, second.id] } })).status, 200);
        for (const { api } of links) assert.equal((await visitor.get(api)).status, 404);

        const combined = await share();
        assert.equal((await owner.post(`/api/routes/${routeId}/undo-combine`, { json: {} })).status, 200);
        assert.equal((await visitor.get(combined.api)).status, 404);
    });
});
