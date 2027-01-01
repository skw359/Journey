import { AttributionControl, FullscreenControl, LngLatBounds, Map, Marker, NavigationControl, setWorkerCount, setWorkerUrl } from 'maplibre-gl';
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url';
import 'maplibre-gl/dist/maplibre-gl.css';
import { fromLonLat, toLonLat } from 'ol/proj';
import { buildTiltedStyle } from './basemapLayers';
import { buildHeadings, keptUpTo, thinTrack, trackLength } from './replay';
import { isZoomWheel } from './wheelZoom';
import './replay3d.css';

setWorkerUrl(workerUrl);
setWorkerCount(Math.max(1, Math.min(3, Math.floor((navigator.hardwareConcurrency || 2) / 2))));

const ROUTE_COLOR = '#02d87f';
const CLEAR = 'rgba(2, 216, 127, 0)';
// Opaque, because a see-through line darkens wherever it crosses itself.
const AHEAD_COLOR = { dark: '#14805a', light: '#86e0bb' };
const MERCATOR_WORLD = 2 * Math.PI * 6378137;
const TILE_PX = 512;
const FOLLOW_PITCH = 60;
const OVERVIEW_PITCH = 45;
const MIN_FOLLOW_ZOOM = 3;
const MAX_FOLLOW_ZOOM = 16.5;
// The follow camera is zoomed so the ground passes at about this pace at 2× speed.
const GROUND_PX_PER_S = 180;
const MIN_POINT_GAP_PX = 0.75;
const CAMERA_MOVE_MS = 1100;
const CENTER_LAG_MS = 220;
const TURN_LAG_MS = 450;
const LOAD_TIMEOUT_MS = 5000;
const PHOTO_HEIGHT_PX = 170;
// The marker sits below the middle, leaving more of the road ahead in view.
const LOOK_AHEAD_SHARE = 0.15;
const MAX_PADDING_SHARE = 0.75;

const shortestTurn = (from, to) => ((((to - from) % 360) + 540) % 360) - 180;
const travelledPaint = (progress) => ['step', ['line-progress'], ROUTE_COLOR, progress, CLEAR];

function routeData(flat) {
  const coordinates = [];
  for (let i = 0; i < flat.length; i += 2) coordinates.push(toLonLat([flat[i], flat[i + 1]]));
  return { type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates } };
}

const ROUTE_SOURCE = {
  type: 'geojson',
  data: { type: 'FeatureCollection', features: [] },
  lineMetrics: true,
  tolerance: 0,
};

const spotsSource = (spots) => ({
  type: 'geojson',
  data: {
    type: 'FeatureCollection',
    features: spots.map(({ lonLat, color, radius }) => ({
      type: 'Feature',
      properties: { color, radius },
      geometry: { type: 'Point', coordinates: lonLat },
    })),
  },
});

const SPOTS_LAYER = {
  id: 'spots',
  type: 'circle',
  source: 'spots',
  paint: {
    'circle-color': ['get', 'color'],
    'circle-radius': ['get', 'radius'],
    'circle-stroke-color': '#ffffff',
    'circle-stroke-width': 2,
  },
};

const routeLine = (id, paint) => ({
  id,
  type: 'line',
  source: 'route',
  layout: { 'line-cap': 'round', 'line-join': 'round' },
  paint,
});

function loaded(map, signal) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      if (map.getLayer('route-travelled')) resolve();
      else reject(new Error('The 3D map took too long to load'));
    }, LOAD_TIMEOUT_MS);
    const settle = (finish) => () => { clearTimeout(timer); finish(); };
    map.once('load', settle(resolve));
    signal.addEventListener('abort', settle(resolve), { once: true });
  });
}

