/*
 * Quick Actions (built-in plugin, API v3).
 *
 * Every shortcut is executed through the public TodoBridge namespace API (v3)
 * — the exact same surface a third-party plugin gets. This proves the host API
 * is sufficient to build the app's own shortcut tray with no private channel.
 */
function newTask() {
  require('todo').nav.openCompose();
  return { ok: true };
}

function openMyDay() {
  require('todo').nav.openSmartList('myDay');
  return { ok: true };
}

function openImportant() {
  require('todo').nav.openSmartList('important');
  return { ok: true };
}

function openPlanned() {
  require('todo').nav.openSmartList('planned');
  return { ok: true };
}

function openTasks() {
  require('todo').nav.openSmartList('tasks');
  return { ok: true };
}

function focus25(input) {
  var minutes = input && input.minutes ? input.minutes : 25;
  require('todo').stats.logMinutes('focus', minutes);
  return { ok: true, minutes: minutes };
}

function toggleStats() {
  var todo = require('todo');
  var list = todo.plugins.all();
  var enabled = false;
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === 'builtin.stats') enabled = list[i].enabled;
  }
  todo.plugins.toggle('builtin.stats', !enabled);
  return { ok: true, enabled: !enabled };
}

function describe() {
  return {
    apiVersion: require('todo').version,
    contributes: {
      quickActions: [
        { id: 'new-task', handler: 'newTask', icon: 'add' },
        { id: 'my-day', handler: 'openMyDay', icon: 'wb_sunny' },
        { id: 'important', handler: 'openImportant', icon: 'star' },
        { id: 'planned', handler: 'openPlanned', icon: 'calendar_month' },
        { id: 'tasks', handler: 'openTasks', icon: 'checklist' },
        { id: 'focus-25', handler: 'focus25', icon: 'bolt' },
        { id: 'toggle-stats', handler: 'toggleStats', icon: 'auto_graph' }
      ]
    }
  };
}

module.exports = {
  describe: describe,
  newTask: newTask,
  openMyDay: openMyDay,
  openImportant: openImportant,
  openPlanned: openPlanned,
  openTasks: openTasks,
  focus25: focus25,
  toggleStats: toggleStats
};
