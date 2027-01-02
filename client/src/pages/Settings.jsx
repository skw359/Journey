import { useEffect, useRef, useState } from 'react';
import { Link, Navigate, useLocation, useNavigate, useParams } from 'react-router-dom';
import {
  ChevronLeft, ChevronRight, CircleUser, HardDrive, Palette, Plug, Route, Search, Server, Smartphone, Users, X,
} from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import AdminAccountsPanel from '../components/AdminAccountsPanel';
import AccountSection from './settings/AccountSection';
import AppearanceSection from './settings/AppearanceSection';
import DevicesSection from './settings/DevicesSection';
import JourneysSection from './settings/JourneysSection';
import DataSection from './settings/DataSection';
import WeatherCard from './settings/WeatherCard';
import FlightCard from './settings/FlightCard';
import MarcoCard from './settings/MarcoCard';
import SystemSection from './settings/SystemSection';
import { fullNameFor, initialsFor } from './settings/profile';
import { findSettingElement, searchSettings } from '../utils/settingsSearch';
import './Settings.css';

function IntegrationsSection() {
  return (
    <>
      <WeatherCard />
      <FlightCard />
      <MarcoCard />
    </>
  );
}

// Matches the opacity transition on .settings-content.
const FADE_MS = 250;
// How long a searched-for setting is kept in view while the cards around it load.
const SETTLE_MS = 2500;

const GROUPS = [
  {
    label: 'Personal',
    sections: [
      { id: 'account', label: 'Account', icon: CircleUser, description: 'Your profile, password and sign-in.', Component: AccountSection },
      { id: 'appearance', label: 'Appearance', icon: Palette, description: 'Theme, maps and units.', Component: AppearanceSection },
      { id: 'journeys', label: 'Journeys', icon: Route, description: 'How journeys are named, and the links you have shared.', Component: JourneysSection },
      { id: 'devices', label: 'Devices', icon: Smartphone, description: 'Pair your iPhone and manage paired devices.', Component: DevicesSection },
      { id: 'data', label: 'Data & storage', icon: HardDrive, description: 'Usage, where photos live, and exporting your journeys.', Component: DataSection },
    ],
  },
  {
    label: 'Server',
    adminOnly: true,
    sections: [
      { id: 'integrations', label: 'Integrations', icon: Plug, description: 'Outside services the server uses for every account.', Component: IntegrationsSection },
      { id: 'users', label: 'Users & invites', icon: Users, description: 'Who can sign in to this server.', Component: AdminAccountsPanel },
      { id: 'system', label: 'System', icon: Server, description: 'The database behind this server.', Component: SystemSection },
    ],
  },
];

const resultPath = ({ section, id }) => `/settings/${section}${id ? `#${id}` : ''}`;

function highlight(element) {
  const ring = { outlineStyle: 'solid', outlineWidth: '2px', outlineOffset: '6px', borderRadius: '10px' };
  if (element.classList.contains('settings-panel')) Object.assign(ring, { outlineOffset: '0px', borderRadius: '16px' });
  return element.animate([
    { ...ring, outlineColor: 'var(--accent-primary)' },
    { ...ring, outlineColor: 'var(--accent-primary)', offset: 0.6 },
    { ...ring, outlineColor: 'transparent' },
  ], 2000);
}

