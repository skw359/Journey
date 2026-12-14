'use strict';

// Predictive naming: a new journey takes the name the user has given journeys like it.
// A name usually stands for where a journey went, so the end point decides most; origin,
// route, length, time of day, day type and travel mode refine it. Only names the user gave
// count as evidence (a predicted name never does, so a wrong guess can't reinforce itself),
// and a corrected prediction counts against the rejected name near that spot.

const { haversine } = require('./geo');

const M_PER_MI = 1609.344;
const M_PER_DEG_LAT = 110_540;
const M_PER_DEG_LON = 111_320;

const NAME_SOURCE = Object.freeze({ DEFAULT: 'default', USER: 'user', PREDICTED: 'predicted' });

const TUNING = Object.freeze({
    windowM: 2000,              // only journeys ending this close are compared
    maxExamples: 2000,
    shapePoints: 24,
    endSigmaM: 100,             // arrival scatter assumed before a place's own is known
    endSigmaMinM: 40,
    endSigmaMaxM: 400,
    endPriorWeight: 2,          // pseudo-journeys behind endSigmaM
    startSigmaM: 250,
    startSigmaPerM: 0.03,       // recordings started late drift with trip length
    startSigmaMaxM: 1200,
    fixedOriginFloor: 0.15,     // a name only ever used from one origin
    anyOriginFloor: 0.5,        // a name used from several origins (destination-only)
    originSpreadM: 1000,
    loopMinM: 250,
    loopRatio: 0.25,
    shapeSigmaM: 120,
    shapeSigmaPerM: 0.06,
    shapeSigmaMaxM: 1500,
    routeFloor: 0.6,            // another route to the same place still counts this much
    lengthSigma: 0.45,          // in ln(length ratio)
    loopLengthSigma: 0.3,
    hourSigma: 2.5,
    hourFloor: 0.6,
    otherDayType: 0.85,
    otherMode: 0.6,
    unknownFactor: 0.8,
    halfLifeDays: 365,
    correctionWeight: 1.5,
    supportSim: 0.35,           // a "close match"
    minSupport: 2,              // close matches needed: a name must recur
    prior: 0.5,                 // evidence held back for "somewhere new"
    vetoWeight: 3,
    minConfidence: 0.7,
});

const DEFAULT_NAME = /^(?:Journey - [A-Z][a-z]{2} \d{2}, \d{4} - \d{2}:\d{2}|Flight - .+ to .+ - [A-Z][a-z]{2} \d{2}, \d{4})$/;

function isDefaultName(name) {
    return typeof name !== 'string' || !name.trim() || DEFAULT_NAME.test(name.trim());
}

// Rows from before name_source existed are judged by their name.
function nameSourceOf(row) {
    if (Object.values(NAME_SOURCE).includes(row.name_source)) return row.name_source;
    return isDefaultName(row.name) ? NAME_SOURCE.DEFAULT : NAME_SOURCE.USER;
}

function labelKey(name) {
    return name.trim().replace(/\s+/g, ' ').toLowerCase();
}

/** What a journey says about naming: { label (null = "no name"), rejected, weight } or null. */
function evidenceOf(row) {
    const source = nameSourceOf(row);
    if (source === NAME_SOURCE.PREDICTED) return null;
    const label = source === NAME_SOURCE.USER && !isDefaultName(row.name) ? row.name.trim() : null;
    const rejected = typeof row.predicted_name === 'string' && row.predicted_name.trim()
        && (label === null || labelKey(label) !== labelKey(row.predicted_name))
        ? row.predicted_name.trim() : null;
    if (label === null && rejected === null) return null; // an untouched default name says nothing
    return { label, rejected, weight: rejected ? TUNING.correctionWeight : 1 };
}

const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
const gauss = (x, sigma) => Math.exp(-0.5 * (x / sigma) ** 2);
const meters = (a, b) => haversine(a[0], a[1], b[0], b[1]) * M_PER_MI;
const finite = (...values) => values.every(Number.isFinite);

