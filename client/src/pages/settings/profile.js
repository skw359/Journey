export function initialsFor(user) {
  return [user?.firstName, user?.lastName]
    .filter(Boolean)
    .map(n => n[0]?.toUpperCase())
    .join('') || user?.username?.[0]?.toUpperCase() || '?';
}

export function fullNameFor(user) {
  return [user?.firstName, user?.lastName].filter(Boolean).join(' ') || user?.displayName || user?.username;
}
