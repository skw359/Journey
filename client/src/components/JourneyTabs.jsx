import { useContext } from 'react';
import { Link } from 'react-router-dom';
import { ActivePathContext } from '../context/activePath';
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
