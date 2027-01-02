// Each id is the DOM id of the card or control a result scrolls to.
export const SETTINGS_INDEX = [
  {
    section: 'account', id: 'profile-card', title: 'Profile picture', keywords: 'avatar photo image name username member since',
  },
  {
    section: 'account', id: 'sign-in-card', title: 'Sign-in', keywords: 'login security',
    items: [
      { id: 'password-row', title: 'Change password', keywords: 'security login' },
      { id: 'sign-out-row', title: 'Sign out', keywords: 'log out logout signout' },
    ],
  },
  {
    section: 'account', id: 'danger-zone-card', title: 'Delete account', keywords: 'danger zone remove erase close permanently',
  },
  {
    section: 'appearance', id: 'theme-card', title: 'Theme', keywords: 'dark light mode night color colour',
  },
  {
    section: 'appearance', id: 'maps-card', title: 'Maps', keywords: '',
    items: [
      { id: 'map-color-toggle', title: 'Colored map', keywords: 'colour plain black white parks water roads' },
      { id: 'journey-media-toggle', title: 'Show user media on journey timeline', keywords: 'photos videos pictures pins' },
    ],
  },
  {
    section: 'appearance', id: 'units-card', title: 'Units', keywords: 'measurement system metric imperial km kilometers kilometres miles mph feet meters metres distance speed',
  },
  {
    section: 'journeys', id: 'predictive-naming-card', title: 'Predictive naming', keywords: 'name journeys automatically auto rename title',
  },
  {
    section: 'journeys', id: 'name-suggestions-card', title: 'Name older journeys', keywords: 'naming suggestions rename title', fallback: 'predictive-naming-card',
  },
  {
    section: 'journeys', id: 'shared-links-card', title: 'Shared links', keywords: 'share sharing public url turn off',
  },
  {
    section: 'devices', id: 'pair-device-card', title: 'Pair a device', keywords: 'pairing iphone phone ios app qr code scan connect',
  },
  {
    section: 'devices', id: 'paired-devices-card', title: 'Paired devices', keywords: 'iphone phone revoke remove unpair',
  },
  {
    section: 'data', id: 'usage-card', title: 'Your usage', keywords: 'storage space size disk photos',
  },
  {
    section: 'data', id: 'attachment-storage-card', title: 'Attachment storage', keywords: 'photos videos media external drive disk usb location folder move rescan',
  },
  {
    section: 'data', id: 'originals-card', title: 'Original quality', keywords: 'full resolution uploads',
    items: [
      { id: 'keep-original-videos-toggle', title: 'Keep original videos', keywords: 'mp4 mov download full quality' },
      { id: 'keep-original-photos-toggle', title: 'Keep original HEIC photos', keywords: 'jpeg jpg pictures full quality' },
    ],
  },
  {
    section: 'data', id: 'export-card', title: 'Export', keywords: 'download your journeys backup json',
  },
  {
    section: 'data', id: 'performance-card', title: 'Preload journey data', keywords: 'performance speed memory bandwidth atlas top journeys startup',
  },
  {
    section: 'integrations', id: 'weather-card', title: 'Weather', keywords: 'forecast temperature',
    items: [
      { id: 'weather-toggle', title: 'Enable weather data', keywords: 'temperature conditions' },
      { id: 'weather-sounding-toggle', title: 'Show atmospheric sounding on click', keywords: 'chart badge' },
      { id: 'weather-provider', title: 'Weather provider', keywords: 'open-meteo openweather custom url endpoint' },
      { id: 'weather-api-key', title: 'Weather API key', keywords: 'openweather token' },
    ],
  },
  {
    section: 'integrations', id: 'flight-card', title: 'Flight import', keywords: 'flightaware aeroapi api key token plane airline',
  },
  {
    section: 'integrations', id: 'marco-card', title: 'Journey AI', keywords: 'marco llm ollama assistant chat ask',
    items: [
      { id: 'marco-toggle', title: 'Enable Journey AI', keywords: 'marco llm assistant' },
      { id: 'marco-url', title: 'Ollama URL', keywords: 'marco server address host' },
      { id: 'marco-model', title: 'Model', keywords: 'marco ollama llm gemma' },
      { id: 'marco-timeout', title: 'Response timeout', keywords: 'marco ollama seconds wait' },
    ],
  },
  {
    section: 'users', id: 'invites-card', title: 'Invites', keywords: 'invite link new account register sign up add user',
  },
  {
    section: 'users', id: 'accounts-card', title: 'Accounts', keywords: 'users people admin reset password remove',
  },
  {
    section: 'system', id: 'database-card', title: 'Database', keywords: 'postgresql postgres connection host port size on disk version',
  },
];

const ENTRIES = SETTINGS_INDEX.flatMap(({ items = [], ...card }) => [
  card,
  ...items.map(item => ({ ...item, section: card.section, card: card.title, fallback: card.id })),
]);

const words = (text) => text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
const matches = (terms, haystack) => terms.every(term => haystack.some(word => word.startsWith(term)));

export function searchSettings(query, sections) {
  const terms = words(query);
  if (terms.length === 0) return [];
  const phrase = terms.join(' ');

  return sections
    .flatMap(section => [
      { section: section.id, sectionLabel: section.label, title: section.label },
      ...ENTRIES.filter(entry => entry.section === section.id)
        .map(entry => ({ ...entry, sectionLabel: section.label })),
    ])
    .map((entry) => {
      const title = words(entry.title);
      const all = [...title, ...words(`${entry.keywords || ''} ${entry.card || ''} ${entry.sectionLabel}`)];
      let rank = null;
      if (title.join(' ').startsWith(phrase)) rank = 0;
      else if (matches(terms, title)) rank = 1;
      else if (matches(terms, all)) rank = 2;
      return { entry, rank };
    })
    .filter(({ rank }) => rank !== null)
    .sort((a, b) => a.rank - b.rank)
    .map(({ entry }) => entry);
}

// Falls back to the card for controls that only show in some states.
export function findSettingElement(id) {
  const fallback = ENTRIES.find(entry => entry.id === id)?.fallback;
  const element = document.getElementById(id) || (fallback && document.getElementById(fallback));
  return element?.closest('.settings-item, .settings-row, .settings-form-group, .settings-panel') || null;
}
