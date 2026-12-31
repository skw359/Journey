import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import './CitiesPassed.css';

const EDGE_GAP = 12;
const TRIGGER_GAP = 10;
// Skips labels the pointer only sweeps across.
const OPEN_DELAY_MS = 90;
// Time to cross from the label to the panel.
const CLOSE_DELAY_MS = 220;
const TWO_COLUMNS_FROM = 13;

// `cities` is in travel order, without the start and end.
export default function CitiesPassed({ cities, start, end }) {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef(null);
  const panelRef = useRef(null);
  const listRef = useRef(null);
  const timerRef = useRef(null);
  const pointerTypeRef = useRef(null);
  const focusListRef = useRef(false);
  const panelId = useId();

  const count = `${cities.length} ${cities.length === 1 ? 'city' : 'cities'}`;

  const schedule = (nextOpen, delay) => {
    clearTimeout(timerRef.current);
    timerRef.current = setTimeout(() => setOpen(nextOpen), delay);
  };
  const handleEnter = (e) => {
    if (e.pointerType === 'mouse') schedule(true, OPEN_DELAY_MS);
  };
  const handleLeave = (e) => {
    if (e.pointerType === 'mouse') schedule(false, CLOSE_DELAY_MS);
  };

  const handleClick = (e) => {
    const fromKeyboard = e.detail === 0;
    // A mouse already gets the list on hover, so its click still selects the card.
    if (!fromKeyboard && pointerTypeRef.current === 'mouse') return;
    e.stopPropagation();
    clearTimeout(timerRef.current);
    focusListRef.current = fromKeyboard;
    setOpen(true);
  };

  useEffect(() => () => clearTimeout(timerRef.current), []);

  useLayoutEffect(() => {
    if (!open) return;
    const panel = panelRef.current;
    const label = triggerRef.current.getBoundingClientRect();
    const { offsetWidth: width, offsetHeight: height } = panel;
    const clamp = (value, max) => Math.max(EDGE_GAP, Math.min(value, max - EDGE_GAP));
    let left = label.right + TRIGGER_GAP;
    let top = label.top + label.height / 2 - height / 2;
    if (left + width > window.innerWidth - EDGE_GAP) {
      // No room beside the label: go above it, or below when that doesn't fit.
      left = clamp(label.left, window.innerWidth - width);
      top = label.top - height - TRIGGER_GAP;
      if (top < EDGE_GAP) top = label.bottom + TRIGGER_GAP;
    }
    panel.style.left = `${left}px`;
    panel.style.top = `${clamp(top, window.innerHeight - height)}px`;
    if (focusListRef.current) listRef.current.focus();
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const close = () => {
      clearTimeout(timerRef.current);
      setOpen(false);
    };
    const closeIfOutside = (e) => {
      if (panelRef.current?.contains(e.target) || triggerRef.current?.contains(e.target)) return;
      close();
    };
    const onKeyDown = (e) => {
      if (e.key !== 'Escape' && e.key !== 'Tab') return;
      if (panelRef.current?.contains(document.activeElement)) triggerRef.current?.focus();
      close();
    };
    document.addEventListener('pointerdown', closeIfOutside, true);
    document.addEventListener('scroll', closeIfOutside, true);
    document.addEventListener('keydown', onKeyDown);
    window.addEventListener('resize', close);
    return () => {
      document.removeEventListener('pointerdown', closeIfOutside, true);
      document.removeEventListener('scroll', closeIfOutside, true);
      document.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('resize', close);
    };
  }, [open]);

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        className="cities-passed"
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        onPointerEnter={handleEnter}
        onPointerLeave={handleLeave}
        onPointerDown={(e) => { pointerTypeRef.current = e.pointerType; }}
        onClick={handleClick}
      >
        Passed through {count}
      </button>
      {open && createPortal(
        <div
          ref={panelRef}
          id={panelId}
          className={`cities-panel${cities.length >= TWO_COLUMNS_FROM ? ' two-columns' : ''}`}
          role="dialog"
          aria-label={`Passed through ${count}`}
          onPointerEnter={handleEnter}
          onPointerLeave={handleLeave}
          // React bubbles portal clicks to the card, which would select it.
          onClick={(e) => e.stopPropagation()}
        >
          <div className="cities-panel-header">
            <strong>{count}</strong>
            <span>{start === end ? `Round trip from ${start}` : `${start} to ${end}`}</span>
          </div>
          <ol ref={listRef} className="cities-panel-list" tabIndex={-1}>
            {cities.map((city, i) => (
              <li key={city}>
                <span className="cities-panel-number" aria-hidden="true">{i + 1}</span>
                <span className="cities-panel-name">{city}</span>
              </li>
            ))}
          </ol>
        </div>,
        document.body
      )}
    </>
  );
}
