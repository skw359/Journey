'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const h = require('./helpers');

const START = { lat: 40.748817, lon: -73.985428 };
const GEOCODER = 'http://geocoder.test';

function json(body, status = 200) {
    return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
}

const forecast = {
    hourly: {
        time: ['2025-10-29T09:00'],
        temperature_2m: [55], apparent_temperature: [52], relative_humidity_2m: [60],
        wind_speed_10m: [8], wind_direction_10m: [200], weather_code: [2],
    },
};

test('weather never sends the exact start point to a third party', { skip: h.skipReason() }, async (t) => {
    const env = await h.setupTestServer({ env: { GEOCODE_BASE_URL: GEOCODER } });
    t.after(env.teardown);
    const owner = await h.registerAdmin(env.origin);
    let geocoderUp = true;
    let geocoderCenter = null;

    h.outbound.handler = (url) => {
        if (url.startsWith(`${GEOCODER}/lookup`)) {
            if (!geocoderUp) return json({ error: 'down' }, 503);
            return json({ city: 'New York', state_code: 'NY', country_code: 'US', ...(geocoderCenter || {}) });
        }
        if (url.startsWith(GEOCODER)) return json({}, 404);
        if (url.startsWith('https://geocoding-api.open-meteo.com/v1/search')) {
            return json({ results: [
                { name: 'New York', latitude: 39.68, longitude: -93.92, country_code: 'US', admin1: 'Missouri' },
                { name: 'New York', latitude: 40.71427, longitude: -74.00597, country_code: 'US', admin1: 'New York' },
                { name: 'New York', latitude: 53.07, longitude: -0.14, country_code: 'GB', admin1: 'England' },
            ] });
        }
        if (url.startsWith('https://historical-forecast-api.open-meteo.com/')) return json(forecast);
        if (url.startsWith('https://custom.test/')) return json({ temp: 50, condition: 'Clear' });
        return null;
    };

    const thirdParty = () => h.outbound.calls.filter((url) => !url.startsWith(GEOCODER));
    const leaksExactPoint = (url) => url.includes('40.7488') || url.includes('-73.9854') || url.includes('40.74881');
    let lat = START.lat;
    async function uploadAndWait() {
        const rows = h.lineRows({ lat, lon: START.lon, count: 300 });
        lat += 0.0000001; // a distinct recording each time, same start city
        const res = await h.uploadJourney(owner, h.journeyZip(rows));
        assert.equal(res.status, 201, res.text);
        for (let i = 0; i < 50; i++) {
            const detail = (await owner.get(`/api/routes/${res.data.id}`)).data;
            if (detail.weather) return detail;
            await new Promise((resolve) => setTimeout(resolve, 50));
        }
        return (await owner.get(`/api/routes/${res.data.id}`)).data;
    }

    await t.test('weather is fetched for the start city found by name', async () => {
        h.outbound.calls.length = 0;
        const journey = await uploadAndWait();
        assert.equal(journey.weather.location, 'New York, NY');
        const weatherCalls = thirdParty().filter((u) => u.includes('historical-forecast') && !u.includes('hPa'));
        assert.equal(weatherCalls.length, 1);
        assert.match(weatherCalls[0], /latitude=40\.7143&longitude=-74\.006/);
        assert.ok(thirdParty().every((u) => !leaksExactPoint(u)), thirdParty().join('\n'));
        const search = thirdParty().find((u) => u.includes('geocoding-api'));
        assert.ok(search && !/lat|lon/i.test(new URL(search).search.replace(/language/, '')), 'the search sends only the name');
    });

    await t.test('a city center from the geocoder is used directly', async () => {
        geocoderCenter = { city_lat: 40.7128, city_lon: -74.006 };
        h.outbound.calls.length = 0;
        const journey = await uploadAndWait();
        geocoderCenter = null;
        assert.ok(journey.weather);
        assert.ok(!thirdParty().some((u) => u.includes('geocoding-api')), 'no name search needed');
        assert.ok(thirdParty().some((u) => /latitude=40\.7128&longitude=-74\.006/.test(u)));
    });

    await t.test('without a city, weather comes from a 0.1° grid cell', async () => {
        geocoderUp = false;
        h.outbound.calls.length = 0;
        const journey = await uploadAndWait();
        geocoderUp = true;
        assert.ok(journey.weather);
        assert.equal(journey.weather.location, null);
        const call = thirdParty().find((u) => u.includes('historical-forecast'));
        assert.match(call, /latitude=40\.7&longitude=-74(&|$)/);
        assert.ok(thirdParty().every((u) => !leaksExactPoint(u)));
    });

    await t.test('a custom provider gets the city point and name', async () => {
        const saved = await owner.put('/api/settings/weather', {
            json: { provider: 'custom', customUrl: 'https://custom.test/w?lat={lat}&lon={lon}&city={city}&t={timestamp}' },
        });
        assert.equal(saved.status, 200);
        h.outbound.calls.length = 0;
        await uploadAndWait();
        const call = thirdParty().find((u) => u.startsWith('https://custom.test/'));
        assert.ok(call, thirdParty().join('\n'));
        assert.match(call, /lat=40\.7143&lon=-74\.006&city=New%20York%2C%20NY/);
        assert.ok(!leaksExactPoint(call));
        await owner.put('/api/settings/weather', { json: { provider: 'open-meteo' } });
    });

    await t.test('soundings use the stored city location, not coordinates from the browser', async () => {
        const journey = (await owner.get('/api/routes')).data[0];
        h.outbound.calls.length = 0;
        const res = await owner.get(`/api/settings/weather/sounding?routeId=${journey.id}&lat=40.748817&lon=-73.985428&time=2025-10-29T09:26:40Z`);
        assert.ok([200, 404].includes(res.status));
        const call = thirdParty().find((u) => u.includes('historical-forecast'));
        assert.ok(call);
        assert.ok(!leaksExactPoint(call), call);
        assert.equal((await owner.get('/api/settings/weather/sounding?lat=1&lon=2&time=x')).status, 400);
    });

    await t.test('the sounding is stored at upload, so opening it needs no lookup', async () => {
        const level = Object.fromEntries(['temperature', 'relative_humidity', 'wind_speed', 'wind_direction']
            .map((v) => [`${v}_1000hPa`, [50]]));
        forecast.hourly = { ...forecast.hourly, ...level };
        h.outbound.calls.length = 0;
        const journey = await uploadAndWait();
        for (let i = 0; i < 50 && !thirdParty().some((u) => u.includes('hPa')); i++) {
            await new Promise((resolve) => setTimeout(resolve, 50));
        }
        await new Promise((resolve) => setTimeout(resolve, 100));
        h.outbound.calls.length = 0;
        const res = await owner.get(`/api/settings/weather/sounding?routeId=${journey.id}`);
        assert.equal(res.status, 200);
        assert.equal(res.data.levels[0].pressure, 1000);
        assert.equal(thirdParty().length, 0, thirdParty().join('\n'));
    });

    await t.test('turning weather off stops every lookup', async () => {
        await owner.put('/api/settings/weather', { json: { enabled: false } });
        h.outbound.calls.length = 0;
        const rows = h.lineRows({ lat: 41.5, lon: -72, count: 300 });
        await h.uploadJourney(owner, h.journeyZip(rows));
        await new Promise((resolve) => setTimeout(resolve, 300));
        assert.equal(thirdParty().length, 0);
    });

    await t.test('cities and places passed are collected from the geocoder', async () => {
        const { computeCitiesPassed, computePlacesPassed } = require('../utils/passedThrough');
        const usual = h.outbound.handler;
        t.after(() => { h.outbound.handler = usual; });
        // A geocoder that answers by latitude: the name in `answers`, or a status code.
        let answers = {};
        const asked = [];
        h.outbound.handler = (url) => {
            const { pathname, searchParams } = new URL(url);
            if (!url.startsWith(GEOCODER) || (pathname !== '/city' && pathname !== '/place')) return usual(url);
            asked.push(`${pathname} ${searchParams.get('lat')}`);
            const answer = answers[searchParams.get('lat')];
            if (typeof answer === 'number') return json({ error: 'no' }, answer);
            if (answer instanceof Error) throw answer;
            return json(pathname === '/city' ? { city: answer } : { place: answer });
        };
        const along = (...lats) => lats.map((lat) => [lat, -74]);

        // Cities keep their order and repeat when a journey comes back; places are a set.
        answers = { 1: 'Seattle', 2: 'Seattle', 3: 'Shoreline', 4: 'unknown', 5: 404, 6: 'Seattle', 7: undefined };
        assert.deepEqual(await computeCitiesPassed(along(1, 2, 3, 4, 5, 6, 7)), ['Seattle', 'Shoreline', 'Seattle']);
        assert.deepEqual(await computePlacesPassed(along(1, 2, 3, 4, 5, 6, 7)), ['Seattle', 'Shoreline']);
        // Other spellings of a place's name, and points without coordinates.
        const namedBy = h.outbound.handler;
        h.outbound.handler = (url) => (url.includes('/place?lat=8') ? json({ place_name: 'Green Lake Park' })
            : url.includes('/place?lat=9') ? json({ name: 'Starbucks' }) : namedBy(url));
        assert.deepEqual(await computePlacesPassed([[8, -74], [null, null], [9, -74]]), ['Green Lake Park', 'Starbucks']);
        h.outbound.handler = namedBy;

        // One lookup per grid cell: 0.001 degrees for cities, 0.0001 for places.
        asked.length = 0;
        answers = {};
        await computeCitiesPassed([[10.00011, -74], [10.00012, -74], [10.00041, -74], [10.002, -74]]);
        await computePlacesPassed([[10.00011, -74], [10.00012, -74], [10.00041, -74], [10.002, -74]]);
        assert.deepEqual(asked, ['/city 10.00011', '/city 10.002', '/place 10.00011', '/place 10.00041', '/place 10.002']);
        // A shared cache carries answers from one journey to the next.
        const cache = new Map();
        answers = { 11: 'Tacoma', 12: 'Olympia' };
        assert.deepEqual(await computeCitiesPassed(along(11, 12), { cache }), ['Tacoma', 'Olympia']);
        asked.length = 0;
        assert.deepEqual(await computeCitiesPassed(along(12, 11), { cache }), ['Olympia', 'Tacoma']);
        assert.deepEqual(asked, []);

        // A geocoder that is down gives null (try again later), never a partial list.
        for (const compute of [computeCitiesPassed, computePlacesPassed]) {
            answers = { 20: 503, 21: new Error('refused') };
            assert.equal(await compute(along(20, 21)), null, 'every request failed');
            answers = Object.fromEntries(Array.from({ length: 12 }, (_, i) => [31 + i, 500]));
            answers[30] = 'Yakima';
            asked.length = 0;
            assert.equal(await compute(along(30, ...Array.from({ length: 12 }, (_, i) => 31 + i))), null, 'it went down partway');
            assert.equal(asked.length, 11, 'and stops asking after ten failures in a row');
            // A few failures among answers are tolerated.
            answers = { 50: 'Spokane', 51: 500, 52: 'Pullman' };
            assert.deepEqual(await compute(along(50, 51, 52)), ['Spokane', 'Pullman']);

            const stopped = new AbortController();
            stopped.abort();
            assert.equal(await compute(along(60, 61), { signal: stopped.signal }), null);
            assert.deepEqual(await compute([[1, 2]]), [], 'a single point is no journey');
            const progress = [];
            answers = {};
            await compute(along(70, 71, 72), { onProgress: (done, total) => progress.push(`${done}/${total}`) });
            assert.deepEqual(progress, ['1/3', '2/3', '3/3']);
        }
    });

    await t.test('a geocoder reply is served as JSON whatever the geocoder calls it', async () => {
        const usual = h.outbound.handler;
        h.outbound.handler = (url) => (url.startsWith(`${GEOCODER}/building`)
            ? new Response('<script>alert(1)</script>', { status: 200, headers: { 'content-type': 'text/html' } })
            : usual(url));
        const res = await owner.get('/api/geocode/building?lat=40.7&lon=-74', { raw: true });
        h.outbound.handler = usual;
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('content-type').split(';')[0], 'application/json');
        assert.equal(res.headers.get('x-content-type-options'), 'nosniff');
    });
});
