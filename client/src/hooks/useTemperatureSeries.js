import { useMemo } from 'react';
import { useTheme } from '../context/ThemeContext';
import { useUnits } from '../context/UnitsContext';

export const DAY_MS = 86400000;
// A gap this long starts the inline view after it, so one old journey
// doesn't squash the rest of the history.
const INLINE_GAP_DAYS = 90;

// Cold-to-hot bands in °F, blue <-> gray <-> red.
const BANDS = [
  { upTo: 32, dark: '#2f7fe0', light: '#1a5fc2' },
  { upTo: 50, dark: '#a3c8f2', light: '#5f9be6' },
  { upTo: 70, dark: '#8f8f8f', light: '#6b6b6b' },
  { upTo: 85, dark: '#f5b3aa', light: '#ea7a6e' },
  { upTo: Infinity, dark: '#e5484d', light: '#c4282f' },
];

function bandColor(tempF, theme) {
  return BANDS.find(b => tempF <= b.upTo)[theme === 'light' ? 'light' : 'dark'];
}

function dayMs(dateStr) {
  return new Date(`${dateStr}T12:00:00`).getTime();
}

export function useTemperatureSeries(timeline) {
  const { theme } = useTheme();
  const { temperatureUnit } = useUnits();

  return useMemo(() => {
    if (!timeline.length) return null;
    const metric = temperatureUnit === '°C';
    const toUnit = (f) => (metric ? ((f - 32) * 5) / 9 : f);

    const journeys = timeline.map(t => ({
      x: dayMs(t.date),
      y: toUnit(t.temp),
      name: t.name,
      feelsLike: t.feelsLike != null ? toUnit(t.feelsLike) : null,
    }));

    // Weekly averages, Monday-based, plotted mid-week.
    const weeks = new Map();
    for (const t of timeline) {
      const d = new Date(`${t.date}T12:00:00`);
      d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
      const key = d.getTime();
      const w = weeks.get(key) ?? { sum: 0, count: 0 };
      w.sum += t.temp;
      w.count++;
      weeks.set(key, w);
    }
    const weekly = [];
    let prevX = null;
    for (const [start, w] of [...weeks].sort((a, b) => a[0] - b[0])) {
      const x = start + 3.5 * DAY_MS;
      // Break the line across stretches with no journeys.
      if (prevX != null && x - prevX > 21 * DAY_MS) weekly.push({ x: (x + prevX) / 2, y: null });
      weekly.push({ x, y: toUnit(w.sum / w.count), weekStart: start, count: w.count });
      prevX = x;
    }

    let inlineStart = 0;
    for (let i = 1; i < journeys.length; i++) {
      if (journeys[i].x - journeys[i - 1].x > INLINE_GAP_DAYS * DAY_MS) inlineStart = i;
    }

    const temps = journeys.map(j => j.y);
    const step = metric ? 10 : 20;
    return {
      theme,
      unit: temperatureUnit,
      journeys,
      weekly,
      pointColors: timeline.map(t => bandColor(t.temp, theme)),
      bandColors: BANDS.map(b => b[theme === 'light' ? 'light' : 'dark']),
      bandLabels: BANDS.map((b, i) => {
        const lo = i > 0 ? Math.round(toUnit(BANDS[i - 1].upTo)) : null;
        const hi = Number.isFinite(b.upTo) ? Math.round(toUnit(b.upTo)) : null;
        if (lo == null) return `Below ${hi}°`;
        if (hi == null) return `${lo}°+`;
        return `${lo}–${hi}°`;
      }),
      freezing: toUnit(32),
      yMin: Math.floor(Math.min(...temps) / step) * step,
      yMax: Math.ceil(Math.max(...temps) / step) * step,
      yStep: step,
      fullMin: journeys[0].x - 7 * DAY_MS,
      fullMax: journeys.at(-1).x + 7 * DAY_MS,
      inlineMin: journeys[inlineStart].x - 7 * DAY_MS,
      hiddenCount: inlineStart,
      hiddenUntil: inlineStart > 0 ? timeline[inlineStart - 1].date.slice(0, 7) : null,
    };
  }, [timeline, theme, temperatureUnit]);
}
