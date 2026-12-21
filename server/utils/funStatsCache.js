// Recent results per account (a few keys each), keyed by data_version and date.
const MAX_KEYS_PER_USER = 6;
const cache = new Map();

function get(userId, key) {
    const entries = cache.get(userId);
    if (!entries || !entries.has(key)) return null;
    const value = entries.get(key);
    entries.delete(key);
    entries.set(key, value);
    return value;
}

function set(userId, key, value) {
    let entries = cache.get(userId);
    if (!entries) cache.set(userId, entries = new Map());
    entries.delete(key);
    entries.set(key, value);
    while (entries.size > MAX_KEYS_PER_USER) entries.delete(entries.keys().next().value);
}

function forgetUser(userId) {
    cache.delete(userId);
}

module.exports = { get, set, forgetUser };
