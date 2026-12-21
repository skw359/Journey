import { useEffect, useState } from 'react';
import { Share2 } from 'lucide-react';
import Modal from './Modal';
import ShareLinkRow from './ShareLinkRow';
import { createShare, deleteShare, listShares } from '../api/shares';
import { useUnits } from '../context/UnitsContext';
import { isViewable } from '../utils/media';
import './ShareModal.css';

const HIDE_OPTIONS = [
  { meters: 400, imperial: '¼ mile', metric: '400 m' },
  { meters: 800, imperial: '½ mile', metric: '800 m' },
  { meters: 1600, imperial: '1 mile', metric: '1.6 km' },
];

function ShareForm({ route, onClose }) {
  const { isMetric } = useUnits();
  const [shares, setShares] = useState([]);
  const [days, setDays] = useState('7');
  const [hideMeters, setHideMeters] = useState('400');
  const [withPhotos, setWithPhotos] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const hasPhotos = (route.photos || []).some(isViewable);

  useEffect(() => {
    let cancelled = false;
    listShares(route.id)
      .then((list) => { if (!cancelled) setShares(list); })
      .catch((err) => { if (!cancelled) setError(err.message); });
    return () => { cancelled = true; };
  }, [route.id]);

  const run = async (action) => {
    setBusy(true);
    setError('');
    try {
      await action();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  const handleCreate = () => run(async () => {
    const share = await createShare({
      routeId: route.id,
      expiresInDays: days === 'never' ? null : Number(days),
      hideMeters: Number(hideMeters),
      includePhotos: hasPhotos && withPhotos,
    });
    setShares((prev) => [share, ...prev]);
  });

  const handleTurnOff = (share) => run(async () => {
    await deleteShare(share.id);
    setShares((prev) => prev.filter((item) => item.id !== share.id));
  });

  return (
    <>
      <div className="modal-header rename-header">
        <Share2 size={24} />
        <h3>Share Journey</h3>
      </div>
      <div className="modal-body">
        <p className="share-intro">
          Anyone with the link can see this journey&apos;s name, date and times, route, stats and saved spots,
          without signing in.
        </p>

        <label className="share-field">
          <span>Hide start and end</span>
          <select value={hideMeters} onChange={(e) => setHideMeters(e.target.value)}>
            {HIDE_OPTIONS.map(({ meters, imperial, metric }) => (
              <option key={meters} value={meters}>At least {isMetric ? metric : imperial}</option>
            ))}
            <option value="0">Show the full route</option>
          </select>
        </label>
        {hideMeters === '0' && (
          <p className="share-warning">The link will show exactly where this journey began and ended.</p>
        )}
        <label className="share-field">
          <span>Link works for</span>
          <select value={days} onChange={(e) => setDays(e.target.value)}>
            <option value="1">1 day</option>
            <option value="7">7 days</option>
            <option value="30">30 days</option>
            <option value="never">Until I turn it off</option>
          </select>
        </label>
        {hasPhotos && (
          <label className="share-field">
            <span>Include photos and videos</span>
            <input type="checkbox" checked={withPhotos} onChange={(e) => setWithPhotos(e.target.checked)} />
          </label>
        )}

        {error && <p className="share-warning" role="alert">{error}</p>}

        {shares.length > 0 && (
          <div className="share-links">
            {shares.map((share) => (
              <ShareLinkRow key={share.id} share={share} onTurnOff={handleTurnOff} disabled={busy} />
            ))}
          </div>
        )}
      </div>
      <div className="modal-buttons">
        <button className="modal-btn modal-btn-cancel" onClick={onClose}>Done</button>
        <button className="modal-btn modal-btn-confirm" onClick={handleCreate} disabled={busy}>Create Link</button>
      </div>
    </>
  );
}

export default function ShareModal({ route, open, onClose }) {
  return (
    <Modal open={open} onClose={onClose}>
      {open && route && <ShareForm key={route.id} route={route} onClose={onClose} />}
    </Modal>
  );
}
