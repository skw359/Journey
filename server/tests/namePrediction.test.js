'use strict';

// Predictive naming against simulated travel histories (no database).
require('./helpers');
const test = require('node:test');
const assert = require('node:assert/strict');
const { predictName, evidenceOf, isDefaultName, nameSourceOf } = require('../utils/namePrediction');

const M_LAT = 1 / 110_540;
const M_LON = 1 / (111_320 * Math.cos(40 * Math.PI / 180));

// Places, as [lat, lon]; offsets in meters.
const at = (base, eastM, northM) => [base[0] + northM * M_LAT, base[1] + eastM * M_LON];
const HOME = [40.0, -75.0];
const OFFICE = at(HOME, -7000, 6500);
const RESTAURANT = at(OFFICE, 350, 0);       // its own place, a block away
const GYM = at(OFFICE, 160, 40);             // next door to the office
const FRIEND = at(HOME, 4000, -3000);
const LAKE = at(HOME, 1500, 1500);

function rng(seed) {
    let a = seed >>> 0;
    return () => {
        a = (a + 0x6D2B79F5) >>> 0;
        let t = a;
        t = Math.imul(t ^ (t >>> 15), t | 1);
        t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}
const random = rng(42);
const jitter = (p, m) => at(p, (random() - 0.5) * 2 * m, (random() - 0.5) * 2 * m);

function pathThrough(stops, perLeg = 30, noiseM = 8) {
    const out = [];
    for (let i = 1; i < stops.length; i++) {
        const [a, b] = [stops[i - 1], stops[i]];
        for (let k = i === 1 ? 0 : 1; k <= perLeg; k++) {
            const t = k / perLeg;
            out.push(jitter([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t], noiseM));
        }
    }
    return out;
}

function miles(path) {
    const { haversine } = require('../utils/geo');
    let total = 0;
    for (let i = 1; i < path.length; i++) total += haversine(path[i - 1][0], path[i - 1][1], path[i][0], path[i][1]);
    return total;
}

let day = 0;
let nextId = 0;
/**
 * A journey row. `hour` is local solar time (lon -75 is UTC-5); `weekend` picks a Saturday.
 * from/to get `startScatterM`/`endScatterM` of variation (parking, late starts, GPS).
 */
function journey({ from, to, via = [], name = null, source, predicted = null, hour = 8, weekend = false, mode = 'drive',
    startScatterM = 150, endScatterM = 40, daysAgo }) {
    day += 1;
    const ago = daysAgo ?? 400 - day;
    const base = Date.UTC(2026, 0, 5) + 300 * 86_400_000 - ago * 86_400_000;
    const date = new Date(base);
    const dow = date.getUTCDay();
    const shift = weekend ? (6 - dow + 7) % 7 : (dow === 0 ? 1 : dow === 6 ? 2 : 0);
    const startMs = base + shift * 86_400_000 + (hour + 5 + (random() - 0.5)) * 3_600_000;
    const path = pathThrough([jitter(from, startScatterM), ...via, jitter(to, endScatterM)]);
    const first = path[0];
    const last = path[path.length - 1];
    return {
        id: `j${++nextId}`,
        name: name ?? `Journey - Jan 05, 2026 - 08:${String(nextId % 60).padStart(2, '0')}`,
        name_source: source ?? (name ? 'user' : 'default'),
        predicted_name: predicted,
        start_lat: first[0], start_lon: first[1], end_lat: last[0], end_lon: last[1],
        start_time: new Date(startMs).toISOString(),
        distance: miles(path),
        travel_mode: mode,
        path,
    };
}

const times = (n, make) => Array.from({ length: n }, (_, i) => make(i));
const commute = (opts = {}) => journey({ from: HOME, to: OFFICE, ...opts });
const named = (n, name, opts) => times(n, () => commute({ name, ...opts }));
const predict = (query, history) => predictName({ ...query, id: 'query' }, history)?.name ?? null;

test('recurring journeys get the name the user gives them', () => {
    const history = named(5, 'Appian');
    assert.equal(predict(commute(), history), 'Appian');
    const result = predictName(commute(), history);
    assert.ok(result.confidence >= 0.75, `confidence ${result.confidence}`);
    assert.ok(result.support >= 3);
});

test('the name follows the destination, not just the origin', () => {
    const history = [...named(5, 'Appian'), ...times(5, () => journey({ from: OFFICE, to: HOME, name: 'Home', hour: 17 }))];
    assert.equal(predict(journey({ from: OFFICE, to: HOME, hour: 17 }), history), 'Home');
    assert.equal(predict(commute(), history), 'Appian');
});

test('a different route to the same place is still recognised', () => {
    const history = named(6, 'Appian');
    const detour = commute({ via: [at(HOME, -1500, 4500)] }); // ~20% longer, off the usual road
    assert.equal(predict(detour, history), 'Appian');
});

test('names written differently by case count as one', () => {
    const history = [
        ...named(2, 'Appian', { daysAgo: 60 }),
        ...named(2, 'appian ', { daysAgo: 30 }),
        commute({ name: 'APPIAN', daysAgo: 5 }),
    ];
    const result = predictName(commute(), history);
    assert.equal(result.name, 'APPIAN', 'the latest spelling is used');
});

test('a place near a named destination is not given its name', () => {
    const history = named(8, 'Appian');
    assert.equal(predict(journey({ from: HOME, to: RESTAURANT, hour: 19 }), history), null);
    // Even at the usual hour.
    assert.equal(predict(journey({ from: HOME, to: RESTAURANT }), history), null);
});

test('many loose resemblances never add up to a name', () => {
    const history = named(60, 'Appian');
    assert.equal(predict(journey({ from: HOME, to: RESTAURANT, hour: 12 }), history), null);
});

test('nearby places the user tells apart stay apart', () => {
    const history = [
        ...named(6, 'Appian'),
        ...times(4, () => journey({ from: HOME, to: GYM, name: 'Gym', hour: 18 })),
    ];
    assert.equal(predict(commute(), history), 'Appian');
    assert.equal(predict(journey({ from: HOME, to: GYM, hour: 18 }), history), 'Gym');
});

test('equally likely names leave the journey unnamed', () => {
    const history = [...named(4, 'Appian'), ...named(4, 'Work')];
    assert.equal(predict(commute(), history), null);
});

test('one or no named journeys is not enough', () => {
    assert.equal(predict(commute(), []), null);
    assert.equal(predict(commute(), named(1, 'Appian')), null);
    assert.equal(predict(commute(), times(10, () => commute())), null, 'default names teach nothing');
});

test('somewhere unfamiliar keeps the default name', () => {
    const history = [...named(6, 'Appian'), ...times(4, () => journey({ from: OFFICE, to: HOME, name: 'Home', hour: 17 }))];
    assert.equal(predict(journey({ from: HOME, to: FRIEND, hour: 14 }), history), null);
});

test('a name only used from one origin is not given to trips from elsewhere', () => {
    const history = named(6, 'Appian');
    assert.equal(predict(journey({ from: FRIEND, to: OFFICE }), history), null);
    // Once the user has named trips from several origins, the destination alone carries it.
    const varied = [
        ...history,
        ...times(3, () => journey({ from: FRIEND, to: OFFICE, name: 'Appian' })),
    ];
    assert.equal(predict(journey({ from: at(FRIEND, -2000, 3000), to: OFFICE }), varied), 'Appian');
});

test('loops are told apart by their route', () => {
    const lake = [at(LAKE, 0, 600), at(LAKE, 600, 0), at(LAKE, 0, -600), at(LAKE, -600, 0)];
    const loop = (opts) => journey({ from: HOME, to: HOME, via: lake, mode: 'foot', hour: 7, startScatterM: 30, endScatterM: 30, ...opts });
    const history = times(4, () => loop({ name: 'Lake loop' }));
    assert.equal(predict(loop(), history), 'Lake loop');
    const otherLoop = journey({
        from: HOME, to: HOME, mode: 'foot', hour: 7, startScatterM: 30, endScatterM: 30,
        via: [at(HOME, -1500, -200), at(HOME, -2500, -1500), at(HOME, -800, -2200)],
    });
    assert.equal(predict(otherLoop, history), null);
});

test('flights and ground journeys never share names', () => {
    const history = named(5, 'Appian');
    assert.equal(predict(commute({ mode: 'flight' }), history), null);
});

test('predicted names are not evidence', () => {
    const history = [...times(8, () => commute({ name: 'Appian', source: 'predicted', predicted: 'Appian' })), ...named(1, 'Appian')];
    assert.equal(predict(commute(), history), null);
});

test('a corrected prediction outweighs the name it replaced there', () => {
    // The gym next door was guessed as Appian and the user corrected it.
    const history = [
        ...named(10, 'Appian', { hour: 18 }),
        journey({ from: HOME, to: GYM, hour: 18, name: 'Gym', predicted: 'Appian' }),
    ];
    assert.equal(predict(journey({ from: HOME, to: GYM, hour: 18 }), history), null, 'not Appian any more');
    history.push(journey({ from: HOME, to: GYM, hour: 18, name: 'Gym', predicted: 'Appian' }));
    history.push(journey({ from: HOME, to: GYM, hour: 18, name: 'Gym' }));
    assert.equal(predict(journey({ from: HOME, to: GYM, hour: 18 }), history), 'Gym');
    assert.equal(predict(commute({ hour: 18 }), history), 'Appian', 'the office keeps its name');
});

test('removing a predicted name counts against it', () => {
    const history = [...named(3, 'Appian'), ...times(3, () => commute({ source: 'default', predicted: 'Appian' }))];
    assert.equal(predict(commute(), history), null);
});

test('a newer name for the same place takes over', () => {
    const old = named(6, 'Work', { daysAgo: 900 });
    const recent = [
        ...times(3, () => commute({ name: 'Appian', predicted: 'Work', daysAgo: 30 })),
        ...named(3, 'Appian', { daysAgo: 10 }),
    ];
    assert.equal(predict(commute({ daysAgo: 0 }), [...old, ...recent]), 'Appian');
});

test('name provenance', () => {
    assert.ok(isDefaultName('Journey - Dec 13, 2026 - 08:12'));
    assert.ok(isDefaultName('Flight - SFO to JFK - Dec 13, 2026'));
    assert.ok(!isDefaultName('Appian'));
    assert.ok(!isDefaultName('Journey to the coast'));
    assert.equal(nameSourceOf({ name: 'Appian' }), 'user', 'legacy names are judged by their text');
    assert.equal(nameSourceOf({ name: 'Journey - Dec 13, 2026 - 08:12' }), 'default');
    assert.deepEqual(evidenceOf({ name: 'Gym', name_source: 'user', predicted_name: 'Appian' }), { label: 'Gym', rejected: 'Appian', weight: 1.5 });
    assert.deepEqual(evidenceOf({ name: 'Appian', name_source: 'user', predicted_name: 'appian' }), { label: 'Appian', rejected: null, weight: 1 });
    assert.equal(evidenceOf({ name: 'Appian', name_source: 'predicted', predicted_name: 'Appian' }), null);
    assert.equal(evidenceOf({ name: 'Journey - Dec 13, 2026 - 08:12', name_source: 'default' }), null);
});
