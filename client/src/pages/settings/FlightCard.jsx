import { useEffect, useState } from 'react';
import { Plane } from 'lucide-react';
import { getFlightConfig, updateFlightConfig } from '../../api/settings';
import { BtnLabel, ResultNote, SettingsCard } from './parts';

const MASK = '•'.repeat(8);

export default function FlightCard() {
  const [loaded, setLoaded] = useState(false);
  const [apiKey, setApiKey] = useState('');
  // Whether the server holds a key, so it can be removed as well as replaced.
  const [keyStored, setKeyStored] = useState(false);
  const [saving, setSaving] = useState(false);
  const [result, setResult] = useState(null);

  useEffect(() => {
    getFlightConfig().then(config => {
      if (config.flightaware_api_key) setApiKey(config.flightaware_api_key);
      setKeyStored(Boolean(config.configured));
      setLoaded(true);
    }).catch(() => {});
  }, []);

  const handleSave = async () => {
    setSaving(true);
    setResult(null);
    const newKey = apiKey && !apiKey.startsWith('•') ? apiKey : null;
    try {
      await updateFlightConfig(newKey ? { apiKey: newKey } : {});
      setResult({ success: true, message: 'Flight settings saved' });
      if (newKey) {
        setApiKey(MASK);
        setKeyStored(true);
      }
    } catch (err) {
      setResult({ success: false, error: err.message });
    } finally {
      setSaving(false);
    }
  };

  const handleRemoveKey = async () => {
    setSaving(true);
    setResult(null);
    try {
      await updateFlightConfig({ apiKey: '' });
      setApiKey('');
      setKeyStored(false);
      setResult({ success: true, message: 'API key removed. Flight imports will use estimated routes.' });
    } catch (err) {
      setResult({ success: false, error: err.message });
    } finally {
      setSaving(false);
    }
  };

  return (
    <SettingsCard
      icon={Plane}
      id="flight-card"
      title="Flight import"
      description="FlightAware AeroAPI provides real flight tracks. Without a key, imported flights use estimated great-circle routes."
      status={loaded ? { label: keyStored ? 'Key saved' : 'Estimated routes', on: keyStored } : null}
    >
      <div className="settings-fields">
        <div className="settings-form-group">
          <label className="settings-field-label" htmlFor="flight-api-key">FlightAware API Key</label>
          <input
            id="flight-api-key"
            className="settings-input"
            type="password"
            value={apiKey}
            onChange={(e) => setApiKey(e.target.value)}
            placeholder="Enter your FlightAware AeroAPI key"
            onFocus={(e) => { if (e.target.value.startsWith('•')) e.target.value = ''; setApiKey(''); }}
          />
          <span className="settings-field-hint">
            Free personal tier available at flightaware.com/aeroapi — provides ~500 lookups/month with actual flight track data.
          </span>
        </div>
      </div>

      <ResultNote result={result} />

      <div className="settings-btn-row">
        <button className="settings-btn settings-btn-primary" onClick={handleSave} disabled={saving}>
          <BtnLabel loading={saving}>Save</BtnLabel>
        </button>
        {keyStored && (
          <button className="settings-btn settings-btn-secondary" onClick={handleRemoveKey} disabled={saving}>
            Remove API Key
          </button>
        )}
      </div>
    </SettingsCard>
  );
}
