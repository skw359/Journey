import { useEffect, useState } from 'react';
import { Sparkles } from 'lucide-react';
import { useAuth } from '../../context/AuthContext';
import { getMarcoConfig, updateMarcoConfig, testMarcoConnection } from '../../api/ask';
import { BtnLabel, ResultNote, SettingsCard, ToggleRow } from './parts';

export default function MarcoCard() {
  const { marcoEnabled: savedEnabled, setMarcoEnabled: setSavedEnabled } = useAuth();
  const [loaded, setLoaded] = useState(false);
  const [enabled, setEnabled] = useState(false);
  const [url, setUrl] = useState('');
  const [model, setModel] = useState('');
  const [defaultModel, setDefaultModel] = useState('gemma4:e4b');
  const [timeoutS, setTimeoutS] = useState('');
  const [timeoutMeta, setTimeoutMeta] = useState({ def: 120, min: 10, max: 600 });
  const [testing, setTesting] = useState(false);
  const [saving, setSaving] = useState(false);
  const [result, setResult] = useState(null);

  useEffect(() => {
    getMarcoConfig().then(config => {
      setEnabled(Boolean(config.enabled));
      if (config.url) setUrl(config.url);
      if (config.model) setModel(config.model);
      if (config.defaultModel) setDefaultModel(config.defaultModel);
      if (config.timeoutS != null) setTimeoutS(String(config.timeoutS));
      setTimeoutMeta(prev => ({
        def: config.defaultTimeoutS ?? prev.def,
        min: config.minTimeoutS ?? prev.min,
        max: config.maxTimeoutS ?? prev.max,
      }));
      setLoaded(true);
    }).catch(() => {});
  }, []);

  const handleTest = async () => {
    setTesting(true);
    setResult(null);
    try {
      const res = await testMarcoConnection({ url, model: model || defaultModel });
      setResult(res.success
        ? { success: true, message: res.message }
        : { success: false, error: res.message || res.error || 'Connection test failed' });
    } catch {
      setResult({ success: false, error: 'Connection test failed' });
    } finally {
      setTesting(false);
    }
  };

  const handleSave = async () => {
    setSaving(true);
    setResult(null);
    try {
      const saved = await updateMarcoConfig({ enabled, url, model: model || defaultModel, timeoutS });
      setUrl(saved.url || '');
      setModel(saved.model || '');
      if (saved.timeoutS != null) setTimeoutS(String(saved.timeoutS));
      setSavedEnabled(Boolean(saved.enabled));
      setResult({
        success: true,
        message: saved.enabled
          ? 'Journey AI is on — ask Marco anything from the Marco tab'
          : 'Journey AI settings saved (currently off)',
      });
    } catch (err) {
      setResult({ success: false, error: err.message });
    } finally {
      setSaving(false);
    }
  };

  return (
    <SettingsCard
      icon={Sparkles}
      id="marco-card"
      title="Journey AI"
      description="Ask Marco natural-language questions about your travels, answered from your own journey data by a local LLM on your Ollama server. Nothing leaves your network."
      status={loaded ? { label: savedEnabled ? 'On' : 'Off', on: savedEnabled } : null}
    >
      <ToggleRow
        id="marco-toggle"
        title="Enable Journey AI"
        detail={enabled
          ? 'Marco is available in the navigation bar.'
          : 'Adds a Marco tab where you can ask about distances, speeds, and places.'}
        checked={enabled}
        onChange={(e) => setEnabled(e.target.checked)}
      />

      {enabled && (
        <div className="settings-fields">
          <div className="settings-form-group">
            <label className="settings-field-label" htmlFor="marco-url">Ollama URL</label>
            <input
              id="marco-url"
              className="settings-input"
              type="text"
              value={url}
              onChange={(e) => setUrl(e.target.value)}
              placeholder="http://192.168.1.50:11434"
            />
            <span className="settings-field-hint">
              The address of the machine running Ollama. The Journey server talks to it directly,
              so use an address reachable from the server, not from your browser.
            </span>
          </div>

          <div className="settings-form-row">
            <div className="settings-form-group">
              <label className="settings-field-label" htmlFor="marco-model">Model</label>
              <input
                id="marco-model"
                className="settings-input"
                type="text"
                value={model}
                onChange={(e) => setModel(e.target.value)}
                placeholder={defaultModel}
              />
            </div>
            <div className="settings-form-group">
              <label className="settings-field-label" htmlFor="marco-timeout">Response timeout (seconds)</label>
              <input
                id="marco-timeout"
                className="settings-input"
                type="number"
                min={timeoutMeta.min}
                max={timeoutMeta.max}
                step="1"
                value={timeoutS}
                onChange={(e) => setTimeoutS(e.target.value)}
                placeholder={String(timeoutMeta.def)}
              />
            </div>
          </div>
          <span className="settings-field-hint">
            The model must already be pulled on the Ollama machine and support tool calling
            (gemma4:e4b works well); Test Connection checks both. The timeout is how long Marco waits
            for an answer ({timeoutMeta.min}–{timeoutMeta.max} seconds, blank uses {timeoutMeta.def}). Raise it
            if the machine is slow or takes a while to load the model.
          </span>
        </div>
      )}

      <ResultNote result={result} />

      <div className="settings-btn-row">
        <button
          className="settings-btn settings-btn-primary"
          onClick={handleSave}
          disabled={saving || (enabled && !url)}
        >
          <BtnLabel loading={saving}>Save</BtnLabel>
        </button>
        {enabled && (
          <button className="settings-btn settings-btn-secondary" onClick={handleTest} disabled={testing || !url}>
            <BtnLabel loading={testing}>Test Connection</BtnLabel>
          </button>
        )}
      </div>
    </SettingsCard>
  );
}
