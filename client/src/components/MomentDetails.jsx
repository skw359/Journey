import { useMemo } from 'react';
import { MapPin } from 'lucide-react';
import { useUnits } from '../context/UnitsContext';
import { formatClock, formatCompactDurationMs } from '../utils/formatters';
import { buildReadings, canReplay, photoReading } from '../utils/replay';
import RouteMiniMap from './RouteMiniMap';
import './MomentDetails.css';

function describeWhen(reading) {
  if (reading?.when === 'during') return `${formatCompactDurationMs(reading.sinceStartMs)} into the journey`;
  if (reading?.when === 'before') return 'Just before the journey';
  if (reading?.when === 'after') return 'Just after the journey';
  return null;
}

/** Where the journey had got to when a photo or video was taken. */
export default function MomentDetails({ route, item, onShowOnMap }) {
  const { convertDistance, convertElevation, convertSpeed, distanceUnit, elevationUnit, speedUnit } = useUnits();
  // The preview's 100 points would give a misleading speed.
  const readings = useMemo(
    () => (canReplay(route) && route.isFullResolution !== false ? buildReadings(route) : null),
    [route],
  );
  const reading = readings && photoReading(item, readings);
  const taken = item.takenAt ? new Date(item.takenAt) : null;
  const when = describeWhen(reading);

  const stats = [
    ['Distance in', convertDistance(reading?.miles), 1, distanceUnit],
    ['Speed', convertSpeed(reading?.speedMph), 0, speedUnit],
    ['Elevation', convertElevation(reading?.elevationM), 0, elevationUnit],
  ].filter(([, value]) => Number.isFinite(value));

  return (
    <div className="moment-details">
      {taken && (
        <div>
          <div className="moment-time">{formatClock(item.takenAt)}</div>
          <div className="moment-date">
            {taken.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' })}
          </div>
          {when && <div className="moment-when">{when}</div>}
        </div>
      )}
      {stats.length > 0 && (
        <dl className="moment-stats">
          {stats.map(([label, value, digits, unit]) => (
            <div key={label}>
              <dt>{label}</dt>
              <dd>{value.toFixed(digits)} <span>{unit}</span></dd>
            </div>
          ))}
        </dl>
      )}
      {item.location ? (
        <div className="moment-place">
          {canReplay(route) && <RouteMiniMap coordinates={route.coordinates} location={item.location} />}
          {onShowOnMap && (
            <button type="button" className="moment-show" onClick={() => onShowOnMap(item.id)}>
              <MapPin size={15} /> Show on map
            </button>
          )}
          {item.location.source === 'route' && <p className="moment-note">Placed on the route by the time it was taken.</p>}
        </div>
      ) : (
        <p className="moment-note">
          {taken ? 'Taken outside this journey, with no location saved.' : 'No time or location was saved with this.'}
        </p>
      )}
    </div>
  );
}
