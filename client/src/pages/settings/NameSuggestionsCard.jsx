import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { Check, ChevronDown, Tags, X } from 'lucide-react';
import { applyNameSuggestions, fetchNameSuggestions } from '../../api/journeys';
import { useUnits } from '../../context/UnitsContext';
import { formatJourneyDateTime } from '../../utils/formatters';
import { BtnLabel, SettingsCard } from './parts';

function groupByName(suggestions) {
  const groups = new Map();
  for (const s of suggestions) {
    if (!groups.has(s.name)) groups.set(s.name, []);
    groups.get(s.name).push(s);
  }
  return [...groups].map(([name, items]) => ({ name, items })).sort((a, b) => b.items.length - a.items.length);
}

export default function NameSuggestionsCard() {
  const { convertDistance, distanceUnit } = useUnits();
  const [suggestions, setSuggestions] = useState(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(null); // the group name or journey id being saved
  const [open, setOpen] = useState(() => new Set());
  const [done, setDone] = useState(null);

  const load = useCallback(() => fetchNameSuggestions()
    .then(list => { setSuggestions(list); setError(''); })
    .catch(err => setError(err.message)), []);

  useEffect(() => { load(); }, [load]);

  const groups = useMemo(() => groupByName(suggestions || []), [suggestions]);

  // A turned-down name can withdraw other suggestions nearby, so reload afterwards.
  const apply = async (key, { accept = [], dismiss = [] }) => {
    setBusy(key);
    setError('');
    try {
      const pick = ({ id, name }) => ({ id, name });
      const result = await applyNameSuggestions({ accept: accept.map(pick), dismiss: dismiss.map(pick) });
      const handled = new Set([...accept, ...dismiss].map(s => s.id));
      setSuggestions(prev => prev.filter(s => !handled.has(s.id)));
      setDone(result);
      await load();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(null);
    }
  };

  const toggle = (name) => setOpen(prev => {
    const next = new Set(prev);
    if (next.has(name)) next.delete(name); else next.add(name);
    return next;
  });

  const total = suggestions?.length || 0;

  return (
    <SettingsCard
      icon={Tags}
      id="name-suggestions-card"
      title="Name older journeys"
      description="Suggestions for journeys that still have their dated name, based on journeys you've named yourself."
      status={suggestions ? { label: total ? `${total} suggested` : 'None', on: total > 0 } : null}
    >
      {!suggestions && !error && (
        <div className="settings-row naming-status">
          <span className="settings-btn-spinner" role="status" aria-label="Loading" />
          <span className="settings-item-detail">Looking through your journeys…</span>
        </div>
      )}

      {suggestions && total === 0 && (
        <div className="settings-row">
          <span className="settings-item-detail">
            No suggestions right now. Name a few journeys you make often (at least two of each), then check back.
          </span>
        </div>
      )}

      {done && (done.named > 0 || done.dismissed > 0) && (
        <div className="settings-connection-status success" role="status">
          {[
            done.named > 0 && `Named ${done.named} ${done.named === 1 ? 'journey' : 'journeys'}.`,
            done.dismissed > 0 && `Turned down ${done.dismissed}; Journey won't suggest that name there again.`,
          ].filter(Boolean).join(' ')}
        </div>
      )}

      {groups.map(({ name, items }) => {
        const expanded = open.has(name);
        return (
          <div key={name} className="naming-group">
            <div className="settings-row">
              <button
                type="button"
                className="naming-group-toggle"
                onClick={() => toggle(name)}
                aria-expanded={expanded}
              >
                <ChevronDown size={16} className={`naming-chevron${expanded ? ' open' : ''}`} aria-hidden="true" />
                <span className="settings-item-copy">
                  <span className="settings-item-title">{name}</span>
                  <span className="settings-item-detail">
                    {items.length} {items.length === 1 ? 'journey' : 'journeys'}
                  </span>
                </span>
              </button>
              <div className="settings-btn-row settings-btn-row-inline">
                <button
                  type="button"
                  className="settings-btn settings-btn-secondary"
                  onClick={() => apply(name, { dismiss: items })}
                  disabled={busy !== null}
                  title={`These aren't "${name}"`}
                >
                  Not these
                </button>
                <button
                  type="button"
                  className="settings-btn settings-btn-primary"
                  onClick={() => apply(name, { accept: items })}
                  disabled={busy !== null}
                >
                  <BtnLabel loading={busy === name}>{items.length === 1 ? 'Name it' : 'Name all'}</BtnLabel>
                </button>
              </div>
            </div>

            {expanded && (
              <ul className="naming-list">
                {items.map(item => (
                  <li key={item.id} className="naming-item">
                    <Link to={`/journeys?routeId=${encodeURIComponent(item.id)}`} className="naming-item-link">
                      <span>{formatJourneyDateTime(item.startTime) || item.date}</span>
                      {item.distance != null && (
                        <span className="naming-item-meta">
                          {convertDistance(Number(item.distance)).toFixed(1)} {distanceUnit}
                        </span>
                      )}
                    </Link>
                    <button
                      type="button"
                      className="naming-icon-btn"
                      onClick={() => apply(item.id, { dismiss: [item] })}
                      disabled={busy !== null}
                      title={`Not "${name}"`}
                      aria-label={`Not ${name}`}
                    >
                      <X size={16} />
                    </button>
                    <button
                      type="button"
                      className="naming-icon-btn accept"
                      onClick={() => apply(item.id, { accept: [item] })}
                      disabled={busy !== null}
                      title={`Name it "${name}"`}
                      aria-label={`Name it ${name}`}
                    >
                      {busy === item.id ? <span className="settings-btn-spinner" /> : <Check size={16} />}
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        );
      })}

      {error && <div className="settings-inline-error">{error}</div>}
    </SettingsCard>
  );
}
