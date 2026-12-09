import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/providers/app_state.dart';

/// Renders one plugin handler result, running the handler from state instead of
/// from `build()`.
///
/// The obvious `FutureBuilder(future: state.invokePlugin(...))` written inline
/// in `build()` is a trap for this app: `AppState` notifies on every completed
/// gateway request, plugin screens watch `AppState`, and so each notification
/// would queue a *fresh* handler run while the previous one is still pending.
/// Handler runs are serialized per plugin on its own QuickJS context and host
/// isolate, so the queue grows without bound — every plugin page shows a spinner
/// at once and no request ever settles.
///
/// This widget keeps the run in its state: it invokes once per input change,
/// never more than one at a time (a refresh requested while running is folded
/// into a single follow-up run), and it keeps showing the previous result while
/// refreshing, so a reload never flashes a spinner.
class PluginInvokeBuilder extends StatefulWidget {
  const PluginInvokeBuilder({
    super.key,
    required this.pluginId,
    required this.handler,
    this.payload = const <String, dynamic>{},
    this.token,
    required this.builder,
    this.loading,
  });

  final String pluginId;
  final String handler;
  final Map<String, dynamic> payload;

  /// Extra value that forces a refresh when it changes (a month key, a reload
  /// counter, a data revision). Refreshes stay opt-in and explicit, which is
  /// what breaks the notify -> invoke -> notify feedback loop.
  final Object? token;

  final Widget Function(BuildContext context, Map<String, dynamic> data) builder;

  /// Shown until the first result arrives.
  final Widget? loading;

  @override
  State<PluginInvokeBuilder> createState() => _PluginInvokeBuilderState();
}

class _PluginInvokeBuilderState extends State<PluginInvokeBuilder> {
  Map<String, dynamic>? _data;
  bool _running = false;
  bool _again = false;
  late String _signature;

  @override
  void initState() {
    super.initState();
    _signature = _describe();
    _start();
  }

  @override
  void didUpdateWidget(PluginInvokeBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _describe();
    if (next == _signature) return;
    _signature = next;
    _start();
  }

  String _describe() {
    String body;
    try {
      body = jsonEncode(widget.payload);
    } on JsonUnsupportedObjectError {
      body = widget.payload.toString();
    }
    return '${widget.pluginId}\u0000${widget.handler}\u0000$body'
        '\u0000${widget.token}';
  }

  void _start() {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final state = context.read<AppState>();
    state
        .invokePlugin(widget.pluginId, widget.handler, widget.payload)
        .then(
          (result) => _apply(result.data),
          onError: (Object _) => _apply(null),
        )
        .whenComplete(_finish);
  }

  void _apply(Map<String, dynamic>? data) {
    if (!mounted) return;
    setState(() => _data = data ?? const <String, dynamic>{});
  }

  void _finish() {
    _running = false;
    if (!_again) return;
    _again = false;
    if (mounted) _start();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) return widget.loading ?? const SizedBox.shrink();
    return widget.builder(context, data);
  }
}
