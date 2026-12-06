/*
 * Quick Actions (built-in plugin, API v3.2).
 *
 * Every shortcut is executed through the public TodoBridge namespace API —
 * the exact same surface a third-party plugin gets. This proves the host API
 * is sufficient to build the app's own shortcut tray with no private channel.
 *
 * v1.1.0: contributions are now dynamic. describe() builds the shortcut list
 * from the current plugin state, and the list is refreshed at runtime with
 * plugins.setContributions() after a toggle. This exercises the API 3.2
 * dynamic-contribution path the host renders.
 */
function statsEnabled() {
  var list = require('todo').plugins.all();
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === 'builtin.stats') return !!list[i].enabled;
  }
  return false;
}

function buildActions(enabled) {
  var actions = [
    { id: 'new-task', title: { en: 'New task', zh: '新建任务' }, icon: 'add', handler: 'newTask' },
    { id: 'my-day', title: { en: 'My Day', zh: '我的一天' }, icon: 'wb_sunny', handler: 'openMyDay' },
    { id: 'important', title: { en: 'Important', zh: '重要' }, icon: 'star', handler: 'openImportant' },
    { id: 'planned', title: { en: 'Planned', zh: '计划内' }, icon: 'calendar_month', handler: 'openPlanned' },
    { id: 'tasks', title: { en: 'Tasks', zh: '任务' }, icon: 'checklist', handler: 'openTasks' },
    { id: 'focus-25', title: { en: 'Focus 25m', zh: '专注 25 分钟' }, icon: 'bolt', handler: 'focus25', args: { minutes: 25 } }
  ];
  // A contributed shortcut appears only while the Statistics module is on —
  // the host re-renders the tray from this list with no restart required.
  if (enabled) {
    actions.push({ id: 'focus-50', title: { en: 'Focus 50m', zh: '专注 50 分钟' }, icon: 'auto_graph', handler: 'focus50', args: { minutes: 50 } });
  }
  actions.push({
    id: 'toggle-stats',
    title: enabled ? { en: 'Statistics on', zh: '统计已开启' } : { en: 'Statistics', zh: '统计模块' },
    icon: 'auto_graph',
    handler: 'toggleStats'
  });
  return actions;
}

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

function focus50() {
  require('todo').stats.logMinutes('focus', 50);
  return { ok: true, minutes: 50 };
}

function toggleStats() {
  var todo = require('todo');
  var next = !statsEnabled();
  todo.plugins.toggle('builtin.stats', next);
  // Refresh this plugin's own contributions so the tray reflects the new
  // state immediately. The host stamps the caller id — no cross-plugin writes.
  todo.plugins.setContributions({ quickActions: buildActions(next) });
  return { ok: true, enabled: next };
}

function describe() {
  return {
    apiVersion: require('todo').version,
    contributes: {
      quickActions: buildActions(statsEnabled())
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
  focus50: focus50,
  toggleStats: toggleStats
};
