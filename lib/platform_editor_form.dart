import 'dart:async';

import 'package:flutter/material.dart';

import 'app_navigation.dart';
import 'theme.dart';
import 'ui_components.dart';

bool get platformEditorInForeground =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
    appNavigatorKey.currentState?.overlay?.context.mounted == true;

typedef EditorForm =
    Future<Map<String, Object?>?> Function(
      String source,
      String title,
      String message,
      List<EditorField> fields,
    );

class EditorField {
  const EditorField(
    this.id,
    this.label,
    this.type, {
    this.options = const [],
    this.required = false,
  });
  final String id, label, type;
  final List<String> options;
  final bool required;
}

Future<Map<String, Object?>?> showPlatformEditorForm(
  String source,
  String title,
  String message,
  List<EditorField> fields,
) async {
  if (!platformEditorInForeground) return null;
  final navigator = appNavigatorKey.currentState!;
  RawDialogRoute<List<String>>? picker;
  final route = TideDialogs.route<Map<String, Object?>>(
    barrierDismissible: false,
    builder: (_) => _EditorDialog(
      source: source,
      title: title,
      message: message,
      fields: fields,
      choose: (field, selected) async {
        if (picker != null || !platformEditorInForeground) return null;
        final selection = TideDialogs.route<List<String>>(
          builder: (_) => _EditorPicker(field: field, initial: selected),
        );
        picker = selection;
        try {
          return await navigator.push(selection);
        } finally {
          picker = null;
        }
      },
    ),
  );
  void cancel() {
    if (!navigator.mounted) return;
    final selection = picker;
    if (selection?.isActive == true) navigator.removeRoute(selection!);
    if (route.isActive) navigator.removeRoute(route);
  }

  final listener = AppLifecycleListener(onHide: cancel);
  final timer = Timer(const Duration(minutes: 2), cancel);
  try {
    return await navigator.push(route);
  } finally {
    timer.cancel();
    listener.dispose();
  }
}

class _EditorSurface extends StatelessWidget {
  const _EditorSurface({
    required this.kind,
    required this.icon,
    required this.title,
    required this.content,
    required this.actions,
  });

