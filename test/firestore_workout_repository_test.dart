import 'package:drift/drift.dart' show Value;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/database.dart'
    show
        DifficultyValues,
        SetCompletion,
        TargetRaise,
        TargetSuggestion,
        TargetValues;
import 'package:gym_tracker/data/firestore_repositories.dart';

void main() {
  late FakeFirebaseFirestore fs;
  late FirestoreWorkoutRepository workouts;

  setUp(() {
    fs = FakeFirebaseFirestore();
    // Consented, so these cases exercise ordinary behaviour. The gate itself —
    // and what happens without consent — is covered at the bottom of the file.
    workouts = FirestoreWorkoutRepository(
      uid: 'u1',
      firestore: fs,
      allowHealthUpload: () => true,
    );
  });

  wcol() => fs.collection('users').doc('u1').collection('workouts');

  Future<void> seed(
    String id, {
    int startedAtMs = 1000,
    int? endedAtMs = 2000,
    String? routineSyncId,
    List<Map<String, dynamic>> exercises = const [],
    List<Map<String, dynamic>> completions = const [],
    int? version,
    int? deletedAtMs,
  }) => wcol().doc(id).set({
    'syncId': id,
    'routineSyncId': routineSyncId,
    'startedAtMs': startedAtMs,
    'endedAtMs': endedAtMs,
    'exercises': exercises,
    'completions': completions,
    'avgHeartRate': null,
    'maxHeartRate': null,
    'version': ?version,
    'deletedAtMs': deletedAtMs,
  });

  Map<String, dynamic> exercise(String id, {List<Map<String, dynamic>> sets = const []}) => {
    'syncId': id,
    'exerciseSyncId': 'ex-$id',
    'exerciseName': 'Bench',
    'kind': 'reps',
    'orderIndex': 0,
    'restSeconds': 90,
    'circuitGroup': null,
    'sets': sets,
    'routineExerciseSyncId': null,
  };

  Map<String, dynamic> wset(String id, {int idx = 0}) => {
    'syncId': id,
    'setIndex': idx,
    'targetReps': 8,
    'targetWeightKg': 40.0,
    'targetSeconds': null,
  };

  // --- Suggestion helpers: routine docs + fully-linked workout snapshots ---

  rcol() => fs.collection('users').doc('u1').collection('routines');

  Map<String, dynamic> pset(
    String id, {
    int idx = 0,
    int? reps,
    double? weight,
    int? seconds,
  }) => {
    'syncId': id,
    'setIndex': idx,
    'targetReps': reps,
    'targetWeightKg': weight,
    'targetSeconds': seconds,
  };

  Map<String, dynamic> altRef(
    String id, {
    required String exId,
    List<Map<String, dynamic>> plannedSets = const [],
  }) => {
    'syncId': id,
    'exerciseSyncId': exId,
    'exerciseName': 'Alt',
    'exerciseKind': 'reps',
    'orderIndex': 0,
    'plannedSets': plannedSets,
  };

  Map<String, dynamic> rexercise(
    String id, {
    required String exId,
    String kind = 'reps',
    List<Map<String, dynamic>> plannedSets = const [],
    List<Map<String, dynamic>> alternatives = const [],
  }) => {
    'syncId': id,
    'exerciseSyncId': exId,
    'exerciseName': 'Bench',
    'exerciseKind': kind,
    'orderIndex': 0,
    'restSeconds': 90,
    'circuitGroup': null,
    'plannedSets': plannedSets,
    'alternatives': alternatives,
    'muscleSyncIds': <String>[],
  };

  Future<void> seedRoutine(
    String id, {
    int version = 1,
    int? deletedAtMs,
    bool? suggestsNewTargets,
    List<Map<String, dynamic>> exercises = const [],
  }) => rcol().doc(id).set({
    'syncId': id,
    'name': 'R',
    'version': version,
    'createdAtMs': 0,
    'deletedAtMs': deletedAtMs,
    'suggestsNewTargets': ?suggestsNewTargets,
    'exercises': exercises,
  });

  Map<String, dynamic> wexercise(
    String id, {
    required String exId,
    String? reId,
    String kind = 'reps',
    List<Map<String, dynamic>> sets = const [],
  }) => {
    'syncId': id,
    'exerciseSyncId': exId,
    'exerciseName': 'Bench',
    'kind': kind,
    'orderIndex': 0,
    'restSeconds': 90,
    'circuitGroup': null,
    'sets': sets,
    'routineExerciseSyncId': reId,
  };

  /// A workout set started with the targets of [planned], as startWorkout and a
  /// swap copy them.
  Map<String, dynamic> startedFrom(Map<String, dynamic> planned, String id) => {
    ...planned,
    'syncId': id,
  };

  Map<String, dynamic> completion(
    String id, {
    required String wsId,
    int? reps,
    double? weight,
    int? seconds,
  }) => {
    'syncId': id,
    'workoutSetSyncId': wsId,
    'actualReps': reps,
    'actualWeightKg': weight,
    'actualSeconds': seconds,
    'completedAtMs': 1500,
    'avgHeartRate': null,
    'maxHeartRate': null,
  };

  test('watchRecentWorkouts is newest-first', () async {
    await seed('a', startedAtMs: 1000);
    await seed('b', startedAtMs: 3000);
    await seed('c', startedAtMs: 2000);
    final list = await workouts.watchRecentWorkouts().first;
    expect(list.map((w) => w.syncId), ['b', 'c', 'a']);
  });

  test('routineName from the doc surfaces on the workout row', () async {
    await wcol().doc('w1').set({
      'syncId': 'w1',
      'routineSyncId': 'r1',
      'routineName': 'Leg Day',
      'startedAtMs': 1000,
      'endedAtMs': 2000,
      'exercises': <Object?>[],
      'completions': <Object?>[],
      'avgHeartRate': null,
      'maxHeartRate': null,
    });
    final w = (await workouts.watchRecentWorkouts().first).single;
    expect(w.routineName, 'Leg Day');
  });

  test('createWorkout snapshots a routine into a new workout doc', () async {
    await seedRoutine('r1', exercises: [
      rexercise('re1', exId: 'exA', plannedSets: [pset('ps1', reps: 5, weight: 100.0)]),
    ]);
    final started = DateTime(2026, 7, 20, 18);
    final w = await workouts.createWorkout(
      routineId: 'r1',
      startedAt: started,
      endedAt: started,
    );
    expect(w.routineName, 'R'); // seedRoutine names it 'R'
    expect(w.endedAt, started);

    final full = (await workouts.watchFullWorkout(w.syncId).first)!;
    expect(full.exercises.single.workoutExercise.exerciseName, 'Bench');
    expect(full.exercises.single.sets.single.workoutSet.targetReps, 5);
    expect(full.exercises.single.sets.single.completion, isNull);
  });

  test('createWorkout with no routine is empty', () async {
    final w = await workouts.createWorkout(startedAt: DateTime(2026, 7, 20));
    expect(w.routineId, isNull);
    final full = (await workouts.watchFullWorkout(w.syncId).first)!;
    expect(full.exercises, isEmpty);
  });

  test('watchInProgressWorkout returns the open one', () async {
    await seed('done', endedAtMs: 2000);
    await seed('open', endedAtMs: null);
    final w = await workouts.watchInProgressWorkout().first;
    expect(w!.syncId, 'open');
    expect(w.endedAt, isNull);
  });

  test('watchFullWorkout builds the tree with completions attached', () async {
    await seed(
      'w1',
      exercises: [exercise('we1', sets: [wset('ws1')])],
      completions: [
        {
          'syncId': 'c1',
          'workoutSetSyncId': 'ws1',
          'actualReps': 8,
          'actualWeightKg': 40.0,
          'actualSeconds': null,
          'completedAtMs': 1500,
          'avgHeartRate': null,
          'maxHeartRate': null,
        },
      ],
    );
    final full = (await workouts.watchFullWorkout('w1').first)!;
    final slot = full.exercises.single;
    expect(slot.workoutExercise.exerciseName, 'Bench');
    expect(slot.sets.single.workoutSet.targetReps, 8);
    expect(slot.sets.single.completion!.actualReps, 8);
  });

  test('upsertSetCompletion inserts then updates in place', () async {
    await seed('w1', exercises: [exercise('we1', sets: [wset('ws1')])]);

    await workouts.upsertSetCompletion(
      workoutId: 'w1',
      workoutSetId: 'ws1',
      actualReps: 10,
      actualWeightKg: 50,
      avgHeartRate: const Value(120),
    );
    var full = (await workouts.watchFullWorkout('w1').first)!;
    expect(full.exercises.single.sets.single.completion!.actualReps, 10);
    expect(full.exercises.single.sets.single.completion!.avgHeartRate, 120);

    await workouts.upsertSetCompletion(
      workoutId: 'w1',
      workoutSetId: 'ws1',
      actualReps: 12,
      actualWeightKg: 55,
    );
    full = (await workouts.watchFullWorkout('w1').first)!;
    // still one completion, updated
    final doc = await wcol().doc('w1').get();
    expect((doc.data()!['completions'] as List).length, 1);
    expect(full.exercises.single.sets.single.completion!.actualReps, 12);
  });

  test('addWorkoutSet / removeWorkoutSet also drops the set completion', () async {
    await seed('w1', exercises: [exercise('we1')]);
    final ws = await workouts.addWorkoutSet(
      workoutExerciseId: 'we1',
      targetReps: 5,
      targetWeightKg: 100,
    );
    await workouts.upsertSetCompletion(
      workoutId: 'w1',
      workoutSetId: ws.syncId,
      actualReps: 5,
      actualWeightKg: 100,
    );

    var full = (await workouts.watchFullWorkout('w1').first)!;
    expect(full.exercises.single.sets.single.completion, isNotNull);

    await workouts.removeWorkoutSet(ws.syncId);
    full = (await workouts.watchFullWorkout('w1').first)!;
    expect(full.exercises.single.sets, isEmpty);
    final doc = await wcol().doc('w1').get();
    expect((doc.data()!['completions'] as List), isEmpty);
  });

  test('updateWorkoutTimes and deleteWorkout', () async {
    await seed('w1', startedAtMs: 1000, endedAtMs: 2000);
    await workouts.updateWorkoutTimes(
      workoutId: 'w1',
      startedAt: DateTime.fromMillisecondsSinceEpoch(500),
      endedAt: null,
    );
    final w = (await workouts.watchFullWorkout('w1').first)!.workout;
    expect(w.startedAt.millisecondsSinceEpoch, 500);
    expect(w.endedAt, isNull);

    await workouts.deleteWorkout('w1');
    expect(await workouts.watchFullWorkout('w1').first, isNull);
  });

  group('findTargetSuggestions', () {
    final planned = pset('ps1', reps: 8, weight: 40.0);

    /// A routine whose one exercise plans 8 × 40 kg, and a finished workout of
    /// it that did [reps] × [weight].
    Future<void> seedDone({
      int reps = 8,
      double weight = 40.0,
      int? routineDeletedAtMs,
      bool? suggestsNewTargets,
      int? endedAtMs = 2000,
    }) async {
      await seedRoutine(
        'r1',
        deletedAtMs: routineDeletedAtMs,
        suggestsNewTargets: suggestsNewTargets,
        exercises: [
          rexercise('re1', exId: 'exA', plannedSets: [planned]),
        ],
      );
      await seed(
        'w1',
        routineSyncId: 'r1',
        endedAtMs: endedAtMs,
        exercises: [
          wexercise('we1', exId: 'exA', reId: 're1', sets: [
            startedFrom(planned, 'ws1'),
          ]),
        ],
        completions: [
          completion('c1', wsId: 'ws1', reps: reps, weight: weight),
        ],
      );
    }

    Future<List<TargetSuggestion>> find() =>
        workouts.findTargetSuggestions('w1');

    test('an exercise done exactly as planned is suggested', () async {
      await seedDone();

      final found = (await find()).single;

      expect(found.routineId, 'r1');
      expect(found.routineExerciseId, 're1');
      expect(found.exerciseId, 'exA');
      expect(found.exerciseName, 'Bench');
      expect(found.current, {
        'ps1': const TargetValues(reps: 8, weightKg: 40),
      });
      expect(found.raises, {
        TargetRaise.reps: {'ps1': const TargetValues(reps: 9, weightKg: 40)},
        TargetRaise.weight: {
          'ps1': const TargetValues(reps: 8, weightKg: 42.5),
        },
      });
    });

    test('a set that beat its target offers what was done', () async {
      await seedDone(reps: 10);

      expect((await find()).single.raises, {
        TargetRaise.asDone: {
          'ps1': const TargetValues(reps: 10, weightKg: 40),
        },
        TargetRaise.weight: {
          'ps1': const TargetValues(reps: 8, weightKg: 42.5),
        },
      });
    });

    test('a set below its target suggests nothing', () async {
      await seedDone(reps: 7);
      expect(await find(), isEmpty);
    });

    test('the alternative that was performed raises its own targets', () async {
      final alternative = pset('aps1', reps: 6, weight: 30.0);
      await seedRoutine(
        'r1',
        exercises: [
          rexercise(
            're1',
            exId: 'exA',
            plannedSets: [planned],
            alternatives: [
              altRef('alt1', exId: 'exB', plannedSets: [alternative]),
            ],
          ),
        ],
      );
      await seed(
        'w1',
        routineSyncId: 'r1',
        exercises: [
          wexercise('we1', exId: 'exB', reId: 're1', sets: [
            startedFrom(alternative, 'ws1'),
          ]),
        ],
        completions: [completion('c1', wsId: 'ws1', reps: 8, weight: 30.0)],
      );

      final found = (await find()).single;

      expect(found.exerciseId, 'exB');
      expect(found.current, {
        'aps1': const TargetValues(reps: 6, weightKg: 30),
      });
      expect(found.raises[TargetRaise.asDone], {
        'aps1': const TargetValues(reps: 8, weightKg: 30),
      });
    });

    test('an alternative without targets of its own suggests nothing',
        () async {
      await seedRoutine(
        'r1',
        exercises: [
          rexercise(
            're1',
            exId: 'exA',
            plannedSets: [planned],
            alternatives: [altRef('alt1', exId: 'exB')],
          ),
        ],
      );
      await seed(
        'w1',
        routineSyncId: 'r1',
        exercises: [
          wexercise('we1', exId: 'exB', reId: 're1', sets: [
            startedFrom(planned, 'ws1'),
          ]),
        ],
        completions: [completion('c1', wsId: 'ws1', reps: 8, weight: 40.0)],
      );
      expect(await find(), isEmpty);
    });

    test('a workout without a routine suggests nothing', () async {
      await seedDone();
      await wcol().doc('w1').update({'routineSyncId': null});
      expect(await find(), isEmpty);
    });

    test('a missing or tombstoned routine suggests nothing', () async {
      await seedDone(routineDeletedAtMs: 999);
      expect(await find(), isEmpty);

      await rcol().doc('r1').delete();
      expect(await find(), isEmpty);
    });

    test('a workout still in progress suggests nothing', () async {
      await seedDone(endedAtMs: null);
      expect(await find(), isEmpty);
    });

    test('a routine with the switch off suggests nothing', () async {
      await seedDone(suggestsNewTargets: false);
      expect(await find(), isEmpty);
    });

    test('a target changed since the workout suggests nothing', () async {
      await seedDone(reps: 12);
      await seedRoutine(
        'r1',
        exercises: [
          rexercise('re1', exId: 'exA', plannedSets: [
            pset('ps1', reps: 9, weight: 40.0),
          ]),
        ],
      );
      expect(await find(), isEmpty);
    });

    group('two sets with the same index', () {
      final first = pset('ps1', reps: 8, weight: 40.0);
      final second = pset('ps2', reps: 8, weight: 40.0);

      Future<void> seedTwins({required int firstReps}) async {
        await seedRoutine(
          'r1',
          exercises: [
            rexercise('re1', exId: 'exA', plannedSets: [first, second]),
          ],
        );
        await seed(
          'w1',
          routineSyncId: 'r1',
          endedAtMs: 2000,
          exercises: [
            wexercise('we1', exId: 'exA', reId: 're1', sets: [
              startedFrom(first, 'ws1'),
              startedFrom(second, 'ws2'),
            ]),
          ],
          completions: [
            completion('c1', wsId: 'ws1', reps: firstReps, weight: 40),
            completion('c2', wsId: 'ws2', reps: 10, weight: 40),
          ],
        );
      }

      test('suggest nothing when one of them is below its target', () async {
        await seedTwins(firstReps: 5);
        expect(await find(), isEmpty);
      });

      test('each offer their own result', () async {
        await seedTwins(firstReps: 9);
        expect((await find()).single.raises[TargetRaise.asDone], {
          'ps1': const TargetValues(reps: 9, weightKg: 40),
          'ps2': const TargetValues(reps: 10, weightKg: 40),
        });
      });
    });

    test('only the newest finished workout of the routine suggests', () async {
      await seedDone();
      await seed('earlier', routineSyncId: 'r1', startedAtMs: 500);
      await seed(
        'in progress',
        routineSyncId: 'r1',
        startedAtMs: 5000,
        endedAtMs: null,
      );
      await seed(
        'deleted',
        routineSyncId: 'r1',
        startedAtMs: 6000,
        deletedAtMs: 7000,
      );
      await seed('other routine', routineSyncId: 'r2', startedAtMs: 8000);
      expect(await find(), hasLength(1));

      await seed('later', routineSyncId: 'r1', startedAtMs: 9000);
      expect(await find(), isEmpty);
    });

    test('a later workout is found behind a page of other ones', () async {
      await seedDone();
      for (var i = 0; i < 100; i++) {
        await seed('other-$i', routineSyncId: 'r2', startedAtMs: 2000 + i);
      }
      expect(await find(), hasLength(1));

      await seed('later', routineSyncId: 'r1', startedAtMs: 9000);
      expect(await find(), isEmpty);
    });
  });

  group('workout versioning (version-LWW)', () {
    Future<int> versionOf(String id) async {
      final doc = await wcol().doc(id).get();
      return (doc.data()!['version'] as num?)?.toInt() ?? 1;
    }

    test('createWorkout seeds version 1', () async {
      final w = await workouts.createWorkout(startedAt: DateTime(2026, 1, 1));
      expect(await versionOf(w.syncId), 1);
    });

    test('a direct edit bumps the version', () async {
      await seed('w1', version: 1);
      await workouts.updateWorkoutTimes(
        workoutId: 'w1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(500),
        endedAt: null,
      );
      expect(await versionOf('w1'), 2);
    });

    test('an edit found by child id bumps the owning workout', () async {
      await seed('w1', version: 4, exercises: [exercise('we1')]);
      await workouts.addWorkoutSet(
        workoutExerciseId: 'we1',
        targetReps: 5,
        targetWeightKg: 60,
      );
      expect(await versionOf('w1'), 5);
    });

    test('a legacy doc with no version edits to version 2', () async {
      // seed() omits 'version' entirely unless asked — a legacy doc.
      await seed('w1');
      await workouts.updateWorkoutTimes(
        workoutId: 'w1',
        startedAt: DateTime.fromMillisecondsSinceEpoch(500),
        endedAt: null,
      );
      expect(await versionOf('w1'), 2);
    });

    test('deleteWorkout writes a tombstone instead of removing the doc',
        () async {
      await seed(
        'w1',
        version: 2,
        exercises: [exercise('we1', sets: [wset('s1')])],
        completions: [completion('c1', wsId: 's1', reps: 5)],
      );

      await workouts.deleteWorkout('w1');

      final doc = await wcol().doc('w1').get();
      expect(doc.exists, isTrue, reason: 'a removal would never reach peers');
      expect(doc.data()!['deletedAtMs'], isNotNull);
      expect(doc.data()!['version'], 3);
      expect(doc.data()!['exercises'], isEmpty);
      expect(doc.data()!['completions'], isEmpty);
    });

    test('a tombstoned workout is hidden from every read', () async {
      await seed('w1', endedAtMs: null, exercises: [exercise('we1')]);
      await workouts.deleteWorkout('w1');

      expect(await workouts.watchRecentWorkouts().first, isEmpty);
      expect(await workouts.watchFullWorkout('w1').first, isNull);
      expect(await workouts.watchInProgressWorkout().first, isNull);
    });

    test('a tombstoned workout suggests no new targets', () async {
      final planned = pset('ps1', reps: 8, weight: 40.0);
      await seedRoutine(
        'r1',
        exercises: [
          rexercise('re1', exId: 'exA', plannedSets: [planned]),
        ],
      );
      await seed(
        'w1',
        routineSyncId: 'r1',
        exercises: [
          wexercise('we1', exId: 'exA', reId: 're1', sets: [
            startedFrom(planned, 'ws1'),
          ]),
        ],
        completions: [completion('c1', wsId: 'ws1', reps: 8, weight: 40.0)],
      );
      expect(await workouts.findTargetSuggestions('w1'), hasLength(1));

      await wcol().doc('w1').update({'deletedAtMs': 3000});

      expect(await workouts.findTargetSuggestions('w1'), isEmpty);
    });
  });

  test('reorderWorkoutExercises rewrites order and bumps version', () async {
    await seed(
      'w1',
      version: 3,
      exercises: [exercise('we1'), exercise('we2'), exercise('we3')],
    );

    await workouts.reorderWorkoutExercises(
      workoutId: 'w1',
      orderedIds: ['we3', 'we1', 'we2'],
    );

    final doc = (await wcol().doc('w1').get()).data()!;
    final exs = (doc['exercises'] as List).cast<Map<String, dynamic>>();
    expect(exs.map((e) => e['syncId']).toList(), ['we3', 'we1', 'we2']);
    // orderIndex is rewritten too — that is what the Drift side sorts on once
    // the DTO round-trips through sync.
    expect(exs.map((e) => e['orderIndex']).toList(), [0, 1, 2]);
    // A reorder is an edit: without the bump it would lose to a peer's copy.
    expect((doc['version'] as num).toInt(), greaterThan(3));
  });

  group('changeWorkoutExercise', () {
    Future<void> seedLibraryExercise(
      String id, {
      required String name,
      String kind = 'reps',
    }) => fs.collection('users').doc('u1').collection('exercises').doc(id).set({
      'syncId': id,
      'name': name,
      'kind': kind,
      'muscleSyncIds': <String>[],
    });

    test('adopts the new name and kind, keeping sets and completions',
        () async {
      await seedLibraryExercise('ex-new', name: 'Dumbbell Press');
      await seed(
        'w1',
        version: 3,
        exercises: [
          exercise('we1', sets: [wset('ws1'), wset('ws2', idx: 1)]),
        ],
        completions: [completion('c1', wsId: 'ws1', reps: 9)],
      );

      await workouts.changeWorkoutExercise(
        workoutExerciseId: 'we1',
        exerciseId: 'ex-new',
      );

      final doc = (await wcol().doc('w1').get()).data()!;
      final we = (doc['exercises'] as List).cast<Map<String, dynamic>>().single;
      expect(we['exerciseSyncId'], 'ex-new');
      expect(we['exerciseName'], 'Dumbbell Press');
      expect(we['kind'], 'reps');
      // The whole point: the sets ride along untouched.
      expect((we['sets'] as List), hasLength(2));
      expect((doc['completions'] as List), hasLength(1));
      // A swap is an edit, so it has to win against a peer's stale copy.
      expect((doc['version'] as num).toInt(), greaterThan(3));
    });

    test('keeps the routine back-pointer', () async {
      await seedLibraryExercise('ex-new', name: 'Dumbbell Press');
      await seed('w1', exercises: [
        {...exercise('we1'), 'routineExerciseSyncId': 're1'},
      ]);

      await workouts.changeWorkoutExercise(
        workoutExerciseId: 'we1',
        exerciseId: 'ex-new',
      );

      final doc = (await wcol().doc('w1').get()).data()!;
      final we = (doc['exercises'] as List).cast<Map<String, dynamic>>().single;
      // Safe to keep: findTargetSuggestions skips a slot whose exercise is
      // neither the routine's primary nor a registered alternative.
      expect(we['routineExerciseSyncId'], 're1');
    });

    test('an unknown exercise changes nothing', () async {
      await seed('w1', exercises: [exercise('we1')]);

      await workouts.changeWorkoutExercise(
        workoutExerciseId: 'we1',
        exerciseId: 'nope',
      );

      final doc = (await wcol().doc('w1').get()).data()!;
      final we = (doc['exercises'] as List).cast<Map<String, dynamic>>().single;
      expect(we['exerciseSyncId'], 'ex-we1');
    });
  });

  group('lastCompletionForExerciseAtSetIndex', () {
    // Seeds one finished workout containing exercise `ex-we1` with two sets,
    // completing whichever of them the caller names.
    Future<void> seedSession(
      String id, {
      required int startedAtMs,
      required Map<int, int> repsBySetIndex,
      int? endedAtMs = 2000,
      int? deletedAtMs,
    }) => seed(
      id,
      startedAtMs: startedAtMs,
      endedAtMs: endedAtMs,
      deletedAtMs: deletedAtMs,
      exercises: [
        exercise('we1', sets: [
          wset('$id-s0', idx: 0),
          wset('$id-s1', idx: 1),
        ]),
      ],
      completions: [
        for (final e in repsBySetIndex.entries)
          completion('$id-c${e.key}', wsId: '$id-s${e.key}', reps: e.value),
      ],
    );

    Future<SetCompletion?> lookup({int setIndex = 0, String exclude = 'live'}) =>
        workouts.lastCompletionForExerciseAtSetIndex(
          exerciseId: 'ex-we1',
          setIndex: setIndex,
          excludeWorkoutId: exclude,
          difficulty: DifficultyValues.none,
        );

    test('returns the newest matching completion', () async {
      await seedSession('old', startedAtMs: 1000, repsBySetIndex: {0: 5});
      await seedSession('new', startedAtMs: 3000, repsBySetIndex: {0: 9});
      await seedSession('mid', startedAtMs: 2000, repsBySetIndex: {0: 7});

      expect((await lookup())?.actualReps, 9);
    });

    test('matches on set index, not just exercise', () async {
      await seedSession('w1', startedAtMs: 1000, repsBySetIndex: {0: 5, 1: 3});

      expect((await lookup(setIndex: 0))?.actualReps, 5);
      expect((await lookup(setIndex: 1))?.actualReps, 3);
    });

    test('ignores the live workout', () async {
      await seedSession('old', startedAtMs: 1000, repsBySetIndex: {0: 5});
      // The session in progress is the newest, but it is the one being run.
      await seedSession('live', startedAtMs: 3000, repsBySetIndex: {0: 99});

      expect((await lookup())?.actualReps, 5);
    });

    test('ignores unfinished and tombstoned workouts', () async {
      await seedSession('old', startedAtMs: 1000, repsBySetIndex: {0: 5});
      await seedSession(
        'unfinished',
        startedAtMs: 3000,
        endedAtMs: null,
        repsBySetIndex: {0: 98},
      );
      await seedSession(
        'deleted',
        startedAtMs: 4000,
        deletedAtMs: 4100,
        repsBySetIndex: {0: 97},
      );

      expect((await lookup())?.actualReps, 5);
    });

    test('falls back to any set number; null with no history', () async {
      await seedSession('w1', startedAtMs: 1000, repsBySetIndex: {0: 5});

      // Set 1 exists in the snapshot but was never completed.
      expect((await lookup(setIndex: 1))?.actualReps, 5);
      expect(
        await workouts.lastCompletionForExerciseAtSetIndex(
          exerciseId: 'ex-never-done',
          setIndex: 0,
          excludeWorkoutId: 'live',
          difficulty: DifficultyValues.none,
        ),
        isNull,
      );
    });
  });

  /// Web writes its documents directly rather than through the sync transport,
  /// so the health-data consent gate has to be enforced here too — otherwise
  /// web would be a hole in it.
  group('health-data consent gate', () {
    late FirestoreWorkoutRepository withoutConsent;

    setUp(() {
      withoutConsent = FirestoreWorkoutRepository(uid: 'u1', firestore: fs);
    });

    test('defaults to withholding when consent is not wired', () async {
      // The safe way to be wrong: a caller that forgets to pass the callback
      // uploads no health data rather than all of it.
      await seed('w1', exercises: [exercise('we1', sets: [wset('ws1')])]);

      await withoutConsent.upsertSetCompletion(
        workoutId: 'w1',
        workoutSetId: 'ws1',
        actualReps: 10,
        avgHeartRate: const Value(120),
        maxHeartRate: const Value(150),
      );

      final comps =
          (await wcol().doc('w1').get()).data()!['completions'] as List;
      final row = comps.single as Map;
      expect(row['actualReps'], 10, reason: 'the set itself still saves');
      expect(row.containsKey('avgHeartRate'), isFalse);
      expect(row.containsKey('maxHeartRate'), isFalse);
    });

    test('stripStoredHealthData clears readings already in the account',
        () async {
      // The counterpart of the phone's re-push: withdrawing consent has to
      // delete what was stored, not merely stop new writes.
      await seed('w1', exercises: [exercise('we1', sets: [wset('ws1')])]);
      await workouts.upsertSetCompletion(
        workoutId: 'w1',
        workoutSetId: 'ws1',
        actualReps: 10,
        avgHeartRate: const Value(120),
      );
      await wcol().doc('w1').update({
        'heartRateSamples': [
          {'t': 1000, 'bpm': 120},
        ],
        'avgHeartRate': 118,
      });
      final before = (await wcol().doc('w1').get()).data()!;

      await withoutConsent.stripStoredHealthData();

      final after = (await wcol().doc('w1').get()).data()!;
      expect(after.containsKey('heartRateSamples'), isFalse);
      expect(after.containsKey('avgHeartRate'), isFalse);
      expect(
        ((after['completions'] as List).single as Map)
            .containsKey('avgHeartRate'),
        isFalse,
      );
      // The workout itself survives, and the rewrite is a versioned edit so it
      // wins the LWW arbitration against a peer holding the old copy.
      expect((after['completions'] as List).single['actualReps'], 10);
      expect(
        (after['version'] as num).toInt(),
        greaterThan((before['version'] as num).toInt()),
      );
    });

    test('a workout with no readings is left alone', () async {
      await seed('w1', exercises: [exercise('we1')]);
      final before = (await wcol().doc('w1').get()).data()!;

      await withoutConsent.stripStoredHealthData();

      // No pointless write, so no version bump and nothing for peers to
      // re-sync.
      final after = (await wcol().doc('w1').get()).data()!;
      expect(after['version'], before['version']);
    });
  });
}
