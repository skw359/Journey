const crypto = require('crypto');
const { pool, toApiRoute, toApiWaypoint } = require('../db');
const { haversine } = require('./geo');
const { statsFromTrack, trackFromRow } = require('./journeyStats');
const { sampleRoute } = require('./sampleRoute');

const HIDE_METERS = [0, 400, 800, 1600];
const MAX_SHARE_DAYS = 365;
const MAX_SHARED_POINTS = 5000;
const METERS_PER_MILE = 1609.344;
const METERS_PER_DEGREE = 111_320;
const TOKEN_PATTERN = /^[\w-]{22}$/;

// Stored as is, so the owner can copy the link again; the journeys sit in the same database.
function newToken() {
    return crypto.randomBytes(16).toString('base64url');
}

async function findShare(token) {
    if (!TOKEN_PATTERN.test(token)) return null;
    const { rows } = await pool.query(
        'SELECT * FROM journey_shares WHERE token = $1 AND (expires_at IS NULL OR expires_at > NOW())',
        [token]
    );
    return rows[0] || null;
}

function revokeShares(db, userId, routeIds) {
    return db.query('DELETE FROM public.journey_shares WHERE user_id = $1 AND route_id = ANY($2)', [userId, routeIds]);
}

// Centred on a grid cell, not the endpoint: a circle around the endpoint would point straight at it.
function zoneAround([lat, lon], meters) {
    const latStep = meters / METERS_PER_DEGREE;
    const zoneLat = (Math.floor(lat / latStep) + 0.5) * latStep;
    const lonStep = latStep / Math.max(Math.cos(zoneLat * Math.PI / 180), 0.01);
    return {
        lat: zoneLat,
        lon: (Math.floor(lon / lonStep) + 0.5) * lonStep,
        // Half the cell's diagonal more, so everything within `meters` of the endpoint is covered.
        miles: meters * (1 + Math.SQRT1_2) / METERS_PER_MILE,
    };
}

async function loadZones(db, routeId, hideMeters) {
    const { rows: [route] } = await db.query(
        'SELECT coordinates->0 AS first, coordinates->-1 AS last FROM routes WHERE id = $1', [routeId]
    );
    if (!route?.first || !route?.last) return null;
    return hideMeters > 0 ? [route.first, route.last].map((end) => zoneAround(end, hideMeters)) : [];
}

function isHidden(zones, lat, lon) {
    return zones.some((zone) => haversine(zone.lat, zone.lon, lat, lon) <= zone.miles);
}

function canSharePhoto(photo, zones) {
    if ((photo.status || 'ready') !== 'ready') return false;
    if (zones.length === 0) return true;
    if (photo.lat != null && photo.lon != null) return !isHidden(zones, photo.lat, photo.lon);
    // Timed but not placeable on the route: taken before or after the journey, perhaps at home.
    return photo.taken_at == null;
}

function sharedPhoto(photo) {
    const isVideo = String(photo.mimetype).startsWith('video/');
    return {
        id: photo.id,
        kind: isVideo ? 'video' : 'photo',
        status: 'ready',
        ...(isVideo ? {
            hasPoster: Boolean(photo.poster_filename),
            durationMs: photo.duration_ms ?? null,
            width: photo.width ?? null,
            height: photo.height ?? null,
        } : {}),
    };
}

// The row as it would be without its hidden points, or null if too little is left.
function trimRow(row, zones) {
    const { track, error } = trackFromRow(row);
    if (error) return null;
    const removed = new Set();
    track.coords.forEach(([lat, lon], i) => {
        if (isHidden(zones, lat, lon)) removed.add(i);
    });
    const total = track.coords.length;
    if (total - removed.size < 2) return null;
    if (removed.size === 0) return row;

    const stats = statsFromTrack(track, { removed });
    const keep = (name) => (row[name]?.length === total ? stats[name] : []);
    return {
        ...row,
        ...stats,
        start_time: new Date(stats.start_time),
        end_time: new Date(stats.end_time),
        profile_time_ms: keep('profile_time_ms'),
        profile_dist_mi: stats.profile_dist_mi,
        profile_elev_m: keep('profile_elev_m'),
        profile_speed_mph: keep('profile_speed_mph'),
    };
}

// What a visitor sees. Fields are listed one by one so new columns stay private.
async function loadSharedJourney(db, { route_id: routeId, hide_meters: hideMeters, include_photos: includePhotos }) {
    const zones = await loadZones(db, routeId, hideMeters);
    if (!zones) return null;
    const { rows: [row] } = await db.query('SELECT * FROM routes WHERE id = $1', [routeId]);
    const trimmed = row && trimRow(row, zones);
    if (!trimmed) return null;

    const { rows: waypoints } = await db.query(
        'SELECT * FROM waypoints WHERE route_id = $1 ORDER BY "timestamp" ASC', [routeId]
    );
    const { rows: photos } = includePhotos
        ? await db.query('SELECT * FROM photos WHERE route_id = $1 ORDER BY uploaded_at ASC', [routeId])
        : { rows: [] };

    const route = toApiRoute(trimmed);
    const { temp, feelsLike, humidity, windSpeed, windDir, condition, description, icon } = route.weather || {};
    return sampleRoute({
        name: route.name,
        date: route.date,
        distance: route.distance,
        duration: route.duration,
        topSpeed: route.topSpeed,
        avgSpeed: route.avgSpeed,
        topElevation: route.topElevation,
        lowestElevation: route.lowestElevation,
        avgElevation: route.avgElevation,
        elevationGain: route.elevationGain,
        elevationLoss: route.elevationLoss,
        startTime: route.startTime,
        endTime: route.endTime,
        startCoord: route.startCoord,
        endCoord: route.endCoord,
        travelMode: route.travelMode,
        watchRecorded: route.watchRecorded,
        weather: route.weather && { temp, feelsLike, humidity, windSpeed, windDir, condition, description, icon },
        coordinates: route.coordinates,
        profileTimeMs: route.profileTimeMs,
        profileDistMi: route.profileDistMi,
        profileElevM: route.profileElevM,
        profileSpeedMph: route.profileSpeedMph,
        waypoints: waypoints
            .filter((wp) => wp.lat != null && wp.lon != null && !isHidden(zones, wp.lat, wp.lon))
            .map(toApiWaypoint)
            .map(({ lat, lon, note, label }) => ({ lat, lon, note, label })),
        photos: photos.filter((photo) => canSharePhoto(photo, zones)).map(sharedPhoto),
    }, MAX_SHARED_POINTS);
}

async function loadSharedPhoto(db, share, photoId) {
    if (!share.include_photos) return null;
    const { rows: [photo] } = await db.query(
        'SELECT * FROM photos WHERE id = $1 AND route_id = $2', [photoId, share.route_id]
    );
    const zones = photo && await loadZones(db, share.route_id, share.hide_meters);
    return zones && canSharePhoto(photo, zones) ? photo : null;
}

module.exports = {
    HIDE_METERS,
    MAX_SHARE_DAYS,
    newToken,
    findShare,
    revokeShares,
    zoneAround,
    loadSharedJourney,
    loadSharedPhoto,
};
