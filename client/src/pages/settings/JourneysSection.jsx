import { useEffect, useState } from 'react';
import { Sparkles } from 'lucide-react';
import { getNamingSettings, updateNamingSettings } from '../../api/settings';
import { SettingsCard, ToggleRow } from './parts';
import NameSuggestionsCard from './NameSuggestionsCard';
import SharedLinksCard from './SharedLinksCard';

export default function JourneysSection() {
  const [enabled, setEnabled] = useState(true);
  const [loaded, setLoaded] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    getNamingSettings()
      .then(({ predictiveNaming }) => { setEnabled(predictiveNaming); setLoaded(true); })
      .catch(err => setError(err.message));
  }, []);

  const handleToggle = async (event) => {
    const next = event.target.checked;
    setEnabled(next);
    setSaving(true);
    setError('');
    try {
      await updateNamingSettings(next);
    } catch (err) {
      setEnabled(!next);
      setError(err.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <>
      <SettingsCard
        icon={Sparkles}
        id="predictive-naming-card"
        title="Predictive naming"
        description="Saved to your account."
        status={loaded ? { label: enabled ? 'On' : 'Off', on: enabled } : null}
      >
        <ToggleRow
          id="predictive-naming-toggle"
          title="Name journeys automatically"
          detail={enabled
            ? 'A new journey takes the name you gave similar ones, once you have named at least two, and older journeys get suggestions below. When Journey isn\'t sure, it keeps the dated name. Renaming a journey teaches it for next time.'
            : 'Journeys keep their dated name until you rename them, and older journeys get no suggestions.'}
          checked={enabled}
          onChange={handleToggle}
          disabled={!loaded || saving}
        />
        {error && <div className="settings-inline-error">{error}</div>}
      </SettingsCard>
      {loaded && enabled && <NameSuggestionsCard />}
      <SharedLinksCard />
    </>
  );
}
