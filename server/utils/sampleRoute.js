const PROFILES = ['profileTimeMs', 'profileDistMi', 'profileElevM', 'profileSpeedMph'];

function sampleIndices(total, max) {
    if (max <= 0 || total <= max) return Array.from({ length: total }, (_, i) => i);
    if (max === 1) return [0];
    if (max === 2) return [0, total - 1];
    const step = (total - 1) / (max - 1);
    const indices = [0];
    for (let i = 1; i < max - 1; i++) {
        indices.push(Math.floor(i * step));
    }
    indices.push(total - 1);
    return indices;
}

// Thins an API journey to at most maxPoints evenly spaced points (null or 0: all of them).
function sampleRoute(route, maxPoints) {
    const coordinates = Array.isArray(route.coordinates) ? route.coordinates : [];
    const sampled = { ...route, totalPoints: coordinates.length, isFullResolution: true };
    if (!(maxPoints > 0) || coordinates.length <= maxPoints) return sampled;

    const keep = sampleIndices(coordinates.length, maxPoints);
    sampled.coordinates = keep.map((idx) => coordinates[idx]);
    for (const name of PROFILES) {
        const series = route[name];
        sampled[name] = Array.isArray(series) && series.length > 0
            ? keep.map((idx) => series[Math.min(idx, series.length - 1)])
            : [];
    }
    sampled.isFullResolution = false;
    return sampled;
}

module.exports = { sampleRoute };
