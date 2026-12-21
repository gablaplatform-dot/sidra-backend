import '../../../core/network/api_exception.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/form_style.dart';
import '../../../core/widgets/recovery_notice.dart';

class WorkspaceField {
  const WorkspaceField(
    this.keyName,
    this.label, {
    this.type = 'text',
    this.required = false,
    this.options = const [],
    this.value,
    this.labels = const {},
  });
  final String keyName, label, type;
  final bool required;
  final List<String> options;
  final Map<String, String> labels;
  final dynamic value;
}

Future<bool?> showWorkspaceForm(
  BuildContext context, {
  required String title,
  required List<WorkspaceField> fields,
  required Future<void> Function(Map<String, dynamic>) save,
  String action = 'Save',
}) => showModalBottomSheet<bool>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: false,
  enableDrag: false,
  isDismissible: false,
  constraints: const BoxConstraints(maxWidth: 560),
  backgroundColor: GablaFormSurface.paper,
  shape: GablaFormSurface.sheetShape,
  builder: (_) =>
      WorkspaceForm(title: title, fields: fields, save: save, action: action),
);

class WorkspaceForm extends StatefulWidget {
  const WorkspaceForm({
    super.key,
    required this.title,
    required this.fields,
    required this.save,
    required this.action,
    this.inline = false,
  });
  final String title, action;
  final bool inline;
  final List<WorkspaceField> fields;
  final Future<void> Function(Map<String, dynamic>) save;
  @override
  State<WorkspaceForm> createState() => _WorkspaceFormState();
}

class _WorkspaceFormState extends State<WorkspaceForm> {
  final _form = GlobalKey<FormState>();
  late final _controllers = {
    for (final field in widget.fields)
      field.keyName: TextEditingController(text: field.value?.toString() ?? ''),
  };
  late final Map<String, dynamic> _values = {
    for (final field in widget.fields) field.keyName: field.value,
  };
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: GablaFormSurface(child: Builder(builder: _buildForm)),
  );

  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    final form = Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!widget.inline)
                IconButton(
                  tooltip: 'Close form',
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          if (!widget.inline) const Divider(),
          const SizedBox(height: 16),
          for (final f in widget.fields)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: f.type == 'bool'
                  ? SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(f.label),
                      value: _values[f.keyName] == true,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _values[f.keyName] = v),
                    )
                  : GablaFormLabel(
                      label: f.label,
                      child: f.options.isNotEmpty
                          ? DropdownButtonFormField<String>(
                              initialValue:
                                  f.options.contains(_values[f.keyName])
                                  ? _values[f.keyName]
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(),
                              items: f.options
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s,
                                      child: Text(
                                        f.labels[s] ?? s,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _busy
                                  ? null
                                  : (v) => _values[f.keyName] = v,
                              validator: (v) => f.required && (v ?? '').isEmpty
                                  ? 'Choose ${f.label.toLowerCase()}.'
                                  : null,
                            )
                          : TextFormField(
                              controller: _controllers[f.keyName],
                              enabled: !_busy,
                              obscureText: f.type == 'password',
                              maxLines: f.type == 'long' ? 3 : 1,
                              keyboardType: f.type == 'number'
                                  ? const TextInputType.numberWithOptions(
                                      decimal: true,
                                    )
                                  : f.type == 'email'
                                  ? TextInputType.emailAddress
                                  : TextInputType.text,
                              decoration: const InputDecoration(),
                              validator: (v) {
                                if (f.required && (v ?? '').trim().isEmpty)
                                  return 'Enter ${f.label.toLowerCase()}.';
                                if (f.type == 'number' &&
                                    (v ?? '').isNotEmpty &&
                                    double.tryParse(v!) == null)
                                  return 'Enter a valid number.';
                                if (f.type == 'password' &&
                                    (v?.length ?? 0) < 8)
                                  return 'Use at least 8 characters.';
                                return null;
                              },
                            ),
                    ),
            ),
          if (_error case final error?)
            RecoveryNotice(title: 'Changes not saved', message: error),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              shape: const RoundedRectangleBorder(
                borderRadius: gablaFieldRadius,
              ),
            ),
            onPressed: _busy
                ? null
                : () async {
                    if (_busy || !_form.currentState!.validate()) return;
                    setState(() {
                      _busy = true;
                      _error = null;
                    });
                    try {
                      final values = <String, dynamic>{
                        for (final f in widget.fields)
                          f.keyName: f.type == 'bool' || f.options.isNotEmpty
                              ? _values[f.keyName]
                              : f.type == 'number'
                              ? num.tryParse(
                                  _controllers[f.keyName]!.text.trim(),
                                )
                              : _controllers[f.keyName]!.text.trim(),
                      };
                      await widget.save(values);
                      if (!mounted) return;
                      setState(() => _busy = false);
                      if (!widget.inline) Navigator.pop(this.context, true);
                    } catch (e) {
                      if (mounted)
                        setState(() {
                          _busy = false;
                          _error = friendlyErrorMessage(
                            e,
                            fallback:
                                'Your entries are still here. Try saving again.',
                          );
                        });
                    }
                  },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(_busy ? 'Saving…' : widget.action),
            ),
          ),
        ],
      ),
    );
    if (widget.inline) return form;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          22,
          6,
          22,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(child: form),
      ),
    );
  }
}
