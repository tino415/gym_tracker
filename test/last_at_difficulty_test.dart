import 'package:drift/native.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/database.dart';
import 'package:gym_tracker/data/drift_repositories.dart';
import 'package:gym_tracker/data/firestore_repositories.dart';
import 'package:gym_tracker/data/repositories.dart';

typedef Logged = ({int? reps, double? weightKg, int? seconds, ParamValues? params});

/// One entry of a logged workout: the exercise and its sets in order, a null
/// set being one that exists but was skipped.
typedef Entry = ({String exerciseId, List<Logged?> sets});

typedef Backend = ({
  ExerciseRepository exercises,
  WorkoutRepository workouts,
  Future<void> Function() close,
});

Backend _drift() {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  return (
    exercises: DriftExerciseRepository(db),
    workouts: DriftWorkoutRepository(db),
    close: db.close,
  );
}

Backend _firestore() {
  final fs = FakeFirebaseFirestore();
  return (
    exercises: FirestoreExerciseRepository(uid: 'u1', firestore: fs),
    workouts: FirestoreWorkoutRepository(
      uid: 'u1',
      firestore: fs,
      allowHealthUpload: () => true,
    ),
    close: () async {},
  );
}

const _performance = 1.0;
const _recovery = 2.0;

const _intensity = CustomParam(
  id: 'intensity',
  name: 'Intensity',
  isDifficulty: true,
  kind: ParamKind.choice,
  options: [
    ParamOption(id: 1, name: 'Performance'),
    ParamOption(id: 2, name: 'Recovery'),
  ],
);

const _bikeParams = <ParamEntry>[_intensity, WeightEntry()];

Logged _bike(int seconds, double intensity) => (
  reps: null,
  weightKg: null,
  seconds: seconds,
  params: {'intensity': intensity},
);

Logged _bench(int reps, double weightKg) =>
    (reps: reps, weightKg: weightKg, seconds: null, params: null);

