const { pool, withTenantClient } = require('../db');
const storage = require('./mediaStorage');
const { readPhotoCapture, readVideoCapture } = require('./mediaCapture');
const { placeMediaOnRoute } = require('./photoPlacement');
const video = require('./video');
const log = require('./logger').scope('photo-map');

const BATCH = 50;
const yieldToLoop = () => new Promise((resolve) => setImmediate(resolve));

async function readStoredCapture(row, canProbe) {
    const isVideo = String(row.mimetype || '').startsWith('video/');
    if (isVideo && !canProbe) return { capture: null, retry: true };
    let missing = false;
    for (const name of [row.original_filename, row.filename]) {
        if (!name) continue;
        const file = storage.find(name);
        if (!file) { missing = true; continue; }
        const capture = await (isVideo ? readVideoCapture(file) : readPhotoCapture(file)).catch(() => null);
        if (capture) return { capture };
    }
    // Files on an unplugged drive get another try on a later start.
    return { capture: null, retry: missing && storage.hasOfflineLocations() };
}

async function backfillUser(userId, canProbe) {
    let read = 0;
    let lastId = '';
    for (;;) {
        const { rows } = await withTenantClient(userId, (db) => db.query(`
            SELECT id, route_id, filename, original_filename, mimetype FROM photos
            WHERE NOT capture_read AND status IS DISTINCT FROM 'processing' AND id > $1
            ORDER BY id LIMIT ${BATCH}
        `, [lastId]));
        if (rows.length === 0) break;
        lastId = rows[rows.length - 1].id;
        const routes = new Set();
        for (const row of rows) {
            const { capture, retry } = await readStoredCapture(row, canProbe);
            if (retry) continue;
            await withTenantClient(userId, (db) => db.query(`
                UPDATE photos SET taken_at = $2, lat = $3, lon = $4, geo_source = $5, capture_read = TRUE
                WHERE id = $1 AND NOT capture_read
            `, [row.id, capture?.takenAt ?? null, capture?.lat ?? null, capture?.lon ?? null, capture?.lat != null ? 'exif' : null]));
            if (capture) read += 1;
            if (capture?.takenAt && capture.lat == null) routes.add(row.route_id);
            await yieldToLoop();
        }
        for (const routeId of routes) {
            await withTenantClient(userId, (db) => placeMediaOnRoute(db, routeId));
        }
    }
    return read;
}

async function backfillPhotoCapture() {
    const { available } = await video.getCapabilities();
    const { rows: users } = await pool.query('SELECT id FROM users ORDER BY created_at');
    let read = 0;
    for (const user of users) {
        try {
            read += await backfillUser(user.id, available);
        } catch (err) {
            log.error(`could not read photo locations for ${user.id}`, err);
        }
    }
    return read;
}

module.exports = { backfillPhotoCapture };
