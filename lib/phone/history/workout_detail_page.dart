import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../l10n/l10n.dart';
import '../routines/exercise_picker.dart';
import '../routines/set_editor_dialog.dart' show ChoiceParamField;
import '../circuit_units.dart';
import '../number_format.dart';
import '../target_text.dart';
import 'next_target_dialog.dart';

class WorkoutDetailPage extends ConsumerStatefulWidget {
  const WorkoutDetailPage({
    super.key,
    required this.workoutId,
    this.embedded = false,
    this.onDeleted,
  });

  final String workoutId;

  /// Hosted in the wide master-detail pane rather than pushed as a route: no
  /// back stack, so delete reports out via [onDeleted] instead of popping.
  final bool embedded;

  /// Called when an embedded editor deletes its workout (clears the selection).
  final VoidCallback? onDeleted;

  @override
  ConsumerState<WorkoutDetailPage> createState() => _WorkoutDetailPageState();
}

class _WorkoutDetailPageState extends ConsumerState<WorkoutDetailPage> {
  @override
  Widget build(BuildContext context) {
    final asyncSnap = ref.watch(fullWorkoutProvider(widget.workoutId));
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(context.l10n.historyDetailTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: context.l10n.historyDeleteWorkout,
            onPressed: () => _deleteWorkout(context),
          ),
        ],
      ),
      body: asyncSnap.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(context.l10n.historyError('$e'))),
        data: (snap) {
          if (snap == null) {
            return Center(child: Text(context.l10n.historyNotFound));
          }
          return _Body(snap: snap);
        },
      ),
    );
  }

  Future<void> _deleteWorkout(BuildContext context) async {
    final router = GoRouter.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.historyDeleteTitle),
        content: Text(ctx.l10n.historyDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.historyCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.historyDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(workoutRepositoryProvider).deleteWorkout(widget.workoutId);
    if (!mounted) return;
    if (widget.embedded) {
      widget.onDeleted?.call();
    } else {
      router.pop();
    }
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.snap});

  final FullWorkout snap;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  bool _reorderMode = false;

  FullWorkout get snap => widget.snap;

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(workoutRepositoryProvider);
    // Circuits are positional: consecutive exercises sharing a group are one.
    // Reordering therefore moves whole units, so a drag can never interleave
    // two groups and silently change what the workout means.
    final units = buildCircuitUnits<FullWorkoutExercise>(
      snap.exercises,
      (e) => e.workoutExercise.circuitGroup,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        _TargetSuggestionsCard(
          workoutId: snap.workout.syncId,
          version: snap.workout.version,
        ),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.play_arrow_outlined),
                title: Text(context.l10n.historyStarted),
                subtitle: _StampRow(
                  value: snap.workout.startedAt,
                  onEditDate: () => _editStamp(context, ref, isStart: true, date: true),
                  onEditTime: () => _editStamp(context, ref, isStart: true, date: false),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.stop_outlined),
                title: Text(context.l10n.historyEnded),
                subtitle: snap.workout.endedAt == null
                    // No timestamp to split yet, so offer the full flow.
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () =>
                              _editStamp(context, ref, isStart: false, date: true, thenTime: true),
                          child: Text(context.l10n.historyInProgressSetEnd),
                        ),
                      )
                    : _StampRow(
                        value: snap.workout.endedAt!,
                        onEditDate: () => _editStamp(context, ref, isStart: false, date: true),
                        onEditTime: () => _editStamp(context, ref, isStart: false, date: false),
                      ),
              ),
              if (snap.routine != null)
                ListTile(
                  leading: const Icon(Icons.fitness_center),
                  title: Text(context.l10n.historyRoutine),
                  subtitle: Text(snap.routine!.name),
                ),
              if (snap.workout.avgHeartRate != null ||
                  snap.workout.maxHeartRate != null) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.favorite, color: Colors.redAccent),
                  title: Text(context.l10n.historyHeartRate),
                  subtitle: Text(
                    _hrLine(
                      context,
                      snap.workout.avgHeartRate,
                      snap.workout.maxHeartRate,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (snap.exercises.length > 1)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _reorderMode = !_reorderMode),
              icon: Icon(_reorderMode ? Icons.check : Icons.swap_vert),
              label: Text(
                _reorderMode
                    ? context.l10n.historyDone
                    : context.l10n.historyReorder,
              ),
            ),
          ),
        if (_reorderMode)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: units.length,
            itemBuilder: (context, idx) => _ReorderUnitTile(
              key: ValueKey(units[idx].first.workoutExercise.syncId),
              unit: units[idx],
              index: idx,
              onInnerReorder: (o, n) => _reorderInside(units, idx, o, n),
            ),
            onReorder: (o, n) => _reorderUnits(units, o, n),
          )
        else
          for (final unit in units) ...[
            if (unit.isGroup) const _CircuitHeader(),
            for (final ex in unit.members) ...[
              _ExerciseSection(
                ex: ex,
                inCircuit: unit.isGroup,
                onAddSet: () => _addSet(context, ref, ex),
                onSwapExercise: () => _swapExercise(context, ref, ex),
                onRemoveExercise: () => _removeExercise(context, ref, ex),
                onEditCompletion: (set) =>
                    _editCompletion(context, ref, ex: ex, set: set),
                onRemoveCompletion: (id) => db.deleteCompletion(id),
                onRemoveSet: (id) => db.removeWorkoutSet(id),
              ),
              const SizedBox(height: 12),
            ],
          ],
        if (!_reorderMode)
          Center(
            child: TextButton.icon(
              onPressed: () => _addExercise(context, ref),
              icon: const Icon(Icons.add),
              label: Text(context.l10n.historyAddExercise),
            ),
          ),
      ],
    );
  }

  Future<void> _reorderUnits(
    List<CircuitUnit<FullWorkoutExercise>> units,
    int oldIndex,
    int newIndex,
  ) => ref.read(workoutRepositoryProvider).reorderWorkoutExercises(
    workoutId: snap.workout.syncId,
    orderedIds: reorderUnits(
      units,
      oldIndex,
      newIndex,
      (e) => e.workoutExercise.syncId,
    ),
  );

  Future<void> _reorderInside(
    List<CircuitUnit<FullWorkoutExercise>> units,
    int unitIndex,
    int oldIndex,
    int newIndex,
  ) => ref.read(workoutRepositoryProvider).reorderWorkoutExercises(
    workoutId: snap.workout.syncId,
    orderedIds: reorderWithinUnit(
      units,
      unitIndex,
      oldIndex,
      newIndex,
      (e) => e.workoutExercise.syncId,
    ),
  );

  /// Edit one half of a timestamp. [date] picks which picker opens, so the
  /// time is reachable in one tap instead of only after dismissing a date
  /// dialog. [thenTime] chains both, for a workout with no end time yet —
  /// there's no existing value to keep, so both halves have to be chosen.
  Future<void> _editStamp(
    BuildContext context,
    WidgetRef ref, {
    required bool isStart,
    required bool date,
    bool thenTime = false,
  }) async {
    final initial = isStart ? snap.workout.startedAt : snap.workout.endedAt;
    final base = initial ?? DateTime.now();
    var merged = base;

    if (date) {
      final picked = await showDatePicker(
        context: context,
        initialDate: base,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (picked == null) return;
      merged = DateTime(
        picked.year,
        picked.month,
        picked.day,
        base.hour,
        base.minute,
      );
      if (!thenTime) return _writeStamp(ref, isStart: isStart, value: merged);
      if (!context.mounted) return;
    }

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return;
    merged = DateTime(
      merged.year,
      merged.month,
      merged.day,
      time.hour,
      time.minute,
    );
    return _writeStamp(ref, isStart: isStart, value: merged);
  }

  Future<void> _writeStamp(
    WidgetRef ref, {
    required bool isStart,
    required DateTime value,
  }) async {
    final merged = value;
    final db = ref.read(workoutRepositoryProvider);
    await db.updateWorkoutTimes(
      workoutId: snap.workout.syncId,
      startedAt: isStart ? merged : snap.workout.startedAt,
      endedAt: isStart ? snap.workout.endedAt : merged,
    );
  }

  Future<void> _addSet(
    BuildContext context,
    WidgetRef ref,
    FullWorkoutExercise ex,
  ) async {
    // A finished workout is a record of what happened, so a set added here is
    // something the user *did* — capture it as a completion too. Without that
    // it lands as a bare target and renders as an unfinished set. An
    // in-progress workout keeps the old meaning: a set added there is a plan.
    final finished = snap.workout.endedAt != null;
    final values = await _showSetEditDialog(
      context,
      kind: ex.kind,
      reps: null,
      weightKg: null,
      seconds: null,
      params: ex.workoutExercise.params,
      paramValues: null,
      title: finished
          ? context.l10n.historyAddCompletedSet
          : context.l10n.historyAddSet,
    );
    if (values == null) return;
    final db = ref.read(workoutRepositoryProvider);
    final set = await db.addWorkoutSet(
      workoutExerciseId: ex.workoutExercise.syncId,
      targetReps: values.$1,
      targetWeightKg: values.$2,
      targetSeconds: values.$3,
      targetParams: values.$4,
    );
    if (!finished) return;
    await db.upsertSetCompletion(
      workoutId: snap.workout.syncId,
      workoutSetId: set.syncId,
      actualReps: values.$1,
      actualWeightKg: values.$2,
      actualSeconds: values.$3,
      actualParams: values.$4,
    );
  }

  Future<void> _removeExercise(
    BuildContext context,
    WidgetRef ref,
    FullWorkoutExercise ex,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.historyRemoveExerciseTitle),
        content: Text(
          ctx.l10n.historyRemoveExerciseBody(ex.workoutExercise.exerciseName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.historyCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.historyRemove),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(workoutRepositoryProvider).removeWorkoutExercise(ex.workoutExercise.syncId);
  }

  Future<void> _editCompletion(
    BuildContext context,
    WidgetRef ref, {
    required FullWorkoutExercise ex,
    required FullWorkoutSet set,
  }) async {
    final c = set.completion;
    final values = await _showSetEditDialog(
      context,
      kind: ex.kind,
      reps: c?.actualReps ?? set.workoutSet.targetReps,
      weightKg: c?.actualWeightKg ?? set.workoutSet.targetWeightKg,
      seconds: c?.actualSeconds ?? set.workoutSet.targetSeconds,
      params: ex.workoutExercise.params,
      paramValues: c?.actualParams ?? set.workoutSet.targetParams,
      title: c == null
          ? context.l10n.historyAddCompletion
          : context.l10n.historyEditCompletion,
    );
    if (values == null) return;
    final db = ref.read(workoutRepositoryProvider);
    if (c == null) {
      await db.upsertSetCompletion(
        workoutId: snap.workout.syncId,
        workoutSetId: set.workoutSet.syncId,
        actualReps: values.$1,
        actualWeightKg: values.$2,
        actualSeconds: values.$3,
        actualParams: values.$4,
      );
    } else {
      await db.updateCompletion(
        id: c.syncId,
        actualReps: values.$1,
        actualWeightKg: values.$2,
        actualSeconds: values.$3,
        actualParams: values.$4,
      );
    }
  }

  /// Swap which exercise this slot records, keeping its sets and completions —
  /// for when the machine you planned on was occupied.
  ///
  /// The picker is narrowed to the same kind: the sets carry over untouched, so
  /// swapping a reps exercise for a time one would leave every target blank.
  Future<void> _swapExercise(
    BuildContext context,
    WidgetRef ref,
    FullWorkoutExercise ex,
  ) async {
    final current = ex.workoutExercise.exerciseId;
    final picked = await showExercisePicker(
      context,
      ref,
      kind: ex.kind,
      excludeIds: {?current},
      markCounts: countExerciseIds(
        snap.exercises.map((e) => e.workoutExercise.exerciseId),
      ),
      markLabel: context.l10n.historyInThisWorkout,
    );
    if (picked == null) return;
    await ref.read(workoutRepositoryProvider).changeWorkoutExercise(
          workoutExerciseId: ex.workoutExercise.syncId,
          exerciseId: picked.syncId,
        );
  }

  Future<void> _addExercise(BuildContext context, WidgetRef ref) async {
    final workouts = ref.read(workoutRepositoryProvider);
    // The routine editor's picker — name search, muscle filters, and a "Create
    // new exercise" tile. The workout editor used to roll its own list, which
    // is why an exercise could not be created while adding one here. No
    // excludeIds: repeating an exercise within a workout is legitimate.
    final picked = await showExercisePicker(
      context,
      ref,
      markCounts: countExerciseIds(
        snap.exercises.map((e) => e.workoutExercise.exerciseId),
      ),
      markLabel: context.l10n.historyInThisWorkout,
    );
    if (picked == null) return;
    await workouts.addWorkoutExercise(
      workoutId: snap.workout.syncId,
      exerciseId: picked.syncId,
    );
  }

  static String _hrLine(BuildContext context, int? avg, int? max) {
    final l10n = context.l10n;
    if (avg != null && max != null) return l10n.historyHrAvgMax(avg, max);
    if (avg != null) return l10n.historyHrAvg(avg);
    return l10n.historyHrMax(max!);
  }
}

