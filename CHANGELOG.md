# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.25.0] - 2026-12-20

### Added (Bridge API 3.11.0, non-breaking)

- **Bridge API 3.11.0.** No `require('todo')` method, option or field changed —
  the namespace surface is identical. Both additions are host-side capabilities;
  absent fields keep the prior rendering byte-for-byte.

- **Generic card `badges` block.** A card payload may carry a `badges` block:
  an optional header (host l10n default, overridable via `title`), an
  `unlockedCount`, and `groups` of badge tiles. Each badge has `id`, `title`,
  `desc`, `image`, `icon`, `unlocked`, `unlockedAt` and
  `progress: { value, total, label }`, all optional. Unlocked tiles show the
  image with the `unlockedAt` caption; locked tiles reuse the same image with a
  grayscale + opacity treatment and the `progress.label` caption. The host
  attaches no meaning to ids or titles — every label and state is plugin-owned.
- **Generic plugin image assets.** A plugin archive may bundle binary resources
  under `assets/`. The host extracts them into dedicated, per-plugin
  SharedPreferences entries (base64) and resolves them for widgets via
  `PluginManager.resolveAssetBytes(pluginId, path)`; bytes never enter the JS
  heap or the plugin record. Assets are cleared on reinstall and uninstall.
  Paths are strictly validated (slash-separated `[A-Za-z0-9._-]+` segments, no
  traversal or absolute paths) and each asset is capped at 2 MiB. Missing or
  corrupt assets degrade to a circular icon. This is a generic mechanism used
  by widget code only — it is not exposed through `require('todo')`.

## [0.24.0] - 2026-12-19

### Added (Bridge API 3.10.0, non-breaking)

- **Bridge API 3.10.0.** No `require('todo')` method, option or field changed —
  the namespace surface is identical. Every new field is an optional payload
  addition; absent fields keep the prior rendering.

- **Generic card calendar month layout.** A card `calendar` may set
  `"layout": "month"` to render a month grid (weekday headers, day numbers from
  each cell's `date`, heat tint, an outlined `today` and an `achieved`/`tracked`
  summary) so the standalone month calendar section can retire. `layout` defaults
  to `"strip"`, which keeps the historical heat strip byte-for-byte unchanged.
- **Timeline today-focus header.** A `timeline` section may carry `now`, `next`,
  `tasksDone` and `tasksOpen` to render a compact focus row; `now` is highlighted.
  Each span may set `"deletable": false` to hide its delete button even when a
  `deleteHandler` is present. All fields are optional; absent fields keep the
  prior rendering.

## [0.23.0] - 2026-12-18

### Added (Bridge API 3.9.0, non-breaking)

- **Generic data grid section.** A tabView handler may return a `grid` block
  to render a domain-free table: plugin-supplied `columns` and `rows` (each with
  a localized label), and `cells` holding `{ text, tone }` (or a null
  placeholder). `tone` is an opaque non-negative band index the host maps onto
  its single-hue palette — the host assigns no category meaning to it. Row and
  column order, counts and all text are entirely plugin-controlled; the host
  sorts, deduplicates and interprets nothing.
- **Row, column and single-cell emphasis.** `activeColumn` / `activeRow` are
  plain zero-based indices (`-1` = none) the host emphasizes, and `activeCells`
  is a list of `{ row, column }` coordinates each drawn with an emphasis ring.
  These may be combined; the host never interprets why a region is active.
- **Grid actions and navigation.** A `grid` block may carry generic `actions`
  that reuse the existing openForm seam (inline `openForm` or a handler whose
  result contains one), so an import/edit action opens a form and refreshes the
  grid on submit. The section is anchored at `grid` (or its own `anchor`), so a
  plugin tab's `tabSidebar` row with `target: "grid"` scrolls to it; an
  unrecognized key is ignored harmlessly.

These are additive payload-schema changes recorded as Bridge API 3.9.0. No
`require('todo')` method, option or field changed.

## [0.22.0] - 2026-12-17

### Added (Bridge API 3.8.0, non-breaking)

- **Cards render in their plugin tab by default.** A `contributes.cards` entry
  may now set `"mirrorToHome": true` to also appear on the home screen. The home
  list consumes only cards that explicitly opt in, so a plugin can keep its
  generic cards tab-only. `contributes.homeCards` remain home-only by definition
  and carry no such flag. This makes render placement a host-decided,
  plugin-requested choice rather than an unconditional home mirror.
- **Generic per-tab sidebar.** A tabView handler may return a `tabSidebar`
  block (`menuIcon` + generic `items` of `id`/`label`/`icon`/`target`) to give
  that one plugin tab its own section navigation. A button to the left of the
  tab title opens a drawer; tapping a row scrolls the tab body to a named
  section/card anchor. It is entirely separate from the host `NavigationBar`
  and any app-level drawer, and disappears with the tab. Every label, icon and
  target comes from the plugin; the host attaches no business meaning.
- **Card `anchor`.** A generic card payload may declare an `anchor` id so a tab
  sidebar item can scroll to it. Built-in section anchors are the payload keys
  `goals`, `board`, `timeline`, `calendar`, `habits`, `schedule`.

These are additive contribution/payload-schema changes recorded as Bridge API
3.8.0. No `require('todo')` method, option or field changed.

## [0.21.0] - 2026-12-11

### Added (non-breaking)

