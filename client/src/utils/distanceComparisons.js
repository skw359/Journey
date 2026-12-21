const EARTH_RADIUS_MILES = 3958.8;
// Same figures as Fun Stats.
export const EARTH_CIRCUMFERENCE_MILES = 24901;
export const MOON_DISTANCE_MILES = 238900;

const CITIES = {
  sanFrancisco: { name: 'San Francisco', lat: 37.7749, lon: -122.4194 },
  sanJose: { name: 'San Jose', lat: 37.3382, lon: -121.8863 },
  newYork: { name: 'New York', lat: 40.7128, lon: -74.006 },
  philadelphia: { name: 'Philadelphia', lat: 39.9526, lon: -75.1652 },
  losAngeles: { name: 'Los Angeles', lat: 34.0522, lon: -118.2437 },
  sanDiego: { name: 'San Diego', lat: 32.7157, lon: -117.1611 },
  seattle: { name: 'Seattle', lat: 47.6062, lon: -122.3321 },
  portland: { name: 'Portland', lat: 45.5152, lon: -122.6784 },
  boston: { name: 'Boston', lat: 42.3601, lon: -71.0589 },
  london: { name: 'London', lat: 51.5074, lon: -0.1278 },
  paris: { name: 'Paris', lat: 48.8566, lon: 2.3522 },
  lasVegas: { name: 'Las Vegas', lat: 36.1699, lon: -115.1398 },
  chicago: { name: 'Chicago', lat: 41.8781, lon: -87.6298 },
  rome: { name: 'Rome', lat: 41.9028, lon: 12.4964 },
  miami: { name: 'Miami', lat: 25.7617, lon: -80.1918 },
  denver: { name: 'Denver', lat: 39.7392, lon: -104.9903 },
  honolulu: { name: 'Honolulu', lat: 21.3069, lon: -157.8583 },
  tokyo: { name: 'Tokyo', lat: 35.6762, lon: 139.6503 },
  sydney: { name: 'Sydney', lat: -33.8688, lon: 151.2093 },
};

const PAIRS = [
  ['sanFrancisco', 'sanJose'],
  ['newYork', 'philadelphia'],
  ['losAngeles', 'sanDiego'],
  ['seattle', 'portland'],
  ['newYork', 'boston'],
  ['london', 'paris'],
  ['losAngeles', 'lasVegas'],
  ['sanFrancisco', 'losAngeles'],
  ['paris', 'rome'],
  ['newYork', 'chicago'],
  ['newYork', 'miami'],
  ['newYork', 'denver'],
  ['newYork', 'losAngeles'],
  ['losAngeles', 'honolulu'],
  ['london', 'newYork'],
  ['newYork', 'tokyo'],
  ['london', 'sydney'],
];

export function greatCircleMiles(a, b) {
  const toRad = (deg) => deg * Math.PI / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLon = toRad(b.lon - a.lon);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS_MILES * Math.asin(Math.min(1, Math.sqrt(h)));
}

export const CITY_PAIRS = PAIRS
  .map(([from, to]) => ({ from: CITIES[from], to: CITIES[to], miles: greatCircleMiles(CITIES[from], CITIES[to]) }))
  .sort((a, b) => a.miles - b.miles);

export function pickComparison(totalMiles) {
  if (!(totalMiles > 0)) return null;
  if (totalMiles >= EARTH_CIRCUMFERENCE_MILES) {
    return { kind: 'earth', times: totalMiles / EARTH_CIRCUMFERENCE_MILES, miles: EARTH_CIRCUMFERENCE_MILES };
  }
  let best = null;
  for (const pair of CITY_PAIRS) if (pair.miles <= totalMiles) best = pair;
  if (!best) return null;
  return { kind: 'cities', from: best.from.name, to: best.to.name, miles: best.miles, times: totalMiles / best.miles };
}

export function timesPhrase(times) {
  if (!(times >= 1.15)) return null;
  if (times < 1.95) return `${times.toFixed(1)} times over`;
  if (times < 2.05) return 'twice over';
  return `${Math.floor(times * 10) / 10} times over`;
}
