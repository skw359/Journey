/**
 * Per-point times in ms, indexed like row.coordinates: the recorded times when they line
 * up with the coordinates, otherwise spread evenly over start..end (null if unknown).
 */
function pointTimes(row) {
    const coords = Array.isArray(row.coordinates) ? row.coordinates : [];
    const n = coords.length;
    const times = row.profile_time_ms;
    if (Array.isArray(times) && times.length === n && times.every((t) => Number.isFinite(Number(t)))) {
        return times.map(Number);
    }
    const startMs = row.start_time ? new Date(row.start_time).getTime() : null;
    const endMs = row.end_time ? new Date(row.end_time).getTime() : null;
    if (startMs == null || endMs == null || !(endMs >= startMs)) return null;
    const denom = Math.max(n - 1, 1);
    return coords.map((_, i) => startMs + Math.floor((endMs - startMs) * (i / denom)));
}

module.exports = { pointTimes };
