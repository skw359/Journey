import { useEffect, useRef } from 'react';
import { feature } from 'topojson-client';
import { landDots, orient } from '../utils/globe';

const TILT = 23.4 * Math.PI / 180;
// Viewed from slightly above, so the equator reads as an ellipse.
const PITCH = 16 * Math.PI / 180;
const SPIN_SPEED = 0.16; // radians a second
const MOON_SPEED = 0.32;
const BAND_MS = 2800;
const MAX_RINGS = 4;
const LIGHT = (() => { const v = [-0.55, 0.45, 0.7]; const l = Math.hypot(...v); return v.map((c) => c / l); })();
const SHADES = 10;

let landPromise = null;
function loadLand() {
  landPromise ||= fetch('/world-land-110m.json')
    .then((r) => (r.ok ? r.json() : Promise.reject(new Error('land'))))
    .then((topology) => landDots(feature(topology, topology.objects.land)))
    .catch((err) => { landPromise = null; throw err; });
  return landPromise;
}

const STARS = Array.from({ length: 110 }, (_, i) => {
  const r = (n) => { const x = Math.sin(i * 127.1 + n * 311.7) * 43758.5453; return x - Math.floor(x); };
  return { x: r(1), y: r(2), s: 0.4 + r(3) * 1.2, p: r(4) * Math.PI * 2 };
});

const CRATERS = [[-0.3, -0.25, 0.22], [0.25, 0.1, 0.16], [-0.05, 0.35, 0.12], [0.35, -0.35, 0.1]];

const easeInOut = (t) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2);

