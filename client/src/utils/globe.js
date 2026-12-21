export function fibonacciSphere(n) {
  const points = new Float32Array(n * 3);
  const golden = Math.PI * (3 - Math.sqrt(5));
  for (let i = 0; i < n; i++) {
    const y = 1 - (2 * (i + 0.5)) / n;
    const r = Math.sqrt(1 - y * y);
    const theta = golden * i;
    points[i * 3] = Math.cos(theta) * r;
    points[i * 3 + 1] = y;
    points[i * 3 + 2] = Math.sin(theta) * r;
  }
  return points;
}

// lon 0 faces +z.
export function toLatLon(x, y, z) {
  return [Math.asin(Math.max(-1, Math.min(1, y))) * 180 / Math.PI, Math.atan2(x, z) * 180 / Math.PI];
}

// Returns screen [x, y, depth]; depth > 0 faces the viewer.
export function orient(x, y, z, spin, tilt, pitch = 0) {
  const cs = Math.cos(spin);
  const sn = Math.sin(spin);
  const x1 = x * cs + z * sn;
  const z1 = -x * sn + z * cs;
  const cp = Math.cos(pitch);
  const sp = Math.sin(pitch);
  const y2 = y * cp - z1 * sp;
  const z2 = y * sp + z1 * cp;
  const ct = Math.cos(tilt);
  const st = Math.sin(tilt);
  return [x1 * ct - y2 * st, x1 * st + y2 * ct, z2];
}

// One canvas fill instead of a point-in-polygon test per point.
export function landDots(land, count = 18000) {
  const W = 1024;
  const H = 512;
  const canvas = document.createElement('canvas');
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  const px = (lon) => ((lon + 180) / 360) * W;
  const py = (lat) => ((90 - lat) / 180) * H;
  ctx.fillStyle = '#fff';
  ctx.beginPath();
  for (const polygon of polygonsOf(land)) {
    for (const ring of polygon) {
      // Antimeridian rings are unwrapped and repeated a world either side; pole rings are closed.
      const lons = unwrap(ring.map(([lon]) => lon));
      const span = lons[lons.length - 1] - lons[0];
      const pole = ring[0][1] < 0 ? -90 : 90;
      for (const shift of [-360, 0, 360]) {
        ring.forEach(([, lat], i) => {
          const x = px(lons[i] + shift);
          if (i === 0) ctx.moveTo(x, py(lat)); else ctx.lineTo(x, py(lat));
        });
        if (Math.abs(span) > 180) {
          ctx.lineTo(px(lons[lons.length - 1] + shift), py(pole));
          ctx.lineTo(px(lons[0] + shift), py(pole));
        }
        ctx.closePath();
      }
    }
  }
  ctx.fill('evenodd');
  const pixels = ctx.getImageData(0, 0, W, H).data;

  const lattice = fibonacciSphere(count);
  const kept = [];
  for (let i = 0; i < count; i++) {
    const x = lattice[i * 3];
    const y = lattice[i * 3 + 1];
    const z = lattice[i * 3 + 2];
    const [lat, lon] = toLatLon(x, y, z);
    const cx = Math.min(W - 1, Math.floor(px(lon)));
    const cy = Math.min(H - 1, Math.floor(py(lat)));
    if (pixels[(cy * W + cx) * 4 + 3] > 127) kept.push(x, y, z);
  }
  return new Float32Array(kept);
}

export function unwrap(lons) {
  const out = [lons[0]];
  for (let i = 1; i < lons.length; i++) {
    let lon = lons[i];
    const prev = out[i - 1];
    while (lon - prev > 180) lon -= 360;
    while (lon - prev < -180) lon += 360;
    out.push(lon);
  }
  return out;
}

function polygonsOf(geo) {
  if (geo.type === 'FeatureCollection') return geo.features.flatMap((f) => polygonsOf(f.geometry));
  if (geo.type === 'Feature') return polygonsOf(geo.geometry);
  if (geo.type === 'Polygon') return [geo.coordinates];
  if (geo.type === 'MultiPolygon') return geo.coordinates;
  return [];
}
