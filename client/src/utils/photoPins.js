import { Style, Icon } from 'ol/style';

export const PIN_SIZE = 44;
const BORDER = 2;
const RADIUS = 8;
const BADGE_RADIUS = 10;
const PAD = BADGE_RADIUS + 2;

export function isPhotoCluster(feature) {
  return feature?.get('features')?.[0]?.get('photo') != null;
}

function thumbSrc(photo) {
  return `/photos/thumb-160/${photo.posterFilename || photo.filename}`;
}

function drawPin(img, count, video) {
  const dpr = Math.min(Math.max(window.devicePixelRatio || 1, 1), 3);
  const size = PIN_SIZE + PAD * 2;
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = Math.round(size * dpr);
  const g = canvas.getContext('2d');
  g.scale(dpr, dpr);

  g.save();
  g.shadowColor = 'rgba(0, 0, 0, 0.4)';
  g.shadowBlur = 6;
  g.shadowOffsetY = 1;
  g.beginPath();
  g.roundRect(PAD, PAD, PIN_SIZE, PIN_SIZE, RADIUS);
  g.fillStyle = '#ffffff';
  g.fill();
  g.restore();

  const inner = PIN_SIZE - BORDER * 2;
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
    const cy = PAD + PIN_SIZE - BORDER - 9;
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
    const cx = PAD + PIN_SIZE - 2;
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
export function createPhotoPinStyle(onChange) {
  const images = new Map();
  const styles = new Map();
  let frame = 0;
  const changed = () => {
    if (!frame) frame = requestAnimationFrame(() => { frame = 0; onChange(); });
  };

  const imageFor = (src) => {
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
    const src = thumbSrc(photo);
    const img = imageFor(src);
    const key = `${src}|${members.length}|${img ? 1 : 0}`;
    let style = styles.get(key);
    if (!style) {
      const { canvas, dpr } = drawPin(img, members.length, photo.kind === 'video');
      style = new Style({ image: new Icon({ img: canvas, scale: 1 / dpr }) });
      styles.set(key, style);
    }
    return style;
  };
}
