import VectorLayer from 'ol/layer/Vector';
import VectorSource from 'ol/source/Vector';
import Feature from 'ol/Feature';
import LineString from 'ol/geom/LineString';
import Point from 'ol/geom/Point';
import Overlay from 'ol/Overlay';
import { boundingExtent } from 'ol/extent';
import { Style, Stroke, Fill, Circle as CircleStyle } from 'ol/style';

const ROUTE_COLOR = '#02d87f';
const MIN_POINT_GAP_PX = 1.5;
const MAX_ZOOM = 17;
const CAMERA_MOVE_MS = 450;
const CAMERA_LAG_MS = 220;
// Following shows about this fraction of the journey at a time.
const FOLLOW_VIEW_SHARE = 1 / 6;
const PHOTO_HEIGHT_PX = 170;

function vectorLayer(features, style) {
  return new VectorLayer({
    source: new VectorSource({ features }),
    style,
    updateWhileAnimating: true,
    updateWhileInteracting: true,
  });
}

export function createRouteReplay(map, { popupElement, below, getPadding, reduceMotion }) {
  const wholeLine = new Feature();
  const travelledLine = new Feature();
  const marker = new Feature();

  const lineLayer = vectorLayer([wholeLine, travelledLine], (feature) => new Style({
    zIndex: feature === travelledLine ? 1 : 0,
    stroke: new Stroke({
      color: feature === travelledLine ? ROUTE_COLOR : 'rgba(2, 216, 127, 0.3)',
      width: feature === travelledLine ? 5 : 4,
    }),
  }));
  const markerLayer = vectorLayer([marker], [
    new Style({ image: new CircleStyle({ radius: 15, fill: new Fill({ color: 'rgba(2, 216, 127, 0.28)' }) }) }),
    new Style({
      image: new CircleStyle({
        radius: 8,
        fill: new Fill({ color: ROUTE_COLOR }),
        stroke: new Stroke({ color: '#ffffff', width: 3 }),
      }),
    }),
  ]);
  const layers = map.getLayers();
  layers.insertAt(layers.getArray().indexOf(below), lineLayer);
  map.addLayer(markerLayer);

  const popup = new Overlay({ element: popupElement, positioning: 'bottom-center', offset: [0, -20] });
  map.addOverlay(popup);

  let timeline = null;
  let kept = null;
  let shownMoment = null;
  let padding = null;
  let lastFollowAt = 0;

  // Points closer together than a pixel or two are dropped, so long tracks stay cheap to redraw.
  const keptPoints = (resolution) => {
    const level = Math.floor(Math.log2(resolution));
    if (kept?.level === level && kept.timeline === timeline) return kept;
    const { n, xs, ys } = timeline.track;
    const gap = 2 ** level * MIN_POINT_GAP_PX;
    const flat = [xs[0], ys[0]];
    const indices = [0];
    for (let i = 1; i < n; i++) {
      const last = flat.length - 2;
      if (i < n - 1 && Math.hypot(xs[i] - flat[last], ys[i] - flat[last + 1]) < gap) continue;
      flat.push(xs[i], ys[i]);
      indices.push(i);
    }
    kept = { level, timeline, flat, indices };
    wholeLine.setGeometry(new LineString(flat, 'XY'));
    return kept;
  };

  const drawTravelled = (sample) => {
    const { flat, indices } = keptPoints(map.getView().getResolution());
    let lo = 0;
    let hi = indices.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (indices[mid] <= sample.index) lo = mid + 1;
      else hi = mid;
    }
    const line = flat.slice(0, lo * 2);
    line.push(sample.x, sample.y);
    travelledLine.setGeometry(new LineString(line, 'XY'));
    marker.setGeometry(new Point([sample.x, sample.y]));
  };

  const showMoment = (moment) => {
    if (moment === shownMoment) return;
    shownMoment = moment;
    if (!moment) {
      popup.setPosition(undefined);
      return;
    }
    const { x, y } = timeline.at(moment.at);
    const view = map.getView();
    const pixelY = map.getSize()[1] / 2 - (y - view.getCenter()[1]) / view.getResolution();
    const under = pixelY < getPadding()[0] + PHOTO_HEIGHT_PX;
    popup.setPositioning(under ? 'top-center' : 'bottom-center');
    popup.setOffset([0, under ? 20 : -20]);
    popup.setPosition([x, y]);
  };

  // The view centre that puts a point in the middle of the uncovered part of the map.
  const centerFor = (x, y, resolution) => {
    const [top, right, bottom, left] = padding;
    return [x - ((left - right) / 2) * resolution, y + ((top - bottom) / 2) * resolution];
  };

  const follow = (sample, snap) => {
    const view = map.getView();
    const now = performance.now();
    const wait = now - lastFollowAt;
    lastFollowAt = now;
    if (!padding || view.getAnimating() || view.getInteracting()) return;
    const target = centerFor(sample.x, sample.y, view.getResolution());
    const [x, y] = view.getCenter();
    const share = snap ? 1 : 1 - Math.exp(-wait / CAMERA_LAG_MS);
    view.setCenter([x + (target[0] - x) * share, y + (target[1] - y) * share]);
  };

  return {
    show({ timeline: next, sample, moment, following, snap }) {
      if (next !== timeline) {
        timeline = next;
        shownMoment = null;
      }
      drawTravelled(sample);
      if (following) follow(sample, snap);
      showMoment(moment);
    },
    startFollowing(sample) {
      const view = map.getView();
      const { n, xs, ys } = timeline.track;
      let length = 0;
      for (let i = 1; i < n; i++) length += Math.hypot(xs[i] - xs[i - 1], ys[i] - ys[i - 1]);
      padding = getPadding();
      const resolution = Math.min(
        view.getResolution(),
        Math.max((length * FOLLOW_VIEW_SHARE) / Math.min(...map.getSize()), view.getResolutionForZoom(MAX_ZOOM)),
      );
      view.animate({ center: centerFor(sample.x, sample.y, resolution), resolution, duration: CAMERA_MOVE_MS });
    },
    fitRoute() {
      if (!timeline) return;
      const { xs, ys } = timeline.track;
      const extent = boundingExtent(Array.from(xs, (x, i) => [x, ys[i]]));
      map.getView().fit(extent, { padding: getPadding(), maxZoom: MAX_ZOOM, duration: reduceMotion ? 0 : CAMERA_MOVE_MS });
    },
    clear() {
      timeline = null;
      kept = null;
      shownMoment = null;
      for (const feature of [wholeLine, travelledLine, marker]) feature.setGeometry(undefined);
      popup.setPosition(undefined);
    },
  };
}
