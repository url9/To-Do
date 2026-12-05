/*
 * Network Module — a built-in, toggle-only capability plugin.
 *
 * It contributes no tabs, cards or quick actions. Its sole purpose is to be
 * the on/off switch for the controlled HTTP gateway in the host: when this
 * plugin is enabled the host opens the gateway and plugins may call
 * todo.net.fetch()/batch()/stream(); when disabled the gateway closes, cancels
 * every in-flight request and rejects pending Promises, so no plugin can reach
 * the network at all.
 *
 * The actual request machinery lives in the host (Dart), not here — a plugin
 * cannot bypass the gateway because the JS sandbox has no other egress.
 */

function describe() {
  return {
    contributes: {}
  };
}

module.exports = { describe: describe };
