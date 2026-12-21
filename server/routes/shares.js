const express = require('express');
const crypto = require('crypto');
const router = express.Router();
const { pool, withTenantClient } = require('../db');
const { PUBLIC_URL } = require('../config');
const { HIDE_METERS, MAX_SHARE_DAYS, newToken, loadSharedJourney } = require('../utils/shares');
const log = require('../utils/logger').scope('shares');

function shareResponse(req, row, routeName) {
    const origin = PUBLIC_URL || `${req.protocol}://${req.get('host')}`;
    return {
        id: row.id,
        routeId: row.route_id,
        routeName,
        url: `${origin}/shared/${row.token}`,
        hideMeters: row.hide_meters,
        includePhotos: row.include_photos,
        createdAt: row.created_at,
        expiresAt: row.expires_at,
    };
}

// GET /api/shares?routeId= — links that still work, newest first
router.get('/', async (req, res) => {
    const routeId = typeof req.query.routeId === 'string' ? req.query.routeId : null;
    try {
        await pool.query('DELETE FROM journey_shares WHERE user_id = $1 AND expires_at <= NOW()', [req.userId]);
        const { rows } = await withTenantClient(req.userId, (db) => db.query(
            `SELECT s.*, r.name AS route_name
             FROM public.journey_shares s JOIN routes r ON r.id = s.route_id
             WHERE s.user_id = $1 AND ($2::text IS NULL OR s.route_id = $2)
             ORDER BY s.created_at DESC`,
            [req.userId, routeId]
        ));
        res.json(rows.map((row) => shareResponse(req, row, row.route_name)));
    } catch (err) {
        log.error('GET /api/shares error:', err);
        res.status(500).json({ error: 'Failed to load shared links' });
    }
});

// POST /api/shares { routeId, expiresInDays, hideMeters, includePhotos } — expiresInDays null: no expiry
router.post('/', async (req, res) => {
    const { routeId, expiresInDays = 7, hideMeters = 400, includePhotos = false } = req.body || {};
    if (typeof routeId !== 'string' || !routeId) return res.status(400).json({ error: 'Choose a journey to share' });
    if (expiresInDays !== null && !(Number.isInteger(expiresInDays) && expiresInDays >= 1 && expiresInDays <= MAX_SHARE_DAYS)) {
        return res.status(400).json({ error: `Links can last from 1 to ${MAX_SHARE_DAYS} days, or have no expiry` });
    }
    if (!HIDE_METERS.includes(hideMeters)) {
        return res.status(400).json({ error: `hideMeters must be one of ${HIDE_METERS.join(', ')}` });
    }
    if (typeof includePhotos !== 'boolean') return res.status(400).json({ error: 'includePhotos must be true or false' });

    try {
        const { route, preview } = await withTenantClient(req.userId, async (db) => {
            const { rows: [found] } = await db.query('SELECT name FROM routes WHERE id = $1', [routeId]);
            return {
                route: found,
                preview: found && await loadSharedJourney(db, { route_id: routeId, hide_meters: hideMeters, include_photos: false }),
            };
        });
        if (!route) return res.status(404).json({ error: 'Journey not found' });
        if (!preview) {
            return res.status(409).json({
                error: hideMeters > 0
                    ? 'Too little of this journey is left with its start and end hidden. Hide a smaller area.'
                    : "This journey doesn't have a route to share",
            });
        }
        const { rows: [share] } = await pool.query(
            `INSERT INTO journey_shares (id, token, user_id, route_id, hide_meters, include_photos, expires_at)
             VALUES ($1, $2, $3, $4, $5, $6, NOW() + make_interval(days => $7::int))
             RETURNING *`,
            [`share-${crypto.randomBytes(8).toString('hex')}`, newToken(), req.userId, routeId, hideMeters, includePhotos, expiresInDays]
        );
        res.status(201).json(shareResponse(req, share, route.name));
    } catch (err) {
        log.error('POST /api/shares error:', err);
        res.status(500).json({ error: 'Failed to create the link' });
    }
});

router.delete('/:id', async (req, res) => {
    try {
        const { rowCount } = await pool.query(
            'DELETE FROM journey_shares WHERE id = $1 AND user_id = $2', [req.params.id, req.userId]
        );
        if (rowCount === 0) return res.status(404).json({ error: 'Link not found' });
        res.json({ success: true });
    } catch (err) {
        log.error('DELETE /api/shares error:', err);
        res.status(500).json({ error: 'Failed to turn off the link' });
    }
});

module.exports = router;
