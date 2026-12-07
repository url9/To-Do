import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';

/// Storage management page contributed by the built-in Storage Module.
///
/// The 500MB budget is split equally among installed (non-built-in) plugins;
/// built-ins are host functionality and never appear here. Every number and
/// mutation is read/written through [AppState]'s public methods — the same
/// ones exposed to plugins over the bridge — so the UI and the API cannot
/// drift apart.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  String _sort = 'size'; // 'size' | 'lastUsed'

  String _mb(int bytes) => AppState.formatMiB(bytes / (1024 * 1024));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();
    final rows = state.storageOverview();
    final limitMiB = AppState.formatMiB(AppState.storageTotalLimitBytes / (1024 * 1024));
    final usedMiB = _mb(state.totalUsageBytes);
    final percent = AppState.storageTotalLimitBytes == 0
        ? 0.0
        : (state.totalUsageBytes / AppState.storageTotalLimitBytes).clamp(0.0, 1.0);

    final sorted = List<Map<String, dynamic>>.from(rows);
    if (_sort == 'lastUsed') {
      sorted.sort((a, b) => (b['lastUsedAt'] as int).compareTo(a['lastUsedAt'] as int));
    } else {
      sorted.sort((a, b) => (b['totalBytes'] as int).compareTo(a['totalBytes'] as int));
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.storageTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _UsageCard(
              usedMiB: usedMiB,
              limitMiB: limitMiB,
              percent: percent,
              l10nUsedOf: l10n.storageUsedOf(usedMiB, limitMiB),
              l10nHint: l10n.storageSegmentHint,
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l10n.storageSortBy.toUpperCase(),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.0, color: scheme.onSurfaceVariant)),
                DropdownButton<String>(
                  value: _sort,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(value: 'size', child: Text(l10n.storageSortSize)),
                    DropdownMenuItem(value: 'lastUsed', child: Text(l10n.storageSortLastUsed)),
                  ],
                  onChanged: (v) => setState(() => _sort = v ?? 'size'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (sorted.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 48, color: scheme.outline),
                    const SizedBox(height: 12),
                    Text(l10n.storageNoPlugins, style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text(l10n.storageNoPluginsHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: scheme.outline)),
                  ],
                ),
              )
            else
              ...sorted.map((row) => _pluginTile(context, state, row, l10n)),
          ],
        ),
      ),
    );
  }

  Widget _pluginTile(BuildContext context, AppState state, Map<String, dynamic> row, AppLocalizations l10n) {
    final name = (row['name'] as Map?) != null
        ? _localized(row['name'] as Map, l10n.localeName)
        : (row['id'] as String);
    final version = row['version'] as String? ?? '';
    final total = row['totalBytes'] as int;
    final enabled = row['enabled'] as bool? ?? true;
    final lastUsed = row['lastUsedAt'] as int? ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        // No plugin icons: show the name and version directly.
        title: Text(name, style: TextStyle(fontWeight: FontWeight.w600, color: enabled ? null : Theme.of(context).colorScheme.outline)),
        subtitle: Text(
          'v$version'
          '${enabled ? '' : ' · ${l10n.storagePluginDisabled}'}'
          '${_sort == 'lastUsed' ? ' · ${lastUsed == 0 ? l10n.storageNeverUsed : _relativeTime(lastUsed, l10n)}' : ''}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Text('${_mb(total)} ${l10n.storageMB}', style: const TextStyle(fontSize: 13)),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StorageDetailPage(pluginId: row['id'] as String),
        )),
      ),
    );
  }

  static String _localized(Map name, String locale) {
    final map = Map<String, dynamic>.from(name);
    final value = locale.toLowerCase().startsWith('zh') ? map['zh'] : map['en'];
    return (value as String?)?.isNotEmpty == true ? value as String : (map['en'] as String? ?? '');
  }

  static String _relativeTime(int epochMs, AppLocalizations l10n) {
    final diff = DateTime.now().millisecondsSinceEpoch - epochMs;
    if (diff < 0 || diff < 60 * 1000) return '${l10n.storageLastUsed}: now';
    final minutes = diff ~/ (60 * 1000);
    if (minutes < 60) return '${l10n.storageLastUsed}: ${minutes}m';
    final hours = minutes ~/ 60;
    if (hours < 24) return '${l10n.storageLastUsed}: ${hours}h';
    final days = hours ~/ 24;
    return '${l10n.storageLastUsed}: ${days}d';
  }
}

