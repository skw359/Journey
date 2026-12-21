const express = require('express');
const router = express.Router();
const { pool, withTenantClient } = require('../db');
const { findShare, loadSharedJourney, loadSharedPhoto } = require('../utils/shares');
const { getThumbnail, getShareVideo } = require('../utils/photoThumbs');
const mediaStorage = require('../utils/mediaStorage');
const log = require('../utils/logger').scope('shares');

// Public: the token in the URL is the only credential.

const NOT_AVAILABLE = { error: 'This link has expired or was turned off' };

router.get('/:token', async (req, res) => {
    res.set('Cache-Control', 'no-store');
    try {
        const share = await findShare(req.params.token);
        const journey = share && await withTenantClient(share.user_id, (db) => loadSharedJourney(db, share));
        if (!journey) return res.status(404).json(NOT_AVAILABLE);
        const { rows: [owner] } = await pool.query('SELECT unit_preference FROM users WHERE id = $1', [share.user_id]);
        res.json({ journey, unitPreference: owner?.unit_preference });
    } catch (err) {
        log.error('shared journey error:', err);
        res.status(500).json({ error: 'Failed to load this journey' });
    }
});

// Never the stored files: those can hold the GPS position they were taken at.
async function cleanCopy(photo, variant) {
    const isVideo = String(photo.mimetype).startsWith('video/');
    if (variant === 'video') {
        const file = isVideo && mediaStorage.find(photo.filename);
        return file ? getShareVideo(file) : null;
    }
    const file = mediaStorage.find(isVideo ? photo.poster_filename : photo.filename);
    return file ? getThumbnail(file, variant === 'thumb' ? 'gallery' : 'share') : null;
}

router.get('/:token/media/:photoId/:variant(thumb|image|video)', async (req, res) => {
    try {
        const share = await findShare(req.params.token);
        const photo = share && await withTenantClient(share.user_id, (db) => loadSharedPhoto(db, share, req.params.photoId));
        const file = photo && await cleanCopy(photo, req.params.variant);
        if (!file) return res.status(404).json({ error: 'Not found' });
        res.set('Cache-Control', 'private, max-age=3600');
        res.sendFile(file);
    } catch (err) {
        log.error('shared media error:', err);
        res.status(500).json({ error: 'Failed to load this file' });
    }
});

module.exports = router;
