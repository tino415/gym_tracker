import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../data/exercise_params.dart';
import '../../l10n/l10n.dart';

const _uuid = Uuid();

class ParamOrderEditor extends StatelessWidget {
  const ParamOrderEditor({
    super.key,
    required this.order,
    required this.onChanged,
  });

  final List<ParamEntry> order;
  final ValueChanged<List<ParamEntry>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.paramsTitle, style: theme.textTheme.titleMedium),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: _reorder,
          children: [
            for (var i = 0; i < order.length; i++) _row(context, i, order[i]),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _add(context),
            icon: const Icon(Icons.add),
            label: Text(l10n.paramsAdd),
          ),
        ),
        Text(
          l10n.paramsDifficultyHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, int index, ParamEntry entry) {
    final l10n = context.l10n;
    final caption = switch (index) {
      0 => l10n.paramsOnWatchFace,
      1 => l10n.paramsSwipePage,
      _ => null,
    };
    final kindSummary = switch (entry) {
      WeightEntry() => null,
      CustomParam(isChoice: true, :final pickableOptions) =>
        l10n.paramsChoiceSummary(pickableOptions.map((o) => o.name).join(', ')),
      CustomParam() => l10n.paramsKindNumber,
    };
    final subtitle = [?kindSummary, ?caption].join(' · ');
    return ListTile(
      key: ValueKey(switch (entry) {
        WeightEntry() => 'weight',
        CustomParam(:final id) => id,
      }),
      contentPadding: EdgeInsets.zero,
      title: Text(switch (entry) {
        WeightEntry() => l10n.commonWeight,
        CustomParam(:final name) => name,
      }),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      onTap: entry is CustomParam ? () => _edit(context, index, entry) : null,
      leading: ReorderableDragStartListener(
        index: index,
        child: const Icon(Icons.drag_handle),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DifficultySwitch(
            value: entry.isDifficulty,
            onChanged: (on) =>
                onChanged([...order]..[index] = entry.withDifficulty(on)),
          ),
          Visibility(
            visible: entry is CustomParam,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: IconButton(
              onPressed: () => onChanged([...order]..removeAt(index)),
              icon: const Icon(Icons.close),
              tooltip: l10n.paramsRemove,
            ),
          ),
        ],
      ),
    );
  }

  void _reorder(int from, int to) {
    final next = [...order];
    final moved = next.removeAt(from);
    next.insert(to > from ? to - 1 : to, moved);
    onChanged(next);
  }

  Future<void> _add(BuildContext context) async {
    final added = await showDialog<CustomParam>(
      context: context,
      builder: (_) => const ParamDialog(),
    );
    if (added != null) onChanged([...order, added]);
  }

  Future<void> _edit(BuildContext context, int index, CustomParam entry) async {
    final edited = await showDialog<CustomParam>(
      context: context,
      builder: (_) => ParamDialog(initial: entry),
    );
    if (edited != null) onChanged([...order]..[index] = edited);
  }
}

class _DifficultySwitch extends StatelessWidget {
  const _DifficultySwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.paramsDifficulty;
    return Semantics(
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 32,
            child: FittedBox(
              child: Switch(value: value, onChanged: onChanged),
            ),
          ),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// Adds a parameter, or renames one and edits its options. The kind is picked
/// once: an existing parameter keeps it, since its stored values mean
/// different things as a number and as an option id.
class ParamDialog extends StatefulWidget {
  const ParamDialog({super.key, this.initial});

  final CustomParam? initial;

  @override
  State<ParamDialog> createState() => _ParamDialogState();
}

class _OptionDraft {
  _OptionDraft({required this.option, required this.isStored})
    : controller = TextEditingController(text: option.name);

  final ParamOption option;
  final bool isStored;
  final TextEditingController controller;

  String get name => controller.text.trim();

  ParamOption toOption() => option.renamed(name.isEmpty ? option.name : name);
}

class _ParamDialogState extends State<ParamDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late var _kind = widget.initial?.kind ?? ParamKind.number;
  late final List<_OptionDraft> _visible = [
    for (final o in widget.initial?.pickableOptions ?? const <ParamOption>[])
      _OptionDraft(option: o, isStored: true),
  ];
  late final List<ParamOption> _removed = [
    ...?widget.initial?.options.where((o) => o.removed),
  ];
  late var _nextOptionId = widget.initial?.nextOptionId ?? 1;

  bool get _isNew => widget.initial == null;

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      (_kind == ParamKind.number || _optionNamesAreValid);

  bool get _optionNamesAreValid {
    final names = [
      for (final d in _visible)
        if (d.name.isNotEmpty) d.name,
    ];
    return names.isNotEmpty && names.toSet().length == names.length;
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _name.dispose();
    for (final d in _visible) {
      d.controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(_isNew ? l10n.paramsNew : l10n.paramsEdit),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: _isNew,
                decoration: InputDecoration(labelText: l10n.paramsName),
              ),
              const SizedBox(height: 16),
              SegmentedButton<ParamKind>(
                segments: [
                  ButtonSegment(
                    value: ParamKind.number,
                    label: Text(l10n.paramsKindNumber),
                  ),
                  ButtonSegment(
                    value: ParamKind.choice,
                    label: Text(l10n.paramsKindChoice),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: _isNew
                    ? (s) => setState(() => _kind = s.first)
                    : null,
              ),
              if (_kind == ParamKind.choice) ..._optionEditors(context),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _canSave
              ? () => Navigator.of(context).pop(_build())
              : null,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }

  List<Widget> _optionEditors(BuildContext context) {
    final l10n = context.l10n;
    return [
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (from, to) => setState(() {
          final moved = _visible.removeAt(from);
          _visible.insert(to > from ? to - 1 : to, moved);
        }),
        children: [
          for (var i = 0; i < _visible.length; i++)
            Row(
              key: ObjectKey(_visible[i]),
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: const Icon(Icons.drag_handle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _visible[i].controller,
                    autofocus: _visible[i].option.name.isEmpty,
                    decoration: InputDecoration(labelText: l10n.paramsOption),
                    onChanged: (_) => _refresh(),
                  ),
                ),
                IconButton(
                  onPressed: () => _removeOption(i),
                  icon: const Icon(Icons.close),
                  tooltip: l10n.paramsRemoveOption,
                ),
              ],
            ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _addOption,
          icon: const Icon(Icons.add),
          label: Text(l10n.paramsAddOption),
        ),
      ),
    ];
  }

  void _addOption() => setState(
    () => _visible.add(
      _OptionDraft(
        option: ParamOption(id: _nextOptionId++, name: ''),
        isStored: false,
      ),
    ),
  );

  void _removeOption(int index) {
    final draft = _visible[index];
    setState(() {
      _visible.removeAt(index);
      if (draft.isStored) _removed.add(draft.toOption().asRemoved);
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => draft.controller.dispose(),
    );
  }

  CustomParam _build() {
    final name = _name.text.trim();
    final options = _kind == ParamKind.choice
        ? [
            for (final d in _visible)
              if (d.isStored || d.name.isNotEmpty) d.toOption(),
            ..._removed,
          ]
        : const <ParamOption>[];
    final initial = widget.initial;
    return initial == null
        ? CustomParam(id: _uuid.v4(), name: name, kind: _kind, options: options)
        : initial.copyWith(name: name, options: options);
  }
}