  final TideDialogKind kind;
  final IconData icon;
  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final material = Theme.of(context);
    final scheme = material.colorScheme.copyWith(
      primary: theme.primary,
      onPrimary:
          ThemeData.estimateBrightnessForColor(theme.primary) ==
              Brightness.light
          ? Colors.black
          : Colors.white,
      surface: theme.surface,
      onSurface: theme.textStrong,
    );
    return Theme(
      data: material.copyWith(colorScheme: scheme),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 420;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: TideDialogSurface(
                  kind: kind,
                  maxHeightFactor: compact ? 1 : .78,
                  margin: EdgeInsets.fromLTRB(
                    16,
                    compact ? 4 : 16,
                    16,
                    compact ? 4 : 16,
                  ),
                  contentPadding: EdgeInsets.all(compact ? 12 : 18),
                  title: Row(
                    children: [
                      if (!compact) ...[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.primary.withValues(alpha: .13),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(icon, color: theme.primary, size: 19),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'TideFont',
                            fontSize: compact ? 15 : 18,
                            fontWeight: FontWeight.w700,
                            color: theme.textStrong,
                          ),
                        ),
                      ),
                    ],
                  ),
                  content: Material(
                    type: MaterialType.transparency,
                    child: SizedBox(width: double.infinity, child: content),
                  ),
                  actions: [
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: actions,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EditorDialog extends StatefulWidget {
  const _EditorDialog({
    required this.source,
    required this.title,
    required this.message,
    required this.fields,
    required this.choose,
  });
  final String source, title, message;
  final List<EditorField> fields;
  final Future<List<String>?> Function(EditorField, List<String>) choose;

  @override
  State<_EditorDialog> createState() => _EditorDialogState();
}

class _EditorDialogState extends State<_EditorDialog> {
  final _form = GlobalKey<FormState>();
  final _values = <String, Object?>{};

  void _submit() {
    final form = _form.currentState!;
    final errors = form.validateGranularly();
    if (errors.isNotEmpty) {
      final invalid = errors.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (invalid.mounted) {
          Scrollable.ensureVisible(
            invalid.context,
            duration: const Duration(milliseconds: 180),
            alignment: .15,
          );
        }
      });
      return;
    }
    _values.clear();
    form.save();
    Navigator.pop(context, _values);
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return _EditorSurface(
      kind: widget.fields.isEmpty
          ? TideDialogKind.confirm
          : TideDialogKind.form,
      icon: Icons.tune_rounded,
      title: 'SkyTide 平台编辑器',
      content: Scrollbar(
        child: SingleChildScrollView(
          primary: true,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '请求来源：${widget.source}',
                  style: TextStyle(color: theme.textWeak, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.title,
                  style: TextStyle(
                    color: theme.textStrong,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.message.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _EditorMessage(
                    message: widget.message,
                    // The credential destination should not be folded away.
                    collapsible: !widget.fields.any(
                      (field) => field.type == 'secret',
                    ),
                  ),
                ],
                for (final field in widget.fields) ...[
                  const SizedBox(height: 12),
                  _field(theme, field),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.fields.isEmpty ? '允许此操作' : '确认'),
        ),
      ],
    );
  }

  InputDecoration _input(String label, {String? error, bool floating = false}) {
    final theme = TideTheme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: theme.border),
    );
    return InputDecoration(
      labelText: label,
      errorText: error,
      floatingLabelBehavior: floating ? FloatingLabelBehavior.always : null,
      isDense: true,
      filled: true,
      fillColor: theme.surfaceVariant.withValues(alpha: .75),
      border: border,
      enabledBorder: border,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    );
  }

  Widget _field(TideTheme theme, EditorField field) {
    if (field.type == 'single' || field.type == 'multi') {
      final multiple = field.type == 'multi';
      return FormField<List<String>>(
        initialValue: const [],
        validator: (value) => field.required && value!.isEmpty
            ? (multiple ? '请至少选择一项' : '请选择一项')
            : null,
        onSaved: (value) {
          if (multiple) {
            _values[field.id] = value ?? <String>[];
          } else if (value?.isNotEmpty == true) {
            _values[field.id] = value!.single;
          }
        },
        builder: (state) {
          final selected = state.value!;
          final summary = selected.isEmpty
              ? (multiple ? '请选择一项或多项' : '请选择')
              : (multiple
                    ? '已选 ${selected.length} 项 · ${selected.join('、')}'
                    : selected.single);
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              FocusScope.of(state.context).unfocus();
              final result = await widget.choose(field, selected);
              if (state.mounted && result != null) state.didChange(result);
            },
            child: InputDecorator(
              decoration: _input(
                field.label,
                error: state.errorText,
                floating: true,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected.isEmpty
                            ? theme.textWeak
                            : theme.textStrong,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.expand_more_rounded,
                    color: theme.textWeak,
                    size: 20,
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
    if (field.type == 'toggle') {
      return FormField<bool>(
        initialValue: false,
        onSaved: (value) => _values[field.id] = value == true,
        builder: (state) => SwitchListTile.adaptive(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          tileColor: theme.surfaceVariant.withValues(alpha: .75),
          title: Text(
            field.label,
            style: TextStyle(color: theme.textStrong, fontSize: 14),
          ),
          value: state.value == true,
          onChanged: state.didChange,
        ),
      );
    }

    final secret = field.type == 'secret';
    final multiline = field.type == 'multiline';
    return TextFormField(
      decoration: _input(field.label).copyWith(counterText: ''),
      style: TextStyle(color: theme.textStrong, fontSize: 14),
      obscureText: secret,
      autocorrect: !secret,
      enableSuggestions: !secret,
      minLines: multiline ? 2 : 1,
      maxLines: multiline ? 4 : 1,
      maxLength: secret ? 4096 : 2000,
      keyboardType: switch (field.type) {
        'number' => const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        'multiline' => TextInputType.multiline,
        _ => TextInputType.text,
      },
      onSaved: (raw) {
        final value = raw?.trim() ?? '';
        if (value.isNotEmpty) {
          _values[field.id] = field.type == 'number' ? num.parse(value) : value;
        }
      },
      validator: (raw) {
        final value = raw?.trim() ?? '';
        if (value.isEmpty) return field.required ? '请填写此项' : null;
        if (field.type == 'number' && num.tryParse(value)?.isFinite != true) {
          return '请输入有效数字';
        }
        return null;
      },
    );
  }
}

class _EditorMessage extends StatefulWidget {
  const _EditorMessage({required this.message, required this.collapsible});
  final String message;
  final bool collapsible;

  @override
  State<_EditorMessage> createState() => _EditorMessageState();
}

class _EditorMessageState extends State<_EditorMessage> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final style = TextStyle(color: theme.textWeak, fontSize: 13, height: 1.55);
    const previewLines = 4;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceVariant.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            var overflows = false;
            if (widget.collapsible) {
              final painter = TextPainter(
                text: TextSpan(text: widget.message, style: style),
                textDirection: TextDirection.ltr,
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: previewLines,
              )..layout(maxWidth: constraints.maxWidth);
              overflows = painter.didExceedMaxLines;
              painter.dispose();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.message,
                  textDirection: TextDirection.ltr,
                  maxLines: overflows && !_expanded ? previewLines : null,
                  overflow: overflows && !_expanded
                      ? TextOverflow.ellipsis
                      : null,
                  style: style,
                ),
                if (overflows)
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 17,
                    ),
                    label: Text(_expanded ? '收起内容' : '展开完整内容'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EditorPicker extends StatefulWidget {
  const _EditorPicker({required this.field, required this.initial});
  final EditorField field;
  final List<String> initial;

  @override
  State<_EditorPicker> createState() => _EditorPickerState();
}

class _EditorPickerState extends State<_EditorPicker> {
  late final _selected = widget.initial.toSet();

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final multiple = field.type == 'multi';
    final theme = TideTheme.of(context);
    return _EditorSurface(
      kind: TideDialogKind.choice,
      icon: multiple ? Icons.checklist_rounded : Icons.list_alt_rounded,
      title: field.label,
      content: Scrollbar(
        child: ListView.separated(
          primary: true,
          shrinkWrap: true,
          itemCount: field.options.length,
          separatorBuilder: (_, _) => const SizedBox(height: 4),
          itemBuilder: (_, index) {
            final option = field.options[index];
            final active = _selected.contains(option);
            return Semantics(
              selected: active,
              child: ListTile(
                dense: true,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: active ? theme.primary.withValues(alpha: .12) : null,
                title: Text(
                  option,
                  style: TextStyle(color: theme.textStrong, fontSize: 14),
                ),
                trailing: Icon(
                  multiple
                      ? (active
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded)
                      : (active
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked),
                  color: active ? theme.primary : theme.textWeak,
                  size: 20,
                ),
                onTap: () {
                  if (!multiple) {
                    Navigator.pop(context, [option]);
                    return;
                  }
                  setState(() {
                    if (!_selected.remove(option)) _selected.add(option);
                  });
                },
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (!multiple && !field.required && _selected.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, <String>[]),
            child: const Text('清空'),
          ),
        if (multiple)
          FilledButton(
            onPressed: field.required && _selected.isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    field.options.where(_selected.contains).toList(),
                  ),
            child: Text('应用 (${_selected.length})'),
          ),
      ],
    );
  }
}
