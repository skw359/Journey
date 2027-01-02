import { useRef, useState } from 'react';
import { Camera, KeyRound, LogOut, TriangleAlert } from 'lucide-react';
import { useAuth } from '../../context/AuthContext';
import Modal from '../../components/Modal';
import { uploadAvatar, changePassword } from '../../api/auth';
import { SettingsCard } from './parts';
import { fullNameFor, initialsFor } from './profile';

const EMPTY_PASSWORDS = { current: '', next: '', confirm: '' };

export default function AccountSection() {
  const { user, logout, updateUser, deleteAccount } = useAuth();
  const avatarInputRef = useRef(null);
  const [avatarUploading, setAvatarUploading] = useState(false);
  const [avatarError, setAvatarError] = useState('');

  const [passwordModalOpen, setPasswordModalOpen] = useState(false);
  const [passwordForm, setPasswordForm] = useState(EMPTY_PASSWORDS);
  const [passwordError, setPasswordError] = useState('');
  const [passwordSaving, setPasswordSaving] = useState(false);
  const [passwordNotice, setPasswordNotice] = useState('');

  const [deleteModalOpen, setDeleteModalOpen] = useState(false);
  const [deletePassword, setDeletePassword] = useState('');
  const [deleteError, setDeleteError] = useState('');
  const [deleteLoading, setDeleteLoading] = useState(false);

  const handleAvatarChange = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setAvatarUploading(true);
    setAvatarError('');
    try {
      const data = await uploadAvatar(file);
      updateUser({ avatarUrl: data.avatarUrl });
    } catch (err) {
      setAvatarError(err.message || 'Failed to upload the picture');
    } finally {
      setAvatarUploading(false);
      e.target.value = '';
    }
  };

  const closePasswordModal = () => {
    if (passwordSaving) return;
    setPasswordModalOpen(false);
    setPasswordForm(EMPTY_PASSWORDS);
    setPasswordError('');
  };

  const handleChangePassword = async (event) => {
    event.preventDefault();
    if (passwordForm.next !== passwordForm.confirm) {
      setPasswordError('The new passwords do not match');
      return;
    }
    setPasswordSaving(true);
    setPasswordError('');
    try {
      const { sessionsEnded } = await changePassword(passwordForm.current, passwordForm.next);
      setPasswordModalOpen(false);
      setPasswordForm(EMPTY_PASSWORDS);
      setPasswordNotice(sessionsEnded > 0
        ? `Password changed. Signed out of ${sessionsEnded} other ${sessionsEnded === 1 ? 'session' : 'sessions'}.`
        : 'Password changed.');
    } catch (err) {
      setPasswordError(err.message || 'Failed to change password');
    } finally {
      setPasswordSaving(false);
    }
  };

  const openDeleteModal = () => {
    setDeletePassword('');
    setDeleteError('');
    setDeleteModalOpen(true);
  };

  const closeDeleteModal = () => {
    if (deleteLoading) return;
    setDeleteModalOpen(false);
    setDeletePassword('');
    setDeleteError('');
  };

  const handleDeleteAccount = async () => {
    if (!deletePassword) {
      setDeleteError('Please enter your password to confirm account deletion');
      return;
    }
    setDeleteLoading(true);
    setDeleteError('');
    try {
      await deleteAccount(deletePassword);
      setDeleteModalOpen(false);
    } catch (err) {
      setDeleteError(err.message || 'Failed to delete account');
    } finally {
      setDeleteLoading(false);
    }
  };

  const memberSince = user?.createdAt
    ? new Date(user.createdAt).toLocaleDateString(undefined, { year: 'numeric', month: 'long', day: 'numeric' })
    : null;

  return (
    <>
      <section id="profile-card" className="settings-panel settings-profile-card">
        <div className="settings-profile-header">
          <div className="settings-profile-avatar-wrap">
            <button
              type="button"
              className={`settings-profile-avatar-btn${avatarUploading ? ' uploading' : ''}`}
              onClick={() => avatarInputRef.current?.click()}
              disabled={avatarUploading}
              title="Change profile picture"
              aria-label="Change profile picture"
            >
              {user?.avatarUrl ? (
                <img src={user.avatarUrl} alt="" className="settings-profile-avatar-img" />
              ) : (
                <span className="settings-profile-avatar-initials">{initialsFor(user)}</span>
              )}
              <span className="settings-profile-avatar-overlay">
                {avatarUploading ? <span className="settings-btn-spinner" role="status" aria-label="Uploading" /> : 'Edit'}
              </span>
            </button>
            <span className="settings-profile-avatar-badge" aria-hidden="true"><Camera size={14} /></span>
          </div>
          <input ref={avatarInputRef} type="file" accept="image/jpeg" onChange={handleAvatarChange} hidden />
          <div className="settings-profile-info">
            <h2 className="settings-profile-name">{fullNameFor(user)}</h2>
            <span className="settings-profile-username">{user?.username}</span>
            {memberSince && <span className="settings-profile-member-since">Member since {memberSince}</span>}
          </div>
          {user?.isAdmin && <span className="settings-pill on settings-profile-role">Admin</span>}
        </div>
        {avatarError && <div className="settings-inline-error">{avatarError}</div>}
      </section>

      <SettingsCard icon={KeyRound} id="sign-in-card" title="Sign-in" description="How you get into Journey.">
        {passwordNotice && <div className="settings-connection-status success">{passwordNotice}</div>}
        <div id="password-row" className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Password</span>
            <span className="settings-item-detail">Changing it signs out your other browsers. Paired devices keep working.</span>
          </div>
          <button
            type="button"
            className="settings-btn settings-btn-secondary"
            onClick={() => { setPasswordNotice(''); setPasswordModalOpen(true); }}
          >
            Change password
          </button>
        </div>
        <div id="sign-out-row" className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Sign out</span>
            <span className="settings-item-detail">Sign out of Journey in this browser.</span>
          </div>
          <button type="button" className="settings-btn settings-btn-secondary settings-btn-icon" onClick={logout}>
            <LogOut size={15} /> Sign out
          </button>
        </div>
      </SettingsCard>

      <SettingsCard icon={TriangleAlert} id="danger-zone-card" title="Danger zone" tone="danger">
        <div className="settings-row">
          <div className="settings-item-copy">
            <span className="settings-item-title">Delete account</span>
            <span className="settings-item-detail">
              Permanently removes your journeys, waypoints, photos, pairing tokens and profile. This can&apos;t be undone.
            </span>
          </div>
          <button type="button" className="settings-btn settings-btn-danger" onClick={openDeleteModal}>
            Delete account
          </button>
        </div>
      </SettingsCard>

      <Modal open={passwordModalOpen} onClose={closePasswordModal}>
        <form onSubmit={handleChangePassword}>
          <div className="modal-header">
            <h3>Change Password</h3>
          </div>
          <div className="modal-body">
            <p>Your other browsers will be signed out. Paired devices keep working.</p>
            {/* Lets a password manager file the new password under the right account. */}
            <input type="text" name="username" autoComplete="username" value={user?.username || ''} readOnly hidden />
            <label className="settings-field-label" htmlFor="current-password">Current password</label>
            <input
              id="current-password"
              className="modern-input"
              type="password"
              value={passwordForm.current}
              onChange={(e) => setPasswordForm(form => ({ ...form, current: e.target.value }))}
              autoComplete="current-password"
              disabled={passwordSaving}
              required
            />
            <label className="settings-field-label" htmlFor="new-password" style={{ marginTop: 12 }}>New password</label>
            <input
              id="new-password"
              className="modern-input"
              type="password"
              value={passwordForm.next}
              onChange={(e) => setPasswordForm(form => ({ ...form, next: e.target.value }))}
              autoComplete="new-password"
              minLength={8}
              placeholder="At least 8 characters"
              disabled={passwordSaving}
              required
            />
            <label className="settings-field-label" htmlFor="confirm-new-password" style={{ marginTop: 12 }}>New password again</label>
            <input
              id="confirm-new-password"
              className="modern-input"
              type="password"
              value={passwordForm.confirm}
              onChange={(e) => setPasswordForm(form => ({ ...form, confirm: e.target.value }))}
              autoComplete="new-password"
              disabled={passwordSaving}
              required
            />
            {passwordError && <div className="settings-inline-error" role="alert">{passwordError}</div>}
          </div>
          <div className="modal-buttons">
            <button type="button" className="modal-btn modal-btn-cancel" onClick={closePasswordModal} disabled={passwordSaving}>
              Cancel
            </button>
            <button type="submit" className="modal-btn modal-btn-confirm" disabled={passwordSaving}>
              {passwordSaving ? 'Saving...' : 'Change Password'}
            </button>
          </div>
        </form>
      </Modal>

      <Modal open={deleteModalOpen} onClose={closeDeleteModal}>
        <div className="modal-header">
          <h3>Delete Account</h3>
        </div>
        <div className="modal-body">
          <p>This action is permanent. All data associated with your account will be removed.</p>
          <label className="settings-field-label" htmlFor="confirm-delete-password">Confirm with your password</label>
          <input
            id="confirm-delete-password"
            className="modern-input"
            type="password"
            value={deletePassword}
            onChange={(e) => setDeletePassword(e.target.value)}
            autoComplete="current-password"
            placeholder="Enter your password"
            disabled={deleteLoading}
          />
          {deleteError && <div className="settings-inline-error">{deleteError}</div>}
        </div>
        <div className="modal-buttons">
          <button className="modal-btn modal-btn-cancel" onClick={closeDeleteModal} disabled={deleteLoading}>
            Cancel
          </button>
          <button
            className={`modal-btn modal-btn-delete${deleteLoading ? ' loading' : ''}`}
            onClick={handleDeleteAccount}
            disabled={deleteLoading}
          >
            <span className="btn-text">Delete Account</span>
            <span className="btn-loader" />
          </button>
        </div>
      </Modal>
    </>
  );
}
