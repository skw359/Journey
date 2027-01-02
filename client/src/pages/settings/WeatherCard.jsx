import { useEffect, useRef, useState } from 'react';
import { CloudSun } from 'lucide-react';
import { WEATHER_SOUNDING_STORAGE_KEY, getWeatherConfig, updateWeatherConfig } from '../../api/settings';
import { BtnLabel, ResultNote, SettingsCard, ToggleRow } from './parts';

const MASK = '•'.repeat(8);
const PROVIDER_NAMES = { 'open-meteo': 'Open-Meteo', openweather: 'OpenWeather', custom: 'Custom' };

export default function WeatherCard() {
  const [loaded, setLoaded] = useState(false);
  const [saved, setSaved] = useState({ enabled: true, provider: 'open-meteo' });
  const [enabled, setEnabled] = useState(true);
  const [provider, setProvider] = useState('open-meteo');
  const [apiKey, setApiKey] = useState('');
  const [keyStored, setKeyStored] = useState(false);
  const [customUrl, setCustomUrl] = useState('');
  const [soundingEnabled, setSoundingEnabled] = useState(
    () => localStorage.getItem(WEATHER_SOUNDING_STORAGE_KEY) !== 'false'
  );
  const [soundingSaving, setSoundingSaving] = useState(false);
  const [soundingError, setSoundingError] = useState('');
  const [saving, setSaving] = useState(false);
  const [result, setResult] = useState(null);
  const soundingTouchedRef = useRef(false);

  useEffect(() => {
    getWeatherConfig().then(config => {
      const nextEnabled = config.weather_enabled !== 'false';
      const nextProvider = config.weather_provider || 'open-meteo';
      setEnabled(nextEnabled);
      setProvider(nextProvider);
      setSaved({ enabled: nextEnabled, provider: nextProvider });
      if (config.weather_custom_url) setCustomUrl(config.weather_custom_url);
      if (config.weather_api_key) setApiKey(config.weather_api_key);
      setKeyStored(Boolean(config.weather_api_key));
      const nextSounding = config.weather_sounding_enabled !== 'false';
      if (!soundingTouchedRef.current) {
        setSoundingEnabled(nextSounding);
        localStorage.setItem(WEATHER_SOUNDING_STORAGE_KEY, String(nextSounding));
      }
      setLoaded(true);
    }).catch(() => {});
  }, []);

  const handleSoundingToggle = async (event) => {
    const nextValue = event.target.checked;
    const previousValue = soundingEnabled;
    soundingTouchedRef.current = true;
    setSoundingEnabled(nextValue);
    setSoundingSaving(true);
    setSoundingError('');
    localStorage.setItem(WEATHER_SOUNDING_STORAGE_KEY, String(nextValue));
    try {
      await updateWeatherConfig({ soundingEnabled: nextValue });
      setResult(null);
    } catch (err) {
      setSoundingEnabled(previousValue);
      setSoundingError(err.message || 'Failed to save atmospheric sounding setting');
      localStorage.setItem(WEATHER_SOUNDING_STORAGE_KEY, String(previousValue));
    } finally {
      setSoundingSaving(false);
    }
  };

  const handleSave = async () => {
    setSaving(true);
    setResult(null);
    const newKey = apiKey && !apiKey.startsWith('•') ? apiKey : null;
    try {
      const payload = { enabled, provider, soundingEnabled };
      if (newKey) payload.apiKey = newKey;
      if (provider === 'custom') payload.customUrl = customUrl;
      await updateWeatherConfig(payload);
      localStorage.setItem(WEATHER_SOUNDING_STORAGE_KEY, String(soundingEnabled));
      setSaved({ enabled, provider });
      setResult({ success: true, message: 'Weather settings saved' });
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

  // An empty field means "leave the key alone", so removing one is its own action.
  const handleRemoveKey = async () => {
    setSaving(true);
    setResult(null);
    try {
      await updateWeatherConfig({ apiKey: '' });
      setApiKey('');
      setKeyStored(false);
      setResult({ success: true, message: 'API key removed' });
    } catch (err) {
      setResult({ success: false, error: err.message });
    } finally {
      setSaving(false);
    }
  };

  const needsKey = provider === 'openweather' && !apiKey;
  const needsUrl = provider === 'custom' && !customUrl;

  return (
    <SettingsCard
      icon={CloudSun}
      id="weather-card"
      title="Weather"
      description="Weather is looked up for the city a journey starts in, never its exact starting point."
      status={loaded ? { label: saved.enabled ? PROVIDER_NAMES[saved.provider] || 'On' : 'Off', on: saved.enabled } : null}
    >
      <ToggleRow
        id="weather-toggle"
        title="Enable weather data"
        detail="Fetch weather conditions when new journeys are uploaded."
        checked={enabled}
        onChange={(e) => setEnabled(e.target.checked)}
      />

      <ToggleRow
        id="weather-sounding-toggle"
        title="Show atmospheric sounding on click"
        detail={`${soundingEnabled
          ? 'Clicking the weather badge opens the atmospheric sounding chart and details.'
          : 'Clicking the weather badge stays on the basic weather summary only.'} Saves right away.${soundingSaving ? ' Saving...' : ''}`}
        checked={soundingEnabled}
        onChange={handleSoundingToggle}
        disabled={soundingSaving}
      />
      {soundingError && <div className="settings-inline-error">{soundingError}</div>}

      {enabled && (
        <div className="settings-fields">
          <div className="settings-form-group">
            <label className="settings-field-label" htmlFor="weather-provider">Provider</label>
            <select
              id="weather-provider"
              className="settings-input"
              value={provider}
              onChange={(e) => { setProvider(e.target.value); setApiKey(''); }}
            >
              <option value="open-meteo">Open-Meteo (free, no API key)</option>
              <option value="openweather">OpenWeather (requires API key)</option>
              <option value="custom">Custom URL</option>
            </select>
            <span className="settings-field-hint">
              {provider === 'open-meteo' && 'Uses historical weather data for the start city at the exact time of the journey. Free with no API key required.'}
              {provider === 'openweather' && 'Uses current weather at the journey location. Requires a free API key from openweathermap.org.'}
              {provider === 'custom' && 'Use your own weather API endpoint. The response must return JSON with weather data.'}
            </span>
          </div>

          {(provider === 'openweather' || provider === 'custom') && (
            <div className="settings-form-group">
              <label className="settings-field-label" htmlFor="weather-api-key">API Key</label>
              <input
                id="weather-api-key"
                className="settings-input"
                type="password"
                value={apiKey}
                onChange={(e) => setApiKey(e.target.value)}
                placeholder={provider === 'custom' ? 'Optional — used with {api_key} placeholder' : 'Enter your OpenWeather API key'}
                onFocus={(e) => { if (e.target.value.startsWith('•')) e.target.value = ''; setApiKey(''); }}
              />
            </div>
          )}

          {provider === 'custom' && (
            <div className="settings-form-group">
              <label className="settings-field-label" htmlFor="weather-custom-url">Endpoint URL</label>
              <input
                id="weather-custom-url"
                className="settings-input"
                type="text"
                value={customUrl}
                onChange={(e) => setCustomUrl(e.target.value)}
                placeholder="https://api.example.com/weather?lat={lat}&lon={lon}&date={date}"
              />
              <span className="settings-field-hint">
                {'Available placeholders: {lat}, {lon} (the start city\'s center), {city}, {date} (YYYY-MM-DD), {timestamp} (ISO 8601), {api_key}. Must be an http(s) URL. Response JSON should include: temp, humidity, wind_speed, description, and optionally feels_like, condition, icon/weather_code.'}
              </span>
            </div>
          )}
        </div>
      )}

      <ResultNote result={result} />

      <div className="settings-btn-row">
        <button
          className="settings-btn settings-btn-primary"
          onClick={handleSave}
          disabled={saving || (enabled && (needsKey || needsUrl))}
        >
          <BtnLabel loading={saving}>Save</BtnLabel>
        </button>
        {enabled && keyStored && provider !== 'open-meteo' && (
          <button className="settings-btn settings-btn-secondary" onClick={handleRemoveKey} disabled={saving}>
            Remove API Key
          </button>
        )}
      </div>
    </SettingsCard>
  );
}
