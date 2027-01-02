import { useEffect, useState } from 'react';
import { FileArchive } from 'lucide-react';
import { getOriginalSettings, updateOriginalSettings } from '../../api/settings';
import { SettingsCard, ToggleRow } from './parts';

const OPTIONS = [
  {
    key: 'keepOriginalVideos',
    id: 'keep-original-videos-toggle',
    title: 'Keep original videos',
    detail: 'Saves each video exactly as uploaded, beside the MP4 used for playback, so you can download it in full quality.',
  },
  {
    key: 'keepOriginalPhotos',
    id: 'keep-original-photos-toggle',
    title: 'Keep original HEIC photos',
    detail: 'Saves the HEIC file beside the JPEG made from it. JPEG uploads are always stored as they are.',
  },
];

export default function OriginalsCard() {
  const [settings, setSettings] = useState(null);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    getOriginalSettings()
      .then(setSettings)
      .catch(err => setError(err.message));
  }, []);

  const handleToggle = async (key, next) => {
    setSettings(current => ({ ...current, [key]: next }));
    setSaving(true);
    setError('');
    try {
      await updateOriginalSettings({ [key]: next });
    } catch (err) {
      setSettings(current => ({ ...current, [key]: !next }));
      setError(err.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <SettingsCard
      icon={FileArchive}
      id="originals-card"
      title="Original quality"
      description="Saved to your account. Applies to new uploads; originals take extra space."
    >
      {OPTIONS.map(({ key, id, title, detail }) => (
        <ToggleRow
          key={key}
          id={id}
          title={title}
          detail={detail}
          checked={settings?.[key] ?? true}
          onChange={(event) => handleToggle(key, event.target.checked)}
          disabled={!settings || saving}
        />
      ))}
      {error && <div className="settings-inline-error">{error}</div>}
    </SettingsCard>
  );
}
