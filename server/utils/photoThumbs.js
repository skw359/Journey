const fs = require('fs');
const path = require('path');
const { FFMPEG_PATH } = require('../config');
const { run } = require('./video');
const log = require('./logger').scope('thumbs');

// sharp is optional: without it, thumbnail requests get the full-size photo.
let sharp = null;
try {
    sharp = require('sharp');
    // sharp's cache keeps recently read files open, and Windows can't delete or move a file
    // that's open. Thumbnails are cached on disk anyway.
    sharp.cache({ files: 0 });
} catch {
    log.warn('sharp is not installed; photo thumbnails fall back to full-size photos (run npm install)');
}

// Each size keeps the whole photo; the page crops it to its slot.
const THUMB_SIZES = {
    // Journey list card backgrounds: shown dimmed under an overlay, so a
    // 480px box is plenty
    card: { resize: { width: 480, height: 480, fit: 'inside' }, quality: 60, suffix: '-480' },
    // Photo gallery tiles: sharp on a 2x screen
    gallery: { resize: { width: 720 }, quality: 72, suffix: '' },
    // Atlas photo pins
    pin: { resize: { width: 160, height: 160, fit: 'outside' }, quality: 70, suffix: '-160' },
    // Full view on a shared page, in place of the original and its metadata
    share: { resize: { width: 2048, height: 2048, fit: 'inside' }, quality: 82, suffix: '-share' },
};
const THUMB_DIRNAME = 'thumbs';
// sharp can't read HEIC; those uploads get thumbnails once converted to JPEG.
const UNREADABLE = /\.hei[cf]$/i;

// One resize per photo, however many requests arrive while it runs
const inFlight = new Map();

// photos/user-1/abc.jpg -> photos/user-1/thumbs/abc-480.jpg, so deleting
// a user's photo folder takes their thumbnails with it.
function thumbPathFor(photoPath, size) {
    const name = `${path.parse(photoPath).name}${THUMB_SIZES[size].suffix}.jpg`;
    return path.join(path.dirname(photoPath), THUMB_DIRNAME, name);
}

function shareVideoPathFor(videoPath) {
    return path.join(path.dirname(videoPath), THUMB_DIRNAME, `${path.parse(videoPath).name}-share.mp4`);
}

function makeOnce(outPath, make) {
    if (fs.existsSync(outPath)) return outPath;
    if (inFlight.has(outPath)) return inFlight.get(outPath);

    const job = (async () => {
        await fs.promises.mkdir(path.dirname(outPath), { recursive: true });
        // Written aside and renamed into place, so a half-written file is never served
        const tmpPath = `${outPath}.${process.pid}.tmp`;
        try {
            await make(tmpPath);
            await fs.promises.rename(tmpPath, outPath);
        } catch (err) {
            await fs.promises.rm(tmpPath, { force: true });
            throw err;
        }
        return outPath;
    })().finally(() => inFlight.delete(outPath));

    inFlight.set(outPath, job);
    return job;
}

// A copy without metadata: iPhone videos carry the position they were filmed at.
async function getShareVideo(videoPath) {
    return makeOnce(shareVideoPathFor(videoPath), (tmpPath) => run(FFMPEG_PATH, [
        '-hide_banner', '-nostdin', '-loglevel', 'error', '-y', '-i', videoPath,
        '-map', '0:v', '-map', '0:a?', '-c', 'copy', '-map_metadata', '-1', '-map_metadata:s', '-1', '-map_chapters', '-1',
        '-movflags', '+faststart', '-f', 'mp4', tmpPath,
    ]));
}

/**
 * Path to a reduced JPEG of the photo at `photoPath` in one of THUMB_SIZES,
 * made on first request and kept on disk after that. Resolves to null when
 * sharp isn't available or can't read the file.
 */
async function getThumbnail(photoPath, size) {
    if (!sharp || UNREADABLE.test(photoPath)) return null;
    const { resize, quality } = THUMB_SIZES[size];
    return makeOnce(thumbPathFor(photoPath, size), (tmpPath) => sharp(photoPath)
        .rotate() // apply the EXIF orientation before metadata is dropped
        .resize({ ...resize, withoutEnlargement: true })
        .jpeg({ quality, mozjpeg: true })
        .toFile(tmpPath));
}

function deleteThumbnail(photoPath) {
    if (!photoPath) return;
    const sizes = Object.keys(THUMB_SIZES);
    for (const thumbPath of [...sizes.map((size) => thumbPathFor(photoPath, size)), shareVideoPathFor(photoPath)]) {
        try {
            if (fs.existsSync(thumbPath)) fs.unlinkSync(thumbPath);
        } catch (err) {
            log.error('could not delete thumbnail', err);
        }
    }
}

module.exports = { getThumbnail, getShareVideo, deleteThumbnail };
