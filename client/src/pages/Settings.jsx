import { useEffect, useRef, useState } from 'react';
import { Link, Navigate, useParams } from 'react-router-dom';
import {
  ChevronLeft, ChevronRight, CircleUser, HardDrive, Palette, Plug, Route, Server, Smartphone, Users,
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

export default function Settings() {
  const { section: sectionId } = useParams();
  const { user } = useAuth();
  const mainRef = useRef(null);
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

  if (!section) return <Navigate to="/settings" replace />;
  const shown = sections.find(s => s.id === shownId) || section;
  const { Component } = shown;

  return (
    <div id="main-app" className="settings-page">
      <main className="settings-main" ref={mainRef}>
        <div className={`settings-layout${sectionId ? '' : ' is-index'}`}>
          <nav className="settings-nav" aria-label="Settings">
            <Link to="/settings/account" className="settings-nav-profile">
              <span className="settings-nav-avatar">
                {user?.avatarUrl ? <img src={user.avatarUrl} alt="" /> : initialsFor(user)}
              </span>
              <span className="settings-nav-profile-copy">
                <span className="settings-nav-profile-name">{fullNameFor(user)}</span>
                <span className="settings-nav-profile-sub">{user?.isAdmin ? 'Admin' : user?.username}</span>
              </span>
              <ChevronRight size={16} className="settings-nav-chevron" aria-hidden="true" />
            </Link>

            {groups.map(group => (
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
            <div className="settings-section" key={shown.id}>
              <Component />
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}