/// Segmented usage bar. Each segment is one plugin, labeled by its name rather
/// than a fixed palette; widths follow each plugin's share of the used bytes.
class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.usedMiB,
    required this.limitMiB,
    required this.percent,
    required this.l10nUsedOf,
    required this.l10nHint,
  });

  final String usedMiB;
  final String limitMiB;
  final double percent;
  final String l10nUsedOf;
  final String l10nHint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final rows = context.watch<AppState>().storageOverview();
    final totalUsed = rows.fold<int>(0, (s, r) => s + (r['totalBytes'] as int));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10nUsedOf, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(l10n.storageSubtitle, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: percent,
                        strokeWidth: 8,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                      Text('${(percent * 100).round()}%', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${l10n.storageDetailTotal}: $usedMiB ${l10n.storageMB}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      Text('${l10n.storageTotalLimit}: $limitMiB ${l10n.storageMB}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text('${l10n.storageDefaultQuota}: ${AppState.formatMiB(context.read<AppState>().defaultQuotaBytes / (1024 * 1024))} ${l10n.storageMB}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (totalUsed > 0)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 22,
                  child: Row(
                    children: [
                      for (final row in rows)
                        Flexible(
                          flex: (row['totalBytes'] as int).clamp(1, totalUsed),
                          child: Container(
                            color: _segmentColor(rows.indexOf(row)),
                            height: double.infinity,
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else
              Container(height: 22, decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(6))),
            const SizedBox(height: 8),
            Text(l10nHint, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final row in rows)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 10, height: 10, color: _segmentColor(rows.indexOf(row))),
                      const SizedBox(width: 4),
                      Text(_StorageScreenState._localized((row['name'] as Map), l10n.localeName),
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Color _segmentColor(int index) {
    const palette = <Color>[
      Color(0xFF2962FF), Color(0xFFF9A825), Color(0xFF8E24AA),
      Color(0xFF43A047), Color(0xFF00ACC1), Color(0xFFE53935),
      Color(0xFF6D4C41), Color(0xFF546E7A),
    ];
    return palette[index % palette.length];
  }
}

/// Detail page for one plugin: total / plugin / data / cache, clear cache, and
/// a quota adjuster constrained by the 500MB ceiling.
class StorageDetailPage extends StatefulWidget {
  const StorageDetailPage({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<StorageDetailPage> createState() => _StorageDetailPageState();
}

class _StorageDetailPageState extends State<StorageDetailPage> {
  late TextEditingController _controller;
  String? _message;

  @override
  void initState() {
    super.initState();
    final quota = context.read<AppState>().quotaFor(widget.pluginId);
    _controller = TextEditingController(text: AppState.formatMiB(quota / (1024 * 1024)));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _mb(int bytes) => AppState.formatMiB(bytes / (1024 * 1024));

  Future<void> _saveQuota(AppState state, AppLocalizations l10n) async {
    final parsed = double.tryParse(_controller.text.trim().replaceAll(',', ''));
    if (parsed == null || parsed <= 0) {
      setState(() => _message = l10n.storageQuotaRejected);
      return;
    }
    final bytes = (parsed * 1024 * 1024).round();
    final ok = await state.setPluginQuota(widget.pluginId, bytes);
    setState(() => _message = ok ? l10n.storageQuotaSaved : l10n.storageQuotaRejected);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();
    final row = state.storageOverview().firstWhere(
          (r) => r['id'] == widget.pluginId,
          orElse: () => <String, dynamic>{
            'id': widget.pluginId,
            'name': {'en': widget.pluginId, 'zh': widget.pluginId},
            'version': '',
            'enabled': true,
            'quotaBytes': 0,
            'pluginBytes': 0,
            'dataBytes': 0,
            'cacheBytes': 0,
            'totalBytes': 0,
            'lastUsedAt': 0,
          },
        );
    final name = _StorageScreenState._localized((row['name'] as Map), l10n.localeName);
    final version = row['version'] as String? ?? '';
    final pluginBytes = row['pluginBytes'] as int;
    final dataBytes = row['dataBytes'] as int; // includes cache
    final cacheBytes = row['cacheBytes'] as int;
    final totalBytes = row['totalBytes'] as int;
    final share = AppState.formatMiB(state.defaultQuotaBytes / (1024 * 1024));

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // Plugin identity: name + version, no icon.
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('v$version', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  _row(l10n.storageDetailTotal, '${_mb(totalBytes)} ${l10n.storageMB}', bold: true),
                  _divider(),
                  _row(l10n.storageDetailPlugin, '${_mb(pluginBytes)} ${l10n.storageMB}'),
                  _divider(),
                  _row(l10n.storageDetailData, '${_mb(dataBytes)} ${l10n.storageMB}'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  _row(l10n.storageDetailCache, '${_mb(cacheBytes)} ${l10n.storageMB}'),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: cacheBytes == 0
                          ? null
                          : () async {
                              await state.clearPluginCache(widget.pluginId);
                              setState(() => _message = l10n.storageCacheCleared);
                            },
                      child: Text(l10n.storageClearCache),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.storageQuotaAdjust, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(l10n.storageQuotaHint(share), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: '${l10n.storageQuota} (${l10n.storageMB})',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed: () => _saveQuota(state, l10n),
                          child: Text(l10n.save),
                        ),
                      ],
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 10),
                      Text(_message!, style: TextStyle(fontSize: 12, color: scheme.primary)),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w700 : FontWeight.normal)),
            Text(value, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w700 : FontWeight.normal)),
          ],
        ),
      );

  Widget _divider() => Divider(height: 1, indent: 16, endIndent: 16, color: Theme.of(context).colorScheme.outlineVariant);
}
