'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const h = require('./helpers');
const { pickMonthlyPhotos, parseYear, defaultYear } = require('../utils/yearReview');

const LA = 'America%2FLos_Angeles';

test('Year in Review', { skip: h.skipReason() }, async (t) => {
    const env = await h.setupTestServer();
    t.after(env.teardown);
    const owner = await h.registerAdmin(env.origin);
    const schema = require('../db').tenantSchemaForUser(owner.user.id);

    let n = 0;
    const journey = async (start, { count = 300, step = 0.0001 } = {}) => {
        n += 1;
        const res = await h.uploadJourney(owner, h.journeyZip(h.lineRows({ start, count, stepDeg: step })), { filename: `route_${n}.zip` });
        assert.equal(res.status, 201, res.text);
        return res.data;
    };

    // 03:00 UTC on 1 Jan 2025 is still 31 Dec 2024 in Los Angeles.
    const boundary = await journey(Date.UTC(2025, 0, 1, 3, 0, 0));
    const march1 = await journey(Date.UTC(2025, 2, 10, 17, 0, 0));
    const march2 = await journey(Date.UTC(2025, 2, 11, 17, 0, 0), { count: 200 });
    const july = await journey(Date.UTC(2025, 6, 4, 17, 0, 0), { count: 900, step: 0.0002 });

    const setCities = (id, cities) => env.pool.query(
        `UPDATE "${schema}".routes SET cities_passed = $2::jsonb WHERE id = $1`, [id, JSON.stringify(cities)]);
    await setCities(boundary.id, ['Springfield', 'Shelbyville']);
    await setCities(march1.id, ['springfield', 'Ogdenville']);
    await setCities(march2.id, ['Ogdenville']);
    // July's cities are left uncomputed (NULL).

    const photo = async (routeId, name) => {
        const bytes = await require('sharp')({ create: { width: 40, height: 30, channels: 3, background: '#2266aa' } }).jpeg().toBuffer();
        const form = new FormData();
        form.append('photos', new Blob([bytes], { type: 'image/jpeg' }), name);
        const res = await owner.post(`/api/routes/${routeId}/photos`, { body: form });
        assert.equal(res.status, 200, res.text);
        return res.data.photos.find((p) => p.originalName === name);
    };
    const onLonger = await photo(march1.id, 'longer.jpg');
    await photo(march2.id, 'shorter.jpg');

    await t.test('the year is cut in the viewer\'s zone', async () => {
        const la = (await owner.get(`/api/year-in-review?year=2025&tz=${LA}`)).data;
        assert.equal(la.totals.journeys, 3);
        assert.deepEqual(la.years.map((y) => [y.year, y.journeys]), [[2025, 3], [2024, 1]]);
        const utc = (await owner.get('/api/year-in-review?year=2025&tz=UTC')).data;
        assert.equal(utc.totals.journeys, 4);
        assert.equal(utc.hasHistoryBefore, false, 'nothing before 2025 in UTC');
        const la2024 = (await owner.get(`/api/year-in-review?year=2024&tz=${LA}`)).data;
        assert.equal(la2024.totals.journeys, 1);
        assert.equal(la2024.firstJourneyDate, '2024-12-31');
        assert.equal(la2024.hasHistoryBefore, false);
    });

    await t.test('totals and the busiest month match Fun Stats\' definitions', async () => {
        const review = (await owner.get(`/api/year-in-review?year=2025&tz=${LA}`)).data;
        const routes = await Promise.all([march1, march2, july].map(async (j) => (await owner.get(`/api/routes/${j.id}`)).data));
        const total = routes.reduce((sum, r) => sum + Number(r.distance), 0);
        assert.ok(Math.abs(review.totals.distanceMiles - total) < 0.1, `${review.totals.distanceMiles} vs ${total}`);
        assert.equal(review.months.length, 12);
        assert.equal(review.months[2].journeys, 2);
        assert.equal(review.months[2].activeDays, 2);
        assert.equal(review.busiestMonth.month, '2025-07');
        assert.equal(review.longestDay.date, '2025-07-04');
        assert.equal(review.longestDay.journeys, 1);
        assert.equal(review.totals.activeDays, 3);
        assert.equal(review.partial, null);
        assert.ok(review.months.every((m) => !m.future));
        assert.equal(review.topMode.mode, review.modes[0].mode);
    });

    await t.test('new places are counted against everything before 1 January', async () => {
        const review = (await owner.get(`/api/year-in-review?year=2025&tz=${LA}`)).data;
        assert.equal(review.hasHistoryBefore, true);
        assert.equal(review.cities.count, 2);
        assert.deepEqual(review.cities.newNames, ['Ogdenville']);
        assert.equal(review.cities.newCount, 1);
        assert.equal(review.cities.missing, 1, 'July has no city data yet');
        assert.ok(review.ground.newCells > 0);
        assert.ok(review.ground.newCells <= review.ground.cells);
    });

    await t.test('one photo a month, from the month\'s longest journey', async () => {
        const review = (await owner.get(`/api/year-in-review?year=2025&tz=${LA}`)).data;
        assert.equal(review.photoCount, 2);
        assert.deepEqual(review.photos.map((p) => p.month), ['2025-03']);
        assert.equal(review.photos[0].filename, onLonger.filename);
        assert.equal(review.photos[0].monthPhotoCount, 2);
        const year2024 = (await owner.get(`/api/year-in-review?year=2024&tz=${LA}`)).data;
        assert.deepEqual(year2024.photos, []);
    });

    await t.test('a year without journeys, and a bad year, are answered plainly', async () => {
        const empty = (await owner.get(`/api/year-in-review?year=2019&tz=${LA}`)).data;
        assert.equal(empty.empty, true);
        assert.equal(empty.year, 2019);
        assert.equal(empty.years.length, 2);
        const fallback = await owner.get(`/api/year-in-review?year=banana&tz=${LA}`);
        assert.equal(fallback.status, 200);
        assert.equal(typeof fallback.data.year, 'number');
    });

    await t.test('a paired phone reads the same review with its token', async () => {
        const paired = await owner.post('/api/pairing/tokens', { json: { label: 'phone' } });
        const phone = h.agent(env.origin, { bearer: paired.data.token });
        const viaPhone = await phone.get(`/api/year-in-review?year=2025&tz=${LA}`);
        assert.equal(viaPhone.status, 200);
        const viaWeb = (await owner.get(`/api/year-in-review?year=2025&tz=${LA}`)).data;
        assert.deepEqual(viaPhone.data, viaWeb);
        assert.equal((await phone.get('/api/fun-stats')).status, 401, 'Fun Stats stays web-only');
        assert.equal((await h.agent(env.origin, { bearer: 'f'.repeat(64) }).get('/api/year-in-review')).status, 401);
    });

    await t.test('another account sees nothing', async () => {
        const other = await h.registerInvited(env.origin, owner, 'other');
        const review = (await other.get('/api/year-in-review')).data;
        assert.equal(review.empty, true);
        assert.deepEqual(review.years, []);
    });

    await t.test('Fun Stats is unchanged by the refactor', async () => {
        const stats = (await owner.get(`/api/fun-stats?tz=${LA}`)).data;
        assert.equal(stats.totalRoutes, 4);
        assert.ok(stats.explorationScore > 0);
    });
});

