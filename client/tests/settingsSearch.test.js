import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { SETTINGS_INDEX, searchSettings } from '../src/utils/settingsSearch.js';

const SECTIONS = [
  { id: 'account', label: 'Account' },
  { id: 'appearance', label: 'Appearance' },
  { id: 'journeys', label: 'Journeys' },
  { id: 'devices', label: 'Devices' },
  { id: 'data', label: 'Data & storage' },
  { id: 'integrations', label: 'Integrations' },
  { id: 'users', label: 'Users & invites' },
  { id: 'system', label: 'System' },
];
const titles = (query, sections = SECTIONS) => searchSettings(query, sections).map(entry => entry.title);

test('settings are found by name, synonym or section', () => {
  assert.equal(titles('theme')[0], 'Theme');
  assert.deepEqual(titles('dark mode'), ['Theme']);
  assert.deepEqual(titles('KILOM'), ['Units']);
  assert.deepEqual(titles('log out'), ['Sign out']);
  assert.ok(titles('appearance').includes('Colored map'));
  assert.ok(titles('marco').includes('Ollama URL'));
});

test('title matches come before keyword matches', () => {
  assert.equal(titles('sign in')[0], 'Sign-in');
  assert.equal(titles('account')[0], 'Account');
  assert.equal(titles('password')[0], 'Change password');
});

test('every word has to match, and blank queries match nothing', () => {
  assert.deepEqual(titles('dark qwerty'), []);
  assert.deepEqual(titles('   '), []);
  assert.deepEqual(titles('&'), []);
});

test('sections the user can\'t open stay out of the results', () => {
  const personal = SECTIONS.slice(0, 5);
  assert.deepEqual(titles('ollama', personal), []);
  assert.deepEqual(titles('database', personal), []);
});

test('every result points at an id on the page', () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
  const source = [
    ...readdirSync(new URL('../src/pages/settings/', import.meta.url)).map(name => read(`../src/pages/settings/${name}`)),
    read('../src/components/AdminAccountsPanel.jsx'),
    read('../src/components/AttachmentStoragePanel.jsx'),
  ].join('\n');
  const ids = SETTINGS_INDEX.flatMap(({ id, items = [] }) => [id, ...items.map(item => item.id)]);
  assert.equal(new Set(ids).size, ids.length);
  for (const id of ids) {
    assert.ok(source.includes(`id="${id}"`) || source.includes(`id: '${id}'`), id);
  }
});
