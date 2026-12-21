const exifr = require('exifr');

// exifr can't open newer iPhone HEICs (ftyp box over 50 bytes), so sharp extracts the EXIF block.
let sharp = null;
try {
    sharp = require('sharp');
} catch {}

const EXIF_PICK = [
    'DateTimeOriginal', 'CreateDate', 'OffsetTimeOriginal', 'OffsetTime', 'SubSecTimeOriginal',
    'GPSLatitude', 'GPSLatitudeRef', 'GPSLongitude', 'GPSLongitudeRef', 'GPSDateStamp', 'GPSTimeStamp',
];
const EARLIEST_MS = Date.UTC(1990, 0, 1);

function validTime(date) {
    const ms = date?.getTime();
    return Number.isFinite(ms) && ms >= EARLIEST_MS && ms <= Date.now() + 24 * 3600 * 1000 ? date : null;
}

function validPosition(lat, lon) {
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return null;
    if (Math.abs(lat) > 90 || Math.abs(lon) > 180 || (lat === 0 && lon === 0)) return null;
    return { lat, lon };
}

// Without an offset the time is read in the server's zone.
function exifDate(dateTime, offset, subsec) {
    const m = /^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})/.exec(String(dateTime || ''));
    if (!m) return null;
    const [, y, mo, d, h, mi, s] = m.map(Number);
    const ms = /^\d+$/.test(String(subsec || '')) ? Number(`0.${subsec}`) * 1000 : 0;
    const off = /^([+-])(\d{2}):?(\d{2})$/.exec(String(offset || '').trim());
    if (off) {
        const offsetMs = (off[1] === '-' ? -1 : 1) * (Number(off[2]) * 60 + Number(off[3])) * 60000;
        return validTime(new Date(Date.UTC(y, mo - 1, d, h, mi, s, ms) - offsetMs));
    }
    return validTime(new Date(y, mo - 1, d, h, mi, s, ms));
}

function gpsDate(dateStamp, timeStamp) {
    const m = /^(\d{4}):(\d{2}):(\d{2})$/.exec(String(dateStamp || ''));
    if (!m || !Array.isArray(timeStamp) || timeStamp.length !== 3) return null;
    const [h, mi, s] = timeStamp.map(Number);
    if (![h, mi, s].every(Number.isFinite)) return null;
    return validTime(new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), h, mi, 0) + s * 1000));
}

function dms(value, ref) {
    const [d, m = 0, s = 0] = Array.isArray(value) ? value.map(Number) : [Number(value)];
    const deg = d + m / 60 + s / 3600;
    return /^[SW]$/i.test(String(ref || '')) ? -deg : deg;
}

function captureFromExif(tags) {
    if (!tags) return null;
    const takenAt = (tags.OffsetTimeOriginal && exifDate(tags.DateTimeOriginal, tags.OffsetTimeOriginal, tags.SubSecTimeOriginal))
        || gpsDate(tags.GPSDateStamp, tags.GPSTimeStamp)
        || exifDate(tags.DateTimeOriginal, null, tags.SubSecTimeOriginal)
        || exifDate(tags.CreateDate, tags.OffsetTime);
    const position = tags.GPSLatitude != null && tags.GPSLongitude != null
        ? validPosition(dms(tags.GPSLatitude, tags.GPSLatitudeRef), dms(tags.GPSLongitude, tags.GPSLongitudeRef))
        : null;
    if (!takenAt && !position) return null;
    return { takenAt, lat: position?.lat ?? null, lon: position?.lon ?? null };
}

async function exifSource(filePath) {
    if (!sharp) return filePath;
    const { exif } = await sharp(filePath).metadata();
    if (!exif) return null;
    return exif.subarray(0, 6).toString('latin1') === 'Exif\0\0' ? exif.subarray(6) : exif;
}

async function readPhotoCapture(filePath) {
    const source = await exifSource(filePath);
    if (!source) return null;
    const tags = await exifr.parse(source, { reviveValues: false, pick: EXIF_PICK });
    return captureFromExif(tags);
}

function iso6709(value) {
    const m = /^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)/.exec(String(value || '').trim());
    return m ? validPosition(Number(m[1]), Number(m[2])) : null;
}

function videoCapture(probeInfo) {
    const tags = {};
    for (const [key, value] of Object.entries(probeInfo?.format?.tags || {})) tags[key.toLowerCase()] = value;
    const position = iso6709(tags['com.apple.quicktime.location.iso6709'] || tags.location || tags['location-eng']);
    const apple = String(tags['com.apple.quicktime.creationdate'] || '').replace(/([+-]\d{2})(\d{2})$/, '$1:$2');
    const takenAt = (apple && validTime(new Date(apple)))
        || (tags.creation_time && validTime(new Date(tags.creation_time)))
        || null;
    if (!takenAt && !position) return null;
    return { takenAt, lat: position?.lat ?? null, lon: position?.lon ?? null };
}

async function readVideoCapture(filePath) {
    return videoCapture(await require('./video').probe(filePath));
}

module.exports = { readPhotoCapture, readVideoCapture, videoCapture, captureFromExif, exifDate, iso6709 };
