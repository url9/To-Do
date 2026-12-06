# Deferred Ideas / Parked Notes

Ideas that came up but were not acted on. This is a **note, not a commitment**:
nothing here is scheduled, and an entry may never be implemented at all. Each
note only preserves the reasoning and design sketch so that, if it is ever
revisited, it does not have to be re-derived from scratch.

## Storage-governance idea (parked 2026-12-06, undecided)

**Status:** Parked, no decision to implement. Recorded on 2026-12-06 right
after API 3.1 shipped per-plugin storage (`storage.get/put/remove`). Whether
this will ever be built is **not decided — it may well never be implemented**.
Do not start it without an explicit go-ahead.

**Where the idea came from.** API 3.1 added one isolated JSON document per
plugin, injected per invocation and written back via `storagePut` /
`storageRemove` intents, with a hard-coded 64 KB cap enforced by the host. The
idea was to optionally add a governance layer on top: per-plugin space
management and read/write bans. This is recorded as a possible direction only,
not as a planned feature.

**Key consideration — why not copy the Network Module pattern.** The Network
Module is a *capability*: turning it off removes all side effects and leaves no
state, so "off means purely local" is clean. Storage is *state*: the data still
lives on disk when access is cut off, and a plugin whose core depends on storage
(e.g. Day Tracker) would break on its next handler call. A "data exists but is
unreadable" half-state is much harder to explain than clean disconnection. If
this area is ever explored, the likely shape would be to keep the storage
primitive resident in the host and make only a governance layer optional.

**Design sketch (reference only — not a plan to build):**

| Layer | Location | Responsibility |
|---|---|---|
| Primitive | Host, always resident | `storage.get/put/remove`, as permanent as `tasks`/`lists` |
| Governance | Built-in module (toggleable, non-removable) | Contributes settings UI only, no tab |
| Policy | Host-persisted | Per-plugin read/write switches + quota, stored alongside `pluginStorage` |

**Permission semantics** (if this were ever implemented, enforcement would
stay in the host so plugins cannot bypass it, same idea as the HTTP gateway):

- **Ban read:** inject `__TODO_STORAGE__` as `{}` so the plugin sees empty data
  and degrades gracefully. Do **not** throw — an exception would crash the
  plugin handler.
- **Ban write:** reject `storagePut` / `storageRemove` at applyIntent time,
  returning `false`.
- The two switches are independent and combinable (e.g. read-only).

**Space management** (idea only):

- Settings page lists each plugin's byte usage.
- Replace the hard-coded 64 KB cap with a per-plugin configurable quota
  (default stays 64 KB).
- Provide a clear/purge entry point.

**Versioning (only if it ever happens):** if new `todo.storageAdmin.*` methods
or intents are added, treat it as an additive change (next free API/app
version at the time — API 3.2 / v0.14.0 are already used by dynamic
contributions), **no `!`** (non-breaking).

**Open questions (unresolved; no decision has been made on any of them):**

1. Governance module on by default? (Leaning: on — it is a management UI, not
   a capability switch; off by default hides the entry point.)
2. When the governance module is turned off, do configured policies keep
   effect? (Leaning: yes — "off" means hide the UI, not silently unlock a
   read-banned plugin.)
3. What happens to data already over quota after the quota is lowered?
   (Leaning: read-only, ban writes, do not delete — avoid data loss.)
