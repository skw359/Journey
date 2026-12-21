const { collectPlaceNames } = require('./placeSets');

const NEW_NAMES_LIMIT = 40;
const FIRST_REVIEW_YEAR = 1970;

const round1 = (value) => Number((Number(value) || 0).toFixed(1));

function yearsOf(days) {
    const counts = new Map();
    for (const day of days) {
        if (!day) continue;
        const year = Number(day.slice(0, 4));
        counts.set(year, (counts.get(year) || 0) + 1);
    }
    return [...counts].map(([year, journeys]) => ({ year, journeys })).sort((a, b) => b.year - a.year);
}

function parseYear(raw, today) {
    if (typeof raw !== 'string' || !/^\d{4}$/.test(raw)) return null;
    const year = Number(raw);
    return year >= FIRST_REVIEW_YEAR && year <= today.year ? year : null;
}

// December reviews the current year, other months the last one.
function defaultYear(years, today) {
    const has = (year) => years.some((y) => y.year === year);
    if (today.month === 11 && has(today.year)) return today.year;
    if (has(today.year - 1)) return today.year - 1;
    return years[0]?.year ?? today.year;
}

function namesOf(column) {
    return (route) => route[column];
}

function newPlaces(before, inYear, column) {
    const base = collectPlaceNames(before, namesOf(column));
    const current = collectPlaceNames(inYear.map((entry) => entry.route), namesOf(column));
    const fresh = [];
    for (const [key, display] of current.names) if (!base.names.has(key)) fresh.push(display);
    return {
        count: current.names.size,
        newCount: fresh.length,
        newNames: fresh.slice(0, NEW_NAMES_LIMIT),
        missing: current.missing,
        missingBefore: base.missing,
    };
}

function coarseCellsOf(route, into) {
    const lat = route.coarse_lat || [];
    const lon = route.coarse_lon || [];
    for (let i = 0; i < lat.length; i++) into.add(`${lat[i]},${lon[i]}`);
    return into;
}

// Per month: the photo from its longest journey taken nearest that journey's midpoint.
function pickMonthlyPhotos(photos) {
    const byMonth = new Map();
    for (const photo of photos) {
        if (!byMonth.has(photo.month)) byMonth.set(photo.month, []);
        byMonth.get(photo.month).push(photo);
    }
    const picks = [];
    for (const [month, list] of [...byMonth].sort(([a], [b]) => a.localeCompare(b))) {
        const offMiddle = (photo) => {
            if (!photo.takenAt || !photo.routeStart || !photo.routeEnd) return Infinity;
            const middle = (photo.routeStart.getTime() + photo.routeEnd.getTime()) / 2;
            return Math.abs(photo.takenAt.getTime() - middle);
        };
        const best = list.slice().sort((a, b) => (b.routeDistance - a.routeDistance)
            || (offMiddle(a) - offMiddle(b))
            || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))[0];
        picks.push({
            month,
            filename: best.filename,
            routeId: best.routeId,
            takenAt: best.takenAt ? best.takenAt.toISOString() : null,
            monthPhotoCount: list.length,
        });
    }
    return picks;
}

function buildYearReview({ year, today, timeZone, years, stats, inYear, before, photos }) {
    const months = [];
    for (let m = 1; m <= 12; m++) {
        const key = `${year}-${String(m).padStart(2, '0')}`;
        months.push({ month: key, distanceMiles: 0, journeys: 0, activeDays: 0, future: year === today.year && m - 1 > today.month });
    }
    const daysSeen = new Set();
    for (const { route, dateKey } of inYear) {
        const month = months[Number(dateKey.slice(5, 7)) - 1];
        month.distanceMiles += Number(route.distance) || 0;
        month.journeys += 1;
        if (!daysSeen.has(dateKey)) { daysSeen.add(dateKey); month.activeDays += 1; }
    }
    for (const month of months) month.distanceMiles = round1(month.distanceMiles);

    // By distance, as Fun Stats' most productive month.
    let busiestMonth = null;
    for (const month of months) {
        if (month.distanceMiles > (busiestMonth?.distanceMiles ?? 0)) busiestMonth = month;
    }

    const modes = Object.keys(stats.modeDistances || {})
        .map((mode) => ({ mode, distanceMiles: stats.modeDistances[mode], journeys: stats.modeCounts[mode] || 0 }))
        .filter((entry) => entry.journeys > 0)
        .sort((a, b) => (b.distanceMiles - a.distanceMiles) || (b.journeys - a.journeys));
    // Fun Stats counts these as driving.
    const unknownModeJourneys = inYear.filter(({ route }) => !route.travel_mode).length;

    const longestDay = stats.mostProductiveDay ? {
        date: stats.mostProductiveDay.date,
        distanceMiles: round1(stats.mostProductiveDay.distanceMiles),
        journeys: stats.activityHeatmap?.[stats.mostProductiveDay.date] || 0,
    } : null;

    const beforeCells = new Set();
    for (const route of before) coarseCellsOf(route, beforeCells);
    const yearCells = new Set();
    for (const { route } of inYear) coarseCellsOf(route, yearCells);
    let newCells = 0;
    for (const cell of yearCells) if (!beforeCells.has(cell)) newCells++;

    const statesBefore = new Set(before.flatMap((route) => route.states || []));
    const states = stats.statesVisited || [];

    return {
        empty: false,
        year,
        timeZone,
        years,
        partial: year === today.year ? { through: today.dateKey } : null,
        firstJourneyDate: inYear[0].dateKey,
        lastJourneyDate: inYear[inYear.length - 1].dateKey,
        hasHistoryBefore: before.length > 0,
        totals: {
            distanceMiles: stats.totalDistance,
            journeys: stats.totalRoutes,
            activeDays: daysSeen.size,
            movingTimeMs: stats.totalTimeMs,
            topSpeedMph: stats.topSpeed,
        },
        longestDay,
        longestJourney: stats.longestByDistance,
        months,
        busiestMonth: busiestMonth ? { month: busiestMonth.month, distanceMiles: busiestMonth.distanceMiles, journeys: busiestMonth.journeys, activeDays: busiestMonth.activeDays } : null,
        modes,
        topMode: modes[0] || null,
        unknownModeJourneys,
        cities: newPlaces(before, inYear, 'cities_passed'),
        places: newPlaces(before, inYear, 'places_passed'),
        ground: { cells: yearCells.size, newCells },
        states: { visited: states, newStates: states.filter((state) => !statesBefore.has(state)) },
        streak: stats.longestStreak > 1 ? { days: stats.longestStreak, start: stats.longestStreakStart, end: stats.longestStreakEnd } : null,
        spiritAnimal: stats.spiritAnimal || null,
        earthLaps: stats.funComparisons?.earthLaps ?? 0,
        photos: pickMonthlyPhotos(photos),
        photoCount: photos.length,
    };
}

module.exports = { yearsOf, parseYear, defaultYear, pickMonthlyPhotos, buildYearReview };
