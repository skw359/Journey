// Shared by Marco's new_places and Year in Review. A null name list means not computed yet.
function collectPlaceNames(rows, namesOf, dayOf = null) {
    const names = new Map();
    const firstSeen = new Map();
    let journeys = 0;
    let missing = 0;
    for (const row of rows) {
        journeys++;
        const list = namesOf(row);
        if (list === null || list === undefined) { missing++; continue; }
        if (!Array.isArray(list)) continue;
        const day = dayOf ? dayOf(row) : null;
        for (const name of list) {
            if (typeof name !== 'string' || !name.trim()) continue;
            const key = name.trim().toLowerCase();
            if (names.has(key)) continue;
            names.set(key, name.trim());
            if (typeof day === 'string') firstSeen.set(key, day);
        }
    }
    return { names, firstSeen, journeys, missing };
}

module.exports = { collectPlaceNames };
