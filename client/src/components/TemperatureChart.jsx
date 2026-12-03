import { useMemo } from 'react';
import { Scatter } from 'react-chartjs-2';
import { Chart as ChartJS, LinearScale, PointElement, LineElement, LineController, Tooltip } from 'chart.js';
import zoomPlugin from 'chartjs-plugin-zoom';
import { DAY_MS } from '../hooks/useTemperatureSeries';

ChartJS.register(LinearScale, PointElement, LineElement, LineController, Tooltip, zoomPlugin);

const INK = {
  dark: { text: '#a1a1aa', grid: '#222222', line: '#f4f4f5', trend: '#02d87f', freeze: '#52525b' },
  light: { text: '#52525b', grid: '#e4e4e7', line: '#18181b', trend: '#059669', freeze: '#a1a1aa' },
};

function formatDay(ms) {
  return new Date(ms).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
}

// Month-start ticks, every 1/2/3/6/12 months so at most `maxTicks` fit.
function monthTicks(min, max, maxTicks) {
  const start = new Date(min);
  const months = (new Date(max).getFullYear() - start.getFullYear()) * 12 + new Date(max).getMonth() - start.getMonth();
  const step = [1, 2, 3, 6, 12].find(s => months / s <= maxTicks) ?? 12;
  const ticks = [];
  const d = new Date(start.getFullYear(), start.getMonth() + 1, 1);
  for (; d.getTime() <= max; d.setMonth(d.getMonth() + 1)) {
    if (d.getMonth() % step === 0) ticks.push({ value: d.getTime() });
  }
  return ticks;
}

const freezingLine = {
  id: 'freezingLine',
  beforeDatasetsDraw(chart, _args, opts) {
    const { ctx, chartArea, scales: { y } } = chart;
    if (opts.value == null || opts.value < y.min || opts.value > y.max) return;
    const py = Math.round(y.getPixelForValue(opts.value)) + 0.5;
    ctx.save();
    ctx.strokeStyle = opts.color;
    ctx.setLineDash([4, 4]);
    ctx.beginPath();
    ctx.moveTo(chartArea.left, py);
    ctx.lineTo(chartArea.right, py);
    ctx.stroke();
    ctx.fillStyle = opts.textColor;
    ctx.font = '10px Montserrat, sans-serif';
    ctx.textAlign = 'right';
    ctx.textBaseline = 'bottom';
    ctx.fillText('Freezing', chartArea.right - 4, py - 3);
    ctx.restore();
  },
};

export default function TemperatureChart({ series, expanded = false, chartRef }) {
  const { data, options } = useMemo(() => {
    const ink = INK[series.theme === 'light' ? 'light' : 'dark'];
    const fmt = (v) => `${Math.round(v)}${series.unit}`;
    // The expanded view opens on the same range; panning reaches the rest.
    const xMin = series.inlineMin;
    const fontSize = expanded ? 12 : 11;

    const data = {
      datasets: [
        {
          label: 'Journeys',
          data: series.journeys,
          pointRadius: expanded ? 2.5 : 2,
          pointHoverRadius: 5,
          pointBackgroundColor: series.pointColors,
          pointBorderWidth: 0,
          pointHoverBorderWidth: 2,
          pointHoverBorderColor: ink.line,
          order: 2,
        },
        {
          // A line dataset: scatter's own showLine skips the curve's control points.
          type: 'line',
          label: 'Weekly average',
          data: series.weekly,
          spanGaps: false,
          borderColor: ink.trend,
          borderWidth: 2.5,
          // Smooth without overshooting the weekly values.
          cubicInterpolationMode: 'monotone',
          pointRadius: 0,
          pointHoverRadius: 4,
          pointHoverBackgroundColor: ink.trend,
          order: 1,
        },
      ],
    };

    const options = {
      responsive: true,
      maintainAspectRatio: false,
      animation: false,
      layout: { padding: { top: 8, right: 8 } },
      interaction: { mode: 'nearest', intersect: false },
      plugins: {
        legend: { display: false },
        freezingLine: { value: series.freezing, color: ink.freeze, textColor: ink.text },
        tooltip: {
          displayColors: false,
          callbacks: {
            title: ([item]) => (item.datasetIndex === 0
              ? item.raw.name
              : `Week of ${formatDay(item.raw.weekStart)}`),
            label: (item) => {
              if (item.datasetIndex === 1) {
                return `Average ${fmt(item.raw.y)} over ${item.raw.count} journey${item.raw.count === 1 ? '' : 's'}`;
              }
              const feels = item.raw.feelsLike != null && Math.round(item.raw.feelsLike) !== Math.round(item.raw.y)
                ? ` (feels like ${fmt(item.raw.feelsLike)})`
                : '';
              return `${formatDay(item.raw.x)} · ${fmt(item.raw.y)}${feels}`;
            },
          },
        },
        // The inline chart sits in a scrolling page, so it doesn't zoom.
        zoom: expanded ? {
          limits: { x: { min: series.fullMin, max: series.fullMax, minRange: 14 * DAY_MS } },
          pan: { enabled: true, mode: 'x', threshold: 2 },
          zoom: {
            wheel: { enabled: true, speed: 0.1 },
            pinch: { enabled: true },
            drag: {
              enabled: true,
              backgroundColor: 'rgba(2, 216, 127, 0.15)',
              borderColor: 'rgba(2, 216, 127, 0.5)',
              borderWidth: 1,
              modifierKey: 'shift',
            },
            mode: 'x',
          },
        } : false,
      },
      scales: {
        x: {
          type: 'linear',
          min: xMin,
          max: series.fullMax,
          afterBuildTicks: (scale) => { scale.ticks = monthTicks(scale.min, scale.max, expanded ? 14 : 8); },
          ticks: {
            color: ink.text,
            font: { size: fontSize },
            maxRotation: 0,
            autoSkip: false,
            callback: (value, index) => {
              const d = new Date(value);
              const month = d.toLocaleDateString(undefined, { month: 'short' });
              return d.getMonth() === 0 || index === 0 ? [month, String(d.getFullYear())] : month;
            },
          },
          grid: { color: ink.grid },
          border: { display: false },
        },
        y: {
          min: series.yMin,
          max: series.yMax,
          ticks: {
            stepSize: series.yStep,
            color: ink.text,
            font: { size: fontSize },
            callback: (value) => `${value}°`,
          },
          grid: { color: ink.grid },
          border: { display: false },
        },
      },
    };

    return { data, options };
  }, [series, expanded]);

  return <Scatter ref={chartRef} data={data} options={options} plugins={[freezingLine]} />;
}

export function TemperatureLegend({ series }) {
  return (
    <div className="funstats-temp-legend">
      <span className="funstats-temp-legend-item">
        <span className="funstats-temp-legend-line" />
        Weekly average
      </span>
      <span className="funstats-temp-legend-item funstats-temp-legend-bands">
        Journeys:
        {series.bandLabels.map((label, i) => (
          <span key={label} className="funstats-temp-legend-band">
            <span className="funstats-temp-legend-dot" style={{ background: series.bandColors[i] }} />
            {label}
          </span>
        ))}
      </span>
    </div>
  );
}
