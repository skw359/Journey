'use strict';

/**
 * Preload for the main SPA window. The web client does not depend on this; it only
 * exposes an optional native bridge (window.journeyDesktop) and hardens desktop-only edge cases.
 */

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('journeyDesktop', {
    isDesktop: true,
    getInfo: () => ipcRenderer.invoke('journey:get-info'),
    getDataStatus: () => ipcRenderer.invoke('journey:data-status'),
    onDataStatus: (cb) => {
        const listener = (_e, status) => { try { cb(status); } catch { /* noop */ } };
        ipcRenderer.on('journey:data-status', listener);
        return () => ipcRenderer.removeListener('journey:data-status', listener);
    },
    openExternal: (url) => ipcRenderer.invoke('journey:open-external', url),
    changeServer: () => ipcRenderer.invoke('journey:reload'), // handled by menu; kept for parity
    reload: () => ipcRenderer.invoke('journey:reload'),
    openLogs: () => ipcRenderer.invoke('journey:open-logs'),
    setPrefs: (prefs) => ipcRenderer.invoke('journey:set-prefs', prefs),
});

// The first-run / "Change Server" page is served into this same window at
// journey://app/__setup, so it shares this preload.
contextBridge.exposeInMainWorld('journeySetup', {
    getInfo: () => ipcRenderer.invoke('journey:get-info'),
    test: (url) => ipcRenderer.invoke('journey:test-server', url),
    save: (url) => ipcRenderer.invoke('journey:save-server', url),
    setPrefs: (prefs) => ipcRenderer.invoke('journey:set-prefs', prefs),
    openExternal: (url) => ipcRenderer.invoke('journey:open-external', url),
});

// Stop a file dropped outside the photo dropzone from navigating the window to file://…
// Only the default action is cancelled; the dropzone still reads files during bubbling.
window.addEventListener('dragover', (e) => { e.preventDefault(); }, false);
window.addEventListener('drop', (e) => { e.preventDefault(); }, false);
