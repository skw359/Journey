import { Link } from 'react-router-dom';
import { ArrowRight } from 'lucide-react';
import './YearReviewBanner.css';

// Same rule as the server: December reviews this year, other months the last one.
function reviewYear(days, now = new Date()) {
  const years = new Set(Object.keys(days || {}).map((day) => Number(day.slice(0, 4))));
  if (years.size === 0) return null;
  const year = now.getFullYear();
  if (now.getMonth() === 11 && years.has(year)) return year;
  if (years.has(year - 1)) return year - 1;
  return Math.max(...years);
}

export default function YearReviewBanner({ activityDays }) {
  const year = reviewYear(activityDays);
  if (!year) return null;
  const current = year === new Date().getFullYear();
  return (
    <Link to={`/review/${year}`} className="yrb">
      <span className="yrb-year" aria-hidden="true">{year}</span>
      <span className="yrb-text">
        <strong>Your {year} in review</strong>
        <span>{current ? 'Your year so far, told as a story you can share.' : 'Relive the year and share the highlights.'}</span>
      </span>
      <ArrowRight className="yrb-arrow" size={22} aria-hidden="true" />
    </Link>
  );
}
