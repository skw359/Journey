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
});
