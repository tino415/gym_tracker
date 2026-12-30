import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_kind.dart';
import 'package:gym_tracker/data/exercise_params.dart';
import 'package:gym_tracker/data/target_suggestion.dart';

TargetValues reps(int? reps, [double? weightKg, ParamValues? params]) =>
    TargetValues(reps: reps, weightKg: weightKg, params: params);

TargetValues held(int? seconds, [double? weightKg]) =>
    TargetValues(seconds: seconds, weightKg: weightKg);

typedef SetCase = ({TargetValues planned, TargetValues? done});

TargetSuggestion? suggest(List<SetCase> sets, {String kind = exerciseKindReps}) =>
    suggestFrom([
      for (final (index, set) in sets.indexed)
        (
          plannedSetId: 'ps-$index',
          planned: set.planned,
          atStart: set.planned,
          done: set.done,
        ),
    ], kind: kind);

TargetSuggestion? suggestFrom(
  List<PlannedSetResult> sets, {
  String kind = exerciseKindReps,
}) => suggestTargets(
  routineId: 'r-1',
  routineExerciseId: 're-1',
  exerciseId: 'ex-1',
  exerciseName: 'Bench Press',
  kind: kind,
  sets: sets,
);

void main() {
  group('a target counts as reached', () {
    test('when every set was done exactly as planned', () {
      final suggestion = suggest([
        (planned: reps(8, 60), done: reps(8, 60)),
        (planned: reps(8, 60), done: reps(8, 60)),
      ])!;

      expect(suggestion.routineId, 'r-1');
      expect(suggestion.routineExerciseId, 're-1');
      expect(suggestion.exerciseId, 'ex-1');
      expect(suggestion.exerciseName, 'Bench Press');
      expect(suggestion.kind, exerciseKindReps);
      expect(suggestion.current, {'ps-0': reps(8, 60), 'ps-1': reps(8, 60)});
      expect(suggestion.raises, {
        TargetRaise.reps: {'ps-0': reps(9, 60), 'ps-1': reps(9, 60)},
        TargetRaise.weight: {'ps-0': reps(8, 62.5), 'ps-1': reps(8, 62.5)},
      });
    });

    test('on a hold, which is raised by five seconds', () {
      final suggestion = suggest([
        (planned: held(45), done: held(45)),
      ], kind: exerciseKindTime)!;

      expect(suggestion.raises, {
        TargetRaise.seconds: {'ps-0': held(50)},
      });
    });

    test('on a weighted hold, which can take more weight too', () {
      final suggestion = suggest([
        (planned: held(45, 10), done: held(45, 10)),
      ], kind: exerciseKindTime)!;

      expect(suggestion.raises, {
        TargetRaise.seconds: {'ps-0': held(50, 10)},
        TargetRaise.weight: {'ps-0': held(45, 12.5)},
      });
    });

    test('on a hold planned at 0 kg, whose zero is not logged', () {
      final suggestion = suggest([
        (planned: held(45, 0), done: held(45)),
      ], kind: exerciseKindTime)!;

      expect(suggestion.raises, {
        TargetRaise.seconds: {'ps-0': held(50, 0)},
      });
    });
  });

  group('nothing is suggested', () {
    test('for an exercise without planned sets', () {
      expect(suggest([]), isNull);
    });

    test('when one set was not logged', () {
      expect(
        suggest([
          (planned: reps(8, 60), done: reps(12, 60)),
          (planned: reps(8, 60), done: null),
        ]),
        isNull,
      );
    });

    test('when one set is below its reps', () {
      expect(
        suggest([
          (planned: reps(8, 60), done: reps(12, 60)),
          (planned: reps(8, 60), done: reps(7, 60)),
        ]),
        isNull,
      );
    });

    test('when more reps were done with less weight', () {
      expect(suggest([(planned: reps(8, 60), done: reps(12, 55))]), isNull);
    });

    test('when a planned weight was not logged', () {
      expect(suggest([(planned: reps(8, 60), done: reps(8))]), isNull);
    });

    test('when a hold is too short', () {
      expect(
        suggest([(planned: held(45), done: held(44))], kind: exerciseKindTime),
        isNull,
      );
    });

    test('when a set has no target or no result in reps or seconds', () {
      expect(suggest([(planned: reps(null, 60), done: reps(8, 60))]), isNull);
      expect(suggest([(planned: reps(8, 60), done: reps(null, 60))]), isNull);
      expect(
        suggest([
          (planned: held(null), done: held(45)),
        ], kind: exerciseKindTime),
        isNull,
      );
    });

    test('when the routine gained a set since the workout', () {
      expect(
        suggestFrom([
          (
            plannedSetId: 'ps-0',
            planned: reps(8, 60),
            atStart: reps(8, 60),
            done: reps(8, 60),
          ),
          (
            plannedSetId: 'ps-1',
            planned: reps(8, 60),
            atStart: null,
            done: null,
          ),
        ]),
        isNull,
      );
    });

    test('when a target or its parameter changed since the workout', () {
      TargetSuggestion? changedTo(TargetValues planned) => suggestFrom([
        (
          plannedSetId: 'ps-0',
          planned: planned,
          atStart: reps(8, 60, {'incline': 2}),
          done: reps(12, 70, {'incline': 2}),
        ),
      ]);

      expect(changedTo(reps(8, 60, {'incline': 2})), isNotNull);
      expect(changedTo(reps(9, 60, {'incline': 2})), isNull);
      expect(changedTo(reps(8, 62.5, {'incline': 2})), isNull);
      expect(changedTo(reps(8, 60, {'incline': 3})), isNull);
      expect(changedTo(reps(8, 60)), isNull);
    });

    test('when a planned parameter was logged at another value or not at all', () {
      TargetSuggestion? loggedAt(ParamValues? params) => suggest([
        (planned: reps(8, 60, {'incline': 2}), done: reps(8, 60, params)),
      ]);

      expect(loggedAt({'incline': 2}), isNotNull);
      expect(loggedAt({'incline': 3}), isNull);
      expect(loggedAt({'incline': 1}), isNull);
      expect(loggedAt(null), isNull);
    });
  });

  group('more than planned offers what was done', () {
    test('by reps, with the weight raise beside it', () {
      final suggestion = suggest([
        (planned: reps(12, 15), done: reps(15, 15)),
        (planned: reps(12, 15), done: reps(14, 15)),
        (planned: reps(12, 15), done: reps(12, 15)),
      ])!;

      expect(suggestion.raises, {
        TargetRaise.asDone: {
          'ps-0': reps(15, 15),
          'ps-1': reps(14, 15),
          'ps-2': reps(12, 15),
        },
        TargetRaise.weight: {
          'ps-0': reps(12, 17.5),
          'ps-1': reps(12, 17.5),
          'ps-2': reps(12, 17.5),
        },
      });
      expect(suggestion.raises.keys.first, TargetRaise.asDone);
    });

    test('by weight, without a weight raise beside it', () {
      final suggestion = suggest([
        (planned: reps(8, 60), done: reps(8, 65)),
        (planned: reps(8, 60), done: reps(8, 60)),
      ])!;

      expect(suggestion.raises, {
        TargetRaise.asDone: {'ps-0': reps(8, 65), 'ps-1': reps(8, 60)},
      });
    });

    test('by weight on a set planned at 0 kg', () {
      final suggestion = suggest([
        (planned: reps(8, 0), done: reps(8, 5)),
      ])!;

      expect(suggestion.raises, {
        TargetRaise.asDone: {'ps-0': reps(8, 5)},
      });
    });

    test('on a hold only from five seconds over', () {
      TargetSuggestion heldFor(int seconds) => suggest([
        (planned: held(45), done: held(seconds)),
      ], kind: exerciseKindTime)!;

      expect(heldFor(49).raises, {
        TargetRaise.seconds: {'ps-0': held(50)},
      });
      expect(heldFor(50).raises, {
        TargetRaise.asDone: {'ps-0': held(50)},
      });
    });

    test('and keeps the planned parameters', () {
      final suggestion = suggest([
        (
          planned: reps(8, 60, {'incline': 2}),
          done: reps(10, 60, {'incline': 2, 'speed': 7}),
        ),
      ])!;

      expect(suggestion.raises[TargetRaise.asDone], {
        'ps-0': reps(10, 60, {'incline': 2}),
      });
    });
  });

  group('a set planned without a weight', () {
    test('never gets one, whatever was logged on it', () {
      expect(
        suggest([(planned: reps(12), done: reps(12, 20))])!.raises,
        {
          TargetRaise.reps: {'ps-0': reps(13)},
        },
      );
      expect(
        suggest([(planned: reps(12), done: reps(15, 20))])!.raises,
        {
          TargetRaise.asDone: {'ps-0': reps(15)},
        },
      );
    });

    test('stays without one as a warm-up beside weighted sets', () {
      final suggestion = suggest([
        (planned: reps(15), done: reps(15, 20)),
        (planned: reps(8, 60), done: reps(8, 60)),
      ])!;

      expect(suggestion.raises, {
        TargetRaise.reps: {'ps-0': reps(16), 'ps-1': reps(9, 60)},
        TargetRaise.weight: {'ps-0': reps(15), 'ps-1': reps(8, 62.5)},
      });
    });

    test('and one planned at 0 kg get no weight raise', () {
      final suggestion = suggest([
        (planned: reps(8, 0), done: reps(8, 0)),
        (planned: reps(8, 60), done: reps(8, 60)),
      ])!;

      expect(suggestion.raises[TargetRaise.weight], {
        'ps-0': reps(8, 0),
        'ps-1': reps(8, 62.5),
      });
    });
  });

  test('a raise keeps the parameters', () {
    final suggestion = suggest([
      (
        planned: reps(8, 60, {'incline': 2}),
        done: reps(8, 60, {'incline': 2}),
      ),
    ])!;

    expect(suggestion.raises, {
      TargetRaise.reps: {
        'ps-0': reps(9, 60, {'incline': 2}),
      },
      TargetRaise.weight: {
        'ps-0': reps(8, 62.5, {'incline': 2}),
      },
    });
  });

  group('TargetValues', () {
    test('compare by value, the parameters in any order', () {
      final a = reps(8, 60, {'incline': 2, 'speed': 7});
      final b = reps(8, 60, {'speed': 7, 'incline': 2});

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(reps(8, 60, {'incline': 2})));
      expect(a, isNot(reps(8, 60, {'incline': 2, 'level': 7})));
      expect(reps(8, 60), isNot(reps(8)));
      expect(reps(8), isNot(held(8)));
    });

    test('take no parameters and an empty map as the same', () {
      expect(reps(8, 60, {}), reps(8, 60));
      expect(reps(8, 60, {}).hashCode, reps(8, 60).hashCode);
    });
  });

  test('sameTargets needs the same sets with the same values', () {
    final targets = {'ps-0': reps(8, 60), 'ps-1': reps(8)};

    expect(sameTargets(targets, {'ps-1': reps(8), 'ps-0': reps(8, 60)}), isTrue);
    expect(sameTargets(targets, {'ps-0': reps(8, 60)}), isFalse);
    expect(
      sameTargets(targets, {'ps-0': reps(8, 60), 'ps-2': reps(8)}),
      isFalse,
    );
    expect(
      sameTargets(targets, {'ps-0': reps(8, 60), 'ps-1': reps(9)}),
      isFalse,
    );
  });
}
