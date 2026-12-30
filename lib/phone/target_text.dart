import 'package:flutter/widgets.dart';

import '../data/database.dart';
import '../l10n/l10n.dart';
import 'number_format.dart';

String repsTargetText(BuildContext context, {int? reps, double? weightKg}) {
  final l10n = context.l10n;
  if (reps == null && weightKg == null) return l10n.routineTapToEdit;
  if (reps == null) return l10n.commonWeightKg(formatKg(context, weightKg!));
  if (weightKg == null) return l10n.routineRepsCount(reps);
  return l10n.routineRepsTimesWeight(reps, formatKg(context, weightKg));
}

String secondsTargetText(
  BuildContext context, {
  int? seconds,
  double? weightKg,
}) {
  final l10n = context.l10n;
  if (seconds == null) return l10n.routineTapToEdit;
  if (weightKg != null && weightKg > 0) {
    return l10n.routineSecondsWithWeight(seconds, formatKg(context, weightKg));
  }
  return l10n.routineSecondsShort(seconds);
}

/// One summary when every set is the same, else the sets after each other.
String setTargetsText(
  BuildContext context,
  String kind,
  Iterable<TargetValues> sets,
) {
  final texts = [
    for (final set in sets)
      kind == exerciseKindTime
          ? secondsTargetText(
              context,
              seconds: set.seconds,
              weightKg: set.weightKg,
            )
          : repsTargetText(context, reps: set.reps, weightKg: set.weightKg),
  ];
  if (texts.toSet().length > 1) return texts.join(', ');
  return '${context.l10n.routineSetCount(texts.length)} · ${texts.first}';
}
