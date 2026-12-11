import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_runtime.dart';
import 'package:todo/widgets/plugin_form_sheet.dart';

/// Runs the two-phase declarative form flow for a [PluginOpenForm] request:
/// invoke the plugin's get handler for the definition, show the host-rendered
/// [PluginFormSheet], then invoke the save handler with the collected values.
///
/// This is the single generic seam for "open a form" — used by tab sections,
/// home cards, quick actions and generic card actions. The host never
/// interprets field semantics; all meaning lives in the plugin.
Future<void> openPluginForm(
  BuildContext context, {
  required String pluginId,
  required PluginOpenForm spec,
  VoidCallback? onSubmitted,
}) async {
  final state = context.read<AppState>();
  final defResult = await state.invokePlugin(
    pluginId, spec.getHandler, spec.basePayload);
  final definition = defResult.data;
  if (definition == null || !context.mounted) return;
  final values = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PluginFormSheet(definition: definition, pluginId: pluginId),
  );
  if (values == null) return;
  await state.invokePlugin(
    pluginId,
    spec.saveHandler,
    <String, dynamic>{...spec.basePayload, 'values': values},
  );
  onSubmitted?.call();
}

/// Detects an `openForm` block in any handler result and launches it.
///
/// Returns true when a form was opened. This lets a quick action or card
/// action handler be a pure form entry point: it only needs to return
/// `{ openForm: {...} }` and the host opens the matching form.
Future<bool> maybeOpenFormFromResult(
  BuildContext context, {
  required String pluginId,
  required PluginInvokeResult result,
  VoidCallback? onSubmitted,
}) async {
  final spec = PluginOpenForm.fromJson(result.data?['openForm']);
  if (spec == null || !context.mounted) return false;
  await openPluginForm(
    context,
    pluginId: pluginId,
    spec: spec,
    onSubmitted: onSubmitted,
  );
  return true;
}
