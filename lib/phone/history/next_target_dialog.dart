import 'package:flutter/material.dart';

import '../../data/exercise_kind.dart';
import '../../data/target_suggestion.dart';
import '../../l10n/l10n.dart';
import '../number_format.dart';

Future<Map<String, TargetValues>?> showNextTargetDialog(
  BuildContext context, {
  required String exerciseName,
  required String kind,
  required Map<String, TargetValues> current,
}) => showDialog<Map<String, TargetValues>>(
  context: context,
  builder: (_) => _NextTargetDialog(
    exerciseName: exerciseName,
    kind: kind,
    current: current,
  ),
);

class _NextTargetDialog extends StatefulWidget {
  const _NextTargetDialog({
    required this.exerciseName,
    required this.kind,
    required this.current,
  });

  final String exerciseName;
  final String kind;
  final Map<String, TargetValues> current;

  @override
  State<_NextTargetDialog> createState() => _NextTargetDialogState();
}

class _NextTargetDialogState extends State<_NextTargetDialog> {
  List<_TargetLine>? _lines;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lines ??= _targetLines();
  }

  @override
  void dispose() {
    for (final line in _lines ?? const <_TargetLine>[]) {
      line.dispose();
    }
    super.dispose();
  }

  List<_TargetLine> _targetLines() {
    final sets = widget.current;
    final shareOneTarget =
        {for (final set in sets.values) (_amountOf(set), set.weightKg)}
            .length ==
        1;
    _TargetLine lineFor(Iterable<String> setIds) {
      final shown = sets[setIds.first]!;
      return _TargetLine(
        setIds: setIds.toList(),
        amount: _amountOf(shown),
        weightKg: shown.weightKg,
        weightText: switch (shown.weightKg) {
          final kg? => formatKg(context, kg),
          null => null,
        },
      );
    }

    return shareOneTarget
        ? [lineFor(sets.keys)]
        : [
            for (final id in sets.keys) lineFor([id]),
          ];
  }

  bool get _isTimed => widget.kind == exerciseKindTime;

  int? _amountOf(TargetValues set) => _isTimed ? set.seconds : set.reps;

  Map<String, TargetValues>? _typedTargets() {
    final typed = <String, TargetValues>{};
    for (final line in _lines!) {
      if (!line.isValid) return null;
      for (final id in line.setIds) {
        final set = widget.current[id]!;
        typed[id] = TargetValues(
          reps: _isTimed ? set.reps : line.typedAmount,
          seconds: _isTimed ? line.typedAmount : set.seconds,
          weightKg: line.typedWeightKg,
          params: set.params,
        );
      }
    }
    return typed;
  }

  void _save() {
    if (_typedTargets() case final typed?) Navigator.of(context).pop(typed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(l10n.nextTargetTitle),
      content: SizedBox(
        width: 320,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.exerciseName),
            for (final (index, line) in _lines!.indexed)
              _lineFields(index, line),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.historyCancel),
        ),
        FilledButton(
          onPressed: _typedTargets() == null ? null : _save,
          child: Text(l10n.historySave),
        ),
      ],
    );
  }

  Widget _lineFields(int index, _TargetLine line) {
    final l10n = context.l10n;
    final isLastLine = index == _lines!.length - 1;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Text(
              line.setIds.length == 1
                  ? l10n.nextTargetSet(index + 1)
                  : l10n.nextTargetAllSets(line.setIds.length),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _numberField(
              line.amount,
              label: _isTimed ? l10n.historySeconds : l10n.historyReps,
              unit: _isTimed ? l10n.commonUnitSeconds : null,
              isFirst: index == 0,
              isLast: isLastLine && line.weight == null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: switch (line.weight) {
              final weight? => _numberField(
                weight,
                label: l10n.historyWeight,
                unit: l10n.commonUnitKg,
                hasDecimals: true,
                isLast: isLastLine,
              ),
              null => const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller, {
    required String label,
    required bool isLast,
    String? unit,
    bool hasDecimals = false,
    bool isFirst = false,
  }) => TextField(
    controller: controller,
    autofocus: isFirst,
    keyboardType: TextInputType.numberWithOptions(decimal: hasDecimals),
    textInputAction: isLast ? TextInputAction.done : TextInputAction.next,
    onChanged: (_) => setState(() {}),
    onSubmitted: isLast ? (_) => _save() : null,
    decoration: InputDecoration(
      labelText: label,
      suffixText: unit,
      isDense: true,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    ),
  );
}

/// The fields of one set, or of every set when they share a target.
class _TargetLine {
  _TargetLine({
    required this.setIds,
    required int? amount,
    required this.weightKg,
    required this.weightText,
  }) : amount = TextEditingController(text: '${amount ?? ''}'),
       weight = weightText == null
           ? null
           : TextEditingController(text: weightText);

  final List<String> setIds;
  final double? weightKg;
  final String? weightText;
  final TextEditingController amount;
  final TextEditingController? weight;

  int? get typedAmount => int.tryParse(amount.text.trim());

  double? get typedWeightKg {
    final text = weight?.text;
    if (text == null || text == weightText) return weightKg;
    final typed = parseDecimal(text);
    return typed == null ? null : (typed * 10).roundToDouble() / 10;
  }

  bool get isValid => (typedAmount ?? 0) > 0 && (weight == null || _isWeightValid);

  bool get _isWeightValid {
    final kg = typedWeightKg;
    return kg != null && kg.isFinite && kg >= 0;
  }

  void dispose() {
    amount.dispose();
    weight?.dispose();
  }
}
