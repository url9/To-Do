import 'plugin.dart';

// Generic, tab-local sidebar contributed by a plugin through its tabView
// payload. This is a sidebar INSIDE one plugin tab — it has nothing to do with
// the host app's NavigationBar or any app-level drawer. Hence the `tabSidebar`
// wire field and `PluginTab*` Dart names.
//
// The host renders only the generic shell: a menu button to the left of the tab
// title that opens a drawer, whose rows scroll to named section/card anchors.
// Every label, icon and target comes from the plugin handler; the host attaches
// no business meaning and interprets no domain noun.

/// Default icon name for the sidebar's open button (the hamburger menu).
const String kDefaultTabSidebarMenuIcon = 'menu';

/// One generic navigation row inside a plugin tab's sidebar.
///
/// [target] is a host section/card anchor id (e.g. a section key or a card id);
/// the host only scrolls to that anchor. [label] and [icon] are plugin-supplied
/// and rendered verbatim — no business interpretation on the host side.
class PluginTabNavItem {
  const PluginTabNavItem({
    required this.id,
    required this.label,
    required this.target,
    this.icon = '',
  });

  final String id;
  final LocalizedText label;
  final String target;
  final String icon;

  static PluginTabNavItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id'] as String? ?? '';
    final target = map['target'] as String? ?? '';
    if (id.isEmpty || target.isEmpty) return null;
    return PluginTabNavItem(
      id: id,
      label: LocalizedText.fromJson(map['label']),
      target: target,
      icon: map['icon'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label.toJson(),
        'target': target,
        if (icon.isNotEmpty) 'icon': icon,
      };

  @override
  bool operator ==(Object other) =>
      other is PluginTabNavItem &&
      other.id == id &&
      other.label.en == label.en &&
      other.label.zh == label.zh &&
      other.target == target &&
      other.icon == icon;

  @override
  int get hashCode => Object.hash(id, label.en, label.zh, target, icon);
}

/// The optional `tabSidebar` block of a tabView payload.
///
/// Absent or empty items means "no sidebar": the tab renders exactly as before,
/// with no menu button. [menuIcon] is the plugin's chosen icon name for the
/// open button; when absent the host uses the hamburger default.
class PluginTabSidebar {
  const PluginTabSidebar({
    this.menuIcon = kDefaultTabSidebarMenuIcon,
    this.items = const <PluginTabNavItem>[],
  });

  final String menuIcon;
  final List<PluginTabNavItem> items;

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;

  static PluginTabSidebar fromJson(dynamic raw) {
    if (raw is! Map) return const PluginTabSidebar();
    final map = Map<String, dynamic>.from(raw);
    final menuIcon = map['menuIcon'] as String? ?? kDefaultTabSidebarMenuIcon;
    final items = (map['items'] as List? ?? const <dynamic>[])
        .map(PluginTabNavItem.fromJson)
        .whereType<PluginTabNavItem>()
        .toList();
    return PluginTabSidebar(menuIcon: menuIcon, items: items);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'menuIcon': menuIcon,
        'items': items.map((e) => e.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) =>
      other is PluginTabSidebar &&
      other.menuIcon == menuIcon &&
      _sameItems(other.items, items);

  @override
  int get hashCode => Object.hash(menuIcon, Object.hashAll(items));

  static bool _sameItems(
    List<PluginTabNavItem> a,
    List<PluginTabNavItem> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
