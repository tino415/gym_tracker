import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/database.dart';
import 'package:gym_tracker/data/drift_repositories.dart';
import 'package:gym_tracker/data/providers.dart';
import 'package:gym_tracker/phone/history/workout_detail_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds every raise and Undo until [gate] completes. The gate has to be made
/// inside the test: a future from setUp never completes in its fake time.
class _GatedRoutineRepository extends DriftRoutineRepository {
  _GatedRoutineRepository(super.db);

  Completer<void>? gate;

  @override
  Future<bool> replaceTargets(
    TargetSuggestion suggestion, {
    required Map<String, TargetValues> from,
    required Map<String, TargetValues> to,
  }) async {
    if (gate case final gate?) await gate.future;
    return super.replaceTargets(suggestion, from: from, to: to);
  }
}

class _GatedWorkoutRepository extends DriftWorkoutRepository {
  _GatedWorkoutRepository(super.db);

  Completer<void>? gate;

  @override
  Future<List<TargetSuggestion>> findTargetSuggestions(String workoutId) async {
    if (gate case final gate?) await gate.future;
    return super.findTargetSuggestions(workoutId);
  }
}

void main() {
  late AppDatabase db;
  late _GatedRoutineRepository routines;
  late _GatedWorkoutRepository workouts;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    routines = _GatedRoutineRepository(db);
    workouts = _GatedWorkoutRepository(db);
  });
  tearDown(() => db.close());

  Future<void> planExercise(
    String routineId,
    String name,
    List<TargetValues> sets, {
    String kind = exerciseKindReps,
  }) async {
    final exercise = await db.createExercise(name, kind: kind);
    final slot = await db.addExerciseToRoutine(
      routineId: routineId,
      exerciseId: exercise.syncId,
    );
    for (final set in sets) {
      await db.addPlannedSet(
        routineExerciseId: slot.syncId,
        targetReps: set.reps,
        targetWeightKg: set.weightKg,
        targetSeconds: set.seconds,
      );
    }
  }

  /// Finishes a workout of [routineId] with the results of [done] by exercise,
  /// in set order. An exercise it does not name stays unlogged.
  Future<String> finishWorkout(
    String routineId,
    Map<String, List<TargetValues>> done,
  ) async {
    final workoutId = (await db.startWorkout(routineId)).syncId;
    final workout = await db.loadFullWorkout(workoutId);
    for (final exercise in workout!.exercises) {
      final results = done[exercise.workoutExercise.exerciseName] ?? const [];
      for (final (index, result) in results.indexed) {
        await db.upsertSetCompletion(
          workoutId: workoutId,
          workoutSetId: exercise.sets[index].workoutSet.syncId,
          actualReps: result.reps,
          actualWeightKg: result.weightKg,
          actualSeconds: result.seconds,
        );
      }
    }
    await db.finishWorkout(workoutId);
    return workoutId;
  }

  const benchSets = [
    TargetValues(reps: 8, weightKg: 60),
    TargetValues(reps: 8, weightKg: 60),
  ];
  const flySets = [
    TargetValues(reps: 12, weightKg: 15),
    TargetValues(reps: 12, weightKg: 15),
  ];
  const flyDone = [
    TargetValues(reps: 15, weightKg: 15),
    TargetValues(reps: 12, weightKg: 15),
  ];

  /// Bench press done as planned, cable fly beyond it.
  Future<({String routineId, String workoutId})> seedTwoReached() async {
    final routine = await db.createRoutine('Push');
    await planExercise(routine.syncId, 'Bench Press', benchSets);
    await planExercise(routine.syncId, 'Cable Fly', flySets);
    final workoutId = await finishWorkout(routine.syncId, {
      'Bench Press': benchSets,
      'Cable Fly': flyDone,
    });
    return (routineId: routine.syncId, workoutId: workoutId);
  }

  Future<List<int?>> plannedReps(String routineId, int slot) async => [
    for (final set in (await db.loadFullRoutine(
      routineId,
    ))!.exercises[slot].plannedSets)
      set.targetReps,
  ];

  Future<void> pumpDetail(WidgetTester tester, String workoutId) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          routineRepositoryProvider.overrideWithValue(routines),
          workoutRepositoryProvider.overrideWithValue(workouts),
        ],
        child: MaterialApp(home: WorkoutDetailPage(workoutId: workoutId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Unmount and pump so drift's stream-close `Timer(Duration.zero)` fires
  /// before teardown, otherwise the test fails with "A Timer is still pending".
  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  /// The ✕ of the row at [row], counted over the rows that have one.
  Future<void> hideRow(WidgetTester tester, int row) async {
    await tester.tap(find.byTooltip('Hide').at(row));
    await tester.pumpAndSettle();
  }

  Future<void> typeWeight(WidgetTester tester, String kg) async {
    await tester.enterText(find.widgetWithText(TextField, 'Weight'), kg);
    await tester.pump();
  }

  Future<List<TargetValues>> plannedSets(String routineId, int slot) async => [
    for (final set in (await db.loadFullRoutine(
      routineId,
    ))!.exercises[slot].plannedSets)
      TargetValues(reps: set.targetReps, weightKg: set.targetWeightKg),
  ];

  const rowSets = [
    TargetValues(reps: 8, weightKg: 23),
    TargetValues(reps: 8, weightKg: 23),
    TargetValues(reps: 8, weightKg: 23),
  ];

  Future<({String routineId, String workoutId})> seedRowReached() async {
    final routine = await db.createRoutine('Pull');
    await planExercise(routine.syncId, 'Cable Row', rowSets);
    final workoutId = await finishWorkout(routine.syncId, {
      'Cable Row': rowSets,
    });
    return (routineId: routine.syncId, workoutId: workoutId);
  }

  testWidgets('a row per exercise, with what was planned and done', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);

    expect(
      find.text(
        'You reached your target on 2 exercises. Raise it for next time?',
      ),
      findsOneWidget,
    );
    expect(find.text('2 sets · 8 × 60 kg'), findsOneWidget);
    expect(find.text('+1 rep'), findsOneWidget);
    expect(find.text('2 sets · 12 × 15 kg'), findsOneWidget);
    expect(find.text('You did 15 × 15 kg, 12 × 15 kg'), findsOneWidget);
    expect(find.text('Use what you did'), findsOneWidget);
    expect(find.text('+2.5 kg'), findsNWidgets(2));

    await disposeTree(tester);
  });

  testWidgets('a hold is raised by seconds', (tester) async {
    final routine = await db.createRoutine('Core');
    const hold = [TargetValues(seconds: 45)];
    await planExercise(routine.syncId, 'Plank', hold, kind: exerciseKindTime);
    final workoutId = await finishWorkout(routine.syncId, {'Plank': hold});
    await pumpDetail(tester, workoutId);

    expect(
      find.text(
        'You reached your target on 1 exercise. Raise it for next time?',
      ),
      findsOneWidget,
    );
    await tapText(tester, '+5 s');

    expect(find.text('Now 1 set · 50s'), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('a raise changes one exercise, and Undo takes it back', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);

    await tapText(tester, 'Use what you did');

    expect(find.text('Now 15 × 15 kg, 12 × 15 kg'), findsOneWidget);
    expect(find.text('+1 rep'), findsOneWidget);
    expect(await plannedReps(seeded.routineId, 0), [8, 8]);
    expect(await plannedReps(seeded.routineId, 1), [15, 12]);

    await tapText(tester, 'Undo');

    expect(find.text('Use what you did'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(await plannedReps(seeded.routineId, 1), [12, 12]);

    await disposeTree(tester);
  });

  testWidgets('Dismiss hides the card, also when the workout is opened again', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);

    await tapText(tester, 'Dismiss');
    expect(find.text('+1 rep'), findsNothing);
    await disposeTree(tester);

    await pumpDetail(tester, seeded.workoutId);
    expect(find.text('+1 rep'), findsNothing);
    expect(find.text('Dismiss'), findsNothing);
    expect(await plannedReps(seeded.routineId, 0), [8, 8]);

    await disposeTree(tester);
  });

  testWidgets('a raised row still has its Undo after scrolling away and back', (
    tester,
  ) async {
    final routine = await db.createRoutine('Push');
    await planExercise(routine.syncId, 'Bench Press', benchSets);
    await planExercise(
      routine.syncId,
      'Squat',
      List.filled(40, const TargetValues(reps: 5, weightKg: 100)),
    );
    final workoutId = await finishWorkout(routine.syncId, {
      'Bench Press': benchSets,
    });
    await pumpDetail(tester, workoutId);
    await tapText(tester, '+1 rep');

    final list = find.byType(ListView).first;
    await tester.drag(list, const Offset(0, -1800));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    await tester.drag(list, const Offset(0, 1800));
    await tester.pumpAndSettle();

    expect(find.text('Now 2 sets · 9 × 60 kg'), findsOneWidget);
    await tapText(tester, 'Undo');
    expect(await plannedReps(routine.syncId, 0), [8, 8]);

    await disposeTree(tester);
  });

  testWidgets('every button is off while a raise is written', (tester) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    const labels = [
      '+1 rep',
      '+2.5 kg',
      'Use what you did',
      'Edit',
      'Dismiss',
    ];
    Iterable<bool> enabled() => [
      for (final label in labels)
        for (final button in tester.widgetList<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        ))
          button.enabled,
      for (final button in tester.widgetList<IconButton>(
        find.widgetWithIcon(IconButton, Icons.close),
      ))
        button.onPressed != null,
    ];
    expect(enabled(), everyElement(isTrue));

    final gate = routines.gate = Completer<void>();
    await tapText(tester, '+1 rep');
    expect(enabled(), hasLength(9));
    expect(enabled(), everyElement(isFalse));

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Now 2 sets · 9 × 60 kg'), findsOneWidget);
    expect(enabled(), hasLength(5));
    expect(enabled(), everyElement(isTrue));

    await disposeTree(tester);
  });

  testWidgets('a row whose target changed meanwhile leaves, the others stay', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    await tapText(tester, 'Use what you did');
    final bench = (await db.loadFullRoutine(
      seeded.routineId,
    ))!.exercises.first.plannedSets.first;
    await db.updatePlannedSet(
      id: bench.syncId,
      targetReps: 10,
      targetWeightKg: 60,
    );

    await tapText(tester, '+1 rep');

    expect(find.text('+1 rep'), findsNothing);
    expect(find.text('Now 15 × 15 kg, 12 × 15 kg'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(await plannedReps(seeded.routineId, 0), [10, 8]);

    await disposeTree(tester);
  });

  testWidgets('editing the workout reads the rows again', (tester) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    await tapText(tester, 'Use what you did');
    final workout = (await db.loadFullWorkout(seeded.workoutId))!;

    await db.upsertSetCompletion(
      workoutId: seeded.workoutId,
      workoutSetId: workout.exercises.first.sets.first.workoutSet.syncId,
      actualReps: 7,
      actualWeightKg: 60,
    );
    await tester.pumpAndSettle();

    expect(find.text('+1 rep'), findsNothing);
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Dismiss'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('no raise while the rows are read again after an edit', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    final workout = (await db.loadFullWorkout(seeded.workoutId))!;

    final gate = workouts.gate = Completer<void>();
    await db.upsertSetCompletion(
      workoutId: seeded.workoutId,
      workoutSetId: workout.exercises.first.sets.first.workoutSet.syncId,
      actualReps: 7,
      actualWeightKg: 60,
    );
    await tester.pumpAndSettle();
    await tapText(tester, '+1 rep');
    expect(await plannedReps(seeded.routineId, 0), [8, 8]);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('+1 rep'), findsNothing);
    await tapText(tester, 'Use what you did');
    expect(await plannedReps(seeded.routineId, 1), [15, 12]);

    await disposeTree(tester);
  });

  testWidgets('a raise that cannot be saved says so and stays on offer', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);

    final gate = routines.gate = Completer<void>();
    await tapText(tester, '+1 rep');
    gate.completeError('refused');
    await tester.pumpAndSettle();
    expect(find.text('Error: refused'), findsOneWidget);

    routines.gate = null;
    await tapText(tester, '+1 rep');
    expect(find.text('Now 2 sets · 9 × 60 kg'), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('a workout edited during a raise shows no raised target as open', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    final workout = (await db.loadFullWorkout(seeded.workoutId))!.workout;

    final gate = routines.gate = Completer<void>();
    await tapText(tester, '+1 rep');
    await db.updateWorkoutTimes(
      workoutId: seeded.workoutId,
      startedAt: workout.startedAt,
      endedAt: workout.endedAt!.add(const Duration(minutes: 1)),
    );
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('+1 rep'), findsNothing);
    expect(find.text('Use what you did'), findsOneWidget);
    expect(await plannedReps(seeded.routineId, 0), [9, 9]);

    await disposeTree(tester);
  });

  testWidgets('a target typed in Edit is saved, and Undo takes it back', (
    tester,
  ) async {
    final seeded = await seedRowReached();
    await pumpDetail(tester, seeded.workoutId);

    await tapText(tester, 'Edit');
    await typeWeight(tester, '26');
    await tapText(tester, 'Save');

    expect(find.text('Now 3 sets · 8 × 26 kg'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(
      await plannedSets(seeded.routineId, 0),
      List.filled(3, const TargetValues(reps: 8, weightKg: 26)),
    );

    await tapText(tester, 'Undo');

    expect(find.text('Edit'), findsOneWidget);
    expect(await plannedSets(seeded.routineId, 0), rowSets);

    await disposeTree(tester);
  });

  testWidgets('Edit saved without a change writes nothing', (tester) async {
    final seeded = await seedRowReached();
    await pumpDetail(tester, seeded.workoutId);
    final version = (await db.loadFullRoutine(
      seeded.routineId,
    ))!.routine.version;

    await tapText(tester, 'Edit');
    await tapText(tester, 'Save');

    expect(find.text('Undo'), findsNothing);
    expect(
      (await db.loadFullRoutine(seeded.routineId))!.routine.version,
      version,
    );

    await disposeTree(tester);
  });

  testWidgets('a routine changed while Edit is open is left alone', (
    tester,
  ) async {
    final seeded = await seedRowReached();
    await pumpDetail(tester, seeded.workoutId);
    await tapText(tester, 'Edit');
    final first = (await db.loadFullRoutine(
      seeded.routineId,
    ))!.exercises.first.plannedSets.first;
    await db.updatePlannedSet(
      id: first.syncId,
      targetReps: 10,
      targetWeightKg: 23,
    );

    await typeWeight(tester, '26');
    await tapText(tester, 'Save');

    expect(find.text('Edit'), findsNothing);
    expect(find.text('3 sets · 8 × 23 kg'), findsNothing);
    expect(await plannedSets(seeded.routineId, 0), const [
      TargetValues(reps: 10, weightKg: 23),
      TargetValues(reps: 8, weightKg: 23),
      TargetValues(reps: 8, weightKg: 23),
    ]);

    await disposeTree(tester);
  });

  testWidgets('a workout edited while Edit is open offers no old target', (
    tester,
  ) async {
    final seeded = await seedRowReached();
    await pumpDetail(tester, seeded.workoutId);
    final workout = (await db.loadFullWorkout(seeded.workoutId))!.workout;
    await tapText(tester, 'Edit');
    await db.updateWorkoutTimes(
      workoutId: seeded.workoutId,
      startedAt: workout.startedAt,
      endedAt: workout.endedAt!.add(const Duration(minutes: 1)),
    );
    await tester.pumpAndSettle();

    await typeWeight(tester, '26');
    await tapText(tester, 'Save');

    expect(find.text('+1 rep'), findsNothing);
    expect(
      await plannedSets(seeded.routineId, 0),
      List.filled(3, const TargetValues(reps: 8, weightKg: 26)),
    );

    await disposeTree(tester);
  });

  testWidgets('a row raised by one rep says Now, has no ✕, and undoes', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    expect(find.byTooltip('Hide'), findsNWidgets(2));

    await tapText(tester, '+1 rep');

    expect(find.text('Now 2 sets · 9 × 60 kg'), findsOneWidget);
    expect(find.byTooltip('Hide'), findsOneWidget);

    await tapText(tester, 'Undo');

    expect(find.byTooltip('Hide'), findsNWidgets(2));
    expect(await plannedReps(seeded.routineId, 0), [8, 8]);

    await disposeTree(tester);
  });

  testWidgets('a hidden row leaves a line whose Undo brings it back', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);

    await hideRow(tester, 0);

    expect(find.text('Bench Press hidden'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('+1 rep'), findsNothing);
    expect(
      find.text(
        'You reached your target on 2 exercises. Raise it for next time?',
      ),
      findsOneWidget,
    );
    expect(await plannedReps(seeded.routineId, 0), [8, 8]);

    await tapText(tester, 'Undo');

    expect(find.text('Bench Press hidden'), findsNothing);
    expect(find.text('+1 rep'), findsOneWidget);
    await disposeTree(tester);

    await pumpDetail(tester, seeded.workoutId);
    expect(find.text('+1 rep'), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('a hidden row is gone when the workout is opened again', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    await hideRow(tester, 0);
    await disposeTree(tester);

    await pumpDetail(tester, seeded.workoutId);

    expect(
      find.text(
        'You reached your target on 1 exercise. Raise it for next time?',
      ),
      findsOneWidget,
    );
    expect(find.text('Bench Press hidden'), findsNothing);
    expect(find.text('+1 rep'), findsNothing);
    expect(find.text('Use what you did'), findsOneWidget);

    await hideRow(tester, 0);
    await disposeTree(tester);

    await pumpDetail(tester, seeded.workoutId);
    expect(find.textContaining('You reached your target'), findsNothing);
    expect(find.text('Dismiss'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('the line of a hidden row outlives an edit of the workout', (
    tester,
  ) async {
    final seeded = await seedTwoReached();
    await pumpDetail(tester, seeded.workoutId);
    await hideRow(tester, 0);
    final workout = (await db.loadFullWorkout(seeded.workoutId))!.workout;

    await db.updateWorkoutTimes(
      workoutId: seeded.workoutId,
      startedAt: workout.startedAt,
      endedAt: workout.endedAt!.add(const Duration(minutes: 1)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bench Press hidden'), findsOneWidget);
    expect(find.text('+1 rep'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('hiding an exercise does not hide the one it is swapped for', (
    tester,
  ) async {
    final seeded = await seedRowReached();
    final slot = (await db.loadFullRoutine(seeded.routineId))!.exercises.first;
    final machineRow = await db.createExercise('Machine Row');
    final alternative = await db.addRoutineExerciseAlternative(
      routineExerciseId: slot.routineExercise.syncId,
      exerciseId: machineRow.syncId,
    );
    for (final set in rowSets) {
      await db.addAlternativePlannedSet(
        alternativeId: alternative.syncId,
        targetReps: set.reps,
        targetWeightKg: set.weightKg,
      );
    }
    await pumpDetail(tester, seeded.workoutId);
    await hideRow(tester, 0);
    expect(find.text('Cable Row hidden'), findsOneWidget);

    final workout = (await db.loadFullWorkout(seeded.workoutId))!;
    await db.changeWorkoutExercise(
      workoutExerciseId: workout.exercises.first.workoutExercise.syncId,
      exerciseId: machineRow.syncId,
    );
    await tester.pumpAndSettle();

    expect(find.text('Machine Row hidden'), findsNothing);
    expect(find.text('+1 rep'), findsOneWidget);

    await disposeTree(tester);
  });
}