/// Labels a run of exercises that form a circuit, so reordering them as one
/// block reads as deliberate rather than as the list refusing to move.
class _CircuitHeader extends StatelessWidget {
  const _CircuitHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, left: 4),
      child: Row(
        children: [
          Icon(Icons.link, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 4),
          Text(
            context.l10n.historyCircuit,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One draggable row in reorder mode: a lone exercise, or a circuit block
/// whose members can be dragged among themselves but never out of the block.
class _ReorderUnitTile extends StatelessWidget {
  const _ReorderUnitTile({
    super.key,
    required this.unit,
    required this.index,
    required this.onInnerReorder,
  });

  final CircuitUnit<FullWorkoutExercise> unit;
  final int index;
  final void Function(int oldIndex, int newIndex) onInnerReorder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!unit.isGroup) {
      return Card(
        key: ValueKey('u-${unit.first.workoutExercise.syncId}'),
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: ReorderableDragStartListener(
            index: index,
            child: const Icon(Icons.drag_handle),
          ),
          title: Text(unit.first.workoutExercise.exerciseName),
        ),
      );
    }
    return Card(
      key: ValueKey('u-${unit.first.workoutExercise.syncId}'),
      margin: const EdgeInsets.only(bottom: 8),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: const Icon(Icons.drag_handle),
                  ),
                  const SizedBox(width: 12),
                  const _CircuitHeader(),
                ],
              ),
            ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: unit.members.length,
              itemBuilder: (context, i) => ListTile(
                key: ValueKey('m-${unit.members[i].workoutExercise.syncId}'),
                dense: true,
                leading: ReorderableDragStartListener(
                  index: i,
                  child: const Icon(Icons.drag_indicator, size: 18),
                ),
                title: Text(unit.members[i].workoutExercise.exerciseName),
              ),
              onReorder: onInnerReorder,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseSection extends ConsumerWidget {
  const _ExerciseSection({
    required this.ex,
    this.inCircuit = false,
    required this.onAddSet,
    required this.onSwapExercise,
    required this.onRemoveExercise,
    required this.onEditCompletion,
    required this.onRemoveCompletion,
    required this.onRemoveSet,
  });

  final FullWorkoutExercise ex;

  /// Indents the card so a circuit's members read as one block.
  final bool inCircuit;
  final VoidCallback onAddSet;
  final VoidCallback onSwapExercise;
  final VoidCallback onRemoveExercise;
  final void Function(FullWorkoutSet set) onEditCompletion;
  final void Function(String completionId) onRemoveCompletion;
  final void Function(String workoutSetId) onRemoveSet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final exerciseId = ex.workoutExercise.exerciseId;
    return Card(
      margin: inCircuit
          ? const EdgeInsets.only(left: 12)
          : EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  ex.kind == exerciseKindTime
                      ? Icons.timer_outlined
                      : Icons.repeat,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    ex.workoutExercise.exerciseName,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: onSwapExercise,
                  icon: const Icon(Icons.swap_horiz),
                  tooltip: context.l10n.historySwapExercise,
                ),
                IconButton(
                  onPressed: onRemoveExercise,
                  icon: const Icon(Icons.delete_outline),
                  tooltip: context.l10n.historyRemoveExercise,
                ),
              ],
            ),
            if (exerciseId != null) _MuscleChipsRow(exerciseId: exerciseId),
            const Divider(),
            for (var i = 0; i < ex.sets.length; i++)
              _SetRow(
                index: i,
                set: ex.sets[i],
                kind: ex.kind,
                params: ex.workoutExercise.params,
                onEdit: () => onEditCompletion(ex.sets[i]),
                onRemoveCompletion: ex.sets[i].completion == null
                    ? null
                    : () => onRemoveCompletion(ex.sets[i].completion!.syncId),
                onRemoveSet: () => onRemoveSet(ex.sets[i].workoutSet.syncId),
              ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onAddSet,
                icon: const Icon(Icons.add, size: 18),
                label: Text(context.l10n.historyAddSet),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MuscleChipsRow extends ConsumerWidget {
  const _MuscleChipsRow({required this.exerciseId});

  final String exerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercises = ref.watch(exerciseRepositoryProvider);
    return FutureBuilder<List<Muscle>>(
      future: exercises.musclesForExercise(exerciseId),
      builder: (context, snap) {
        final list = snap.data ?? const <Muscle>[];
        if (list.isEmpty) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final m in list)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    m.name,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.index,
    required this.set,
    required this.kind,
    required this.params,
    required this.onEdit,
    required this.onRemoveCompletion,
    required this.onRemoveSet,
  });

  final int index;
  final FullWorkoutSet set;
  final String kind;
  final List<ParamEntry> params;
  final VoidCallback onEdit;
  final VoidCallback? onRemoveCompletion;
  final VoidCallback onRemoveSet;

  @override
  Widget build(BuildContext context) {
    final completion = set.completion;
    final missing = completion == null;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    String descActual;
    String descTarget;
    if (kind == exerciseKindTime) {
      if (completion?.actualSeconds == null) {
        descActual = '—';
      } else {
        final s = completion!.actualSeconds!;
        final w = completion.actualWeightKg;
        descActual = w == null || w == 0
            ? l10n.historySecondsActual(s)
            : l10n.historySecondsWeightActual(s, formatKg(context, w));
      }
      final ts = set.workoutSet.targetSeconds;
      final tw = set.workoutSet.targetWeightKg;
      if (ts == null) {
        descTarget = '';
      } else if (tw == null || tw == 0) {
        descTarget = l10n.historySecondsTarget(ts);
      } else {
        descTarget =
            l10n.historySecondsWeightTarget(ts, formatKg(context, tw));
      }
    } else {
      // Bodyweight sets carry reps and no weight. Both halves below drop the
      // weight when there isn't one, rather than inventing "0 kg" or going
      // blank — the time branch above already degrades the same way.
      if (completion == null) {
        descActual = '—';
      } else {
        final w = completion.actualWeightKg;
        final reps = completion.actualReps ?? 0;
        descActual = (w == null || w == 0)
            ? l10n.historyRepsActual(reps)
            : l10n.historyWeightRepsActual(formatKg(context, w), reps);
      }
      final tw = set.workoutSet.targetWeightKg;
      final tr = set.workoutSet.targetReps;
      if (tr == null) {
        descTarget = '';
      } else if (tw == null || tw == 0) {
        descTarget = l10n.historyRepsTarget(tr);
      } else {
        descTarget =
            l10n.historyWeightRepsTarget(formatKg(context, tw), tr);
      }
    }
    final actualExtra = paramLabel(completion?.actualParams, params);
    if (actualExtra.isNotEmpty) descActual = '$descActual · $actualExtra';
    final targetExtra = paramLabel(set.workoutSet.targetParams, params);
    if (targetExtra.isNotEmpty && descTarget.isNotEmpty) {
      descTarget = '$descTarget · $targetExtra';
    }
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Text(
                '${index + 1}.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    descActual,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: missing ? theme.colorScheme.outline : null,
                    ),
                  ),
                  if (descTarget.isNotEmpty)
                    Text(
                      descTarget,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  if (completion?.avgHeartRate != null ||
                      completion?.maxHeartRate != null)
                    Row(
                      children: [
                        Icon(
                          Icons.favorite,
                          size: 12,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _setHrLine(
                            context,
                            completion?.avgHeartRate,
                            completion?.maxHeartRate,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (onRemoveCompletion != null)
              IconButton(
                onPressed: onRemoveCompletion,
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: context.l10n.historyRemoveCompletion,
              ),
            IconButton(
              onPressed: onRemoveSet,
              icon: const Icon(Icons.close),
              tooltip: context.l10n.historyRemoveSet,
            ),
          ],
        ),
      ),
    );
  }
}