void main() {
  for (final (name, open) in [('Drift', _drift), ('Firestore', _firestore)]) {
    group('Last at the Difficulty values ($name)', () {
      late Backend backend;

      setUp(() => backend = open());
      tearDown(() => backend.close());

      Future<String> exercise(String name, String kind, List<ParamEntry> params) async {
        final e = await backend.exercises.createExercise(name, kind: kind);
        await backend.exercises.setExerciseParams(e.syncId, params);
        return e.syncId;
      }

      Future<void> logWorkout(DateTime startedAt, List<Entry> entries) async {
        final w = backend.workouts;
        final workout = await w.createWorkout(
          startedAt: startedAt,
          endedAt: startedAt.add(const Duration(hours: 1)),
        );
        for (final entry in entries) {
          final we = await w.addWorkoutExercise(
            workoutId: workout.syncId,
            exerciseId: entry.exerciseId,
          );
          for (final logged in entry.sets) {
            final ws = await w.addWorkoutSet(
              workoutExerciseId: we.syncId,
              targetParams: logged?.params,
            );
            if (logged == null) continue;
            await w.upsertSetCompletion(
              workoutId: workout.syncId,
              workoutSetId: ws.syncId,
              actualReps: logged.reps,
              actualWeightKg: logged.weightKg,
              actualSeconds: logged.seconds,
              actualParams: logged.params,
            );
          }
        }
      }

      Future<SetCompletion?> last(
        String exerciseId,
        List<ParamEntry> params, {
        required int setIndex,
        double? weightKg,
        ParamValues? values,
      }) => backend.workouts.lastCompletionForExerciseAtSetIndex(
        exerciseId: exerciseId,
        setIndex: setIndex,
        excludeWorkoutId: 'live',
        difficulty: DifficultyValues.of(
          params,
          weightKg: weightKg,
          values: values,
        ),
      );

      Future<int?> lastBikeSeconds(String bike, int setIndex, double intensity) async =>
          (await last(
            bike,
            _bikeParams,
            setIndex: setIndex,
            values: {'intensity': intensity},
          ))?.actualSeconds;

      for (final performanceFirst in [true, false]) {
        test(
          '4x4 shows 241 on performance and 181 on recovery, '
          '${performanceFirst ? 'performance' : 'recovery'} entry first',
          () async {
            final bike = await exercise('Bike', exerciseKindTime, _bikeParams);
            final performance = (
              exerciseId: bike,
              sets: [for (var i = 0; i < 4; i++) _bike(241, _performance)],
            );
            final recovery = (
              exerciseId: bike,
              sets: [for (var i = 0; i < 4; i++) _bike(181, _recovery)],
            );
            await logWorkout(
              DateTime(2026, 11, 1),
              performanceFirst
                  ? [performance, recovery]
                  : [recovery, performance],
            );

            for (var setIndex = 0; setIndex < 4; setIndex++) {
              expect(await lastBikeSeconds(bike, setIndex, _performance), 241);
              expect(await lastBikeSeconds(bike, setIndex, _recovery), 181);
            }
          },
        );
      }

      test('a performance set skipped last time shows the older workout\'s '
          'performance value, not the recovery one', () async {
        final bike = await exercise('Bike', exerciseKindTime, _bikeParams);
        await logWorkout(DateTime(2026, 11, 1), [
          (exerciseId: bike, sets: [for (var i = 0; i < 4; i++) _bike(240, _performance)]),
          (exerciseId: bike, sets: [for (var i = 0; i < 4; i++) _bike(180, _recovery)]),
        ]);
        await logWorkout(DateTime(2026, 11, 8), [
          (
            exerciseId: bike,
            sets: [
              _bike(241, _performance),
              _bike(241, _performance),
              _bike(241, _performance),
              null,
            ],
          ),
          (exerciseId: bike, sets: [for (var i = 0; i < 4; i++) _bike(183, _recovery)]),
        ]);

        expect(await lastBikeSeconds(bike, 3, _performance), 240);
        expect(await lastBikeSeconds(bike, 3, _recovery), 183);
      });

      test('a newer bike set at another Intensity in another routine is '
          'ignored', () async {
        final bike = await exercise('Bike', exerciseKindTime, _bikeParams);
        await logWorkout(DateTime(2026, 11, 1), [
          (exerciseId: bike, sets: [_bike(240, _performance)]),
        ]);
        await logWorkout(DateTime(2026, 11, 8), [
          (exerciseId: bike, sets: [_bike(1200, _recovery)]),
        ]);

        expect(await lastBikeSeconds(bike, 0, _performance), 240);
      });

      test('set 2 at 80 kg shows the last set 2 at 80 kg; with none, the '
          'newest 80 kg set of any number; with none at 80 kg, null', () async {
        final bench = await exercise('Bench', exerciseKindReps, defaultParamOrder);
        await logWorkout(DateTime(2026, 11, 1), [
          (exerciseId: bench, sets: [_bench(8, 80), _bench(6, 80)]),
        ]);
        await logWorkout(DateTime(2026, 11, 8), [
          (exerciseId: bench, sets: [_bench(9, 80), _bench(4, 85)]),
        ]);

        Future<int?> reps(int setIndex, double weightKg) async => (await last(
          bench,
          defaultParamOrder,
          setIndex: setIndex,
          weightKg: weightKg,
        ))?.actualReps;

        expect(await reps(1, 80), 6);
        expect(await reps(1, 85), 4);
        expect(await reps(2, 80), 9);
        expect(await reps(1, 90), isNull);
      });

      test('weight is left out of the match when it is not Difficulty', () async {
        const order = [WeightEntry(isDifficulty: false)];
        final bench = await exercise('Bench', exerciseKindReps, order);
        await logWorkout(DateTime(2026, 11, 1), [
          (exerciseId: bench, sets: [_bench(8, 80)]),
        ]);

        final r = await last(bench, order, setIndex: 0, weightKg: 100);
        expect(r?.actualReps, 8);
      });
    });
  }
}
