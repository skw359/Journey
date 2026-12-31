import './Sidebar.css';

// `tabs` stay put while the rest fades in once `ready`.
export default function Sidebar({ collapsed, children, floating, tabs, ready = true }) {
  const classes = ['route-list-container'];
  if (collapsed) classes.push('collapsed');
  if (floating) classes.push('floating');
  return (
    <aside className={classes.join(' ')}>
      {tabs}
      <div className={`sidebar-content${ready ? ' ready' : ''}`}>
        {children}
      </div>
    </aside>
  );
}
