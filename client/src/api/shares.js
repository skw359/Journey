import apiFetch from './apiFetch';

async function request(url, options, fallbackError) {
  const res = await apiFetch(url, options);
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(data.error || fallbackError), { status: res.status });
  return data;
}

export const listShares = (routeId) =>
  request(`/api/shares${routeId ? `?routeId=${encodeURIComponent(routeId)}` : ''}`, undefined, 'Failed to load shared links');

export const createShare = ({ routeId, expiresInDays, hideMeters, includePhotos }) =>
  request('/api/shares', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ routeId, expiresInDays, hideMeters, includePhotos }),
  }, 'Failed to create the link');

export const deleteShare = (id) =>
  request(`/api/shares/${encodeURIComponent(id)}`, { method: 'DELETE' }, 'Failed to turn off the link');

export async function fetchSharedJourney(token) {
  const base = `/api/shared/${encodeURIComponent(token)}`;
  const { journey, unitPreference } = await request(base, undefined, 'Failed to load this journey');
  const photos = journey.photos.map((photo) => {
    const media = `${base}/media/${encodeURIComponent(photo.id)}`;
    return { ...photo, urls: { thumb: `${media}/thumb`, image: `${media}/image`, video: `${media}/video` } };
  });
  return { journey: { ...journey, id: token, photos }, unitPreference };
}
