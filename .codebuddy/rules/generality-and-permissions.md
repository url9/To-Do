# Generality, permissions and forward compatibility

These principles define what the host is allowed to know and do. They apply
to every feature that crosses the plugin/host boundary.

## 1. The host is a generic runtime, not a feature app

The host renders generic building blocks and never encodes a business domain.
There is no vocabulary card, no trend card, no habit card in the core app —
those are plugin concerns. When asked for a feature that looks domain-specific,
do **not** add a dedicated card/section keyed by that domain. Instead add or
extend a **generic capability** (a labelled metric, a progress ring, a
single-colour trend line, a heat calendar, an action button, a declarative
form) and let the plugin express its domain with it.

- A host rule of thumb: if a string like `vocab`, `vocabulary`, `review`, or any
  other business noun appears in `lib/`, the abstraction has leaked. Content
  labels come from plugin handlers at runtime, not from host constants.
- New payload sections must be shaped as data the host can render without
  interpretation (values, labels, thresholds, handler names), never as
  host-side business logic.
- Reuse and extend the generic card pipeline (`models/plugin_card.dart` +
  `widgets/plugin_card_body.dart`) rather than introducing parallel,
  feature-named renderers.

## 2. Minimise privilege, maximise API

These two goals are complementary and both are mandatory:

- **Permissions are granted sparingly.** Do not widen what a plugin can reach.
  New contribution keys must be added to the explicit allowlist in
  `AppState._contributionKeys` (or the equivalent capability registry), never
  accepted by wildcard. Caller identity is always stamped host-side; a plugin
  never addresses another plugin's data, tab or contribution. Capability
  decisions (e.g. whether a tab may be closed) stay in the host policy layer,
  never in plugin-controlled data.
- **The public Bridge API is opened as widely as safely possible.** Any host
  ability that can be expressed through the documented, validated API should
  be exposed to plugins, so they can build more capabilities without a private
  channel. When adding a capability, prefer a general primitive over a
  one-off endpoint. Every new public API bump follows the version-sync rule in
  `rules/plugin-protocol.md`.

## 3. Do not hardcode — reserve extension points

Design for changes the user has not asked for yet. In particular:

- **Tab model.** A plugin contributes at most one primary tab and two
  secondary tabs, all optional. The limit is a named host constant, not an
  inline literal. Tabs carry `role` and `closable` metadata so a future policy
  change (e.g. user-closable tabs, different limits) needs no schema rewrite.
  Whether a tab can actually be closed is a host decision; plugins only
  declare metadata and cannot perform the close themselves.
- **Configurable over fixed.** Prefer per-card/plugin overrides with host
  defaults (e.g. heat-map `heatLevels` defaults to `[30, 60, 120]`) over baked
  constants. A value the user may tune later must be data, not code.
- **Optional and additive.** New payload fields and contribution keys are
  optional and backward compatible. Old plugins that omit them keep working;
  absent data falls back to a documented host default.

## 4. Render ownership and tab-only UI extensions

Where a contributed item renders is a host decision that the plugin may
*request*, never a per-business special case in host code.

- **Generic cards render in the plugin tab by default.** A `contributes.cards`
  entry may set `mirrorToHome: true` to also appear on the home screen. The host
  home list consumes only those explicitly mirrored cards; it never mirrors the
  whole set. `contributes.homeCards` are home-only by definition and carry no
  "show in tab" flag — a home card is a home card.
- **Tab-local UI extensions use tab-only names.** Anything a plugin adds inside
  its own tab (e.g. the tab sidebar) is namespaced with a `tab` prefix in both
  the wire field (`tabSidebar`) and Dart identifiers (`PluginTabSidebar`). It
  must never be confused with or reuse the host app's navigation surfaces
  (`NavigationBar`, `NavTarget`, app drawer). A plugin tab sidebar is **inside**
  that one tab, is opened by a button to the left of the tab title, and its
  icon is plugin-supplied with a host default (the hamburger menu).
- **Sidebar items are generic.** Each item carries generic data — `id`,
  `label`, `icon`, `target` — where `target` names a host section/card anchor.
  The host only scrolls to anchors; it interprets no business meaning. Labels,
  icons and which anchors are listed all come from the plugin handler.
