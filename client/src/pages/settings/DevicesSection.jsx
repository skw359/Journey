import { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { QrCode, Smartphone } from 'lucide-react';
import { getPairingTokens, revokePairingToken } from '../../api/pairing';
import { SettingsCard } from './parts';

const STEPS = [
  'Open Pairing below to show a QR code.',
  'In the Journey app on your iPhone, go to Settings and tap “Scan QR Code”.',
  'Keep the pairing page open until it says the iPhone is paired. Each code works once, within 15 minutes.',
];

function formatDate(value) {
  return value
    ? new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
    : 'never';
}

export default function DevicesSection() {
  const [devices, setDevices] = useState(null);
  const [error, setError] = useState('');
  const [busyId, setBusyId] = useState(null);

  const load = useCallback(async () => {
    try {
      const tokens = await getPairingTokens();
      // Codes nobody has scanned yet aren't devices.
      setDevices(tokens.filter(token => token.status === 'active'));
      setError('');
    } catch (err) {
      setError(err.message || 'Failed to load paired devices');
    }
  }, []);

  useEffect(() => { load(); }, [load]);

  const revoke = async (id) => {
    setBusyId(id);
    setError('');
    try {
      await revokePairingToken(id);
      await load();
    } catch (err) {
      setError(err.message || 'Failed to revoke device');
    } finally {
      setBusyId(null);
    }
  };

  return (
    <>
      <SettingsCard
        icon={QrCode}
        id="pair-device-card"
        title="Pair a device"
        description="Connect your iPhone to this server so it can upload journeys."
      >
        <ol className="settings-steps">
          {STEPS.map((step, i) => (
            <li key={step}><span className="settings-step-number">{i + 1}</span>{step}</li>
          ))}
        </ol>
        <div className="settings-btn-row">
          <Link to="/pair" className="settings-btn settings-btn-primary settings-btn-link">Open Pairing</Link>
        </div>
      </SettingsCard>

      <SettingsCard
        icon={Smartphone}
        id="paired-devices-card"
        title="Paired devices"
        description="Revoking a device stops it from uploading until it's paired again."
        status={devices ? { label: `${devices.length} paired`, on: devices.length > 0 } : null}
      >
        {error && <div className="settings-inline-error">{error}</div>}
        {!devices && !error && <p className="settings-item-detail settings-storage-loading">Loading devices...</p>}
        {devices?.length === 0 && (
          <p className="settings-empty">No devices paired yet.</p>
        )}
        {devices?.map(device => (
          <div key={device.id} className="settings-row">
            <div className="settings-item-copy">
              <span className="settings-item-title">{device.label || 'Device'}</span>
              <span className="settings-item-detail">
                Paired {formatDate(device.created_at)} · last used {formatDate(device.last_used_at)}
              </span>
            </div>
            <button
              type="button"
              className="settings-btn settings-btn-secondary"
              onClick={() => revoke(device.id)}
              disabled={busyId === device.id}
            >
              Revoke
            </button>
          </div>
        ))}
      </SettingsCard>
    </>
  );
}
