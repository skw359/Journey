import { useContext, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { ActivePathContext } from '../context/activePath';
import { fetchTrash } from '../api/journeys';
import './JourneyTabs.css';

const TABS = [
  { to: '/journeys', label: 'All' },
  { to: '/topjourneys', label: 'Top' },
  { to: '/recently-deleted', label: 'Deleted' },
];

// `standalone` centers the tabs above an empty page, where there's no sidebar to hold them.
export default function JourneyTabs({ standalone = false }) {
  const activePath = useContext(ActivePathContext);
  return (
    <nav className={`journey-tabs${standalone ? ' standalone' : ''}`} aria-label="Journeys">
      {TABS.map(tab => (
        <Link
          key={tab.to}
          to={tab.to}
          className={`journey-tab${tab.to === activePath ? ' active' : ''}`}
          aria-current={tab.to === activePath ? 'page' : undefined}
        >
          {tab.label}
        </Link>
      ))}
    </nav>
  );
}

// With no journeys, the tabs only matter if there's a deleted one to restore.
export function EmptyPageTabs({ justDeleted = false }) {
  const [hasDeleted, setHasDeleted] = useState(false);

  useEffect(() => {
    let cancelled = false;
    fetchTrash()
      .then(items => items.length > 0, () => true) // can't tell: keep Deleted reachable
      .then(found => { if (!cancelled) setHasDeleted(found); });
    return () => { cancelled = true; };
  }, []);

  return hasDeleted || justDeleted ? <JourneyTabs standalone /> : null;
}
