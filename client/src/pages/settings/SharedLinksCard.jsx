import { useEffect, useState } from 'react';
import { Share2 } from 'lucide-react';
import ShareLinkRow from '../../components/ShareLinkRow';
import { deleteShare, listShares } from '../../api/shares';
import { SettingsCard } from './parts';

export default function SharedLinksCard() {
  const [shares, setShares] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    listShares().then(setShares).catch((err) => setError(err.message));
  }, []);

  const handleTurnOff = async (share) => {
    setBusy(true);
    setError('');
    try {
      await deleteShare(share.id);
      setShares((prev) => prev.filter((item) => item.id !== share.id));
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <SettingsCard
      icon={Share2}
      id="shared-links-card"
      title="Shared links"
      description="Anyone with one of these links can see that journey. Deleting or combining a journey turns its links off."
      status={shares?.length > 0 ? { label: `${shares.length} on`, on: true } : null}
    >
      {error && <div className="settings-inline-error">{error}</div>}
      {shares?.length === 0 && (
        <p className="settings-item-detail">No links yet. Open a journey and use its share button to make one.</p>
      )}
      {shares?.map((share) => (
        <ShareLinkRow key={share.id} share={share} title={share.routeName} onTurnOff={handleTurnOff} disabled={busy} />
      ))}
    </SettingsCard>
  );
}
