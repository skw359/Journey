import { useState } from 'react';
import { Map, Ruler, SunMoon } from 'lucide-react';
import { useTheme } from '../../context/ThemeContext';
import { useUnits } from '../../context/UnitsContext';
import { UNIT_PREFERENCES } from '../../utils/units';
import { SettingsCard, ToggleRow } from './parts';

const THEMES = [
  { id: 'light', label: 'Light' },
  { id: 'dark', label: 'Dark' },
];

export default function AppearanceSection() {
  const {
    theme, toggleTheme, coloredMap, setColoredMap, showJourneyMedia, setShowJourneyMedia,
  } = useTheme();
  const { isMetric, setUnitPreference } = useUnits();
  const [unitSaving, setUnitSaving] = useState(false);
  const [unitError, setUnitError] = useState('');

  const chooseUnits = async (metric) => {
    if (metric === isMetric || unitSaving) return;
    setUnitError('');
    setUnitSaving(true);
    try {
      await setUnitPreference(metric ? UNIT_PREFERENCES.METRIC : UNIT_PREFERENCES.IMPERIAL);
    } catch (err) {
      setUnitError(err.message || 'Failed to save unit preference');
    } finally {
      setUnitSaving(false);
    }
  };

  return (
    <>
      <SettingsCard icon={SunMoon} id="theme-card" title="Theme" description="Saved in this browser.">
        <div className="settings-theme-options" role="radiogroup" aria-label="Theme">
          {THEMES.map(option => (
            <button
              key={option.id}
              type="button"
              role="radio"
              aria-checked={theme === option.id}
              className={`settings-theme-option${theme === option.id ? ' selected' : ''}`}
              onClick={() => { if (theme !== option.id) toggleTheme(); }}
            >
              <span className={`settings-theme-preview ${option.id}`} aria-hidden="true">
                <span className="settings-theme-preview-bar" />
                <span className="settings-theme-preview-body">
                  <span className="settings-theme-preview-side" />
                  <span className="settings-theme-preview-main">
                    <span className="settings-theme-preview-line accent" />
                    <span className="settings-theme-preview-line" />
                    <span className="settings-theme-preview-line short" />
                  </span>
                </span>
              </span>
              <span className="settings-theme-label">
                <span className="settings-theme-radio" aria-hidden="true" />
                {option.label}
              </span>
            </button>
          ))}
        </div>
      </SettingsCard>

      <SettingsCard icon={Map} id="maps-card" title="Maps" description="Saved in this browser.">
        <ToggleRow
          id="map-color-toggle"
          title="Colored map"
          detail={coloredMap
            ? 'Maps show parks, water and roads in color.'
            : `Maps are plain ${theme === 'dark' ? 'black' : 'white'}, without color.`}
          checked={coloredMap}
          onChange={(e) => setColoredMap(e.target.checked)}
        />
        <ToggleRow
          id="journey-media-toggle"
          title="Show user media on journey timeline"
          detail={showJourneyMedia
            ? 'Photos and videos are pinned to each journey’s map, with a scrolling row of them below.'
            : 'Photos and videos appear only in a journey’s details, below the map.'}
          checked={showJourneyMedia}
          onChange={(e) => setShowJourneyMedia(e.target.checked)}
        />
      </SettingsCard>

      <SettingsCard icon={Ruler} id="units-card" title="Units" description="Saved to your account.">
        <div className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Measurement system</span>
            <span className="settings-item-detail">
              {isMetric ? 'Showing km, km/h, m, and m/s².' : 'Showing mi, mph, ft, and ft/s².'}
              {unitSaving ? ' Saving...' : ''}
            </span>
          </div>
          <div className="settings-segmented" role="radiogroup" aria-label="Measurement system">
            {[['Imperial', false], ['Metric', true]].map(([label, metric]) => (
              <button
                key={label}
                type="button"
                role="radio"
                aria-checked={isMetric === metric}
                className={isMetric === metric ? 'selected' : ''}
                onClick={() => chooseUnits(metric)}
                disabled={unitSaving}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
        {unitError && <div className="settings-inline-error">{unitError}</div>}
      </SettingsCard>
    </>
  );
}