function median(values) {
    const sorted = [...values].sort((a, b) => a - b);
    const mid = sorted.length >> 1;
    return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function flatDistance(a, b) {
    return Math.sqrt((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2);
}

// n points evenly spaced along the path, in local meters, flat [x0, y0, x1, y1, …].
function resample(points, refLat, n) {
    const k = Math.cos(refLat * Math.PI / 180);
    const xy = points.map((p) => [p[1] * M_PER_DEG_LON * k, p[0] * M_PER_DEG_LAT]);
    const cum = [0];
    for (let i = 1; i < xy.length; i++) cum.push(cum[i - 1] + flatDistance(xy[i - 1], xy[i]));
    const total = cum[cum.length - 1];
    if (!(total > 0)) return null;
    const out = new Float64Array(n * 2);
    let j = 1;
    for (let i = 0; i < n; i++) {
        const target = (total * i) / (n - 1);
        while (j < xy.length - 1 && cum[j] < target) j++;
        const seg = cum[j] - cum[j - 1];
        const t = seg > 0 ? clamp((target - cum[j - 1]) / seg, 0, 1) : 0;
        out[i * 2] = xy[j - 1][0] + t * (xy[j][0] - xy[j - 1][0]);
        out[i * 2 + 1] = xy[j - 1][1] + t * (xy[j][1] - xy[j - 1][1]);
    }
    return { shape: out, lengthM: total };
}

// Mean distance from each point of `a` to the polyline `b`; both flat [x0, y0, x1, y1, …].
function meanDistanceToPath(a, b) {
    let sum = 0;
    for (let i = 0; i < a.length; i += 2) {
        const px = a[i];
        const py = a[i + 1];
        let best = Infinity;
        for (let j = 2; j < b.length; j += 2) {
            const ax = b[j - 2];
            const ay = b[j - 1];
            const dx = b[j] - ax;
            const dy = b[j + 1] - ay;
            const len2 = dx * dx + dy * dy;
            let t = len2 > 0 ? ((px - ax) * dx + (py - ay) * dy) / len2 : 0;
            t = t < 0 ? 0 : t > 1 ? 1 : t;
            const ex = ax + t * dx - px;
            const ey = ay + t * dy - py;
            const d2 = ex * ex + ey * ey;
            if (d2 < best) best = d2;
        }
        sum += Math.sqrt(best);
    }
    return sum / (a.length / 2);
}

// Symmetric and direction-free: the same loop walked either way matches.
function shapeDistance(a, b) {
    return (meanDistanceToPath(a, b) + meanDistanceToPath(b, a)) / 2;
}

// Local solar time from longitude: no time zone is stored, and it is the same for journeys
// in the same place, which are the only ones compared.
function solarClock(ms, lon) {
    const local = new Date(ms + (lon / 15) * 3_600_000);
    const day = local.getUTCDay();
    return { hour: local.getUTCHours() + local.getUTCMinutes() / 60, weekend: day === 0 || day === 6 };
}

/** Comparable features of a route row ({ start_lat, …, start_time, distance, travel_mode, path }). */
function journeyFeatures(row, refLat) {
    const start = [Number(row.start_lat), Number(row.start_lon)];
    const end = [Number(row.end_lat), Number(row.end_lon)];
    if (row.start_lat == null || row.end_lat == null || !finite(...start, ...end)) return null;
    const points = (Array.isArray(row.path) ? row.path : [])
        .filter((p) => Array.isArray(p) && finite(Number(p[0]), Number(p[1])))
        .map((p) => [Number(p[0]), Number(p[1])]);
    const sampled = points.length >= 2 ? resample(points, refLat, TUNING.shapePoints) : null;
    const miles = Number(row.distance);
    const lengthM = miles > 0 ? miles * M_PER_MI : (sampled?.lengthM || 0);
    const ms = row.start_time != null ? new Date(row.start_time).getTime() : NaN;
    const clock = Number.isFinite(ms) ? solarClock(ms, start[1]) : null;
    return {
        start,
        end,
        lengthM,
        loop: meters(start, end) < Math.max(TUNING.loopMinM, TUNING.loopRatio * lengthM),
        shape: sampled?.shape || null,
        mode: row.travel_mode || null,
        time: Number.isFinite(ms) ? ms : null,
        hour: clock?.hour ?? null,
        weekend: clock?.weekend ?? null,
    };
}

/** A name's place model from its journeys: how scattered arrivals are, and whether origin matters. */
function placeModel(journeys) {
    const n = journeys.length;
    const center = (key) => [median(journeys.map((j) => j[key][0])), median(journeys.map((j) => j[key][1]))];
    const endCenter = center('end');
    // Median distance to center is ~1.18 σ for 2D normal scatter.
    const scatter = median(journeys.map((j) => meters(j.end, endCenter))) / 1.18;
    const w = TUNING.endPriorWeight;
    const endSigma = clamp(
        Math.sqrt((n * scatter ** 2 + w * TUNING.endSigmaM ** 2) / (n + w)),
        TUNING.endSigmaMinM, TUNING.endSigmaMaxM,
    );
    const startCenter = center('start');
    const elsewhere = journeys.filter((j) => meters(j.start, startCenter) > TUNING.originSpreadM).length;
    const originFloor = elsewhere >= 2 && elsewhere / n >= 0.2 ? TUNING.anyOriginFloor : TUNING.fixedOriginFloor;
    return { endSigma, originFloor };
}

const DEFAULT_PLACE = Object.freeze({ endSigma: TUNING.endSigmaM, originFloor: TUNING.fixedOriginFloor });

function modeFactor(a, b) {
    if (!a || !b || a === b) return 1;
    if (a === 'flight' || b === 'flight') return 0;
    return TUNING.otherMode;
}

function routeFactor(q, h) {
    if (!q.shape || !h.shape) return q.loop ? 0 : TUNING.unknownFactor; // a loop is only its route
    const sigma = clamp(
        TUNING.shapeSigmaM + TUNING.shapeSigmaPerM * Math.max(q.lengthM, h.lengthM),
        TUNING.shapeSigmaM, TUNING.shapeSigmaMaxM,
    );
    const k = gauss(shapeDistance(q.shape, h.shape), sigma);
    return q.loop ? k : TUNING.routeFloor + (1 - TUNING.routeFloor) * k;
}

/** 0..1: how much journey q looks like named journey h, judged by h's place model. */
function similarity(q, h, place = DEFAULT_PLACE) {
    if (q.loop !== h.loop) return 0;
    const mode = modeFactor(q.mode, h.mode);
    if (mode === 0) return 0;
    const end = gauss(meters(q.end, h.end), place.endSigma);
    if (end < 1e-3) return 0;
    const startSigma = clamp(TUNING.startSigmaM + TUNING.startSigmaPerM * q.lengthM, TUNING.startSigmaM, TUNING.startSigmaMaxM);
    const sameOrigin = gauss(meters(q.start, h.start), startSigma);
    const start = place.originFloor + (1 - place.originFloor) * sameOrigin;
    const length = q.lengthM > 0 && h.lengthM > 0
        ? gauss(Math.log(q.lengthM / h.lengthM), q.loop ? TUNING.loopLengthSigma : TUNING.lengthSigma)
        : TUNING.unknownFactor;
    let hour = TUNING.unknownFactor;
    if (q.hour != null && h.hour != null) {
        const diff = Math.abs(q.hour - h.hour);
        hour = TUNING.hourFloor + (1 - TUNING.hourFloor) * gauss(Math.min(diff, 24 - diff), TUNING.hourSigma);
    }
    const day = q.weekend == null || h.weekend == null || q.weekend === h.weekend ? 1 : TUNING.otherDayType;
    const rest = end * start * hour * day * mode;
    if (rest < 0.01) return 0; // skip the route comparison, the costly part
    // From another origin the route and length differ anyway; the start term already counts that.
    const path = q.loop ? routeFactor(q, h) * length : 1 - sameOrigin * (1 - routeFactor(q, h) * length);
    return rest * path;
}

function recency(queryMs, exampleMs) {
    if (queryMs == null || exampleMs == null) return 1;
    const ageDays = Math.max(0, queryMs - exampleMs) / 86_400_000;
    return 0.5 ** (ageDays / TUNING.halfLifeDays);
}

const featureCache = new WeakMap();

function cachedFeatures(row, refLat) {
    let byBand = featureCache.get(row);
    if (!byBand) featureCache.set(row, (byBand = new Map()));
    if (!byBand.has(refLat)) byBand.set(refLat, journeyFeatures(row, refLat));
    return byBand.get(refLat);
}

/**
 * Every name the user's `history` (route rows with name, name_source, predicted_name and a
 * `path`) offers for `journey`, best first: [{ name, score, support, veto, confidence }].
 */
function rankNames(journey, history) {
    // Shapes are compared in a flat projection; banding its latitude lets rows reuse features.
    const refLat = Math.round(Number(journey.end_lat) * 4) / 4;
    const q = journeyFeatures(journey, refLat);
    if (!q) return [];

    const examples = [];
    for (const row of history) {
        if (row.id != null && row.id === journey.id) continue;
        const evidence = evidenceOf(row);
        const features = evidence && cachedFeatures(row, refLat);
        if (!features) continue;
        examples.push({ ...evidence, key: evidence.label === null ? null : labelKey(evidence.label), features });
    }

    const byKey = new Map();
    for (const ex of examples) {
        if (ex.key === null) continue;
        if (!byKey.has(ex.key)) byKey.set(ex.key, []);
        byKey.get(ex.key).push(ex.features);
    }
    const places = new Map([...byKey].map(([key, journeys]) => [key, placeModel(journeys)]));

    const tally = new Map();
    const entry = (key) => {
        if (!tally.has(key)) tally.set(key, { score: 0, support: 0, veto: 0, name: null, latest: -Infinity });
        return tally.get(key);
    };
    let total = 0;
    for (const ex of examples) {
        const weight = ex.weight * recency(q.time, ex.features.time);
        const s = similarity(q, ex.features, places.get(ex.key) || DEFAULT_PLACE);
        if (s >= 0.01) {
            total += weight * s;
            if (ex.key !== null) {
                const e = entry(ex.key);
                e.score += weight * s;
                if (s >= TUNING.supportSim) e.support += 1;
                const when = ex.features.time ?? 0;
                if (when >= e.latest) { e.latest = when; e.name = ex.label; } // the latest spelling
            }
        }
        if (ex.rejected) {
            // Reaches as far as the tighter of the two places, so a correction next door
            // doesn't count against the rejected name's own place.
            const key = labelKey(ex.rejected);
            const rejectedPlace = places.get(key) || DEFAULT_PLACE;
            const endSigma = Math.min(rejectedPlace.endSigma, (places.get(ex.key) || DEFAULT_PLACE).endSigma);
            entry(key).veto += weight * similarity(q, ex.features, { ...rejectedPlace, endSigma });
        }
    }

    return [...tally.values()]
        .filter((e) => e.name)
        .map(({ name, score, support, veto }) => ({
            name, score, support, veto,
            confidence: score / (total + TUNING.prior + TUNING.vetoWeight * veto),
        }))
        .sort((a, b) => b.score - a.score);
}

/** The name for `journey`, or null when the evidence isn't strong enough: { name, confidence, support }. */
function predictName(journey, history) {
    const [best] = rankNames(journey, history);
    if (!best || best.support < TUNING.minSupport || best.confidence < TUNING.minConfidence) return null;
    return { name: best.name, confidence: best.confidence, support: best.support };
}

async function predictiveNamingEnabled(db, userId) {
    const { rows } = await db.query('SELECT predictive_naming FROM public.users WHERE id = $1', [userId]);
    return rows[0]?.predictive_naming !== false;
}

// Rows that can carry evidence (evidenceOf has the final say); $1 is DEFAULT_NAME.
const EVIDENCE_SQL = `
    SELECT r.id, r.name, r.name_source, r.predicted_name, r.start_lat, r.start_lon, r.end_lat, r.end_lon,
           r.start_time, r.distance, r.travel_mode, d.overview AS path
    FROM routes r
    LEFT JOIN route_derived d ON d.route_id = r.id
    WHERE r.start_lat IS NOT NULL AND r.end_lat IS NOT NULL
      AND (r.name_source IS DISTINCT FROM 'predicted')
      AND (r.name_source IS DISTINCT FROM 'default' OR r.predicted_name IS NOT NULL)
      AND NOT (r.name_source IS NULL AND r.name ~ $1)`;

// The box of end points compared with a journey ending at `lat`, in degrees.
function searchBox(lat) {
    return {
        dLat: TUNING.windowM / M_PER_DEG_LAT,
        dLon: TUNING.windowM / (M_PER_DEG_LON * Math.max(Math.cos(lat * Math.PI / 180), 0.01)),
    };
}

/** Prediction for a new route row (with coordinates), read from the tenant `db`; null if off or unsure. */
async function predictJourneyName(db, userId, route) {
    if (route.end_lat == null || route.end_lon == null) return null;
    if (!(await predictiveNamingEnabled(db, userId))) return null;
    const { dLat, dLon } = searchBox(route.end_lat);
    const { rows } = await db.query(`${EVIDENCE_SQL}
          AND r.end_lat BETWEEN $2 AND $3 AND r.end_lon BETWEEN $4 AND $5
        ORDER BY r.start_time DESC NULLS LAST
        LIMIT $6
    `, [
        DEFAULT_NAME.source,
        route.end_lat - dLat, route.end_lat + dLat, route.end_lon - dLon, route.end_lon + dLon,
        TUNING.maxExamples,
    ]);
    return predictName({ ...route, path: route.coordinates }, rows);
}

// Evidence bucketed by end point, so each journey only scans its neighbourhood.
function evidenceGrid(rows) {
    const cell = TUNING.windowM / M_PER_DEG_LAT;
    const cells = new Map();
    for (const row of rows) {
        const key = `${Math.floor(row.end_lat / cell)},${Math.floor(row.end_lon / cell)}`;
        if (!cells.has(key)) cells.set(key, []);
        cells.get(key).push(row);
    }
    return function near(lat, lon) {
        const { dLat, dLon } = searchBox(lat);
        const found = [];
        for (let a = Math.floor((lat - dLat) / cell); a <= Math.floor((lat + dLat) / cell); a++) {
            for (let o = Math.floor((lon - dLon) / cell); o <= Math.floor((lon + dLon) / cell); o++) {
                for (const row of cells.get(`${a},${o}`) || []) {
                    if (Math.abs(row.end_lat - lat) <= dLat && Math.abs(row.end_lon - lon) <= dLon) found.push(row);
                }
            }
        }
        return found;
    };
}

/**
 * Names for the user's visible journeys that still have their dated name and haven't had a
 * suggestion turned down: [{ route, name, confidence, support }], newest first.
 */
async function suggestNames(db, { minMiles }) {
    const [{ rows: evidence }, { rows: targets }] = await Promise.all([
        db.query(EVIDENCE_SQL, [DEFAULT_NAME.source]),
        db.query(`
            SELECT r.id, r.name, r.date, r.name_source, r.start_lat, r.start_lon, r.end_lat, r.end_lon,
                   r.start_time, r.distance, r.duration, r.travel_mode, d.overview AS path
            FROM routes r
            LEFT JOIN route_derived d ON d.route_id = r.id
            WHERE r.start_lat IS NOT NULL AND r.end_lat IS NOT NULL
              AND (r.distance >= $2 OR r.force_visible = TRUE)
              AND r.predicted_name IS NULL
              AND (r.name_source = 'default' OR (r.name_source IS NULL AND r.name ~ $1))
            ORDER BY r.start_time DESC NULLS LAST
        `, [DEFAULT_NAME.source, minMiles]),
    ]);
    if (evidence.length === 0) return [];
    const near = evidenceGrid(evidence);
    const suggestions = [];
    let slice = Date.now();
    for (const route of targets) {
        // A long history is a lot of comparisons; let other requests in between.
        if (Date.now() - slice > 15) {
            await new Promise((resolve) => setImmediate(resolve));
            slice = Date.now();
        }
        const candidates = near(route.end_lat, route.end_lon);
        const prediction = candidates.length ? predictName(route, candidates) : null;
        if (prediction) suggestions.push({ route, ...prediction });
    }
    return suggestions;
}

module.exports = {
    NAME_SOURCE,
    DEFAULT_NAME_PATTERN: DEFAULT_NAME.source,
    TUNING,
    isDefaultName,
    nameSourceOf,
    evidenceOf,
    journeyFeatures,
    similarity,
    rankNames,
    predictName,
    predictiveNamingEnabled,
    predictJourneyName,
    suggestNames,
};
