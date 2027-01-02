import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_kind.dart';
import 'package:gym_tracker/data/target_suggestion.dart';
import 'package:gym_tracker/l10n/l10n.dart';
import 'package:gym_tracker/phone/history/next_target_dialog.dart';

void main() {
  Map<String, TargetValues>? saved;

  setUp(() => saved = null);

  Future<void> openDialog(
    WidgetTester tester,
    List<TargetValues> sets, {
    String kind = exerciseKindReps,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await showNextTargetDialog(
              context,
              exerciseName: 'Lat Pulldown',
              kind: kind,
              current: {
                for (final (index, set) in sets.indexed) 'set-$index': set,
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String label, [int line = 0]) =>
      find.widgetWithText(TextField, label).at(line);

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  bool canSave(WidgetTester tester) => tester
      .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
      .enabled;

  testWidgets('sets that share a target are typed once', (tester) async {
    await openDialog(
      tester,
      List.filled(3, const TargetValues(reps: 8, weightKg: 23)),
    );
    expect(find.text('Target for next time'), findsOneWidget);
    expect(find.text('Lat Pulldown'), findsOneWidget);
    expect(find.text('All 3 sets'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));

    await type(tester, field('Weight'), '26');
    await save(tester);

    const typed = TargetValues(reps: 8, weightKg: 26);
    expect(saved, {'set-0': typed, 'set-1': typed, 'set-2': typed});
  });

  testWidgets('sets that differ are typed one by one', (tester) async {
    await openDialog(tester, const [
      TargetValues(reps: 10, weightKg: 45),
      TargetValues(reps: 10, weightKg: 50),
    ]);
    expect(find.text('Set 1'), findsOneWidget);
    expect(find.text('Set 2'), findsOneWidget);

    await type(tester, field('Weight'), '47.5');
    await type(tester, field('Reps', 1), '6');
    await save(tester);

    expect(saved, {
      'set-0': const TargetValues(reps: 10, weightKg: 47.5),
      'set-1': const TargetValues(reps: 6, weightKg: 50),
    });
  });

  testWidgets('a single set is not called all sets', (tester) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 23)]);

    expect(find.text('Set 1'), findsOneWidget);
    expect(find.text('All 1 sets'), findsNothing);
  });

  testWidgets('a weight is read with a comma and kept to one decimal', (
    tester,
  ) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 20)]);

    await type(tester, field('Weight'), '22,25');
    await save(tester);

    expect(saved, {'set-0': const TargetValues(reps: 8, weightKg: 22.3)});
  });

  testWidgets('a weight nobody typed over keeps its decimals', (tester) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 22.25)]);

    await type(tester, field('Reps'), '9');
    await save(tester);

    expect(saved, {'set-0': const TargetValues(reps: 9, weightKg: 22.25)});
  });

  testWidgets('a time exercise is typed in seconds', (tester) async {
    await openDialog(tester, const [
      TargetValues(seconds: 45, weightKg: 10),
    ], kind: exerciseKindTime);
    expect(find.text('Reps'), findsNothing);

    await type(tester, field('Seconds'), '60');
    await save(tester);

    expect(saved, {'set-0': const TargetValues(seconds: 60, weightKg: 10)});
  });

  testWidgets('a set planned without a weight gets no weight', (tester) async {
    await openDialog(tester, const [
      TargetValues(reps: 15),
      TargetValues(reps: 8, weightKg: 40),
    ]);
    expect(find.text('Reps'), findsNWidgets(2));
    expect(find.text('Weight'), findsOneWidget);

    await type(tester, field('Reps'), '20');
    await save(tester);

    expect(saved, {
      'set-0': const TargetValues(reps: 20),
      'set-1': const TargetValues(reps: 8, weightKg: 40),
    });
  });

  testWidgets('Save is off until every number can be a target', (tester) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 23)]);
    expect(canSave(tester), isTrue);

    for (final reps in ['', '0', '-1', '8.5', 'x']) {
      await type(tester, field('Reps'), reps);
      expect(canSave(tester), isFalse, reason: 'reps "$reps"');
    }
    await type(tester, field('Reps'), '8');
    for (final weight in ['', '-1', 'x', 'Infinity']) {
      await type(tester, field('Weight'), weight);
      expect(canSave(tester), isFalse, reason: 'weight "$weight"');
    }
    await type(tester, field('Weight'), '0');
    expect(canSave(tester), isTrue);
  });

  testWidgets('parameters are kept, set by set', (tester) async {
    await openDialog(tester, const [
      TargetValues(reps: 8, weightKg: 23, params: {'band': 1}),
      TargetValues(reps: 8, weightKg: 23, params: {'band': 2}),
    ]);

    await type(tester, field('Reps'), '9');
    await save(tester);

    expect(saved, {
      'set-0': const TargetValues(reps: 9, weightKg: 23, params: {'band': 1}),
      'set-1': const TargetValues(reps: 9, weightKg: 23, params: {'band': 2}),
    });
  });

  testWidgets('Cancel gives nothing back', (tester) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 23)]);

    await type(tester, field('Reps'), '9');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Target for next time'), findsNothing);
    expect(saved, isNull);
  });

  testWidgets('the done key saves a valid target and no other', (tester) async {
    await openDialog(tester, const [TargetValues(reps: 8, weightKg: 23)]);

    await type(tester, field('Weight'), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Target for next time'), findsOneWidget);

    await type(tester, field('Weight'), '26');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(saved, {'set-0': const TargetValues(reps: 8, weightKg: 26)});
  });

  testWidgets('many sets in Slovak fit a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openDialog(tester, [
      for (var i = 0; i < 12; i++) TargetValues(reps: 8, weightKg: 102.5 + i),
    ], locale: const Locale('sk'));

    expect(tester.takeException(), isNull);
    expect(find.text('Séria 1'), findsOneWidget);
    expect(find.text('102,5'), findsOneWidget);
  });
}
