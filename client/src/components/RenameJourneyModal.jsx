import { useState } from 'react';
import { Pencil, Sparkles } from 'lucide-react';
import Modal from './Modal';
import { renameRoute, resetRouteName } from '../api/journeys';
import { useToast } from '../context/ToastContext';
import './RenameJourneyModal.css';

// `onNameChange(routeId, { name, nameSource })` runs before the save, and again with the old name if it fails.
export default function RenameJourneyModal({ route, open, onClose, onNameChange }) {
  const toast = useToast();
  const [value, setValue] = useState('');
  const [wasOpen, setWasOpen] = useState(false);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) setValue(route?.name || '');
  }

  const handleRename = async () => {
    onClose();
    const newName = value.trim();
    if (!route || !newName || newName === route.name) return;

    const { id, name, nameSource } = route;
    onNameChange(id, { name: newName, nameSource: 'user' });
    const tid = toast.loading('Renaming journey...');
    try {
      await renameRoute(id, newName);
      toast.success('Journey renamed');
    } catch (err) {
      console.error(err);
      toast.error('Failed to rename journey');
      onNameChange(id, { name, nameSource });
    } finally {
      toast.dismiss(tid);
    }
  };

  const handleReset = async () => {
    onClose();
    if (!route) return;
    try {
      const { name, nameSource } = await resetRouteName(route.id);
      onNameChange(route.id, { name, nameSource });
      toast.success('Name removed');
    } catch (err) {
      console.error(err);
      toast.error(err.message || 'Could not remove the name');
    }
  };

  return (
    <Modal open={open} onClose={onClose}>
      <div className="modal-header rename-header">
        <Pencil size={24} />
        <h3>Rename Journey</h3>
      </div>
      <div className="modal-body">
        <p>Enter a new name for this journey.</p>
        {route?.nameSource === 'predicted' && (
          <p className="rename-predicted-note">
            <Sparkles size={14} aria-hidden="true" />
            <span>
              Named automatically from journeys like this one. Renaming it teaches Journey for next time.{' '}
              <button type="button" className="rename-predicted-remove" onClick={handleReset}>Remove this name</button>
            </span>
          </p>
        )}
        <input
          type="text"
          className="modern-input"
          placeholder="New journey name..."
          autoComplete="off"
          value={value}
          onChange={(e) => setValue(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter') handleRename(); }}
          autoFocus
        />
      </div>
      <div className="modal-buttons">
        <button className="modal-btn modal-btn-cancel" onClick={onClose}>Cancel</button>
        <button className="modal-btn modal-btn-confirm" onClick={handleRename}>
          <span className="btn-text">Rename</span>
          <span className="btn-loader" />
        </button>
      </div>
    </Modal>
  );
}