String _setHrLine(BuildContext context, int? avg, int? max) {
  final l10n = context.l10n;
  if (avg != null && max != null) return l10n.historySetHrAvgMax(avg, max);
  if (avg != null) return l10n.historySetHrAvg(avg);
  return l10n.historySetHrMax(max!);
}

/// Returns (reps, weightKg, seconds) — at most two of them are non-null,
/// depending on [kind]. Null overall means the user cancelled.
/// A timestamp shown as two separately tappable halves, so changing just the
/// time doesn't mean walking through a date picker first.
class _StampRow extends StatelessWidget {
  const _StampRow({
    required this.value,
    required this.onEditDate,
    required this.onEditTime,
  });

  final DateTime value;
  final VoidCallback onEditDate;
  final VoidCallback onEditTime;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final dateLabel =
        DateFormat(context.l10n.historyDatePattern, locale).format(value);
    final timeLabel = DateFormat('HH:mm', locale).format(value);
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 4,
        children: [
          _StampChip(
            icon: Icons.event_outlined,
            label: dateLabel,
            tooltip: context.l10n.historyChangeDate,
            onTap: onEditDate,
          ),
          _StampChip(
            icon: Icons.schedule_outlined,
            label: timeLabel,
            tooltip: context.l10n.historyChangeTime,
            onTap: onEditTime,
          ),
        ],
      ),
    );
  }
}

