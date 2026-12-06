# Roadmap / Deferred Work

Ideas and designs that are deliberately postponed. Nothing here is scheduled
for implementation. Each entry records the decision, the reasoning, and enough
design detail to resume later without re-deriving it.

## Storage governance module (deferred 2026-12-06)

**Status:** Deferred. The user decided to postpone this on 2026-12-06, right
after API 3.1 shipped per-plugin storage (`storage.get/put/remove`). Do not
start it without an explicit go-ahead.

**Background.** API 3.1 added one isolated JSON document per plugin, injected
per invocation and written back via `storagePut` / `storageRemove` intents, with
a hard-coded 64 KB cap enforced by the host. The idea below is to add a
governance layer on top: per-plugin space management and read/write bans.

**Key insight — why not copy the Network Module pattern.** The Network Module is
a *capability*: turning it off removes all side effects and leaves no state, so
"off means purely local" is clean. Storage is *state*: the data still lives on
disk when access is cut off, and a plugin whose core depends on storage (e.g.
Day Tracker) would break on its next handler call. A "data exists but is
unreadable" half-state is much harder to explain than clean disconnection.
Therefore: keep the storage primitive resident in the host, and make only the
governance layer an optional module.

**Proposed design if resumed:**

| Layer | Location | Responsibility |
|---|---|---|
| Primitive | Host, always resident | `storage.get/put/remove`, as permanent as `tasks`/`lists` |
| Governance | Built-in module (toggleable, non-removable) | Contributes settings UI only, no tab |
| Policy | Host-persisted | Per-plugin read/write switches + quota, stored alongside `pluginStorage` |

**Permission semantics** (enforcement stays in the host so plugins cannot
bypass it, same idea as the HTTP gateway):

- **Ban read:** inject `__TODO_STORAGE__` as `{}` so the plugin sees empty data
  and degrades gracefully. Do **not** throw — an exception would crash the
  plugin handler.
- **Ban write:** reject `storagePut` / `storageRemove` at applyIntent time,
  returning `false`.
- The two switches are independent and combinable (e.g. read-only).

**Space management:**

- Settings page lists each plugin's byte usage.
- Replace the hard-coded 64 KB cap with a per-plugin configurable quota
  (default stays 64 KB).
- Provide a clear/purge entry point.

**Versioning:** if new `todo.storageAdmin.*` methods or intents are added, treat
it as an API 3.2 additive change → app v0.14.0, **no `!`** (non-breaking).

**Open questions to settle before implementing:**

1. Governance module on by default? (Recommended: on — it is a management UI,
   not a capability switch; off by default hides the entry point.)
2. When the governance module is turned off, do configured policies keep
   effect? (Recommended: yes — "off" means hide the UI, not silently unlock a
   read-banned plugin.)
3. What happens to data already over quota after the quota is lowered?
   (Recommended: read-only, ban writes, do not delete — avoid data loss.)
