import { NavLink } from 'react-router-dom';
import './JourneyTabs.css';

const TABS = [
  { to: '/journeys', label: 'All' },
  { to: '/topjourneys', label: 'Top' },
  { to: '/recently-deleted', label: 'Deleted' },
];

// `standalone` centers the tabs above an empty page, where there's no sidebar to hold them.
export default function JourneyTabs({ standalone = false }) {
  return (
    <nav className={`journey-tabs${standalone ? ' standalone' : ''}`} aria-label="Journeys">
      {TABS.map(tab => (
        <NavLink key={tab.to} to={tab.to} className="journey-tab">{tab.label}</NavLink>
      ))}
    </nav>
  );
}
