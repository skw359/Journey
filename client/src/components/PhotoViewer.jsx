import { useEffect, useEffectEvent, useRef, useState } from 'react';
import { X, ChevronLeft, ChevronRight, Download } from 'lucide-react';
import { hasPoster, imageUrl, isVideo, thumbUrl, videoUrl } from '../utils/media';
import MediaStrip from './MediaStrip';
import './PhotoViewer.css';

// The image fills its box, so a click in the empty space beside the picture lands on it too.
function isBesidePicture(e) {
  const { naturalWidth, naturalHeight } = e.target;
  if (!naturalWidth) return true;
  const box = e.target.getBoundingClientRect();
  const scale = Math.min(box.width / naturalWidth, box.height / naturalHeight);
  return Math.abs(e.clientX - (box.left + box.width / 2)) > (naturalWidth * scale) / 2
    || Math.abs(e.clientY - (box.top + box.height / 2)) > (naturalHeight * scale) / 2;
}

// Shows the thumbnail the page already has until the full photo arrives.
function StagePhoto({ photo }) {
  const [loaded, setLoaded] = useState(false);
  return (
    <>
      {!loaded && <img src={thumbUrl(photo)} alt="" aria-hidden="true" />}
      <img
        src={imageUrl(photo)}
        alt={photo.originalName || ''}
        style={loaded ? undefined : { opacity: 0 }}
        onLoad={() => setLoaded(true)}
      />
    </>
  );
}

export default function PhotoViewer({ photos, currentIndex, open, onClose, onNavigate, renderCaption, renderDetails }) {
  const overlayRef = useRef(null);
  const photo = photos?.[currentIndex];
  const hasPrevious = currentIndex > 0;
  const hasNext = currentIndex < (photos?.length ?? 0) - 1;

  const handleKeyDown = useEffectEvent((e) => {
    if (!open) return;
    if (e.key === 'Escape') onClose();
    // A focused <video> uses the arrow keys to seek.
    else if (e.target instanceof HTMLVideoElement) return;
    else if (e.key === 'ArrowLeft' && hasPrevious) onNavigate(currentIndex - 1);
    else if (e.key === 'ArrowRight' && hasNext) onNavigate(currentIndex + 1);
  });

  useEffect(() => {
    const listener = (e) => handleKeyDown(e);
    document.addEventListener('keydown', listener);
    return () => document.removeEventListener('keydown', listener);
  }, []);

  useEffect(() => {
    if (!open) return undefined;
    const opener = document.activeElement;
    overlayRef.current?.focus({ preventScroll: true });
    return () => opener?.focus?.({ preventScroll: true });
  }, [open]);

  useEffect(() => {
    if (!open) return;
    for (const neighbour of [photos[currentIndex + 1], photos[currentIndex - 1]]) {
      if (neighbour && (!isVideo(neighbour) || hasPoster(neighbour))) new Image().src = imageUrl(neighbour);
    }
  }, [open, photos, currentIndex]);

  if (!photo) return null;

  // Size videos from their known dimensions so the frame doesn't jump while metadata loads.
  const videoStyle = photo.width && photo.height
    ? { width: `min(100cqw, calc(100cqh * ${photo.width / photo.height}))`, aspectRatio: `${photo.width} / ${photo.height}` }
    : undefined;

  const closeFromBackdrop = (e) => {
    if (e.target === e.currentTarget || (e.target instanceof HTMLImageElement && isBesidePicture(e))) onClose();
  };

  return (
    <div
      ref={overlayRef}
      className={`photo-viewer-overlay${open ? ' active' : ''}`}
      role="dialog"
      aria-modal="true"
      aria-label={isVideo(photo) ? 'Video' : 'Photo'}
      tabIndex={-1}
      inert={!open}
    >
      <div className="photo-viewer-bar">
        <div className="photo-viewer-caption">{renderCaption?.(photo)}</div>
        <div className="photo-counter">{currentIndex + 1} / {photos.length}</div>
        <div className="photo-viewer-actions">
          {photo.hasOriginal && (
            <a href={`/api/photos/${photo.id}/original`} download title="Download original" aria-label="Download original">
              <Download size={22} />
            </a>
          )}
          <button type="button" onClick={onClose} title="Close (Esc)" aria-label="Close">
            <X size={26} />
          </button>
        </div>
      </div>

      <div className="photo-viewer-body">
        <div className="photo-viewer-stage">
          <div className="photo-viewer-media" onClick={closeFromBackdrop}>
            {isVideo(photo) ? (
              // Only mounted while open so closing the viewer stops playback.
              open && (
                <video
                  key={photo.id}
                  src={videoUrl(photo)}
                  poster={hasPoster(photo) ? imageUrl(photo) : undefined}
                  style={videoStyle}
                  controls
                  autoPlay
                  playsInline
                  preload="metadata"
                />
              )
            ) : <StagePhoto key={photo.id} photo={photo} />}
          </div>
          {hasPrevious && (
            <button type="button" className="photo-nav-btn prev" onClick={() => onNavigate(currentIndex - 1)} aria-label="Previous">
              <ChevronLeft size={24} />
            </button>
          )}
          {hasNext && (
            <button type="button" className="photo-nav-btn next" onClick={() => onNavigate(currentIndex + 1)} aria-label="Next">
              <ChevronRight size={24} />
            </button>
          )}
        </div>
        {renderDetails && <aside className="photo-viewer-details">{renderDetails(photo)}</aside>}
      </div>

      {photos.length > 1 && (
        <MediaStrip
          className="photo-viewer-strip"
          label="All photos and videos"
          items={photos}
          activeId={photo.id}
          onSelect={(id) => onNavigate(photos.findIndex((p) => p.id === id))}
        />
      )}
    </div>
  );
}
