import { Fragment, useEffect, useRef } from 'react';
import { formatCount } from '../utils/yearReviewStory';

const ROLL_EASE_MS = 2000;

export function RollingNumber({ value, digits = 0, active, reduced, duration = ROLL_EASE_MS, onRoll }) {
  const text = formatCount(value, digits);
  const rolled = useRef(false);

  useEffect(() => {
    if (!active || reduced || rolled.current) return;
    rolled.current = true;
    onRoll?.(duration);
  }, [active, reduced, duration, onRoll]);

  if (reduced) return <span className="yir-roll-static">{text}</span>;

  const chars = text.split('');
  const digitCount = chars.filter((c) => /\d/.test(c)).length;
  let seen = 0;
  return (
    <span className={`yir-roll${active ? ' is-active' : ''}`}>
      <span className="yir-roll-track" aria-hidden="true">
        {chars.map((char, i) => {
          if (!/\d/.test(char)) return <span key={i} className="yir-roll-sep">{char}</span>;
          const fromRight = digitCount - 1 - seen++;
          const spins = Math.max(1, 3 - fromRight);
          const target = spins * 10 + Number(char);
          const ms = Math.max(900, duration - fromRight * 160);
          return (
            <span key={i} className="yir-roll-col" style={{ '--to': target, '--ms': `${ms}ms` }}>
              {/* Keeps the column's width and baseline. */}
              <span className="yir-roll-ghost">{char}</span>
              <span className="yir-roll-strip">
                {Array.from({ length: target + 1 }, (_, n) => <span key={n}>{n % 10}</span>)}
              </span>
            </span>
          );
        })}
      </span>
      <span className="yir-sr">{text}</span>
    </span>
  );
}

export function SplitText({ text, as = 'span', className = '', delay = 0, step = 70, by = 'word', dim = [] }) {
  const Tag = as;
  const parts = by === 'letter' ? Array.from(String(text)) : String(text).split(' ');
  const joiner = by === 'letter' ? null : ' ';
  return (
    <Tag className={`yir-split ${className}`}>
      <span className="yir-sr">{text}</span>
      <span aria-hidden="true">
        {parts.map((part, i) => (
          <Fragment key={i}>
            <span className={`yir-word${dim.includes(i) ? ' is-dim' : ''}`}>
              <span style={{ transitionDelay: `${delay + i * step}ms` }}>{part === ' ' ? '\u00a0' : part}</span>
            </span>
            {i < parts.length - 1 ? joiner : null}
          </Fragment>
        ))}
      </span>
    </Tag>
  );
}