- **Generic, domain-free cards.** Plugins can contribute `contributes.cards`,
  each backed by a handler whose result supplies the content. The host renders
  only generic sections — `metrics`, `progress`, `chart`, `calendar`, `actions`
  — so no business vocabulary (vocab, trends, habits, ...) lives in the host;
  plugins express their own domain with these primitives. A card handler may
  also return an `openForm` descriptor.
- **Generic `openForm`.** Any quick-action or card-action handler can return
  `data.openForm` (`getHandler` / `saveHandler` / `basePayload`) to open the
  shared two-phase form, so every shortcut can be a form entry point.
- **Configurable heat levels.** A `calendar` section may declare `heatLevels`;
  the host defaults to `[30, 60, 120]`. A trend section is enabled simply by the
  plugin supplying it — there is no dedicated toggle.
- **Tab roles.** A contributed tab may declare `role: primary | secondary` and
  a `closable` hint. The host caps each plugin at one primary and two secondary
  tabs via named constants and never lets a plugin close its own tab. Tabs with
  no `role` keep positional behaviour.
- **`cards` contribution** added to the `setContributions` allowlist with
  host-stamped caller identity. Built-in plugins and existing
  `{done,total,streakDays}` home cards are unchanged.

No `require('todo')` method, option or field changed, so the Bridge API stays
at 3.7.0.

## [0.20.0] - 2026-12-09

### Changed (Bridge API 3.7.0, non-breaking)

- **A synchronous infinite loop in a plugin can no longer freeze the app.**
  Since 0.17.0 the runtime documented its isolation as *cooperative*: plugin
  JavaScript ran on the UI isolate, so `evaluate` was a synchronous call the host
  could not interrupt and a handler stuck in `while (true) {}` blocked every
  sandbox — the whole app — until the 30 s handler timeout abandoned it. Each
  plugin's QuickJS context now lives on **its own Dart isolate**, so a runaway
  handler burns a thread of its own while the UI keeps painting, and the run can
  be stopped from outside instead of waited out.
- **New `lib/services/plugin_engine.dart` — the execution seam.** `PluginEngine`
  is the only way the driver reaches JS (`evaluate`, `pump`, `dispose`, all
  futures). `IsolatePluginEngine` is the production implementation: it spawns one
  worker isolate per plugin (`xhr: false` is re-asserted inside the worker, so the
  security boundary did not move), hands it the QuickJS runtime, and supervises
  every request. `InProcessPluginEngine` keeps the same interface on the calling
  isolate for tests that inject a fake context.
- **Preemption is a supervisor CPU budget, not a JS interrupt.** One evaluation or
  microtask pump may take `kEngineCpuBudget` (10 s) before the supervisor calls
  `isolate.kill(priority: Isolate.immediate)`; the flutter_js `timeout:` option
  cannot serve here because its interrupt callback is Dart code and the worker
  cannot run Dart while it is inside the native call that started the loop. A
  killed run fails with `handler killed: exceeded 10000ms of JavaScript CPU time`
  rather than returning an empty result, so a preempted plugin is distinguishable
  from a plugin that returned nothing.
- **A killed sandbox is never reused.** `PluginRuntime._sandboxFor` drops a dead
  engine and builds a fresh isolate, so the next handler of that plugin starts from
  a clean context; other plugins keep theirs and are unaffected. The LRU bound
  (`kMaxLiveSandboxes`, 8) now bounds live isolates as well as native heaps.
- **Injection order is preserved across the round-trip.** Host results (`__todoSettle`,
  `__todoSettleValue`, `__todoSettleAll`, `__todoPushChunk`) are chained per sandbox,
  so two responses landing at once still reach the shim in the order the host
  produced them, and `_invoke` flushes that chain before reading the final
  `__TODO_ASYNC_STATE__`.
- **Costs, stated honestly:** one thread per live plugin context, isolate startup
  on a plugin's first handler call, and an isolate killed while inside a native
  QuickJS call keeps that thread until the call returns — for a truly endless loop,
  until the process exits. Nothing about the plugin-facing API changed: no method,
  option or field was added, and `TodoBridge.version` moves to `3.7.0` to record the
  new host behavior (`handler killed:` reason, guaranteed-fresh context after it).
- **Tests.** `test/plugin_engine_test.dart` covers the bookkeeping with a fake
  engine anywhere (death surfaces as the invoke error, the dead sandbox is dropped
  and disposed, a fresh engine is built on the next run, another plugin's engine is
  left alone) and the preemption itself against the real library, gated on
  `LIBQUICKJSC_TEST_PATH`: `1 + 1` off-isolate, a script that needs seconds killed
  inside a 200 ms budget, and an end-to-end `PluginRuntime.invoke` of a spinning
  handler whose host isolate is still ticking. `test/bridge_contract_test.dart` now
  pins the invariant so a future refactor cannot quietly move plugin JS back onto
  the calling isolate.

## [0.19.1] - 2026-12-09

### Fixed (Bridge API 3.6.1, non-breaking)

- **A gateway response arrived empty.** `_PluginSandbox.settleFetch` and
  `settleValue` encoded their payload twice (`jsonEncode(jsonEncode(map))`), so
  the sandbox evaluated a *string* where the shim reads an object: `payload.status`,
  `payload.body` and `payload.headers` were `undefined` and every `net.fetch` /
  `net.batch` / `net.remote` response settled as `{ok: false, status: 0, body: ''}`,
  while `fs.*` and `job.start` resolved with a string instead of a map. Both now
  inject a single-encoded JSON object, the same shape `__TODO_HTTP_RESULTS__`
  already uses. (`__TODO_SNAPSHOT__` stays double-encoded on purpose — the bridge
  parses it back with `JSON.parse`.)
