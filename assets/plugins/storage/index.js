/*
 * Storage Module — a built-in plugin (API v3.3).
 *
 * Manages the 500MB storage budget shared by installed (non-built-in) plugins.
 * Built-ins are host functionality and never consume a share. This plugin
 * contributes the "Storage" entry at the top of the Settings page; tapping it
 * invokes openStorage(), which navigates through the public nav API.
 *
 * Every capability the host uses to manage storage is also exposed here via
 * the public bridge (storage.info / storage.admin.*). The host stamps caller
 * identity on each intent, so only builtin.storage may run the privileged
 * admin actions — a third-party plugin calling them is rejected by the host,
 * never trusted by a JS-side check.
 */

function describe() {
  return {
    apiVersion: require('todo').version,
    contributes: {
      settingsEntries: [
        { id: 'storage', title: { en: 'Storage', zh: '存储' }, icon: 'storage', handler: 'openStorage' }
      ]
    }
  };
}

// Navigate to the host-rendered storage management page through the public
// nav intent — the same surface any plugin can use.
function openStorage() {
  require('todo').nav.openStorage();
  return { ok: true };
}

// The read side is public to every plugin via storage.info(); the admin side
// is privileged but demonstrated through the same bridge for completeness.
function overview() {
  return { ok: true, rows: require('todo').storage.admin.overview() };
}

function limits() {
  var info = require('todo').storage.info();
  return {
    ok: true,
    totalLimitBytes: info.totalLimitBytes,
    minQuotaBytes: info.minQuotaBytes,
    defaultQuotaBytes: info.defaultQuotaBytes
  };
}

function setQuota(input) {
  var pluginId = input && input.pluginId;
  var bytes = input && input.bytes;
  if (!pluginId || typeof bytes !== 'number') return { ok: false };
  var result = require('todo').storage.admin.setQuota(pluginId, bytes);
  return { ok: !!result };
}

function clearCache(input) {
  var pluginId = input && input.pluginId;
  if (!pluginId) return { ok: false };
  var result = require('todo').storage.admin.clearCache(pluginId);
  return { ok: !!result };
}

module.exports = {
  describe: describe,
  openStorage: openStorage,
  overview: overview,
  limits: limits,
  setQuota: setQuota,
  clearCache: clearCache
};
