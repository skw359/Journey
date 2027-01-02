import { useEffect, useState } from 'react';
import { Database } from 'lucide-react';
import { getDatabaseConfig, getStorageUsage } from '../../api/settings';
import { formatBytes } from '../../utils/formatters';
import { SettingsCard } from './parts';

export default function SystemSection() {
  const [dbInfo, setDbInfo] = useState(null);
  const [storage, setStorage] = useState(null);
  const [error, setError] = useState('');

  useEffect(() => {
    getDatabaseConfig().then(setDbInfo).catch(err => setError(err.message));
    getStorageUsage().then(setStorage).catch(err => setError(err.message));
  }, []);

  const db = storage?.database;
  const dbBytes = db?.bytes || 0;
  const accountBytes = storage?.account.bytes || 0;
  const accountShare = dbBytes > 0 ? Math.min(100, (accountBytes / dbBytes) * 100) : 0;
  const address = dbInfo
    ? `${dbInfo.db_user ? `${dbInfo.db_user} @ ` : ''}${dbInfo.db_host}${dbInfo.db_port ? `:${dbInfo.db_port}` : ''}`
    : null;

  return (
    <SettingsCard
      icon={Database}
      id="database-card"
      title="Database"
      description="Journey uses the PostgreSQL database in DATABASE_URL in the server's .env file. To move it, change that setting and restart the server."
      status={db?.version ? { label: `PostgreSQL ${db.version}`, on: true } : null}
    >
      {error && <div className="settings-inline-error">{error}</div>}
      {!dbInfo && !storage && !error && <p className="settings-item-detail settings-storage-loading">Loading...</p>}

      {dbInfo && (
        <div className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Connection</span>
            <span className="settings-item-detail settings-mono">{dbInfo.db_name || db?.name || 'Database'} · {address}</span>
          </div>
        </div>
      )}

      {db?.pretty && (
        <>
          <div className="settings-row">
            <div className="settings-item-copy">
              <span className="settings-item-title">Size on disk</span>
              <span className="settings-item-detail">All accounts, plus app data.</span>
            </div>
            <span className="settings-storage-size" title={`${dbBytes.toLocaleString()} bytes`}>{formatBytes(dbBytes)}</span>
          </div>
          <div
            className="settings-storage-bar"
            role="img"
            aria-label={`Your journeys use ${Math.round(accountShare)}% of the database`}
          >
            <span
              className="settings-storage-bar-fill"
              style={{ width: `${accountShare}%`, minWidth: accountBytes > 0 ? 3 : 0 }}
            />
          </div>
          <div className="settings-storage-legend">
            <span className="settings-storage-legend-item">
              <span className="settings-storage-dot mine" />
              Your journeys <strong>{formatBytes(accountBytes)}</strong>
            </span>
            <span className="settings-storage-legend-item">
              <span className="settings-storage-dot other" />
              Other accounts &amp; app data <strong>{formatBytes(dbBytes - accountBytes)}</strong>
            </span>
          </div>
        </>
      )}
    </SettingsCard>
  );
}