- **The reason a run was abandoned was lost.** `settleAll` injected the shutdown
  reason as a bare string, so `payload.error` was `undefined` and a plugin saw
  `network request failed` / `network closed` instead of `gateway disabled` or
  `handler timeout`. The reason now travels as `{ error: <reason> }`.
- **The shim normalizes what a host hands it.** A new `__todoPayload` runs at every
  settle entry point (`__todoSettle`, `__todoSettleValue`, `__todoSettleAll`,
  `__todoResponse`) and accepts an object, an escaped JSON string or a bare reason,
  so an older host build degrades to working values rather than an empty Response.
- **Why the suites missed it:** a Dart test only asserted on the string the host
  built and a Node test only asserted on the object it was handed by hand, so the
  two halves agreed with themselves and not with each other.
  `test/settle_payload_contract_test.dart` now closes that gap: the real
  `PluginRuntime` produces the real injection, and the shipped shim evaluates it in
  Node, asserting the plugin-visible `status` / `body` / rejection message. Each
  assertion fails against the pre-fix encoding.

## [0.19.0] - 2026-12-08

### Changed (Bridge API 3.6.0, non-breaking)

- **Every redirect hop is now checked against the network policy.**
  `HttpGateway.validateUrl` (HTTPS + the user's host allow-list) used to run
  only on the URL a plugin passed in, while `IoHttpTransport` let `dart:io`
  follow `Location` on its own — so one permitted host could bounce a plugin
  into a host the user never allowed, and because `net.remote` injects
  credentials host-side, that hop carried the remote's `Authorization` header
  with it. The transport now sets `followRedirects = false` on the socket and
  walks the chain itself, so the host sees every URL *before* the next request
  leaves the device (`HttpRequest.redirectPolicy`, supplied by the gateway for
  both `request()` and `stream()`).
- A hop that fails the policy is never contacted; the plugin's result carries
  the plain reason (`redirect not allowed: host not allowed`) instead of a
  wrapped `request failed:` message.
- The chain is capped at `IoHttpTransport.maxRedirects` (5); exceeding it fails
  with `too many redirects`. `301/302/303` continue as a bodyless `GET`,
  `307/308` keep method and body. `followRedirects: false` still returns the raw
  `3xx`, and a `3xx` with no usable `Location` (or a non-http scheme) ends the
  walk.
- `Authorization`, `Proxy-Authorization` and `Cookie` are dropped from the hop
  request as soon as the target host changes, so a remote's key or a session
  cookie cannot be handed to a third party. Other headers stay, because a
  same-host redirect is still the same service.
- No plugin-visible API change: no method, option or field was added or altered
  — only the boundary the existing `net.fetch` / `net.remote` / `net.stream`
  calls are enforced at. Bridge API advances to 3.6.0, application version to
  0.19.0.

## [0.18.0] - 2026-12-08

### Changed (Bridge API 3.5.0, non-breaking)

- **Every plugin runs in its own QuickJS context.** `PluginRuntime` used to own
  one shared `JavascriptRuntime`, so the host had to execute one handler at a
  time and a plugin parked on a slow request stalled every other plugin page
  until the 30 s safety timeout released it. Each plugin now gets a sandbox
  holding its own context plus the driver state that belongs to it — intent
  cursor, wake waiters, serialization lock. Handlers of different plugins
  interleave while they wait on the network or a host call; handlers of the same
  plugin stay serialized, because they share globals within one context.
- **Memory path.** Contexts are created lazily per plugin and kept LRU-bounded
  (eight live heaps by default; the coldest idle one is freed first). A plugin
  that is disabled, reinstalled or uninstalled gives up its context
  immediately — unless a run is in flight, in which case the run frees it on the
  way out. `dispose()` now calls flutter_js' real teardown: the previous
  `evaluate('close();')` ran a non-existent JS function and never freed the
  native `JSRuntime`/`JSContext`.
- **Injection path.** Every host injection is tagged with the handler run that
  asked for it. A gateway response that lands after its handler settled or timed
  out is dropped instead of being evaluated into a context that has moved on,
  and the stream subscriptions a run opened are cancelled when that run ends.
- Isolation is cooperative, not preemptive: `evaluate` is a synchronous call into
  QuickJS on the UI isolate, so a handler stuck in a *synchronous* JS loop still
  blocks every other sandbox until the handler timeout abandons it. Preempting
  that would require a host isolate per plugin.
- Application version advances to 0.18.0; the Bridge API stays at 3.5.0 (no
  plugin-visible API change).

## [0.17.1] - 2026-12-08

### Fixed (Bridge API 3.5.0, non-breaking)

- **A network-using plugin no longer freezes the app.** With the Network Module
  on, one plugin that fetched used to spin every plugin page at once, hang the
  host UI and never deliver the request. Three defects combined into that:
  - Plugin screens built their `FutureBuilder` future inside `build()`, so every
    rebuild queued a **new** handler run. Since gateway results notify, one
    completed request rebuilt the screen and re-queued the handler — a feedback
    loop over a runtime that executes one handler at a time. Handler runs now
    live in `PluginInvokeBuilder`, which runs once per input change, folds a
    refresh requested mid-run into a single follow-up, keeps showing the
    previous result while refreshing, and refreshes on an explicit token (the
    home card's done/total, the tab's month plus its reload counter).
  - The async driver polled the sandbox every 10 ms and re-serialized the whole
    intent queue each time. `evaluate` is a synchronous call into QuickJS, so
    that loop kept the UI isolate busy and starved the request completions it
    was waiting for — every handler then ran to the 30 s safety timeout. The
    driver now reads only the intents produced since the last tick and waits for
    the host injection that carries the result, with a 250 ms safety net.
  - Notifications are coalesced: a burst of gateway, OAuth or job results rebuilds
    the UI once per 60 ms instead of once per result, and identical concurrent
    `invokePlugin` calls are folded into a single run so a rebuild burst cannot
    pile up queued handlers.
- Application version advances to 0.17.1; the Bridge API stays at 3.5.0 (no
  plugin-visible API change).

## [0.17.0] - 2026-12-08

### Fixed (Bridge API 3.5.0, non-breaking)

- **HTTP results are isolated per plugin (cross-plugin privacy leak).**
  Completed gateway responses used to live in one shared snapshot table
  (`httpResults`), and `PluginRuntime` stripped every other per-plugin map
  except that one — so any plugin with the Network Module on could read
  another plugin's response bodies (up to 8 MiB each) with a single
  `net.results()` call, including `net.remote` traffic such as ima note
  contents and knowledge-base search results. Request ids are now namespaced
  by the host-stamped caller id: results are injected per plugin as
  `__TODO_HTTP_RESULTS__`, the shared table never reaches the sandbox, and
  `net.consume` / `net.cancel` / `net.cancelAll` only ever touch the caller's
  own requests. Two plugins may now also reuse the same request id.
- **OAuth results are isolated per plugin (same leak class).** An
  authorization code is now owned by the plugin that started the flow
  (host-stamped, a forged `pluginId` in the intent is ignored), injected per
  plugin as `__TODO_OAUTH_RESULTS__`, and `auth.consume` refuses a result owned
  by another plugin.
- **Job steps are judged by the response envelope, not only by HTTP status.**
  A job step used to count as successful whenever the transport reported a
  non-error status, so an API that answers `200 OK` with an error envelope
  (`{"code":110021,"msg":"throttled"}`) advanced the chain and the job ended
  `done` while the upload had in fact been rejected. A step may now declare
  `okWhen: { path, equals }` to judge the decoded JSON body (dotted paths,
  list indices; omit `equals` to require only a non-null value), a job may
  declare `retry.bodyCodes` and `retry.bodyPath` (default `code`) to retry on
  an envelope code in addition to `retry.codes` HTTP statuses, and the
  resolved code is exposed as `code` on every step result. A body that is not
  JSON is never envelope-judged.
- **A `bodyFile` upload is streamed from disk instead of being buffered.**
  `net.fetch({ bodyFile })` and a job step used to read the whole handle as
  base64 into JavaScript, hand it back to the host and decode it into a
  `List<int>` — a 200 MB upload therefore allocated several hundred MB and
  could OOM the app. The host now resolves the handle to its path
  (`PluginFileService.resolvePath`, TTL refreshed, no bytes read) and the
  transport pipes the file straight into the request with an exact
  `Content-Length`; text and byte bodies pin their length too. `net.remote`
  and remote job steps accept `bodyFile` as well (previously the handle was
  silently dropped and a bodyless request was sent), and an unknown or expired
  handle now fails with `file handle unavailable`.
- **`fs.read` only reads the requested range.** `offset`/`length` are served
  with `File.openRead(start, end)` instead of loading the whole file and
  slicing it, so probing a header of a large file stays cheap.
- **Jobs survive a restart and can be resumed.** Job metadata is persisted in
  its own document (`todo_jobs`, so a running chain never races the ordinary
  state write) — but never the step specs (they may carry headers, bodies and
  file handles) and never the result bodies, only `ok`/`status`/`code`/`error`.
  A job that was still running when the app died comes back as `interrupted`,
  and the new `job.resume(id, spec)` continues it after the steps that already
  succeeded: the step that failed, or that was still in flight, is re-run.
  Terminal transitions now emit an update, so the final state is persisted and
  the completion notification is actually delivered (it never fired before).
- **Platform capabilities are probed and reported.** A keystore or file-picker
  plugin that is not registered on the current platform used to throw straight
  into the sandbox. `SecureStoreService` now probes once at startup, exposes
  `available`, and every operation degrades to a typed failure (`set`/`remove`
  return `false`, `names`/`get` return empty) instead of throwing; `fs.pick`
  answers `{ cancelled: true, error: 'file picker unavailable' }` on a missing
  picker plugin. The new `capabilities` namespace (`get`/`has`) exposes
  `network`, `secrets`, `files`, `notifications`, `jobs`, `crypto` and `binary`
  in the snapshot, so a plugin can check before it promises the user a
  credential or a file dialog. A secret write that could not be stored is
  surfaced to the user in their own language.
- **Notifications honour the user's switch and the user's language.**
  `notify.show` is a no-op while Notifications are off (`notify.clear` still
  works so an earlier surface can be dismissed), a job can opt out with
  `notify: false`, and the job completion/failure titles and progress line are
  localized instead of hardcoded English. The storage screen's "last used"
  relative times are localized too.
- Application version advances to 0.17.0; Bridge API advances 3.4.0 → 3.5.0.

## [0.16.0] - 2026-12-07

### Added (Bridge API 3.4.0, non-breaking)

- **`secrets` — write-only, keystore-backed credentials.** `secrets.set/remove/
  list/has` store values in the platform keystore (Android
  EncryptedSharedPreferences, master key held by Android Keystore; iOS
  Keychain) via `flutter_secure_storage`. There is deliberately **no getter**:
  a plugin can store a credential and reference it, but can never read the
  plaintext back. Values never enter the snapshot, the persisted app-state
  document or `exportData`. `minSdk` is now 23 so storage never falls back to
  plaintext. `secrets` is a separate namespace from `storage`; plugin documents
  and the keystore are never mixed.
- **Declarative `remotes`.** `package.json` → `todoPlugin.remotes` declares an
  origin, static headers and header→secret-name mappings. `net.remote(id, path,
  body)` builds the URL from the declared origin (absolute paths rejected),
  injects the headers host-side and still goes through the single `HttpGateway`
  (HTTPS + allow-list + Network Module switch). JavaScript never sees a secret.
- **`secret` form field type.** The host-rendered form renders a password
  field; the value is written straight to the keystore and dropped from the
  values handed to the plugin.
- **`crypto`** — `hmac('sha1', key, data, {as})` and `digest('sha1', data,
  {as})`, implemented in pure JS (QuickJS has no crypto module), returning
  hex/base64. Enough for COS `q-sign-algorithm=sha1` request signing.
- **`net` binary + headers.** `net.fetch` accepts `bodyEncoding:'base64'`,
  `bodyFile` (file handle), `responseType:'text'|'base64'|'file'`,
  `timeoutMs`, `maxResponseBytes` and `followRedirects`; the response now
  exposes `headers`, `statusText`, `base64()`, `fileId` and `truncated`.
- **`fs` file handles.** `fs.pick/info/read/temp/remove` keep bytes on the host:
  plugins hold opaque ids (5-minute TTL, per-plugin, user-picked every time),
  never paths or bytes. `net.fetch({bodyFile})` streams a handle without
  loading it into the JS heap.
- **`job` background step chains.** `job.start/status/list/cancel` runs
  request/upload steps after the handler returns (so long uploads bypass the
  30s budget) with retry-on-status, progress and cancellation; state is
  mirrored into the snapshot.
- **`notify`** — `notify.show/clear` surfaces host notifications (presented
  non-modally by the shell).
- **`cache`** — alias of the per-plugin cache document (`storage.cache*`).
- **Shim encoders.** `TextEncoder`/`TextDecoder`/`atob`/`btoa` are now
  available for UTF-8 validation and base64 handling.
- Application version advances to 0.16.0; Bridge API advances 3.3.0 → 3.4.0.

## [0.15.0] - 2026-12-07

### Added (Bridge API 3.3.0, non-breaking)

- **Storage Module built-in plugin.** Manages the 500 MB (`500 × 1024 × 1024`
  bytes) storage budget shared by installed plugins. It contributes the
  **Storage** entry at the top of Settings (via the new `settingsEntries`
  contribution type) and a management page with per-plugin usage, a segmented
  bar labelled by plugin name, size / last-used sorting, a detail view
  (total / plugin / data / cache), cache clearing and per-plugin quota
  adjustment. Sizes drop insignificant trailing zeros (`475.10 → 475.1`).
- **Equal-share quotas.** The 500 MB ceiling is split evenly among installed
  (non-built-in) plugins; built-ins are host functionality and neither take a
  share nor appear in the management UI. The 64 KB per-plugin cap is replaced
  by the configurable quota; data + cache share one quota and the aggregate
  can never exceed 500 MB (over-limit changes are rejected host-side).
- **Bridge API 3.3.0** (non-breaking additions): `storage.cacheGet/cachePut/
  cacheRemove` (a second isolated cache document), `storage.info()` (caller-
  scoped limits + own usage), and a privileged `storage.admin.overview/
  setQuota/clearCache` surface available only to `builtin.storage`. Added
  `nav.openStorage()` and the `settingsEntries` contribution type. Every
  capability the host uses to manage storage is exposed through the same
  public API; caller identity is host-stamped on all intents so no plugin can
  touch another plugin's data, quota or cache.
- Application version advances to 0.15.0; Bridge API advances 3.2.0 -> 3.3.0.
- Built-in Storage Module version starts at 1.0.0.

## [0.14.0] - 2026-12-06

### Added (Bridge API 3.2.0, non-breaking)

- **Dynamic plugin contributions.** Plugins can declare `contributes` in JS via
  `describe()` (host now calls it at load as a baseline) and replace their own
  `quickActions` / `homeCards` / `goals` / `tabs` at runtime with
  `plugins.setContributions(partial)`. An empty array withdraws a type. The host
  stamps the caller id so overrides cannot cross plugins; overrides are
  persisted and survive reload/import/uninstall, while the `describe()` baseline
  refreshes each launch. The tray, home cards, tabs and the plugin screen's
  contribution counts all read the live value.
- **Built-in Quick Actions plugin upgraded to v1.1.0**: contributions are now
  built dynamically and the tray refreshes immediately when the Statistics
  module is toggled (demonstrating the API 3.2 path with the public API only).
- Application version advances to 0.14.0; Bridge API advances 3.1.0 -> 3.2.0.

## [0.13.1] - 2026-12-06

### Fixed

- Plugin goal tiles now show the row-supplied `title` when present, so
  user-created goals (which have no manifest entry) display their real name
  instead of their internal id. Manifest goals still fall back to the localized
  manifest title. No Bridge API change (still 3.1.0).

## [0.13.0] - 2026-12-05

### Added (Bridge API 3.1.0, non-breaking)

- **Per-plugin persistent storage** (`storage` namespace): `storage.get()`,
  `storage.put(document)` and `storage.remove()`. Each plugin owns one isolated
  JSON document, injected per-invocation as `__TODO_STORAGE__` (a clone on
  read); writes go through `storagePut` / `storageRemove` intents. The host
  stamps the caller id so a plugin cannot touch another plugin's slot, and
  enforces a 64KB encoded-size cap. Documents persist across reloads, app-data
  import/export and plugin uninstall (a reinstall recovers the data).
- **Generic declarative form sheet** rendered by the host from a plugin-supplied
  definition. Supports `text`, `textarea`, `number`, `time`, `date`, `enum`,
  `weekday` and `icon` fields with required-field validation. A shared host icon
  registry backs both the form `icon` picker and quick-action icons.
- **Three optional plugin tab sections**: `habits` (today's checklist with
  toggle + edit), `schedule` (date-grouped time blocks with add/delete) and
  `goalsEditor` (edit-goals entry). All labels, categories and handlers come
  from the plugin; the host renders generically and hard-codes no domain names.
- Application version advances to 0.13.0; Bridge API advances 3.0.0 -> 3.1.0.

## [0.12.0] - 2026-12-05

### Changed (BREAKING, Bridge API 3.0.0)

- **Flat bridge API removed.** All plugin-facing methods now live under
  namespaces only (`tasks`/`lists`/`smart`/`stats`/`settings`/`plugins`/`nav`/
  `net`/`auth`). Legacy flat methods (`allTasks`, `addTodo`, `httpRequest`,
  `startOAuth`, `openCompose`, ...) and the callable-namespace compatibility
  shim are gone. Built-in plugins (stats, quick-actions) migrated to v3 names.
- Application version advances to 0.12.0; Bridge API advances 2.4.0 -> 3.0.0.

### Added

- **Advanced network primitives** (all through the single gated HttpGateway,
  subject to HTTPS + host allow-list, timeout, body cap and the module switch):
  - `net.fetch` — Promise<Response> (already in 2.4).
  - `net.batch(requests)` — Promise<Response[]>, parallel fan-out with ordered
    results through the same gateway.
  - `net.stream(url)` — AsyncIterable<string> for chunked / SSE streams; the
    host pumps decoded chunks into a QuickJS async iterator.
  - `net.cancel(id)` / `net.cancelAll()` — abort in-flight fetch/stream work:
    reject the JS Promise, close the stream and cancel the gateway request.
- Turning the Network Module off now also closes all streams and rejects every
  pending Promise (sandbox becomes purely local).
- Streaming transport added to HttpGateway/HttpTransport (falls back to a
  single chunk for existing transports).

## [0.11.0] - 2026-12-05

### Added

- **Controlled true-async plugin sandbox** (Bridge API 2.4): plugin handlers
  may be `async` and use `await`/`Promise`. The runtime is created with
  `xhr: false`, so flutter_js's native fetch/XHR polyfills never load. The only
  network primitive is a gateway-backed `fetch()` (also `todo.net.fetch`) that
  returns a real `Promise<Response>` (`ok`/`status`/`body`/`text()`/`json()`);
  the host drives it through the single HttpGateway and settles the Promise.
  `Promise.all` runs parallel requests through that same gateway.
- **Permissions welded to the gateway**: `XMLHttpRequest`, `WebSocket`,
  `EventSource` and `navigator.sendBeacon` are trapped; JavaScript has no
  MethodChannel; QuickJS has no DOM. Turning the Network Module off rejects
  every in-flight Promise (`gateway disabled`) and cancels all requests, so the
  sandbox becomes purely local. A 30s handler timeout prevents hangs.
- **Namespaced Bridge API**: `tasks`/`lists`/`smart`/`stats`/`settings`/
  `plugins`/`nav`/`net`/`auth`, with consistent verbs; old flat methods stay
  as callable aliases (colliding namespaces remain callable too).

### Changed

- Bridge API bumped to 2.4.0 (`protocol.json`, `todo-bridge.js`, `node-shim.js`,
  `assets/bridge/README.md`); contract + async-bridge tests added.

## [0.10.0] - 2026-12-05

### Added

- User-configurable **domain allow-list** for the Network Module, in Settings.
  The section is contributed by `builtin.network` and only appears while that
  module is enabled — turning it off removes the setting entirely. Hosts are
  normalized (lowercase, wildcard/URL reduced to the hostname) and persisted.
  An empty list allows every HTTPS host; once set, only the listed hosts and
  their subdomains are permitted. `HttpGateway.allowedHosts` is now updatable
  at runtime instead of being fixed at construction.

### Fixed

- Network Module description no longer says "authorized plugins"; it now says
  **enabled plugins** (zh: 已启用的插件), matching the real plugin model.

## [0.9.0] - 2026-12-05

### Added

- Built-in **Network Module** (`builtin.network`, off by default, toggle-only):
  the single on/off switch for all plugin network traffic. Turning it off
  instantly cancels every in-flight request ("彻底断网").
- Controlled HTTP gateway (API 2.3): plugins call `httpRequest({requestId, url,
  method?, headers?, body?})` and read the outcome later via `httpResult(id)` /
  `httpResults()`. The gateway is host-side and un-bypassable: HTTPS-only with
  optional host allow-list, per-request timeout and response body cap, all
  gated by the Network Module. `consumeHttp` prevents result replay.
- Code-level no-async backstop: `Promise`, `fetch`, `XMLHttpRequest`,
  `setInterval` and `queueMicrotask` are trapped in the JS sandbox and throw a
  clear error; async handlers returning a thenable are rejected by the runtime.

### Changed

- Bridge API bumped to 2.3.0; `protocol.json` and `assets/bridge/README.md`
  updated (single source of truth + contract tests). No new third-party deps.

## [0.8.0] - 2026-12-05

### Added

- Native OAuth / deep-link bridge (API 2.2): plugins can call `startOAuth`
  with `clientId`, `authUrl` and `redirectScheme`; the host opens the system
  browser, Android intercepts the `todobridge://oauth` callback, validates the
  returned `state`, and exposes the authorization code through
  `oauthResult()` / `oauthResults()` in the snapshot. `consumeOAuth` prevents
  code replay. Targets authorized plugins such as the Microsoft To Do
  migration, AI and Git integrations.
- `OAuthFlow` with injectable platform boundary, pure URL/callback helpers and
  contract + integration tests; no new third-party dependencies.

## [0.7.1] - 2026-12-05

### Changed

- The bridge bundle now lives in `assets/bridge/` (alongside `assets/plugins/`)
  instead of `assets/js/`: `todo-bridge.js`, `node-shim.js`, the protocol
  document (now `assets/bridge/README.md`) and a new `protocol.json`.
- `protocol.json` is the single source of truth for the host API version and
  method list. New `test/bridge_contract_test.dart` validates the shipped
  bridge against it, so API bumps can no longer leave a stale version string
  or duplicated method list in tests.

## [0.7.0] - 2026-12-05

### Added

- Time-span session log (API 2.1): plugins can record what was done between
  which hours via `logSession` / `deleteSessionLog` intents and read history
  through `sessionLog()`; spans feed the weekly aggregates and the linked
  task's logged minutes.
- Plugin tabs can render a **today time-line** (with an add/delete span form
  driven by the plugin's handlers) and an **achievement month calendar**
  (month switching re-invokes the tab handler with a `{month}` payload).

## [0.6.3] - 2026-12-04

### Fixed

- The About screen no longer shows a hard-coded version; it now reads the
  actual app version from build metadata via `package_info_plus`, so the
  displayed version always stays in sync with the packaged app.

## [0.6.2] - 2026-12-04

### Changed

- Home tab icon switched from the outlined to the filled `Icons.home` glyph.

## [0.6.1] - 2026-12-04

### Fixed

- Pull-down is now owned solely by the built-in Quick Actions plugin switch:
  turning it off disables the capability even when other installed plugins
  still contribute quick actions.
- The revealed panel is now full-screen (mini-program style) and can be
  swiped up to dismiss and bring the page back, with damping and a release
  threshold retained.
- Built-in plugin versions are normalized to `1.0.0` (the `2.0.0` API version
  is a separate semantic-version track, not a plugin version).

## [0.6.0] - 2026-12-04

### Added

- New built-in plugin **Quick Actions** (`builtin.quickActions`), enabled by
  default, can be toggled off and never uninstalled — split into its own
  `assets/plugins/quick-actions/` folder exactly like the Statistics Module.
- WeChat-mini-program-style pull-down tray on the Home screen: the whole page
  (title bar included) slides down to reveal a grid of plugin-contributed
  quick actions, with exponential damping and a release threshold. Turning
  the Quick Actions plugin off removes the pull-down capability entirely.
- New quick-action contributions with handler-based execution through the
  public bridge, plus a `New task` shortcut backed by the new `openCompose`
  host capability.

### Changed

- Plugin bridge API bumped to **2.0.0** (breaking): read surface consolidated
  and new host-capability intents added (`quickActions()`, `openCompose()`).
  The app version remains on the v0.x line; the API version follows its own
  semantic-version track.

## [0.5.1] - 2026-12-04

### Fixed

- Selected chips no longer render black text on a dark selected background;
  the label now inverts with the checkmark (white on dark selection in the
  light theme, black in the dark theme).
- Restored long-press on custom lists on the Home screen: rename / duplicate /
  delete, with confirmation before deletion.
- The add FAB menu now unfolds upward instead of downward, clear of the bottom
  navigation bar.

## [0.5.0] - 2026-12-04

### Added

- Plugin tabs can now render live content: `contributes.tab.handler` is
  invoked on every tab visit and drives a compact two-column goal grid
  (minutes, task completion, 7-day activity strip, streak badge) plus a
  kanban board (`today` / `upcoming` / `done`) of the plugin's tasks. Tabs
  without a handler keep the classic full-width goal cards.
- New localizations for the board columns, streak badge and goal completion
  line.

## [0.4.0] - 2026-12-04

### Added

- Unified Home tab: Today and Todos are merged into one "Home" destination.
  Tapping a smart list or custom list pushes a task page that slides in from
  the right and covers Home; a back arrow returns. The add FAB opens a menu
  with "New list" and a "New group" placeholder.
- Built-in plugin support: bundled plugins live in their own folder
  (`assets/plugins/<id>/`) and follow the exact same manifest/runtime path as
  installed plugins. They start disabled, can be toggled, and cannot be
  uninstalled (the uninstall button is disabled).
- Statistics Module (built-in `builtin.stats`): a home card showing today's
  focus ring (`done / total`), a streak and a localized greeting. It appears
  between the title and the list navigator only while enabled; disabled by
  default.
- `contributes.homeCards` contribution point: any plugin can render a home card
  by declaring localized title/subtitle and a handler supplying the numbers.

### Changed

- Plugin host API extended so every new capability is available to plugins:
  read `plugins()`, `homeCards()`, `todayTasks()`; write intents `togglePlugin`,
  `openSmartList`, `openList`, `openTask`, `clearList`.

## [0.3.1] - 2026-12-04

### Added

- Quick actions on the Today screen now create their task in My Day and
  attribute it to the owning plugin (`pluginId` was previously the action id).
- Completing a task that carries a plugin category now logs its remaining
  estimated minutes towards the plugin's weekly goal (manual logging is
  topped up, never doubled).
- Plugin snapshot and bridge read API expose `sessions()`: logged minutes
  keyed by `'<date>|<category>'`, so plugins can compute weekly progress
  without scanning task history.

### Fixed

- `todo-bridge.js` now parses the double-encoded JSON snapshot injected by
  `PluginRuntime`; previously every bridge read returned empty values.

## [0.3.0] - 2026-12-04

### Added

- Plugin host API: plugins can now `require('todo')` to read the full app state
  and drive every core capability. Reads come from an injected snapshot; writes
  are declarative intents the host validates and applies after the handler.
- Read API: `allTasks`, `task`, `allLists`, `list`, `smart`/`myDay`/`important`/
  `planned`/`tasks`, `tasksInList`, `settings`, `stats`, plus list identifiers.
- Write intents: task CRUD, completion, important/My Day flags, steps, list
  CRUD, time logging and all preference toggles.
- `AppState.invokePlugin(pluginId, handler, payload)` executes a handler and
  applies its intents, returning `PluginInvokeResult { data, applied, results }`.
- New `assets/js/todo-bridge.js` and updated `docs/PLUGIN_PROTOCOL.md`.

### Changed

- `PluginRuntime` now takes `snapshotProvider` / `intentApplier` callbacks so it
  stays decoupled from `AppState`; a failing or hostile plugin cannot crash the
  host or run unknown operations.

## [0.2.1] - 2026-12-04

### Changed

- Smart lists now follow the Microsoft To Do model: My Day, Important, Planned
  and Tasks. "All Tasks" is renamed to "Tasks" and now collects only
  unassigned tasks (tasks in no custom list); the separate "Completed" smart
  list is removed.
- My Day uses a sun icon, Planned a calendar and Tasks the check-circle icon
  (Material icons, never emoji).
- Deleting any list — including the pre-seeded Inbox — now moves its tasks into
  the unassigned "Tasks" list instead of into Inbox. Inbox is seeded only on
  first launch and can be deleted for good.
- Tasks can be added from any smart list. A task added from My Day / Important
  / Planned is unassigned but also carries the matching flag, so it shows up
  in both that smart list and in Tasks (e.g. My Day clears tomorrow while the
  task remains in Tasks).

### Added

- Contextual empty-state hints for each smart list.
- Status-bar and gesture-bar icon colours follow the active theme.

## [0.2.0] - 2026-12-04

### Added

- Smart lists: My Day, Important, Planned, All Tasks and Completed, shown in a
  navigation drawer alongside custom lists.
- Custom lists with create / rename / duplicate / delete and monochrome accents;
  deleting a list moves its tasks to Inbox.
- Rich task fields: importance star, My Day flag, due date with time, reminder,
  recurrence rules (daily / weekdays / weekly / monthly / yearly / custom) and
  subtask steps. Recurring tasks spawn the next occurrence on completion.
- Task list search, sorting (importance / due date / title / created) and
  grouping (list / priority).
- Settings for confirm-before-delete, first day of week, empty smart-list
  visibility and task reminders.

## [0.1.2] - 2026-12-04

### Fixed

- Plugin goals now advance with logged time. A task created by a plugin quick
  action keeps the plugin's category, so the plugin tab reports real progress
  instead of always showing zero.
- The plugin tab gained a log-time button that records minutes straight into
  the owning plugin's category.

## [0.1.1] - 2026-12-03

### Fixed

- Align the Kotlin `MainActivity` package with the Gradle `namespace` and
  `applicationId` (`com.url9.todos`). The mismatch made the release build
  drop the launcher activity during R8 shrinking, so the app crashed on
  startup with `ActivityNotFoundException`.
- Declare the `INTERNET` permission in the main manifest so the plugin market
  can install plugins from the npm registry in release builds.

## [0.1.0] - 2026-12-03

### Added

- Monochrome general todo app with system, light and dark themes.
- Simplified Chinese and English localization.
- General todo list with priorities, due dates, search and time logging.
- Local persistence and data export / import.
- Plugin market with file import and npm-style install.
- Node-compatible in-app plugin runtime; plugins may contribute tabs, goals and quick actions.
- Android build configuration with Tencent Cloud Gradle mirrors.
- HarmonyOS NEXT placeholder and semantic versioning convention.
