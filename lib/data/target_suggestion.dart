import 'exercise_kind.dart';
import 'exercise_params.dart';

const repsRaise = 1;
const weightRaiseKg = 2.5;
const secondsRaise = 5;

/// What one set asks for, or what was logged on it.
class TargetValues {
  const TargetValues({this.reps, this.weightKg, this.seconds, this.params});

  final int? reps;
  final double? weightKg;
  final int? seconds;
  final ParamValues? params;

  @override
  bool operator ==(Object other) =>
      other is TargetValues &&
      other.reps == reps &&
      other.weightKg == weightKg &&
      other.seconds == seconds &&
      _sameEntries(other.params ?? const {}, params ?? const {});

  @override
  int get hashCode => Object.hash(
    reps,
    weightKg,
    seconds,
    Object.hashAllUnordered(
      (params ?? const {}).entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() =>
      'TargetValues(reps: $reps, weightKg: $weightKg, seconds: $seconds, '
      'params: $params)';
}

bool sameTargets(
  Map<String, TargetValues> a,
  Map<String, TargetValues> b,
) => _sameEntries(a, b);

bool _sameEntries<V>(Map<String, V> a, Map<String, V> b) =>
    a.length == b.length &&
    a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

/// One planned set of the routine beside the same set of the workout: the
/// target it was started with and the logged result, both null when the
/// workout has no such set.
typedef PlannedSetResult = ({
  String plannedSetId,
  TargetValues planned,
  TargetValues? atStart,
  TargetValues? done,
});

enum TargetRaise { reps, seconds, asDone, weight }

/// An exercise whose every set reached its target, with the raises on offer.
/// The maps go by planned set id, in set order.
class TargetSuggestion {
  const TargetSuggestion({
    required this.routineId,
    required this.routineExerciseId,
    required this.exerciseId,
    required this.exerciseName,
    required this.kind,
    required this.current,
    required this.raises,
  });

  final String routineId;
  final String routineExerciseId;
  final String exerciseId;
  final String exerciseName;
  final String kind;
  final Map<String, TargetValues> current;
  final Map<TargetRaise, Map<String, TargetValues>> raises;
}

TargetSuggestion? suggestTargets({
  required String routineId,
  required String routineExerciseId,
  required String exerciseId,
  required String exerciseName,
  required String kind,
  required List<PlannedSetResult> sets,
}) {
  final reached = [for (final set in sets) ?_reachedSet(set, kind)];
  if (reached.isEmpty || reached.length != sets.length) return null;
  return TargetSuggestion(
    routineId: routineId,
    routineExerciseId: routineExerciseId,
    exerciseId: exerciseId,
    exerciseName: exerciseName,
    kind: kind,
    current: {for (final set in reached) set.plannedSetId: set.planned},
    raises: _raisesFor(reached, kind),
  );
}

typedef _ReachedSet = ({
  String plannedSetId,
  TargetValues planned,
  TargetValues done,
});

_ReachedSet? _reachedSet(PlannedSetResult set, String kind) {
  final (:plannedSetId, :planned, :atStart, :done) = set;
  if (done == null || atStart != planned) return null;
  final target = _amount(planned, kind);
  final logged = _amount(done, kind);
  if (target == null || logged == null || logged < target) return null;
  if (_extraWeight(planned, done) < 0) return null;
  if (!_keptPlannedParams(planned, done)) return null;
  return (plannedSetId: plannedSetId, planned: planned, done: done);
}

int? _amount(TargetValues values, String kind) =>
    kind == exerciseKindTime ? values.seconds : values.reps;

/// Zero for a set planned without a weight: the run page fills in and logs one
/// of its own there.
double _extraWeight(TargetValues planned, TargetValues done) {
  final target = planned.weightKg;
  return target == null ? 0 : (done.weightKg ?? 0) - target;
}

bool _keptPlannedParams(TargetValues planned, TargetValues done) =>
    (planned.params ?? const {}).entries.every(
      (e) => done.params?[e.key] == e.value,
    );

Map<TargetRaise, Map<String, TargetValues>> _raisesFor(
  List<_ReachedSet> sets,
  String kind,
) {
  final isTimed = kind == exerciseKindTime;
  final liftedMore = sets.any((s) => _extraWeight(s.planned, s.done) > 0);
  final didMore = liftedMore || sets.any((s) => _wentBeyond(s, kind));
  final hasWeight = sets.any((s) => _plansWeight(s.planned));

  Map<String, TargetValues> raised(TargetValues Function(_ReachedSet) raise) =>
      {for (final set in sets) set.plannedSetId: raise(set)};

  return {
    if (didMore)
      TargetRaise.asDone: raised((s) => _asDone(s, kind))
    else if (isTimed)
      TargetRaise.seconds: raised((s) => _withMoreSeconds(s.planned))
    else
      TargetRaise.reps: raised((s) => _withMoreReps(s.planned)),
    if (hasWeight && !liftedMore)
      TargetRaise.weight: raised((s) => _withMoreWeight(s.planned)),
  };
}

/// A hold's timer runs on until it is tapped, so a few seconds over are noise.
bool _wentBeyond(_ReachedSet set, String kind) {
  final extra = _amount(set.done, kind)! - _amount(set.planned, kind)!;
  return kind == exerciseKindTime ? extra >= secondsRaise : extra > 0;
}

bool _plansWeight(TargetValues planned) => (planned.weightKg ?? 0) > 0;

TargetValues _asDone(_ReachedSet set, String kind) {
  final (plannedSetId: _, :planned, :done) = set;
  final isTimed = kind == exerciseKindTime;
  return TargetValues(
    reps: isTimed ? planned.reps : done.reps,
    seconds: isTimed ? done.seconds : planned.seconds,
    weightKg: planned.weightKg == null
        ? null
        : done.weightKg ?? planned.weightKg,
    params: planned.params,
  );
}

TargetValues _withMoreReps(TargetValues planned) => TargetValues(
  reps: planned.reps! + repsRaise,
  weightKg: planned.weightKg,
  seconds: planned.seconds,
  params: planned.params,
);

TargetValues _withMoreSeconds(TargetValues planned) => TargetValues(
  reps: planned.reps,
  weightKg: planned.weightKg,
  seconds: planned.seconds! + secondsRaise,
  params: planned.params,
);

TargetValues _withMoreWeight(TargetValues planned) => TargetValues(
  reps: planned.reps,
  weightKg: _plansWeight(planned)
      ? planned.weightKg! + weightRaiseKg
      : planned.weightKg,
  seconds: planned.seconds,
  params: planned.params,
);
