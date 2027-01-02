import VectorLayer from 'ol/layer/Vector';
import VectorSource from 'ol/source/Vector';
import ClusterSource from 'ol/source/Cluster';
import Feature from 'ol/Feature';
import Point from 'ol/geom/Point';
import { boundingExtent } from 'ol/extent';
import { fromLonLat } from 'ol/proj';
import { Style, Icon } from 'ol/style';
import { smallThumbUrl } from './media';

export const PIN_SIZE = 44;
export const PHOTO_CLUSTER_PX = 56;
const PHOTO_MAX_ZOOM = 19;
const HIGHLIGHT_SIZE = 64;
const HIGHLIGHT_COLOR = '#02d87f';
const BORDER = 2;
const RADIUS = 8;
const BADGE_RADIUS = 10;
const PAD = BADGE_RADIUS + 2;

export function isPhotoCluster(feature) {
  return feature?.get('features')?.[0]?.get('photo') != null;
}

export function createPhotoFeature(photo) {
  const feature = new Feature({ geometry: new Point(fromLonLat([photo.location.lon, photo.location.lat])) });
  feature.set('photo', photo);
  return feature;
}

// Zooms in to separate a cluster's photos; false when they're as far apart as they'll get.
export function zoomToSplitPhotos(view, members, { padding, duration = 300 }) {
  const extent = boundingExtent(members.map((f) => f.getGeometry().getCoordinates()));
  const spreadPx = Math.max(extent[2] - extent[0], extent[3] - extent[1]) / view.getResolution();
  const zoom = view.getZoom();
  if (members.length === 1 || spreadPx * 2 ** (PHOTO_MAX_ZOOM - zoom) < PHOTO_CLUSTER_PX) return false;
  view.fit(extent, { padding, duration, maxZoom: Math.min(PHOTO_MAX_ZOOM, Math.max(zoom + 2, 15)) });
  return true;
}

function drawPin(img, count, video, pinSize, border) {
  const dpr = Math.min(Math.max(window.devicePixelRatio || 1, 1), 3);
  const size = pinSize + PAD * 2;
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = Math.round(size * dpr);
  const g = canvas.getContext('2d');
  g.scale(dpr, dpr);

  g.save();
  g.shadowColor = 'rgba(0, 0, 0, 0.4)';
  g.shadowBlur = 6;
  g.shadowOffsetY = 1;
  g.beginPath();
  g.roundRect(PAD, PAD, pinSize, pinSize, RADIUS);
  g.fillStyle = border;
  g.fill();
  g.restore();

  const inner = pinSize - BORDER * 2;
  g.save();
  g.beginPath();
  g.roundRect(PAD + BORDER, PAD + BORDER, inner, inner, RADIUS - BORDER);
  g.clip();
  if (img) {
    const side = Math.min(img.naturalWidth, img.naturalHeight);
    g.drawImage(img, (img.naturalWidth - side) / 2, (img.naturalHeight - side) / 2, side, side,
      PAD + BORDER, PAD + BORDER, inner, inner);
  } else {
    g.fillStyle = '#2a2f36';
    g.fillRect(PAD + BORDER, PAD + BORDER, inner, inner);
  }
  g.restore();

  if (video) {
    const cx = PAD + BORDER + 9;
    const cy = PAD + pinSize - BORDER - 9;
    g.beginPath();
    g.arc(cx, cy, 7, 0, Math.PI * 2);
    g.fillStyle = 'rgba(0, 0, 0, 0.6)';
    g.fill();
    g.beginPath();
    g.moveTo(cx - 2, cy - 3.5);
    g.lineTo(cx + 3.5, cy);
    g.lineTo(cx - 2, cy + 3.5);
    g.closePath();
    g.fillStyle = '#ffffff';
    g.fill();
  }

  if (count > 1) {
    const label = count > 99 ? '99+' : String(count);
    const cx = PAD + pinSize - 2;
    const cy = PAD + 2;
    g.font = 'bold 11px sans-serif';
    const w = Math.max(BADGE_RADIUS * 2, g.measureText(label).width + 10);
    g.beginPath();
    g.roundRect(cx - w / 2, cy - BADGE_RADIUS, w, BADGE_RADIUS * 2, BADGE_RADIUS);
    g.fillStyle = '#02d87f';
    g.fill();
    g.lineWidth = 2;
    g.strokeStyle = '#ffffff';
    g.stroke();
    g.fillStyle = '#ffffff';
    g.textAlign = 'center';
    g.textBaseline = 'middle';
    g.fillText(label, cx, cy + 0.5);
  }
  return { canvas, dpr };
}

// Style function for a cluster layer of photo features; calls onChange as thumbnails arrive.
export function createPhotoPinStyle(onChange, { size = PIN_SIZE, border = '#ffffff' } = {}) {
  const images = new Map();
  const styles = new Map();
  let frame = 0;
  const changed = () => {
    if (!frame) frame = requestAnimationFrame(() => { frame = 0; onChange(); });
  };

  const imageFor = (src) => {
    if (!src) return null;
    let img = images.get(src);
    if (!img) {
      img = new Image();
      img.decoding = 'async';
      img.onload = changed;
      img.src = src;
      images.set(src, img);
    }
    return img.complete && img.naturalWidth > 0 ? img : null;
  };

  return (feature) => {
    const members = feature.get('features');
    const photo = members[0].get('photo');
    const video = photo.kind === 'video';
    const src = smallThumbUrl(photo);
    const img = imageFor(src);
    const key = `${src}|${members.length}|${img ? 1 : 0}|${video ? 1 : 0}`;
    let style = styles.get(key);
    if (!style) {
      const { canvas, dpr } = drawPin(img, members.length, video, size, border);
      style = new Style({ image: new Icon({ img: canvas, scale: 1 / dpr }) });
      styles.set(key, style);
    }
    return style;
  };
}

// Clustered pins for one journey's photos, plus a larger one that picks a photo out.
export function createPhotoPins() {
  const source = new VectorSource();
  const layer = new VectorLayer({ source: new ClusterSource({ source, distance: PHOTO_CLUSTER_PX }) });
  layer.setStyle(createPhotoPinStyle(() => layer.changed()));
  const highlightSource = new VectorSource();
  const highlightLayer = new VectorLayer({ source: highlightSource });
  highlightLayer.setStyle(createPhotoPinStyle(() => highlightLayer.changed(), { size: HIGHLIGHT_SIZE, border: HIGHLIGHT_COLOR }));
  const layers = [layer, highlightLayer];

  return {
    layers,
    setPhotos(photos) {
      source.clear(true);
      source.addFeatures(photos.filter((photo) => photo.location).map(createPhotoFeature));
      source.changed();
    },
    highlight(photo) {
      highlightSource.clear();
      if (!photo?.location) return;
      const member = createPhotoFeature(photo);
      const feature = new Feature({ geometry: member.getGeometry() });
      feature.set('features', [member]);
      highlightSource.addFeature(feature);
    },
    setVisible(visible) {
      for (const each of layers) each.setVisible(visible);
    },
  };
}