// Has the same methods as createRouteReplay. Null if `signal` aborts before the map is drawn.
export async function createReplay3d(parent, { theme, signal, spots, popupElement, getPadding, getFlatView, fullscreenElement, onUserPan }) {
  const container = document.createElement('div');
  container.className = 'replay-3d';

  const mapPadding = () => {
    let [top, right, bottom, left] = getPadding();
    const { clientWidth: width, clientHeight: height } = parent;
    top += height * LOOK_AHEAD_SHARE;
    const tall = Math.min(1, (height * MAX_PADDING_SHARE) / (top + bottom));
    const wide = Math.min(1, (width * MAX_PADDING_SHARE) / (left + right));
    return { top: top * tall, right: right * wide, bottom: bottom * tall, left: left * wide };
  };
  const flatCamera = (padding) => {
    const { clientWidth: width, clientHeight: height } = parent;
    return getFlatView([(width + padding.left - padding.right) / 2, (height + padding.top - padding.bottom) / 2]);
  };

  parent.appendChild(container);
  let map;
  try {
    map = new Map({
      container,
      style: buildTiltedStyle(theme, { route: ROUTE_SOURCE, spots: spotsSource(spots) }, [
        routeLine('route-whole', { 'line-color': theme.startsWith('light') ? AHEAD_COLOR.light : AHEAD_COLOR.dark, 'line-width': 5 }),
        routeLine('route-travelled', { 'line-gradient': travelledPaint(0), 'line-width': 6 }),
        SPOTS_LAYER,
      ]),
      attributionControl: false,
      boxZoom: false,
      keyboard: false,
      maxPitch: 75,
    });
    const padding = mapPadding();
    map.jumpTo({ ...flatCamera(padding), padding });
    map.addControl(new FullscreenControl({ container: fullscreenElement }));
    map.addControl(new NavigationControl({ showCompass: false }));
    map.addControl(new AttributionControl({ compact: true }));
    await loaded(map, signal);
  } catch (err) {
    map?.remove();
    container.remove();
    throw err;
  }
  if (signal.aborted) {
    map.remove();
    container.remove();
    return null;
  }
  map.jumpTo(flatCamera(map.getPadding()));
  container.classList.add('is-ready');
  // The credits start folded away, as on the flat map.
  container.querySelector('.maplibregl-ctrl-attrib')?.classList.remove('maplibregl-compact-show');

  const markerElement = document.createElement('div');
  markerElement.className = 'replay-3d-marker';
  const popupHolder = document.createElement('div');
  popupHolder.className = 'replay-3d-popup';
  markerElement.appendChild(popupHolder);
  const popupHome = popupElement.parentNode;
  popupHolder.appendChild(popupElement);
  const marker = new Marker({ element: markerElement });

  let timeline = null;
  let line = null;
  let headingAt = null;
  let followZoom = MAX_FOLLOW_ZOOM;
  let shownMoment = null;
  let lastSample = null;
  let engaged = false;
  let lastFollowAt = 0;
  // How far the viewer has turned the camera away from the direction of travel.
  let turnedBy = 0;

  map.on('dragstart', (e) => { if (e.originalEvent) onUserPan(); });
  map.on('rotateend', (e) => {
    if (e.originalEvent && engaged && lastSample) turnedBy = shortestTurn(headingAt(lastSample.elapsed), map.getBearing());
  });
  map.on('wheel', (e) => {
    if (!isZoomWheel(e.originalEvent) && !document.fullscreenElement) e.preventDefault();
  });

  const setTimeline = (next) => {
    timeline = next;
    shownMoment = null;
    headingAt = buildHeadings(timeline);
    const resolution = trackLength(timeline.track) / (timeline.duration / 1000) / GROUND_PX_PER_S;
    followZoom = Math.min(MAX_FOLLOW_ZOOM, Math.max(MIN_FOLLOW_ZOOM, Math.log2(MERCATOR_WORLD / (TILE_PX * (resolution || 1)))));
    const gap = (MERCATOR_WORLD / (TILE_PX * 2 ** followZoom)) * MIN_POINT_GAP_PX;
    const { flat, indices } = thinTrack(timeline.track, gap);
    const along = new Float64Array(indices.length);
    for (let i = 1; i < along.length; i++) {
      along[i] = along[i - 1] + Math.hypot(flat[i * 2] - flat[i * 2 - 2], flat[i * 2 + 1] - flat[i * 2 - 1]);
    }
    line = { flat, indices, along };
    map.getSource('route').setData(routeData(flat));
  };

  const progressAt = ({ index, x, y }) => {
    const { flat, indices, along } = line;
    const last = along.length - 1;
    const i = Math.min(last - 1, keptUpTo(indices, index) - 1);
    const reached = along[i] + Math.hypot(x - flat[i * 2], y - flat[i * 2 + 1]);
    return Math.min(1, Math.min(along[i + 1], reached) / (along[last] || 1));
  };

  const follow = (sample, snap) => {
    const now = performance.now();
    const wait = now - lastFollowAt;
    lastFollowAt = now;
    if (!engaged || (!snap && map.isMoving())) return;
    const share = (lag) => (snap ? 1 : 1 - Math.exp(-wait / lag));
    const { lng, lat } = map.getCenter();
    const [x, y] = fromLonLat([lng, lat]);
    const move = share(CENTER_LAG_MS);
    const bearing = map.getBearing();
    map.jumpTo({
      center: toLonLat([x + (sample.x - x) * move, y + (sample.y - y) * move]),
      bearing: bearing + shortestTurn(bearing, headingAt(sample.elapsed) + turnedBy) * share(TURN_LAG_MS),
    });
  };

  const showMoment = (moment) => {
    if (moment === shownMoment) return;
    shownMoment = moment;
    if (!moment) return;
    const under = map.project(marker.getLngLat()).y < getPadding()[0] + PHOTO_HEIGHT_PX;
    popupHolder.classList.toggle('is-under', under);
  };

  return {
    show({ timeline: next, sample, moment, following, snap }) {
      if (next !== timeline) setTimeline(next);
      const isFirst = !lastSample;
      marker.setLngLat(toLonLat([sample.x, sample.y]));
      if (isFirst) marker.addTo(map);
      lastSample = sample;
      map.setPaintProperty('route-travelled', 'line-gradient', travelledPaint(progressAt(sample)), { validate: false });
      if (following) follow(sample, snap);
      showMoment(moment);
    },
    startFollowing(sample) {
      engaged = true;
      turnedBy = 0;
      map.setPadding(mapPadding());
      map.easeTo({
        center: toLonLat([sample.x, sample.y]),
        zoom: followZoom,
        pitch: FOLLOW_PITCH,
        bearing: headingAt(sample.elapsed),
        duration: CAMERA_MOVE_MS,
      });
    },
    fitRoute() {
      if (!timeline) return;
      const { lons, lats } = timeline.track;
      const bounds = new LngLatBounds();
      for (let i = 0; i < lons.length; i++) bounds.extend([lons[i], lats[i]]);
      map.setPadding(mapPadding());
      const camera = map.cameraForBounds(bounds, { bearing: 0, maxZoom: MAX_FOLLOW_ZOOM });
      if (camera) map.easeTo({ ...camera, pitch: OVERVIEW_PITCH, duration: CAMERA_MOVE_MS });
    },
    destroy() {
      if (popupElement.parentNode === popupHolder) popupHome?.appendChild(popupElement);
      map.remove();
      container.remove();
    },
  };
}