test('year selection', () => {
    const today = { year: 2026, month: 11 };
    assert.equal(parseYear('2025', today), 2025);
    assert.equal(parseYear('2027', today), null);
    assert.equal(parseYear('25', today), null);
    assert.equal(parseYear(undefined, today), null);
    const years = [{ year: 2026, journeys: 3 }, { year: 2025, journeys: 9 }];
    assert.equal(defaultYear(years, today), 2026, 'December reviews the year ending');
    assert.equal(defaultYear(years, { year: 2026, month: 4 }), 2025, 'mid-year reviews last year');
    assert.equal(defaultYear([{ year: 2026, journeys: 1 }], { year: 2026, month: 4 }), 2026);
    assert.equal(defaultYear([], today), 2026);
});

test('monthly photo pick is deterministic', () => {
    const start = new Date('2025-05-01T10:00:00Z');
    const end = new Date('2025-05-01T12:00:00Z');
    const base = { month: '2025-05', routeStart: start, routeEnd: end };
    const photos = [
        { ...base, id: 'b', filename: 'b.jpg', routeId: 'r1', routeDistance: 10, takenAt: new Date('2025-05-01T10:05:00Z') },
        { ...base, id: 'c', filename: 'c.jpg', routeId: 'r1', routeDistance: 10, takenAt: new Date('2025-05-01T11:10:00Z') },
        { ...base, id: 'a', filename: 'a.jpg', routeId: 'r2', routeDistance: 3, takenAt: new Date('2025-05-01T11:00:00Z') },
        { ...base, month: '2025-02', id: 'z', filename: 'z.jpg', routeId: 'r3', routeDistance: 1, takenAt: null },
        { ...base, month: '2025-02', id: 'y', filename: 'y.jpg', routeId: 'r3', routeDistance: 1, takenAt: null },
    ];
    const picks = pickMonthlyPhotos(photos);
    assert.deepEqual(picks.map((p) => [p.month, p.filename, p.monthPhotoCount]), [
        ['2025-02', 'y.jpg', 2],
        ['2025-05', 'c.jpg', 3],
    ]);
    assert.deepEqual(pickMonthlyPhotos(photos.slice().reverse()), picks);
});
