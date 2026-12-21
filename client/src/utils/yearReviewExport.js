// Totals and photos only: no maps, coordinates, journey or place names.
import { formatCount, monthName, distanceDigits, plural } from './yearReviewStory.js';

export const EXPORT_WIDTH = 1080;
export const EXPORT_HEIGHT = 1920;

const INK = '#ffffff';
const MUTED = 'rgba(255,255,255,0.62)';
const FAINT = 'rgba(255,255,255,0.14)';
const ACCENT = '#02d87f';
const FONT = 'Montserrat, -apple-system, "Segoe UI", Helvetica, Arial, sans-serif';
const PAD = 84;
const MAX_EXPORT_PHOTOS = 4;

const font = (weight, size) => `${weight} ${size}px ${FONT}`;

async function loadFonts() {
  if (!document.fonts?.load) return;
  await Promise.allSettled([500, 600, 700, 800].map((w) => document.fonts.load(font(w, 40), '0123456789 Journey')));
}

// Same-origin, so the canvas isn't tainted.
function loadImage(src) {
  return new Promise((resolve) => {
    const img = new Image();
    img.decoding = 'async';
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = src;
  });
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, r);
}

function coverImage(ctx, img, x, y, w, h, r) {
  ctx.save();
  roundRect(ctx, x, y, w, h, r);
  ctx.clip();
  const scale = Math.max(w / img.naturalWidth, h / img.naturalHeight);
  const dw = img.naturalWidth * scale;
  const dh = img.naturalHeight * scale;
  ctx.drawImage(img, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh);
  ctx.restore();
}

function fitText(ctx, text, weight, size, maxWidth, minSize = 24) {
  let s = size;
  ctx.font = font(weight, s);
  while (s > minSize && ctx.measureText(text).width > maxWidth) {
    s -= 2;
    ctx.font = font(weight, s);
  }
  return s;
}

function drawBackground(ctx) {
  ctx.fillStyle = '#040806';
  ctx.fillRect(0, 0, EXPORT_WIDTH, EXPORT_HEIGHT);
  const glow = (x, y, r, color) => {
    const g = ctx.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, color);
    g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, EXPORT_WIDTH, EXPORT_HEIGHT);
  };
  glow(140, 120, 900, 'rgba(2,216,127,0.34)');
  glow(1000, 1500, 820, 'rgba(0,140,255,0.16)');
  ctx.strokeStyle = 'rgba(255,255,255,0.045)';
  ctx.lineWidth = 2;
  for (let i = 0; i < 9; i++) {
    ctx.beginPath();
    const y0 = 420 + i * 150;
    ctx.moveTo(-20, y0);
    ctx.bezierCurveTo(320, y0 - 120, 700, y0 + 140, EXPORT_WIDTH + 20, y0 - 40);
    ctx.stroke();
  }
}

function drawHeader(ctx, story, logo) {
  let x = PAD;
  if (logo) {
    const h = 44;
    ctx.drawImage(logo, x, 92, h * (logo.naturalWidth / logo.naturalHeight), h);
    x += h * (logo.naturalWidth / logo.naturalHeight) + 18;
  }
  ctx.fillStyle = INK;
  ctx.font = font(700, 34);
  ctx.textBaseline = 'middle';
  ctx.fillText('Journey', x, 116);
  if (story.partial) {
    ctx.font = font(600, 26);
    ctx.fillStyle = MUTED;
    ctx.textAlign = 'right';
    ctx.fillText(story.partial, EXPORT_WIDTH - PAD, 116);
    ctx.textAlign = 'left';
  }
  ctx.textBaseline = 'alphabetic';

  ctx.fillStyle = ACCENT;
  ctx.font = font(700, 40);
  ctx.fillText('MY YEAR IN REVIEW', PAD, 248);
  ctx.fillStyle = INK;
  ctx.font = font(800, 260);
  ctx.fillText(String(story.year), PAD - 10, 470);
}

function drawHero(ctx, story, top) {
  const digits = distanceDigits(story.distance.value);
  const value = formatCount(story.distance.value, digits);
  const size = fitText(ctx, value, 800, 190, EXPORT_WIDTH - PAD * 2);
  ctx.fillStyle = ACCENT;
  ctx.fillText(value, PAD - 6, top + size * 0.78);
  ctx.fillStyle = INK;
  ctx.font = font(600, 44);
  const unitWord = story.distance.unit === 'km' ? 'kilometers' : 'miles';
  ctx.fillText(`${unitWord} traveled`, PAD, top + size * 0.78 + 66);
  let y = top + size * 0.78 + 66;
  if (story.comparison) {
    ctx.fillStyle = MUTED;
    const line = story.comparison.kind === 'earth' ? story.comparison.line : `That's ${story.comparison.line}`;
    fitText(ctx, line, 500, 34, EXPORT_WIDTH - PAD * 2, 22);
    ctx.fillText(line, PAD, y + 58);
    y += 58;
  }
  return y;
}

function drawStatGrid(ctx, cells, top) {
  const gap = 24;
  const w = (EXPORT_WIDTH - PAD * 2 - gap) / 2;
  const h = 170;
  cells.slice(0, 4).forEach((cell, i) => {
    const x = PAD + (i % 2) * (w + gap);
    const y = top + Math.floor(i / 2) * (h + gap);
    ctx.fillStyle = 'rgba(255,255,255,0.06)';
    roundRect(ctx, x, y, w, h, 28);
    ctx.fill();
    ctx.fillStyle = INK;
    fitText(ctx, cell.value, 800, 70, w - 64, 30);
    ctx.fillText(cell.value, x + 32, y + 92);
    ctx.fillStyle = MUTED;
    ctx.font = font(600, 26);
    ctx.fillText(cell.label, x + 32, y + 136);
  });
  return top + Math.ceil(Math.min(cells.length, 4) / 2) * (h + gap) - gap;
}

