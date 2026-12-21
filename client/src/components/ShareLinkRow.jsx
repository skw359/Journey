import { useState } from 'react';
import { Check, Copy } from 'lucide-react';
import './ShareModal.css';

function describe({ expiresAt, hideMeters, includePhotos }) {
  return [
    expiresAt
      ? `Expires ${new Date(expiresAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}`
      : 'No expiry',
    hideMeters > 0 ? 'start and end hidden' : 'full route',
    includePhotos ? 'with photos' : 'no photos',
  ].join(' · ');
}

export default function ShareLinkRow({ share, title, onTurnOff, disabled }) {
  const [copied, setCopied] = useState(false);

  const handleCopy = async (event) => {
    const input = event.currentTarget.parentElement.querySelector('input');
    try {
      await navigator.clipboard.writeText(share.url);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      // No clipboard over plain HTTP: leave the link selected to copy by hand.
      input.select();
    }
  };

  return (
    <div className="share-link">
      {title && <div className="share-link-title">{title}</div>}
      <div className="share-link-row">
        <input className="share-link-url" value={share.url} readOnly aria-label="Share link" onFocus={(e) => e.target.select()} />
        <button type="button" className="share-link-btn" onClick={handleCopy}>
          {copied ? <Check size={15} /> : <Copy size={15} />}
          {copied ? 'Copied' : 'Copy'}
        </button>
      </div>
      <div className="share-link-detail">
        <span>{describe(share)}</span>
        <button type="button" className="share-link-off" onClick={() => onTurnOff(share)} disabled={disabled}>Turn off</button>
      </div>
    </div>
  );
}
