import { useCallback, useEffect, useState } from 'react';
import { Download, Gauge, PieChart } from 'lucide-react';
import AttachmentStoragePanel from '../../components/AttachmentStoragePanel';
import { getStorageUsage } from '../../api/settings';
import { formatBytes } from '../../utils/formatters';
import OriginalsCard from './OriginalsCard';
import { SettingsCard, ToggleRow } from './parts';

const plural = (n, one, many) => `${n.toLocaleString()} ${n === 1 ? one : many}`;

export default function DataSection() {
  const [storage, setStorage] = useState(null);
  const [storageError, setStorageError] = useState('');
  const [preloadData, setPreloadData] = useState(() => localStorage.getItem('preloadData') === 'true');

  const loadStorage = useCallback(() => {
    getStorageUsage()
      .then(data => { setStorage(data); setStorageError(''); })
      .catch(err => setStorageError(err.message || 'Failed to get storage usage'));
  }, []);

  useEffect(() => { loadStorage(); }, [loadStorage]);

  const journeyBytes = storage?.account.bytes || 0;
  const photoBytes = storage?.photos.bytes || 0;
  const totalBytes = journeyBytes + photoBytes;
  const journeyShare = totalBytes > 0 ? (journeyBytes / totalBytes) * 100 : 0;

  return (
    <>
      <SettingsCard icon={PieChart} id="usage-card" title="Your usage" description="How much space your journeys and photos take on the server.">
        {storageError && <div className="settings-inline-error">{storageError}</div>}
        {!storage && !storageError && (
          <p className="settings-item-detail settings-storage-loading">Measuring storage...</p>
        )}
        {storage && (
          <>
            <div className="settings-usage-total">
              <span className="settings-usage-total-value">{formatBytes(totalBytes)}</span>
              <span className="settings-item-detail">in total</span>
            </div>
            <div
              className="settings-storage-bar settings-usage-bar"
              role="img"
              aria-label={`Journeys ${Math.round(journeyShare)}%, photos ${Math.round(100 - journeyShare)}%`}
            >
              <span className="settings-storage-bar-fill" style={{ width: `${journeyShare}%` }} />
              <span className="settings-storage-bar-fill photos" style={{ width: `${100 - journeyShare}%` }} />
            </div>
            <div className="settings-stats">
              <div className="settings-stat">
                <span className="settings-stat-label"><span className="settings-storage-dot mine" />Journeys</span>
                <span className="settings-stat-value">{formatBytes(journeyBytes)}</span>
                <span className="settings-item-detail">{plural(storage.account.journeys, 'journey', 'journeys')}</span>
              </div>
              <div className="settings-stat">
                <span className="settings-stat-label"><span className="settings-storage-dot photos" />Photos</span>
                <span className="settings-stat-value">{formatBytes(photoBytes)}</span>
                <span className="settings-item-detail">
                  {plural(storage.photos.count, 'photo', 'photos')} on {storage.photos.location || "the server's disk"}
                </span>
              </div>
            </div>
          </>
        )}
      </SettingsCard>

      <AttachmentStoragePanel onChanged={loadStorage} />

      <OriginalsCard />

      <SettingsCard icon={Download} id="export-card" title="Export">
        <div className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Download your journeys</span>
            <span className="settings-item-detail">
              Every journey (tracks, timing, stats, waypoints and photo details) as a newline-delimited
              JSON file. Photos themselves stay on the server.
            </span>
          </div>
          <a className="settings-btn settings-btn-secondary settings-btn-link settings-btn-icon" href="/api/export/journeys" download>
            <Download size={15} /> Export
          </a>
        </div>
      </SettingsCard>

      <SettingsCard icon={Gauge} id="performance-card" title="Performance" description="Saved in this browser.">
        <ToggleRow
          id="preload-toggle"
          title="Preload journey data"
          detail="Loads full-resolution data for Atlas and Top Journeys on startup. Uses more memory and bandwidth; best left off."
          checked={preloadData}
          onChange={(e) => {
            const val = e.target.checked;
            localStorage.setItem('preloadData', val ? 'true' : 'false');
            setPreloadData(val);
          }}
        />
      </SettingsCard>
    </>
  );
}