function drawMonths(ctx, story, months, top, h) {
  const width = EXPORT_WIDTH - PAD * 2;
  const gap = 14;
  const barW = (width - gap * 11) / 12;
  const peak = Math.max(...months.map((m) => m.distanceMiles), 0);
  ctx.fillStyle = MUTED;
  ctx.font = font(600, 28);
  const title = story.busiest ? `Biggest month · ${story.busiest.name} · ${story.busiest.distance}` : 'Month by month';
  fitText(ctx, title, 600, 28, width, 20);
  ctx.fillText(title, PAD, top);
  const base = top + 30 + h;
  months.forEach((m, i) => {
    const x = PAD + i * (barW + gap);
    const bh = peak > 0 ? Math.max(6, (m.distanceMiles / peak) * h) : 6;
    const isPeak = story.busiest && m.month === story.busiest.month;
    ctx.fillStyle = m.future ? 'rgba(255,255,255,0.05)' : isPeak ? ACCENT : FAINT;
    roundRect(ctx, x, base - bh, barW, bh, 8);
    ctx.fill();
    ctx.fillStyle = isPeak ? INK : MUTED;
    ctx.font = font(isPeak ? 700 : 600, 22);
    ctx.textAlign = 'center';
    ctx.fillText(monthName(m.month, 'narrow'), x + barW / 2, base + 34);
    ctx.textAlign = 'left';
  });
  return base + 34;
}

function drawPhotos(ctx, images, top, bottom) {
  const gap = 18;
  const w = (EXPORT_WIDTH - PAD * 2 - gap * (MAX_EXPORT_PHOTOS - 1)) / MAX_EXPORT_PHOTOS;
  const h = Math.min(w * 1.1, bottom - top);
  images.forEach(({ img, month }, i) => {
    const x = PAD + i * (w + gap);
    const y = top;
    coverImage(ctx, img, x, y, w, h, 24);
    const label = monthName(month, 'short').toUpperCase();
    ctx.font = font(700, 22);
    const lw = ctx.measureText(label).width + 28;
    ctx.fillStyle = 'rgba(0,0,0,0.55)';
    roundRect(ctx, x + 14, y + h - 52, lw, 38, 19);
    ctx.fill();
    ctx.fillStyle = INK;
    ctx.fillText(label, x + 28, y + h - 25);
  });
}

const FOOTER_BASE = EXPORT_HEIGHT - 76;
const FOOTER_LINE = 42;

function drawFooter(ctx, lines) {
  ctx.fillStyle = MUTED;
  ctx.font = font(600, 28);
  lines.forEach((line, i) => ctx.fillText(line, PAD, FOOTER_BASE - (lines.length - 1 - i) * FOOTER_LINE));
}

export async function renderReviewPng(story, review, { includePhotos, photoSrc }) {
  const picks = includePhotos ? pickExportPhotos(review.photos) : [];
  const [, logo, ...loaded] = await Promise.all([
    loadFonts(),
    loadImage('/logo.png'),
    ...picks.map((p) => loadImage(photoSrc(p.filename))),
  ]);
  const images = picks.map((p, i) => ({ month: p.month, img: loaded[i] })).filter((p) => p.img);

  const canvas = document.createElement('canvas');
  canvas.width = EXPORT_WIDTH;
  canvas.height = EXPORT_HEIGHT;
  const ctx = canvas.getContext('2d');

  drawBackground(ctx);
  drawHeader(ctx, story, logo);
  let y = drawHero(ctx, story, 560);

  const cells = [
    { value: formatCount(story.journeys), label: story.journeys === 1 ? 'journey' : 'journeys' },
    { value: formatCount(story.activeDays), label: story.activeDays === 1 ? 'day on the move' : 'days on the move' },
  ];
  // Never spend a slot on a zero.
  const extras = [];
  if (story.discoveries?.count > 0) extras.push({ value: formatCount(story.discoveries.count), label: story.discoveries.label });
  if (story.topMode) extras.push({ value: story.topMode.short, label: `${Math.round(story.topMode.share * 100)}% of the distance` });
  if (story.longestDay) extras.push({ value: story.longestDay.distance, label: 'longest day', isDay: true });
  const shown = extras.slice(0, 2);
  cells.push(...shown);
  y = drawStatGrid(ctx, cells, y + 70);

  const footer = [];
  if (story.longestDay && !shown.some((c) => c.isDay)) footer.push(`Longest day · ${story.longestDay.label} · ${story.longestDay.distance}`);
  if (review.streak) footer.push(`Longest streak · ${plural(review.streak.days, 'day')} in a row`);
  const footerTop = FOOTER_BASE - (footer.length - 1) * FOOTER_LINE - 28 - 40;

  y = drawMonths(ctx, story, review.months, y + 84, images.length > 0 ? 100 : 200);
  if (images.length > 0) drawPhotos(ctx, images, y + 40, footerTop);
  drawFooter(ctx, footer);

  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error('Could not create the image'))), 'image/png');
  });
}

// Spread across the year.
export function pickExportPhotos(photos) {
  if (photos.length <= MAX_EXPORT_PHOTOS) return photos;
  const picks = [];
  for (let i = 0; i < MAX_EXPORT_PHOTOS; i++) picks.push(photos[Math.round((i * (photos.length - 1)) / (MAX_EXPORT_PHOTOS - 1))]);
  return picks;
}
