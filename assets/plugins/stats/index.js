/*
 * Statistics Module (built-in plugin, API v3).
 *
 * Renders the home-screen card using only the public TodoBridge read API —
 * the exact same API any third-party plugin gets. No private channel, no
 * direct Dart access. This proves the host API is sufficient to build the
 * app's own statistics feature.
 */
function render() {
  var todo = require('todo');
  var stats = todo.stats.get();
  var todayTasks = todo.tasks.today();

  var total = todayTasks.length;
  var done = 0;
  for (var i = 0; i < total; i++) {
    if (todayTasks[i].done) done++;
  }
  var progress = total === 0 ? 0 : done / total;

  return {
    done: done,
    total: total,
    progress: progress,
    streakDays: stats.streakDays || 0
  };
}

function describe() {
  return {
    contributes: {
      homeCards: [{
        id: 'daily-stats',
        handler: 'render',
        icon: 'auto_graph'
      }]
    }
  };
}

module.exports = { render: render, describe: describe };
