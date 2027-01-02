import { useEffect, useRef, useState } from 'react';
import { ChevronLeft, ChevronRight, Film, Play } from 'lucide-react';
import { formatVideoDuration, isVideo, smallThumbUrl } from '../utils/media';
import { formatClock } from '../utils/formatters';
import './MediaStrip.css';

const scrollBehavior = () => (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth');

function StripItem({ item, active, onSelect, onHover }) {
  const src = smallThumbUrl(item);
  // Unplaced items may be from another day, when the time alone would mislead.
  const time = item.location ? formatClock(item.takenAt) : '';
  const video = isVideo(item);
  const name = [video ? 'Video' : 'Photo', video && item.durationMs > 0 && formatVideoDuration(item.durationMs), time && `taken at ${time}`]
    .filter(Boolean).join(', ');
  return (
    <button
      type="button"
      data-media-id={item.id}
      className={`media-strip-item${active ? ' active' : ''}`}
      onClick={() => onSelect(item.id)}
      onPointerEnter={onHover && ((e) => { if (e.pointerType === 'mouse') onHover(item.id); })}
      aria-label={name}
      aria-current={active || undefined}
    >
      {src ? <img src={src} alt="" loading="lazy" decoding="async" draggable="false" /> : <Film size={20} aria-hidden="true" />}
      {video && <span className="media-strip-video"><Play size={10} fill="currentColor" aria-hidden="true" /></span>}
      {time && <span className="media-strip-time">{time}</span>}
    </button>
  );
}

/** A scrolling row of a journey's photos and videos. `markUnplaced` sets apart those with no spot on the map. */
export default function MediaStrip({ items, activeId = null, onSelect, onHover, markUnplaced = false, label, className = '' }) {
  const listRef = useRef(null);
  const ownHoverRef = useRef(null);
  const [more, setMore] = useState({ left: false, right: false });

  const checkMore = () => {
    const { scrollLeft, clientWidth, scrollWidth } = listRef.current;
    const left = scrollLeft > 1;
    const right = scrollLeft + clientWidth < scrollWidth - 1;
    setMore((prev) => (prev.left === left && prev.right === right ? prev : { left, right }));
  };

  useEffect(() => {
    const observer = new ResizeObserver(checkMore);
    observer.observe(listRef.current);
    return () => observer.disconnect();
  }, [items.length]);

  useEffect(() => {
    // Scrolling the row under the pointer would move the item it's on.
    if (activeId == null || activeId === ownHoverRef.current) return;
    const list = listRef.current;
    const item = [...list.children].find((el) => el.dataset.mediaId === String(activeId));
    if (!item) return;
    list.scrollTo({ left: item.offsetLeft - (list.clientWidth - item.offsetWidth) / 2, behavior: scrollBehavior() });
  }, [activeId]);

  const hover = (id) => {
    ownHoverRef.current = id;
    onHover(id);
  };

  const scrollBy = (direction) => {
    const list = listRef.current;
    list.scrollBy({ left: direction * list.clientWidth * 0.8, behavior: scrollBehavior() });
  };

  const firstUnplaced = markUnplaced ? items.findIndex((item) => !item.location) : -1;

  return (
    <div
      className={`media-strip${more.left ? ' more-left' : ''}${more.right ? ' more-right' : ''} ${className}`}
      role="group"
      aria-label={label}
    >
      <div ref={listRef} className="media-strip-list" onScroll={checkMore} onPointerLeave={onHover && (() => hover(null))}>
        {items.flatMap((item, i) => [
          i === firstUnplaced && i > 0 && <span key="unplaced" className="media-strip-divider">Not placed</span>,
          <StripItem key={item.id} item={item} active={item.id === activeId} onSelect={onSelect} onHover={onHover && hover} />,
        ])}
      </div>
      {more.left && (
        <button type="button" className="media-strip-more left" onClick={() => scrollBy(-1)} aria-label="Earlier photos" tabIndex={-1}>
          <ChevronLeft size={16} />
        </button>
      )}
      {more.right && (
        <button type="button" className="media-strip-more right" onClick={() => scrollBy(1)} aria-label="Later photos" tabIndex={-1}>
          <ChevronRight size={16} />
        </button>
      )}
    </div>
  );
}
