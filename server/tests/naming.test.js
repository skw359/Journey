'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const h = require('./helpers');

const DEFAULT_NAME = /^Journey - /;

test('predictive journey naming', { skip: h.skipReason() }, async (t) => {
    const env = await h.setupTestServer();
    t.after(env.teardown);
    const { origin, pool } = env;
    const owner = await h.registerAdmin(origin);
    const schema = require('../db').tenantSchemaForUser(owner.user.id);

    let day = 0;
    // The same commute on a new weekday morning each time.
    const commute = async (opts = {}) => {
        day += 1;
        const start = Date.UTC(2026, 2, 2 + day, 13, 5);
        const res = await h.uploadJourney(owner, h.journeyZip(h.lineRows({ start, lat: 40.7, lon: -74.0, ...opts })));
        assert.equal(res.status, 201, res.text);
        return res.data;
    };
    const rename = async (id, newName) => {
        const res = await owner.patch(`/api/routes/${id}/name`, { json: { newName } });
        assert.equal(res.status, 200, res.text);
        return res.data.route;
    };
    const stored = async (id) => (await pool.query(
        `SELECT name, name_source, predicted_name FROM ${schema}.routes WHERE id = $1`, [id]
    )).rows[0];

    await t.test('the setting is on by default and validated', async () => {
        assert.deepEqual((await owner.get('/api/settings/naming')).data, { predictiveNaming: true });
        assert.equal((await owner.put('/api/settings/naming', { json: { predictiveNaming: 'yes' } })).status, 400);
    });

    const first = await commute();
    const second = await commute();

    await t.test('without named history journeys keep the default name', async () => {
        assert.match(first.name, DEFAULT_NAME);
        assert.equal(first.nameSource, 'default');
        assert.match((await commute()).name, DEFAULT_NAME);
    });

    let predicted;
    await t.test('a journey like ones the user named takes that name', async () => {
        assert.equal((await rename(first.id, 'Appian')).nameSource, 'user');
        await rename(second.id, 'Appian');
        predicted = await commute();
        assert.equal(predicted.name, 'Appian');
        assert.equal(predicted.nameSource, 'predicted');
        const detail = await owner.get(`/api/routes/${predicted.id}`);
        assert.equal(detail.data.nameSource, 'predicted');
        assert.deepEqual(await stored(predicted.id), { name: 'Appian', name_source: 'predicted', predicted_name: 'Appian' });
    });

    await t.test('somewhere else keeps the default name', async () => {
        const elsewhere = await commute({ lat: 41.5, lon: -73.2 });
        assert.match(elsewhere.name, DEFAULT_NAME);
    });

    await t.test('turning the setting off stops predictions', async () => {
        assert.equal((await owner.put('/api/settings/naming', { json: { predictiveNaming: false } })).status, 200);
        assert.deepEqual((await owner.get('/api/settings/naming')).data, { predictiveNaming: false });
        assert.match((await commute()).name, DEFAULT_NAME);
        await owner.put('/api/settings/naming', { json: { predictiveNaming: true } });
        assert.equal((await commute()).name, 'Appian');
    });

    await t.test('provenance survives Recently Deleted', async () => {
        const trashed = await owner.delete(`/api/routes/${predicted.id}`);
        assert.equal(trashed.status, 200, trashed.text);
        assert.equal((await owner.post(`/api/routes/trash/${trashed.data.trashId}/restore`)).status, 200);
        assert.deepEqual(await stored(predicted.id), { name: 'Appian', name_source: 'predicted', predicted_name: 'Appian' });
    });

    await t.test('a corrected prediction is remembered and stops the same guess', async () => {
        const corrected = await rename(predicted.id, 'Office');
        assert.equal(corrected.nameSource, 'user');
        assert.deepEqual(await stored(predicted.id), { name: 'Office', name_source: 'user', predicted_name: 'Appian' });
        assert.notEqual((await commute()).name, 'Appian');
    });

    await t.test('resetting a name restores the dated default', async () => {
        const res = await owner.post(`/api/routes/${second.id}/name/reset`, { json: { timeZone: 'America/New_York' } });
        assert.equal(res.status, 200, res.text);
        assert.equal(res.data.route.name, 'Journey - Mar 04, 2026 - 08:05');
        assert.equal(res.data.route.nameSource, 'default');
        assert.equal((await owner.post('/api/routes/journey-missing/name/reset', { json: {} })).status, 404);
    });

    await t.test('older dated journeys get suggestions to accept or turn down', async () => {
        const other = await h.registerInvited(origin, owner, 'walker');
        const otherSchema = require('../db').tenantSchemaForUser(other.user.id);
        const upload = async (opts = {}) => {
            day += 1;
            const start = Date.UTC(2026, 3, 1 + day, 22, 30);
            const res = await h.uploadJourney(other, h.journeyZip(h.lineRows({ start, lat: 34.05, lon: -118.25, ...opts })));
            assert.equal(res.status, 201, res.text);
            return res.data;
        };
        const trips = [];
        for (let i = 0; i < 5; i++) trips.push(await upload());
        const elsewhere = await upload({ lat: 34.4, lon: -118.9 });
        const suggestions = async () => {
            const res = await other.get('/api/routes/name-suggestions');
            assert.equal(res.status, 200, res.text);
            return res.data.suggestions;
        };

        assert.deepEqual(await suggestions(), [], 'nothing named yet');
        for (const trip of trips.slice(0, 2)) {
            assert.equal((await other.patch(`/api/routes/${trip.id}/name`, { json: { newName: 'Climbing gym' } })).status, 200);
        }

        const found = await suggestions();
        assert.deepEqual(found.map((s) => s.id).sort(), trips.slice(2).map((t) => t.id).sort());
        assert.ok(found.every((s) => s.name === 'Climbing gym' && s.currentName.startsWith('Journey - ') && s.confidence >= 0.7));
        assert.ok(!found.some((s) => s.id === elsewhere.id));

        assert.equal((await other.post('/api/routes/name-suggestions/apply', { json: { accept: 'all' } })).status, 400);
        const [take, refuse, later] = found;

        const row = async (id) => (await pool.query(
            `SELECT name, name_source, predicted_name FROM ${otherSchema}.routes WHERE id = $1`, [id]
        )).rows[0];

        // The predictive naming setting covers suggestions too.
        await other.put('/api/settings/naming', { json: { predictiveNaming: false } });
        assert.deepEqual((await other.get('/api/routes/name-suggestions')).data, { suggestions: [], disabled: true });
        const refused = await other.post('/api/routes/name-suggestions/apply', { json: { accept: [{ id: take.id, name: take.name }] } });
        assert.equal(refused.status, 409);
        assert.equal((await row(take.id)).name_source, 'default');
        await other.put('/api/settings/naming', { json: { predictiveNaming: true } });
        assert.equal((await suggestions()).length, found.length);

        const applied = await other.post('/api/routes/name-suggestions/apply', {
            json: { accept: [{ id: take.id, name: take.name }], dismiss: [{ id: refuse.id, name: refuse.name }] },
        });
        assert.deepEqual(applied.data, { named: 1, dismissed: 1 });
        assert.deepEqual(await row(take.id), { name: 'Climbing gym', name_source: 'predicted', predicted_name: 'Climbing gym' });
        assert.equal((await row(refuse.id)).name_source, 'default');
        assert.equal((await row(refuse.id)).predicted_name, 'Climbing gym');
        // The turned-down suggestion also counts against the name for the identical trip.
        assert.deepEqual(await suggestions(), []);

        // Only still-dated journeys change.
        const again = await other.post('/api/routes/name-suggestions/apply', {
            json: { accept: [{ id: refuse.id, name: 'Climbing gym' }, { id: later.id, name: 'Climbing gym' }] },
        });
        assert.deepEqual(again.data, { named: 1, dismissed: 0 });
        assert.equal((await row(refuse.id)).name_source, 'default');
    });
});
