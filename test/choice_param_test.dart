import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/database.dart';
import 'package:gym_tracker/data/providers.dart';
import 'package:gym_tracker/phone/history/workout_detail_page.dart';
import 'package:gym_tracker/phone/routines/set_editor_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _intensity = CustomParam(
  id: 'intensity',
  name: 'Intensity',
  kind: ParamKind.choice,
  options: [
    ParamOption(id: 1, name: 'Performance'),
    ParamOption(id: 2, name: 'Recovery'),
  ],
);

void main() {
  testWidgets("the set editor saves the picked option's id", (tester) async {
    final added = <SetValues>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SetEditorDialog(
            kind: exerciseKindTime,
            params: const [_intensity],
            onAdd: (v) async => added.add(v),
            onUpdate: (_, _) async {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('—'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recovery').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & add'));
    await tester.pumpAndSettle();

    expect(added.single.params, {'intensity': 2.0});
  });

  group('history', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    testWidgets("shows a removed option's name", (tester) async {
      final workoutId = await tester.runAsync(() async {
        final bike = await db.createExercise('Bike', kind: exerciseKindTime);
        await db.setExerciseParams(bike.syncId, [
          _intensity.copyWith(
            options: [
              _intensity.options.first,
              _intensity.options.last.asRemoved,
            ],
          ),
          const WeightEntry(),
        ]);
        final w = await db.createWorkout(
          startedAt: DateTime(2026, 11, 1, 18),
          endedAt: DateTime(2026, 11, 1, 19),
        );
        final we = await db.addWorkoutExercise(
          workoutId: w.syncId,
          exerciseId: bike.syncId,
        );
        final ws = await db.addWorkoutSet(
          workoutExerciseId: we.syncId,
          targetSeconds: 180,
        );
        await db.upsertSetCompletion(
          workoutId: w.syncId,
          workoutSetId: ws.syncId,
          actualSeconds: 183,
          actualParams: {'intensity': 2},
        );
        return w.syncId;
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: WorkoutDetailPage(workoutId: workoutId!)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Intensity Recovery'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
    });
  });
}