class _StampChip extends StatelessWidget {
  const _StampChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 4),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

Future<(int?, double?, int?, ParamValues?)?> _showSetEditDialog(
  BuildContext context, {
  required String kind,
  required int? reps,
  required double? weightKg,
  required int? seconds,
  required List<ParamEntry> params,
  required ParamValues? paramValues,
  required String title,
}) async {
  final choices = <String, double?>{
    for (final p in params.custom)
      if (p.isChoice) p.id: paramValues?[p.id],
  };
  final paramControllers = {
    for (final p in params.custom)
      if (!p.isChoice)
        p.id: TextEditingController(
        text: paramValues?[p.id] == null
            ? ''
            : formatParamValue(paramValues![p.id]!),
      ),
  };
  final repsController = TextEditingController(text: reps?.toString() ?? '');
  final weightController = TextEditingController(
    text: weightKg == null
        ? ''
        : (weightKg == weightKg.roundToDouble()
            ? weightKg.toStringAsFixed(0)
            : weightKg.toStringAsFixed(1)),
  );
  final secondsController = TextEditingController(
    text: seconds?.toString() ?? '',
  );
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...(kind == exerciseKindTime
            ? [
                TextField(
                  controller: secondsController,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.l10n.historySeconds,
                    suffixText: 's',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: weightController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.historyWeightOptional,
                    suffixText: 'kg',
                  ),
                ),
              ]
            : [
                TextField(
                  controller: weightController,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.historyWeight,
                    suffixText: 'kg',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: repsController,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: context.l10n.historyReps),
                ),
              ]),
          for (final p in params.custom) ...[
            const SizedBox(height: 8),
            if (p.isChoice)
              ChoiceParamField(
                param: p,
                value: choices[p.id],
                onChanged: (v) => choices[p.id] = v,
              )
            else
              TextField(
                controller: paramControllers[p.id],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.l10n.paramsValueOptional(p.name),
                ),
              ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.l10n.historyCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(ctx.l10n.historySave),
        ),
      ],
    ),
  );
  if (result != true) return null;
  final entered = {
    for (final e in paramControllers.entries)
      e.key: ?parseDecimal(e.value.text),
    for (final e in choices.entries) e.key: ?e.value,
  };
  final extra = entered.isEmpty ? null : entered;
  if (kind == exerciseKindTime) {
    final s = int.tryParse(secondsController.text.trim());
    if (s == null) return null;
    final w = parseDecimal(weightController.text);
    return (null, w, s, extra);
  }
  final r = int.tryParse(repsController.text.trim());
  final w = parseDecimal(weightController.text);
  if (r == null || w == null) return null;
  return (r, w, null, extra);
}