export default function EarthMoon({ laps, active, reduced, accent = '#02d87f' }) {
  const wrapRef = useRef(null);
  const canvasRef = useRef(null);
  const stateRef = useRef({ dots: null, start: null, visible: false, spin: 2.2, moon: 0.6 });

  useEffect(() => {
    const wrap = wrapRef.current;
    const canvas = canvasRef.current;
    const ctx = canvas.getContext('2d');
    const state = stateRef.current;
    let frame = 0;
    let last = 0;
    let size = { w: 0, h: 0, dpr: 1 };

    const resize = () => {
      const w = Math.min(680, wrap.clientWidth);
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      size = { w, h: Math.round(w * 0.66), dpr };
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(size.h * dpr);
      canvas.style.width = `${w}px`;
      canvas.style.height = `${size.h}px`;
      draw(performance.now());
    };

    function bandProgress(now) {
      if (reduced) return 1;
      if (!active || state.start == null) return 0;
      return easeInOut(Math.min(1, (now - state.start) / BAND_MS));
    }

    function draw(now) {
      const { w, h, dpr } = size;
      if (!w) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      const R = w * 0.24;
      const cx = w / 2;
      const cy = h / 2;
      const t = now / 1000;

      for (const star of STARS) {
        ctx.globalAlpha = reduced ? 0.5 : 0.3 + 0.35 * (1 + Math.sin(t * 1.3 + star.p)) / 2;
        ctx.fillStyle = '#fff';
        ctx.fillRect(star.x * w, star.y * h, star.s, star.s);
      }
      ctx.globalAlpha = 1;

      const D = R * 1.85;
      const flat = 0.24;
      const moonDepth = Math.sin(state.moon);
      const moon = { x: cx + D * Math.cos(state.moon), y: cy + D * flat * moonDepth, r: R * 0.2 * (1 + 0.12 * moonDepth) };
      const orbit = (from, to) => {
        ctx.beginPath();
        for (let a = from; a <= to + 1e-6; a += Math.PI / 60) {
          const x = cx + D * Math.cos(a);
          const y = cy + D * flat * Math.sin(a);
          if (a === from) ctx.moveTo(x, y); else ctx.lineTo(x, y);
        }
        ctx.strokeStyle = 'rgba(255,255,255,0.16)';
        ctx.lineWidth = 1;
        ctx.setLineDash([3, 6]);
        ctx.stroke();
        ctx.setLineDash([]);
      };
      orbit(Math.PI, Math.PI * 2);
      if (moonDepth < 0) drawMoon(moon);

      // Back halves first, so the globe hides them.
      const progress = bandProgress(now);
      const shownLaps = laps * progress;
      const rings = [];
      for (let k = 0; k < MAX_RINGS && k < Math.ceil(shownLaps); k++) {
        rings.push({ k, frac: Math.min(1, shownLaps - k) });
      }
      drawTrack(R, cx, cy, false);
      for (const ring of rings) drawRing(ring, R, cx, cy, false);

      const glow = ctx.createRadialGradient(cx, cy, R * 0.9, cx, cy, R * 1.45);
      glow.addColorStop(0, 'rgba(70,160,255,0.35)');
      glow.addColorStop(1, 'rgba(70,160,255,0)');
      ctx.fillStyle = glow;
      ctx.fillRect(0, 0, w, h);

      const ocean = ctx.createRadialGradient(cx - R * 0.45, cy - R * 0.4, R * 0.1, cx, cy, R);
      ocean.addColorStop(0, '#1c4f86');
      ocean.addColorStop(0.55, '#0b2547');
      ocean.addColorStop(1, '#030a16');
      ctx.fillStyle = ocean;
      ctx.beginPath();
      ctx.arc(cx, cy, R, 0, Math.PI * 2);
      ctx.fill();

      const dots = state.dots;
      if (dots) {
        const buckets = Array.from({ length: SHADES }, () => []);
        for (let i = 0; i < dots.length; i += 3) {
          const [sx, sy, depth] = orient(dots[i], dots[i + 1], dots[i + 2], state.spin, TILT, PITCH);
          if (depth <= 0.02) continue;
          const light = Math.max(0, sx * LIGHT[0] + sy * LIGHT[1] + depth * LIGHT[2]);
          buckets[Math.min(SHADES - 1, Math.floor(light * SHADES))].push(cx + sx * R, cy - sy * R);
        }
        const dot = Math.max(1.1, R * 0.013);
        ctx.fillStyle = accent;
        buckets.forEach((list, b) => {
          ctx.globalAlpha = 0.18 + 0.82 * (b / (SHADES - 1));
          for (let j = 0; j < list.length; j += 2) ctx.fillRect(list[j] - dot / 2, list[j + 1] - dot / 2, dot, dot);
        });
        ctx.globalAlpha = 1;
      }

      const night = ctx.createLinearGradient(cx - R * LIGHT[0] * 1.2, cy + R * LIGHT[1] * 1.2, cx + R, cy + R * 0.6);
      night.addColorStop(0, 'rgba(0,0,0,0)');
      night.addColorStop(0.55, 'rgba(0,0,0,0.05)');
      night.addColorStop(1, 'rgba(0,0,0,0.55)');
      ctx.fillStyle = night;
      ctx.beginPath();
      ctx.arc(cx, cy, R, 0, Math.PI * 2);
      ctx.fill();

      drawTrack(R, cx, cy, true);
      for (const ring of rings) drawRing(ring, R, cx, cy, true);
      orbit(0, Math.PI);
      if (moonDepth >= 0) drawMoon(moon);
    }

    function drawTrack(R, cx, cy, front) {
      ctx.strokeStyle = front ? 'rgba(255,255,255,0.22)' : 'rgba(255,255,255,0.1)';
      ctx.lineWidth = 1;
      ctx.setLineDash([2, 5]);
      ctx.beginPath();
      let drawing = false;
      for (let i = 0; i <= 180; i++) {
        const a = (i / 180) * Math.PI * 2;
        const p = orient(Math.sin(a) * 1.04, 0, Math.cos(a) * 1.04, 0, TILT, PITCH);
        if ((p[2] > 0) === front) {
          if (drawing) ctx.lineTo(cx + p[0] * R, cy - p[1] * R); else ctx.moveTo(cx + p[0] * R, cy - p[1] * R);
          drawing = true;
        } else {
          drawing = false;
        }
      }
      ctx.stroke();
      ctx.setLineDash([]);
    }

    function drawRing({ k, frac }, R, cx, cy, front) {
      const radius = 1.04 + k * 0.045;
      const steps = Math.max(2, Math.ceil(160 * frac));
      // Left of centre, so short distances cross the near side.
      const startLon = -state.spin - 0.75;
      ctx.lineCap = 'round';
      let prev = null;
      for (let i = 0; i <= steps; i++) {
        const a = startLon + (i / steps) * Math.PI * 2 * frac;
        const p = orient(Math.sin(a) * radius, 0, Math.cos(a) * radius, state.spin, TILT, PITCH);
        if (prev && (prev[2] + p[2] > 0) === front) {
          ctx.strokeStyle = front ? accent : 'rgba(255,255,255,0.22)';
          ctx.globalAlpha = front ? 0.95 - k * 0.15 : 0.8;
          ctx.lineWidth = front ? 2.6 : 1.4;
          ctx.beginPath();
          ctx.moveTo(cx + prev[0] * R, cy - prev[1] * R);
          ctx.lineTo(cx + p[0] * R, cy - p[1] * R);
          ctx.stroke();
        }
        prev = p;
      }
      if (front && frac < 1 && prev && prev[2] > 0) {
        ctx.globalAlpha = 1;
        ctx.fillStyle = '#fff';
        ctx.shadowColor = accent;
        ctx.shadowBlur = 14;
        ctx.beginPath();
        ctx.arc(cx + prev[0] * R, cy - prev[1] * R, 3.2, 0, Math.PI * 2);
        ctx.fill();
        ctx.shadowBlur = 0;
      }
      ctx.globalAlpha = 1;
    }

    function drawMoon({ x, y, r }) {
      const body = ctx.createRadialGradient(x - r * 0.45, y - r * 0.4, r * 0.1, x, y, r);
      body.addColorStop(0, '#f1f1ec');
      body.addColorStop(0.6, '#a9a9a3');
      body.addColorStop(1, '#3f3f3c');
      ctx.fillStyle = body;
      ctx.beginPath();
      ctx.arc(x, y, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = 'rgba(60,60,58,0.35)';
      for (const [dx, dy, cr] of CRATERS) {
        ctx.beginPath();
        ctx.arc(x + dx * r, y + dy * r, cr * r, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    const tick = (now) => {
      const dt = last ? Math.min(0.1, (now - last) / 1000) : 0;
      last = now;
      state.spin += dt * SPIN_SPEED;
      state.moon += dt * MOON_SPEED;
      draw(now);
      frame = state.visible && !document.hidden ? requestAnimationFrame(tick) : 0;
    };
    const run = () => {
      if (reduced || frame || !state.visible || document.hidden) return;
      last = 0;
      frame = requestAnimationFrame(tick);
    };

    const observer = new IntersectionObserver(([entry]) => {
      state.visible = entry.isIntersecting;
      if (state.visible) run();
    });
    observer.observe(canvas);
    const resizeObserver = new ResizeObserver(resize);
    resizeObserver.observe(wrap);
    document.addEventListener('visibilitychange', run);

    let cancelled = false;
    loadLand().then((dots) => {
      if (cancelled) return;
      state.dots = dots;
      draw(performance.now());
    }).catch(() => {});

    return () => {
      cancelled = true;
      cancelAnimationFrame(frame);
      observer.disconnect();
      resizeObserver.disconnect();
      document.removeEventListener('visibilitychange', run);
    };
  }, [laps, reduced, accent, active]);

  useEffect(() => {
    if (active && stateRef.current.start == null) stateRef.current.start = performance.now();
  }, [active]);

  return (
    <div ref={wrapRef} className="yir-earth-canvas">
      <canvas ref={canvasRef} aria-hidden="true" />
    </div>
  );
}
