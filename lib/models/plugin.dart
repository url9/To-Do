/// A short bilingual label used by plugin manifests.
class LocalizedText {
  const LocalizedText({required this.en, required this.zh});

  final String en;
  final String zh;

  String get(String locale) => locale.toLowerCase().startsWith('zh') ? zh : en;

  factory LocalizedText.fromJson(dynamic value) {
    if (value is String) return LocalizedText(en: value, zh: value);
    final map = value is Map ? value : const <String, dynamic>{};
    return LocalizedText(
      en: map['en'] as String? ?? map['default'] as String? ?? '',
      zh: map['zh'] as String? ?? map['zh_CN'] as String? ?? map['en'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{'en': en, 'zh': zh};
}

/// Role of a contributed tab. A plugin may contribute at most one primary and
/// two secondary tabs; the caps live in `AppState` as named host constants.
enum PluginTabRole {
  primary('primary'),
  secondary('secondary');

  const PluginTabRole(this.value);
  final String value;

  static PluginTabRole? fromValue(String? value) => switch (value) {
        'primary' => PluginTabRole.primary,
        'secondary' => PluginTabRole.secondary,
        _ => null,
      };
}

/// A navigation tab contributed by a plugin.
///
/// Plugins may add their own tab to the app shell. The tab renders the goals
/// contributed by the same plugin; the core app ships no feature tabs of its
/// own beyond Today / Todos / Plugins / Settings.
///
/// [role] and [closable] are declarations only — the host policy layer owns the
/// decision to cap tab counts or to actually close a tab, so a future change to
/// either policy needs no manifest schema rewrite. A null [role] means "assign
/// by position" (first tab primary, the rest secondary), which keeps manifests
/// written before roles existed working unchanged.
class PluginTab {
  const PluginTab({
    required this.id,
    required this.title,
    required this.icon,
    required this.pluginId,
    this.role,
    this.closable = false,
  });

  final String id;
  final LocalizedText title;
  final String icon;
  final String pluginId;
  final PluginTabRole? role;
  final bool closable;

  factory PluginTab.fromJson(Map<String, dynamic> json, String pluginId) => PluginTab(
        id: json['id'] as String? ?? '',
        title: LocalizedText.fromJson(json['title']),
        icon: json['icon'] as String? ?? 'extension',
        pluginId: pluginId,
        role: PluginTabRole.fromValue(json['role'] as String?),
        closable: json['closable'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title.toJson(),
        'icon': icon,
        if (role != null) 'role': role!.value,
        if (closable) 'closable': true,
      };
}

/// A goal contributed by a plugin, shown inside its tab.
class PluginGoal {
  const PluginGoal({
    required this.id,
    required this.category,
    required this.weeklyMinutes,
    required this.title,
    required this.hint,
  });

  final String id;
  final String category;
  final int weeklyMinutes;
  final LocalizedText title;
  final LocalizedText hint;

  factory PluginGoal.fromJson(Map<String, dynamic> json) => PluginGoal(
        id: json['id'] as String? ?? '',
        category: json['category'] as String? ?? 'general',
        weeklyMinutes: (json['weeklyMinutes'] as num?)?.toInt() ?? 0,
        title: LocalizedText.fromJson(json['title']),
        hint: LocalizedText.fromJson(json['hint']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'category': category,
        'weeklyMinutes': weeklyMinutes,
        'title': title.toJson(),
        'hint': hint.toJson(),
      };
}

/// A card a plugin contributes to the home screen above the list navigator.
///
/// The plugin declares static copy ([title]/[subtitle]) and a JS [handler].
/// When the plugin is enabled the host renders the card and calls [handler]
/// through the bridge to obtain its live numbers.
class PluginHomeCard {
  const PluginHomeCard({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.handler,
    this.icon = 'auto_graph',
  });

  final String id;
  final LocalizedText title;
  final LocalizedText subtitle;
  final String handler;
  final String icon;

  factory PluginHomeCard.fromJson(Map<String, dynamic> json) => PluginHomeCard(
        id: json['id'] as String? ?? '',
        title: LocalizedText.fromJson(json['title']),
        subtitle: LocalizedText.fromJson(json['subtitle']),
        handler: json['handler'] as String? ?? 'render',
        icon: json['icon'] as String? ?? 'auto_graph',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title.toJson(),
        'subtitle': subtitle.toJson(),
        'handler': handler,
        'icon': icon,
      };
}

/// A generic card contributed by a plugin. The host renders only the shell;
/// the card body comes from [handler]'s return value (see `PluginCardPayload`).
/// No business meaning is attached to the card — the plugin owns its content.
///
/// A generic card renders in the plugin's tab by default. [mirrorToHome] opts
/// the card into the home screen as well; the host's home list consumes only
/// cards that explicitly ask to be mirrored, never the whole set. This is a
/// placement request, not a business flag — homeCards are home-only by
/// definition and carry no such option.
class PluginCard {
  const PluginCard({
    required this.id,
    required this.title,
    this.subtitle = const LocalizedText(en: '', zh: ''),
    this.icon = 'auto_graph',
    this.handler = 'render',
    this.mirrorToHome = false,
  });

  final String id;
  final LocalizedText title;
  final LocalizedText subtitle;
  final String icon;
  final String handler;
  final bool mirrorToHome;

  factory PluginCard.fromJson(Map<String, dynamic> json) => PluginCard(
        id: json['id'] as String? ?? '',
        title: LocalizedText.fromJson(json['title']),
        subtitle: LocalizedText.fromJson(json['subtitle'] ?? ''),
        icon: json['icon'] as String? ?? 'auto_graph',
        handler: json['handler'] as String? ?? 'render',
        mirrorToHome: json['mirrorToHome'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title.toJson(),
        'subtitle': subtitle.toJson(),
        'icon': icon,
        'handler': handler,
        if (mirrorToHome) 'mirrorToHome': true,
      };
}

/// A quick action contributed by a plugin, shown in the home pull-down tray.
///
/// Two ways to execute, selected by which fields are present:
///  - Legacy declarative form: [category] / [estimatedMinutes] / [presetTitle]
///    build an `addTodo` intent through the host.
///  - Handler form (API v2): [handler] names a JS function on the same plugin;
///    the host invokes it with [args] so the plugin can use the full public
///    bridge (navigate, toggle plugins, log time, ...).
class PluginAction {
  const PluginAction({
    required this.id,
    required this.title,
    this.category = 'general',
    this.estimatedMinutes = 0,
    this.presetTitle = '',
    this.icon = 'bolt',
    this.handler = '',
    this.args = const <String, dynamic>{},
  });

  final String id;
  final LocalizedText title;
  final String category;
  final int estimatedMinutes;
  final String presetTitle;
  final String icon;
  final String handler;
  final Map<String, dynamic> args;

  /// True when this action runs a plugin handler instead of the legacy
  /// add-todo shortcut.
  bool get isHandler => handler.isNotEmpty;

  factory PluginAction.fromJson(Map<String, dynamic> json) => PluginAction(
        id: json['id'] as String? ?? '',
        title: LocalizedText.fromJson(json['title']),
        category: json['category'] as String? ?? 'general',
        estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt() ?? 0,
        presetTitle: json['presetTitle'] as String? ?? '',
        icon: json['icon'] as String? ?? 'bolt',
        handler: json['handler'] as String? ?? '',
        args: json['args'] is Map
            ? Map<String, dynamic>.from(json['args'] as Map)
            : const <String, dynamic>{},
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title.toJson(),
        'category': category,
        'estimatedMinutes': estimatedMinutes,
        'presetTitle': presetTitle,
        'icon': icon,
        'handler': handler,
        'args': args,
      };
}

/// A list item a plugin contributes to the Settings page.
///
/// Settings entries are rendered at the top of the page, in plugin order, and
/// are only present while the owning plugin is enabled. Tapping one invokes
/// [handler] on the same plugin through the public bridge, so the plugin can
/// navigate (e.g. `nav.openStorage()`) or change settings using only the
/// documented API. This is the same contribution mechanism as quick actions
/// and tabs — no private host channel.
class PluginSettingsEntry {
  const PluginSettingsEntry({
    required this.id,
    required this.title,
    required this.icon,
    required this.handler,
  });

  final String id;
  final LocalizedText title;
  final String icon;
  final String handler;

  factory PluginSettingsEntry.fromJson(Map<String, dynamic> json) =>
      PluginSettingsEntry(
        id: json['id'] as String? ?? '',
        title: LocalizedText.fromJson(json['title']),
        icon: json['icon'] as String? ?? 'storage',
        handler: json['handler'] as String? ?? 'openStorage',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title.toJson(),
        'icon': icon,
        'handler': handler,
      };
}

/// Parsed `todoPlugin` section of a standard npm package.json.
/// A remote endpoint a plugin may call through the host (API 3.4).
///
/// The host builds every request URL from [origin] and rejects any path that
/// escapes it, so a secret can only ever be sent to the declared origin. Header
/// values that come from secrets are read from the platform keystore on the
/// host and injected here; JavaScript never sees the value.
class PluginRemote {
  const PluginRemote({
    required this.id,
    required this.origin,
    this.staticHeaders = const <String, String>{},
    this.secretHeaders = const <String, String>{},
  });

  final String id;

  /// Scheme + host (+ optional port), e.g. `https://ima.qq.com`. Paths are
  /// appended by the host; absolute URLs supplied by a plugin are rejected.
  final String origin;

  /// Constant headers sent with every call (e.g. an API context version).
  final Map<String, String> staticHeaders;

  /// Header name -> secret name. The host resolves the value from the keystore.
  final Map<String, String> secretHeaders;

  factory PluginRemote.fromJson(Map<String, dynamic> json) => PluginRemote(
        id: json['id'] as String? ?? '',
        origin: json['origin'] as String? ?? '',
        staticHeaders: _stringMap(json['staticHeaders']),
        secretHeaders: _stringMap(json['secrets']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'origin': origin,
        if (staticHeaders.isNotEmpty) 'staticHeaders': staticHeaders,
        if (secretHeaders.isNotEmpty) 'secrets': secretHeaders,
      };

  static Map<String, String> _stringMap(dynamic raw) {
    if (raw is! Map) return const <String, String>{};
    return <String, String>{
      for (final entry in raw.entries)
        '${entry.key}': '${entry.value}',
    };
  }
}

class PluginManifest {
  const PluginManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.main,
    this.author = '',
    this.homepage = '',
    this.goals = const <PluginGoal>[],
    this.actions = const <PluginAction>[],
    this.tabs = const <PluginTab>[],
    this.tabHandler,
    this.homeCards = const <PluginHomeCard>[],
    this.cards = const <PluginCard>[],
    this.settingsEntries = const <PluginSettingsEntry>[],
    this.remotes = const <PluginRemote>[],
    this.defaultEnabled = false,
  });

  final String id;
  final LocalizedText name;
  final String version;
  final LocalizedText description;
  final String main;
  final String author;
  final String homepage;
  final List<PluginGoal> goals;
  final List<PluginAction> actions;
  final List<PluginTab> tabs;

  /// Handler invoked to render the plugin tab's live content (goal grid and
  /// board). When null the tab falls back to rendering manifest goals only.
  final String? tabHandler;
  final List<PluginHomeCard> homeCards;
  final List<PluginCard> cards;
  final List<PluginSettingsEntry> settingsEntries;

  /// Declared remote endpoints (API 3.4). Only these origins may receive the
  /// headers whose values come from stored secrets.
  final List<PluginRemote> remotes;

  /// Whether a built-in starts enabled on first launch. Third-party plugins
  /// are always enabled on install; only built-ins use this initial policy.
  final bool defaultEnabled;

  factory PluginManifest.fromJson(Map<String, dynamic> json) {
    final plugin = Map<String, dynamic>.from(json['todoPlugin'] as Map? ?? const <String, dynamic>{});
    final contributions = Map<String, dynamic>.from(plugin['contributes'] as Map? ?? const <String, dynamic>{});
    final id = plugin['id'] as String? ?? json['name'] as String? ?? 'unknown';
    return PluginManifest(
      id: id,
      name: LocalizedText.fromJson(plugin['displayName'] ?? json['name'] ?? 'Unknown'),
      version: json['version'] as String? ?? '0.0.0',
      description: LocalizedText.fromJson(plugin['description'] ?? ''),
      main: json['main'] as String? ?? 'index.js',
      author: json['author'] is String
          ? json['author'] as String
          : (json['author']?['name'] as String? ?? ''),
      homepage: json['homepage'] as String? ?? '',
      goals: (contributions['goals'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginGoal.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      actions: (contributions['quickActions'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginAction.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      tabs: (contributions['tabs'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginTab.fromJson(Map<String, dynamic>.from(e), id))
          .toList(),
      tabHandler: (contributions['tab'] as Map?)?['handler'] as String?,
      homeCards: (contributions['homeCards'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginHomeCard.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      cards: (contributions['cards'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginCard.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      settingsEntries: (contributions['settingsEntries'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginSettingsEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      remotes: (plugin['remotes'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginRemote.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      defaultEnabled: plugin['defaultEnabled'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': id,
        'version': version,
        'main': main,
        'description': description.toJson(),
        'author': author,
        'homepage': homepage,
        'todoPlugin': <String, dynamic>{
          'id': id,
          'displayName': name.toJson(),
          'defaultEnabled': defaultEnabled,
          if (remotes.isNotEmpty)
            'remotes': remotes.map((r) => r.toJson()).toList(),
          'contributes': <String, dynamic>{
            'goals': goals.map((g) => g.toJson()).toList(),
            'quickActions': actions.map((a) => a.toJson()).toList(),
            'tabs': tabs.map((t) => t.toJson()).toList(),
            if (tabHandler != null)
              'tab': <String, dynamic>{'handler': tabHandler},
            'homeCards': homeCards.map((c) => c.toJson()).toList(),
            'cards': cards.map((c) => c.toJson()).toList(),
            'settingsEntries': settingsEntries.map((s) => s.toJson()).toList(),
          },
        },
      };
}

/// Runtime state of an installed plugin.
class PluginRecord {
  const PluginRecord({
    required this.manifest,
    required this.source,
    this.path = '',
    this.enabled = true,
    this.files = const <String, String>{},
    this.builtin = false,
  });

  final PluginManifest manifest;
  final String source;
  final String path;
  final bool enabled;
  final Map<String, String> files;

  /// Built-in plugins ship with the app, are togglable but cannot be
  /// uninstalled. They follow the exact same manifest/runtime path as any
  /// other plugin — only the removal and default-enabled policy differ.
  final bool builtin;

  PluginRecord copyWith({bool? enabled, bool? builtin}) => PluginRecord(
        manifest: manifest,
        source: source,
        path: path,
        enabled: enabled ?? this.enabled,
        files: files,
        builtin: builtin ?? this.builtin,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'manifest': manifest.toJson(),
        'source': source,
        'path': path,
        'enabled': enabled,
        'files': files,
        'builtin': builtin,
      };

  factory PluginRecord.fromJson(Map<String, dynamic> json) => PluginRecord(
        manifest: PluginManifest.fromJson(Map<String, dynamic>.from(json['manifest'] as Map? ?? const {})),
        source: json['source'] as String? ?? 'installed',
        path: json['path'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? true,
        files: Map<String, String>.from(json['files'] as Map? ?? const <String, String>{}),
        builtin: json['builtin'] as bool? ?? false,
      );
}