export default function Settings() {
  const { section: sectionId } = useParams();
  const { user } = useAuth();
  const location = useLocation();
  const navigate = useNavigate();
  const mainRef = useRef(null);
  const contentRef = useRef(null);
  const searchRef = useRef(null);
  const [query, setQuery] = useState('');
  const groups = GROUPS.filter(group => !group.adminOnly || user?.isAdmin === true);
  const sections = groups.flatMap(group => group.sections);
  // Without a section, wide screens show the first one; narrow screens show only the menu.
  const section = sectionId ? sections.find(s => s.id === sectionId) : sections[0];

  const [shownId, setShownId] = useState(section?.id);
  const fading = Boolean(section) && section.id !== shownId;

  useEffect(() => {
    if (!section || section.id === shownId) return undefined;
    const timer = setTimeout(() => {
      setShownId(section.id);
      mainRef.current?.scrollTo(0, 0);
    }, FADE_MS);
    return () => clearTimeout(timer);
  }, [section, shownId]);

  useEffect(() => {
    const id = location.hash.slice(1);
    if (!id || fading) return undefined;
    let target = null;
    let animation = null;
    const reveal = () => {
      const element = findSettingElement(id);
      if (!element) return;
      element.scrollIntoView({ block: 'nearest' });
      if (element === target) return;
      target = element;
      animation?.cancel();
      animation = highlight(element);
    };
    const observer = new ResizeObserver(reveal);
    const stop = () => observer.disconnect();
    const main = mainRef.current;
    const events = ['wheel', 'touchmove', 'pointerdown', 'keydown'];
    reveal();
    observer.observe(contentRef.current);
    events.forEach(name => main.addEventListener(name, stop, { passive: true }));
    const timer = setTimeout(stop, SETTLE_MS);
    return () => {
      stop();
      clearTimeout(timer);
      events.forEach(name => main.removeEventListener(name, stop));
      animation?.cancel();
    };
  }, [location, fading]);

  if (!section) return <Navigate to="/settings" replace />;
  const shown = sections.find(s => s.id === shownId) || section;
  const { Component } = shown;
  const searching = query.trim() !== '';
  const results = searchSettings(query, sections);

  const clearSearch = () => {
    setQuery('');
    searchRef.current?.focus();
  };

  const handleSearchSubmit = (event) => {
    event.preventDefault();
    if (results.length > 0) navigate(resultPath(results[0]));
  };

  return (
    <div id="main-app" className="settings-page">
      <main className="settings-main" ref={mainRef}>
        <div className={`settings-layout${sectionId ? '' : ' is-index'}`}>
          <nav className="settings-nav" aria-label="Settings">
            <form className="settings-search" role="search" onSubmit={handleSearchSubmit}>
              <Search size={16} className="settings-search-icon" aria-hidden="true" />
              <input
                ref={searchRef}
                type="search"
                className="settings-search-input"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                onKeyDown={(e) => { if (e.key === 'Escape') setQuery(''); }}
                placeholder="Search settings"
                aria-label="Search settings"
                autoComplete="off"
              />
              {query && (
                <button type="button" className="settings-search-clear" onClick={clearSearch} aria-label="Clear search">
                  <X size={14} />
                </button>
              )}
            </form>

            {searching && (
              <div className="settings-search-results">
                <div className="settings-search-status" role="status">
                  {results.length === 0
                    ? `No settings match “${query.trim()}”.`
                    : `${results.length} ${results.length === 1 ? 'result' : 'results'}`}
                </div>
                {results.length > 0 && (
                  <div className="settings-nav-group-links">
                    {results.map((result) => {
                      const path = resultPath(result);
                      const { icon: Icon } = sections.find(s => s.id === result.section);
                      const context = result.id && [result.sectionLabel, result.card].filter(Boolean).join(' › ');
                      return (
                        <Link
                          key={path}
                          to={path}
                          className={`settings-nav-link${path === location.pathname + location.hash ? ' active' : ''}`}
                        >
                          <Icon size={18} aria-hidden="true" />
                          <span className="settings-search-result">
                            <span>{result.title}</span>
                            {context && <span className="settings-search-context">{context}</span>}
                          </span>
                          <ChevronRight size={16} className="settings-nav-chevron" aria-hidden="true" />
                        </Link>
                      );
                    })}
                  </div>
                )}
              </div>
            )}

            {!searching && <Link to="/settings/account" className="settings-nav-profile">
              <span className="settings-nav-avatar">
                {user?.avatarUrl ? <img src={user.avatarUrl} alt="" /> : initialsFor(user)}
              </span>
              <span className="settings-nav-profile-copy">
                <span className="settings-nav-profile-name">{fullNameFor(user)}</span>
                <span className="settings-nav-profile-sub">{user?.isAdmin ? 'Admin' : user?.username}</span>
              </span>
              <ChevronRight size={16} className="settings-nav-chevron" aria-hidden="true" />
            </Link>}

            {!searching && groups.map(group => (
              <div key={group.label} className="settings-nav-group">
                <div className="settings-nav-group-label">{group.label}</div>
                <div className="settings-nav-group-links">
                  {group.sections.map(({ id, label, icon }) => {
                    const Icon = icon;
                    const active = id === section.id;
                    return (
                      <Link
                        key={id}
                        to={`/settings/${id}`}
                        className={`settings-nav-link${active ? ' active' : ''}`}
                        aria-current={active ? 'page' : undefined}
                      >
                        <Icon size={18} strokeWidth={2} aria-hidden="true" />
                        <span>{label}</span>
                        <ChevronRight size={16} className="settings-nav-chevron" aria-hidden="true" />
                      </Link>
                    );
                  })}
                </div>
              </div>
            ))}
          </nav>

          <div className={`settings-content${fading ? ' is-fading' : ''}`}>
            <Link to="/settings" className="settings-back">
              <ChevronLeft size={18} aria-hidden="true" /> Settings
            </Link>
            <header className="settings-content-header">
              <h1>{shown.label}</h1>
              <p>{shown.description}</p>
            </header>
            <div className="settings-section" key={shown.id} ref={contentRef}>
              <Component />
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}
