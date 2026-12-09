// Building blocks shared by the settings sections.

// Label stays in layout (hidden) while loading so the button keeps its size.
export function BtnLabel({ loading, children }) {
  return (
    <>
      <span className={`settings-btn-label${loading ? ' is-hidden' : ''}`}>{children}</span>
      {loading && <span className="settings-btn-spinner" role="status" aria-label="Working" />}
    </>
  );
}

export function SettingsCard({ icon: Icon, title, description, status, tone, children }) {
  return (
    <section className={`settings-panel${tone ? ` is-${tone}` : ''}`}>
      <div className={`settings-card-header${description ? '' : ' is-compact'}`}>
        {Icon && (
          <span className="settings-card-icon" aria-hidden="true">
            <Icon size={20} strokeWidth={2} />
          </span>
        )}
        <div className="settings-card-heading">
          <h2 className="settings-section-title">{title}</h2>
          {description && <p className="settings-description">{description}</p>}
        </div>
        {status && <span className={`settings-pill${status.on ? ' on' : ''}`}>{status.label}</span>}
      </div>
      {children}
    </section>
  );
}

export function ToggleRow({ id, title, detail, checked, onChange, disabled }) {
  return (
    <label className="settings-item" htmlFor={id}>
      <div className="settings-item-copy">
        <span className="settings-item-title">{title}</span>
        {detail && <span className="settings-item-detail">{detail}</span>}
      </div>
      <span className="settings-switch">
        <input id={id} type="checkbox" checked={checked} onChange={onChange} disabled={disabled} />
        <span className="settings-slider" />
      </span>
    </label>
  );
}

export function ResultNote({ result }) {
  if (!result) return null;
  return (
    <div className={`settings-connection-status ${result.success ? 'success' : 'error'}`} role="status">
      {result.success ? result.message : result.error}
    </div>
  );
}
