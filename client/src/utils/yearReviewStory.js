import { pickComparison, timesPhrase, EARTH_CIRCUMFERENCE_MILES, MOON_DISTANCE_MILES } from './distanceComparisons.js';

const MODE_PHRASES = {
  drive: { short: 'Driving', headline: 'Mostly by car' },
  foot: { short: 'On foot', headline: 'Mostly on foot' },
  scooter: { short: 'Scooter & bike', headline: 'Mostly on two wheels' },
  train: { short: 'Train', headline: 'Mostly by train' },
  metro: { short: 'Metro', headline: 'Mostly by metro' },
  flight: { short: 'Flying', headline: 'Mostly in the air' },
};

// Civil dates: formatted in UTC so they don't shift.
function civil(key) {
  const [y, m, d] = key.split('-').map(Number);
  return new Date(Date.UTC(y, (m || 1) - 1, d || 1));
}

export function monthName(monthKey, style = 'long') {
  return civil(monthKey).toLocaleDateString(undefined, { month: style, timeZone: 'UTC' });
}

export function dayLabel(dateKey, options = { month: 'long', day: 'numeric' }) {
  return civil(dateKey).toLocaleDateString(undefined, { ...options, timeZone: 'UTC' });
}

export function weekdayName(dateKey) {
  return civil(dateKey).toLocaleDateString(undefined, { weekday: 'long', timeZone: 'UTC' });
}

export function formatCount(value, digits = 0) {
  return Number(value || 0).toLocaleString(undefined, { minimumFractionDigits: digits, maximumFractionDigits: digits });
}

export function plural(n, one, many = `${one}s`) {
  return `${formatCount(n)} ${n === 1 ? one : many}`;
}

export function distanceDigits(value) {
  return Math.abs(value) >= 100 ? 0 : 1;
}

export function modePhrase(mode) {
  return MODE_PHRASES[mode] || { short: 'Unknown', headline: 'On the move' };
}

export function buildStory(review, { convertDistance, distanceUnit }) {
  const dist = (miles) => convertDistance(miles) ?? 0;
  const distText = (miles) => {
    const value = dist(miles);
    return `${formatCount(value, distanceDigits(value))} ${distanceUnit}`;
  };
  const { totals } = review;

  const comparisonRaw = pickComparison(totals.distanceMiles);
  const comparison = comparisonRaw && (comparisonRaw.kind === 'earth'
    ? {
      ...comparisonRaw,
      headline: `${formatCount(comparisonRaw.times, 1)} times around the Earth`,
      line: `${formatCount(comparisonRaw.times, 1)}× around the Earth at the equator`,
      note: `The equator is ${distText(comparisonRaw.miles)} around.`,
    }
    : {
      ...comparisonRaw,
      headline: `${comparisonRaw.from} to ${comparisonRaw.to}`,
      times: timesPhrase(comparisonRaw.times),
      line: `${comparisonRaw.from} → ${comparisonRaw.to}${timesPhrase(comparisonRaw.times) ? `, ${timesPhrase(comparisonRaw.times)}` : ''}`,
      note: `${distText(comparisonRaw.miles)} in a straight line between city centers.`,
    });

  const busiest = review.busiestMonth && review.busiestMonth.distanceMiles > 0 ? {
    ...review.busiestMonth,
    name: monthName(review.busiestMonth.month),
    distance: distText(review.busiestMonth.distanceMiles),
    share: totals.distanceMiles > 0 ? review.busiestMonth.distanceMiles / totals.distanceMiles : 0,
  } : null;

  const longestDay = review.longestDay && review.longestDay.distanceMiles > 0 ? {
    ...review.longestDay,
    label: dayLabel(review.longestDay.date),
    weekday: weekdayName(review.longestDay.date),
    distance: distText(review.longestDay.distanceMiles),
    value: dist(review.longestDay.distanceMiles),
    unit: distanceUnit,
  } : null;

  const topMode = review.topMode ? {
    ...review.topMode,
    ...modePhrase(review.topMode.mode),
    share: totals.distanceMiles > 0 ? review.topMode.distanceMiles / totals.distanceMiles : 0,
  } : null;

  return {
    year: review.year,
    partial: review.partial ? `So far, through ${dayLabel(review.partial.through, { month: 'long', day: 'numeric' })}` : null,
    distance: { value: dist(totals.distanceMiles), unit: distanceUnit, text: distText(totals.distanceMiles) },
    journeys: totals.journeys,
    activeDays: totals.activeDays,
    movingTimeMs: totals.movingTimeMs,
    comparison,
    earth: earthAndMoon(totals.distanceMiles, distText),
    busiest,
    longestDay,
    topMode,
    discoveries: discoveries(review),
    distText,
  };
}