class _TargetSuggestionsCard extends ConsumerStatefulWidget {
  const _TargetSuggestionsCard({
    required this.workoutId,
    required this.version,
  });

  final String workoutId;

  /// The workout's version. Editing the workout bumps it, which is the signal
  /// to look again — otherwise the card keeps naming exercises the user has
  /// since removed or swapped.
  final int version;

  @override
  ConsumerState<_TargetSuggestionsCard> createState() =>
      _TargetSuggestionsCardState();
}

/// Kept alive because the page's list drops a child scrolled far away, and the
/// raised and hidden rows with their Undo live only here.
class _TargetSuggestionsCardState extends ConsumerState<_TargetSuggestionsCard>
    with AutomaticKeepAliveClientMixin {
  /// Persisted, because this widget is recreated whenever the page is reopened.
  static String _dismissKey(String workoutId) =>
      'improvements_dismissed_$workoutId';

  static String _hiddenKey(String workoutId) =>
      'improvements_hidden_$workoutId';

  /// A slot keeps its id when its exercise is swapped.
  static String _hiddenId(TargetSuggestion suggestion) =>
      '${suggestion.routineExerciseId}/${suggestion.exerciseId}';

  List<TargetSuggestion> _suggestions = const [];

  /// The targets written into the routine from here, by planned set id.
  final Map<TargetSuggestion, Map<String, TargetValues>> _raised = {};

  Set<String> _hiddenBefore = const {};
  final Set<String> _hiddenInThisVisit = {};

  /// Two quick taps would read the same web document, and the second write
  /// would drop the first.
  bool _writing = false;

  int _loads = 0;

  /// The rows on screen may be out of date until the running load lands.
  bool _loading = false;

  /// null while the persisted choices are still loading — render nothing rather
  /// than flashing a card or a row the user already put away.
  bool? _dismissed;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
    _loadPutAway();
  }

  @override
  void didUpdateWidget(_TargetSuggestionsCard old) {
    super.didUpdateWidget(old);
    if (old.workoutId != widget.workoutId) {
      _dismissed = null;
      _suggestions = const [];
      _raised.clear();
      _hiddenBefore = const {};
      _hiddenInThisVisit.clear();
      _loadPutAway();
      _loadSuggestions();
    } else if (old.version != widget.version) {
      _loadSuggestions();
    }
  }

  Future<void> _loadPutAway() async {
    final workoutId = widget.workoutId;
    bool dismissed = false;
    Set<String> hidden = const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      dismissed = prefs.getBool(_dismissKey(workoutId)) ?? false;
      hidden = {...?prefs.getStringList(_hiddenKey(workoutId))};
    } catch (e, st) {
      // Prefs can be unavailable on some web builds; showing the card is the
      // safe failure (the user can dismiss again) — never block the page.
      debugPrint('target suggestions dismissal read failed: $e\n$st');
    }
    if (!mounted || workoutId != widget.workoutId) return;
    setState(() {
      _dismissed = dismissed;
      _hiddenBefore = hidden;
    });
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dismissKey(widget.workoutId), true);
    } catch (e, st) {
      debugPrint('target suggestions dismissal write failed: $e\n$st');
    }
  }

  void _hide(TargetSuggestion suggestion) {
    setState(() => _hiddenInThisVisit.add(_hiddenId(suggestion)));
    _saveHidden();
  }

  void _unhide(TargetSuggestion suggestion) {
    setState(() => _hiddenInThisVisit.remove(_hiddenId(suggestion)));
    _saveHidden();
  }

  Future<void> _saveHidden() async {
    final key = _hiddenKey(widget.workoutId);
    final hidden = [..._hiddenBefore, ..._hiddenInThisVisit];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(key, hidden);
    } catch (e, st) {
      debugPrint('hidden target suggestions write failed: $e\n$st');
    }
  }

  Future<void> _loadSuggestions() async {
    final load = ++_loads;
    _loading = true;
    List<TargetSuggestion> found = const [];
    try {
      found = await ref
          .read(workoutRepositoryProvider)
          .findTargetSuggestions(widget.workoutId);
    } catch (e, st) {
      debugPrint('target suggestions failed to load: $e\n$st');
    }
    if (!mounted || load != _loads) return;
    setState(() {
      _loading = false;
      _suggestions = found;
      _raised.clear();
    });
  }

  Future<void> _raise(TargetSuggestion suggestion, TargetRaise raise) =>
      _writeNextTarget(suggestion, suggestion.raises[raise]!);

  Future<void> _edit(TargetSuggestion suggestion) async {
    final typed = await showNextTargetDialog(
      context,
      exerciseName: suggestion.exerciseName,
      kind: suggestion.kind,
      current: suggestion.current,
    );
    if (!mounted || typed == null || sameTargets(typed, suggestion.current)) {
      return;
    }
    await _writeNextTarget(suggestion, typed);
  }

  Future<void> _writeNextTarget(
    TargetSuggestion suggestion,
    Map<String, TargetValues> target,
  ) => _replaceTargets(
    suggestion,
    from: suggestion.current,
    to: target,
    onReplaced: () => _raised[suggestion] = target,
  );

  Future<void> _undo(TargetSuggestion suggestion) => _replaceTargets(
    suggestion,
    from: _raised[suggestion]!,
    to: suggestion.current,
    onReplaced: () => _raised.remove(suggestion),
  );

  Future<void> _replaceTargets(
    TargetSuggestion suggestion, {
    required Map<String, TargetValues> from,
    required Map<String, TargetValues> to,
    required VoidCallback onReplaced,
  }) async {
    setState(() => _writing = true);
    try {
      final replaced = await ref
          .read(routineRepositoryProvider)
          .replaceTargets(suggestion, from: from, to: to);
      if (!mounted) return;
      if (_loading || !_suggestions.contains(suggestion)) {
        // The rows were read again since this one was drawn, maybe before this
        // write.
        await _loadSuggestions();
      } else if (replaced) {
        onReplaced();
      } else {
        _removeRow(suggestion);
      }
    } catch (e, st) {
      debugPrint('target raise failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.commonError('$e'))));
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  void _removeRow(TargetSuggestion suggestion) {
    _suggestions = [
      for (final s in _suggestions)
        if (s != suggestion) s,
    ];
    _raised.remove(suggestion);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rows = [
      for (final suggestion in _suggestions)
        if (!_hiddenBefore.contains(_hiddenId(suggestion))) suggestion,
    ];
    if (_dismissed != false || rows.isEmpty) return const SizedBox.shrink();
    final enabled = !_writing && !_loading;
    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onPrimaryContainer;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.historyTargetsReached(rows.length),
              style: theme.textTheme.titleSmall?.copyWith(color: onCard),
            ),
            const SizedBox(height: 4),
            for (final suggestion in rows) ...[
              if (suggestion != rows.first)
                Divider(height: 1, color: onCard.withValues(alpha: 0.13)),
              if (_hiddenInThisVisit.contains(_hiddenId(suggestion)))
                _HiddenSuggestionRow(
                  exerciseName: suggestion.exerciseName,
                  onUndo: enabled ? () => _unhide(suggestion) : null,
                )
              else
                _TargetSuggestionRow(
                  suggestion: suggestion,
                  raised: _raised[suggestion],
                  enabled: enabled,
                  onRaise: (raise) => _raise(suggestion, raise),
                  onEdit: () => _edit(suggestion),
                  onHide: () => _hide(suggestion),
                  onUndo: () => _undo(suggestion),
                ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _writing ? null : _dismiss,
                child: Text(context.l10n.historyDismiss),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HiddenSuggestionRow extends StatelessWidget {
  const _HiddenSuggestionRow({
    required this.exerciseName,
    required this.onUndo,
  });

  final String exerciseName;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final onCard = Theme.of(context).colorScheme.onPrimaryContainer;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.historyRowHidden(exerciseName),
              style: TextStyle(color: onCard.withValues(alpha: 0.85)),
            ),
          ),
          TextButton(onPressed: onUndo, child: Text(l10n.historyUndo)),
        ],
      ),
    );
  }
}

