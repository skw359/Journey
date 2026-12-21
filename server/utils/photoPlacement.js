const { pointTimes } = require('./pointTimes');

// Photos taken just before or after the recording snap to its nearest end.
const GRACE_MS = 10 * 60 * 1000;

function trackOf(row) {
    const coords = Array.isArray(row.coordinates) ? row.coordinates : [];
    const times = pointTimes(row);
    if (!times) return [];
    const track = [];
    for (let i = 0; i < coords.length; i++) {
        const c = coords[i];
        if (Array.isArray(c) && Number.isFinite(c[0]) && Number.isFinite(c[1]) && Number.isFinite(times[i])) {
            track.push({ t: times[i], lat: c[0], lon: c[1] });
        }
    }
    return track.sort((a, b) => a.t - b.t);
}

function positionAt(track, ms) {
    const n = track.length;
    if (n === 0 || !Number.isFinite(ms)) return null;
    if (ms <= track[0].t) return track[0].t - ms <= GRACE_MS ? [track[0].lat, track[0].lon] : null;
    if (ms >= track[n - 1].t) return ms - track[n - 1].t <= GRACE_MS ? [track[n - 1].lat, track[n - 1].lon] : null;
    let lo = 0;
    let hi = n - 1;
    while (hi - lo > 1) {
        const mid = (lo + hi) >> 1;
        if (track[mid].t <= ms) lo = mid;
        else hi = mid;
    }
    const a = track[lo];
    const b = track[hi];
    const f = b.t > a.t ? (ms - a.t) / (b.t - a.t) : 0;
    return [a.lat + (b.lat - a.lat) * f, a.lon + (b.lon - a.lon) * f];
}

const round6 = (v) => (v == null ? null : Math.round(v * 1e6) / 1e6);

// Positions photos without their own GPS along the route at their capture time.
async function placeRoutePhotos(db, row) {
    const { rows } = await db.query(`
        SELECT id, taken_at, lat, lon, geo_source FROM photos
        WHERE route_id = $1 AND geo_source IS DISTINCT FROM 'exif'
          AND (taken_at IS NOT NULL OR geo_source = 'route')
    `, [row.id]);
    if (rows.length === 0) return 0;
    const track = trackOf(row);
    let changed = 0;
    for (const photo of rows) {
        const pos = photo.taken_at ? positionAt(track, photo.taken_at.getTime()) : null;
        const lat = round6(pos?.[0]);
        const lon = round6(pos?.[1]);
        const source = pos ? 'route' : null;
        if (lat === photo.lat && lon === photo.lon && source === photo.geo_source) continue;
        await db.query('UPDATE photos SET lat = $2, lon = $3, geo_source = $4 WHERE id = $1', [photo.id, lat, lon, source]);
        changed += 1;
    }
    return changed;
}

async function placeMediaOnRoute(db, routeId) {
    const { rows: [row] } = await db.query(
        'SELECT id, coordinates, profile_time_ms, start_time, end_time FROM routes WHERE id = $1', [routeId]
    );
    return row ? placeRoutePhotos(db, row) : 0;
}

module.exports = { positionAt, trackOf, placeRoutePhotos, placeMediaOnRoute, GRACE_MS };