// New cities once looked up, else new map squares.
function discoveries(review) {
  const { cities, ground, hasHistoryBefore } = review;
  const caveats = [];
  const groundInstead = hasHistoryBefore && cities.newCount === 0 && ground.newCells > 0;
  if (cities.count > 0 && !groundInstead) {
    if (cities.missing > 0) {
      caveats.push(`${plural(cities.missing, 'journey')} from this year ${cities.missing === 1 ? 'hasn\'t' : 'haven\'t'} had ${cities.missing === 1 ? 'its' : 'their'} cities looked up yet, so this may grow.`);
    }
    if (hasHistoryBefore && cities.missingBefore > 0) {
      caveats.push('Some earlier journeys haven\'t had their cities looked up, so a few of these may be repeats.');
    }
    return hasHistoryBefore ? {
      kind: 'cities',
      count: cities.newCount,
      label: cities.newCount === 1 ? 'new city' : 'new cities',
      shortLabel: 'New cities',
      sub: `${plural(cities.count, 'city', 'cities')} in all. ${cities.newCount === 0 ? 'Every one was a familiar place.' : `${cities.newCount === 1 ? 'One was' : `${formatCount(cities.newCount)} were`} new to your map.`}`,
      names: cities.newNames,
      more: Math.max(0, cities.newCount - cities.newNames.length),
      caveats,
    } : {
      kind: 'cities',
      count: cities.count,
      label: cities.count === 1 ? 'city' : 'cities',
      shortLabel: 'Cities',
      sub: 'Your first year on Journey, so every one is new to your map.',
      names: cities.newNames,
      more: Math.max(0, cities.count - cities.newNames.length),
      caveats,
    };
  }
  if (ground.cells > 0) {
    const count = hasHistoryBefore ? ground.newCells : ground.cells;
    return {
      kind: 'ground',
      count,
      label: count === 1 ? 'new map square' : 'new map squares',
      shortLabel: 'New map squares',
      sub: `Squares about a kilometer across that you crossed for the first time${hasHistoryBefore ? '' : ' on Journey'}.`,
      names: [],
      more: 0,
      caveats: cities.missing > 0 ? ['Look up cities in Fun Stats to see the places by name.'] : [],
    };
  }
  return null;
}

// Enough decimals not to round to 0.
function percentParts(share) {
  const pct = share * 100;
  const digits = pct >= 10 ? 0 : pct >= 1 ? 1 : 2;
  return { value: pct, digits };
}

function earthAndMoon(miles, distText) {
  if (!(miles > 0)) return null;
  const laps = miles / EARTH_CIRCUMFERENCE_MILES;
  const moonShare = miles / MOON_DISTANCE_MILES;
  const around = laps >= 1
    ? { value: laps, digits: 1, suffix: laps < 1.05 ? 'time around the world' : 'times around the world' }
    : { ...percentParts(laps), suffix: '% of the way around the world', percent: true };
  const moon = moonShare >= 1
    ? `That’s far enough to reach the Moon${moonShare >= 1.95 ? `, ${formatCount(moonShare, 1)} times over` : ''}.`
    : `And ${formatCount(percentParts(moonShare).value, percentParts(moonShare).digits)}% of the way to the Moon.`;
  return {
    laps,
    around,
    moon,
    note: `The equator is ${distText(EARTH_CIRCUMFERENCE_MILES)} around; the Moon is ${distText(MOON_DISTANCE_MILES)} away on average.`,
  };
}