class _TargetSuggestionRow extends StatelessWidget {
  const _TargetSuggestionRow({
    required this.suggestion,
    required this.raised,
    required this.enabled,
    required this.onRaise,
    required this.onEdit,
    required this.onHide,
    required this.onUndo,
  });

  final TargetSuggestion suggestion;
  final Map<String, TargetValues>? raised;
  final bool enabled;
  final ValueChanged<TargetRaise> onRaise;
  final VoidCallback onEdit;
  final VoidCallback onHide;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onPrimaryContainer;
    final small = theme.textTheme.bodySmall?.copyWith(color: onCard);
    final done = suggestion.raises[TargetRaise.asDone];
    return Padding(
      padding: const EdgeInsets.only(top: 10, right: 8, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      suggestion.exerciseName,
                      style: theme.textTheme.bodyLarge?.copyWith(color: onCard),
                    ),
                    Text(_setsText(context, suggestion.current), style: small),
                    if (done != null)
                      Text(
                        l10n.historyYouDid(_setsText(context, done)),
                        style: small,
                      ),
                  ],
                ),
              ),
              if (raised == null)
                IconButton(
                  onPressed: enabled ? onHide : null,
                  tooltip: l10n.historyHideRow,
                  color: onCard,
                  iconSize: 20,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          if (raised case final targets?)
            _raisedLine(context, targets)
          else
            Wrap(
              spacing: 8,
              children: [
                for (final raise in suggestion.raises.keys)
                  OutlinedButton(
                    onPressed: enabled ? () => onRaise(raise) : null,
                    child: Text(_raiseLabel(context, raise)),
                  ),
                TextButton(
                  onPressed: enabled ? onEdit : null,
                  child: Text(l10n.historyEditTarget),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _raisedLine(BuildContext context, Map<String, TargetValues> targets) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Icons.check,
          size: 20,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            context.l10n.historyTargetNow(_setsText(context, targets)),
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ),
        TextButton(
          onPressed: enabled ? onUndo : null,
          child: Text(context.l10n.historyUndo),
        ),
      ],
    );
  }

  String _setsText(BuildContext context, Map<String, TargetValues> targets) =>
      setTargetsText(context, suggestion.kind, targets.values);

  String _raiseLabel(BuildContext context, TargetRaise raise) {
    final l10n = context.l10n;
    return switch (raise) {
      TargetRaise.reps => l10n.historyRaiseReps,
      TargetRaise.seconds => l10n.historyRaiseSeconds(secondsRaise),
      TargetRaise.asDone => l10n.historyUseWhatYouDid,
      TargetRaise.weight => l10n.historyRaiseWeight(
        formatKg(context, weightRaiseKg),
      ),
    };
  }
}

