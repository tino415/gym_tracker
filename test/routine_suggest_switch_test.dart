import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/database.dart';
import 'package:gym_tracker/data/providers.dart';
import 'package:gym_tracker/phone/routines/routine_edit_page.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {String? routineId}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(home: RoutineEditPage(routineId: routineId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  final suggestSwitch = find.widgetWithText(
    SwitchListTile,
    'Suggest new targets after a workout',
  );

  testWidgets('starts on and saves at once', (tester) async {
    final routine = await db.createRoutine('Push');
    Future<Routine> stored() async =>
        (await db.loadFullRoutine(routine.syncId))!.routine;
    await pump(tester, routineId: routine.syncId);
    expect(tester.widget<SwitchListTile>(suggestSwitch).value, isTrue);

    await tester.tap(suggestSwitch);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(suggestSwitch).value, isFalse);
    expect((await stored()).suggestsNewTargets, isFalse);
    expect((await stored()).version, routine.version + 1);

    await tester.tap(suggestSwitch);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(suggestSwitch).value, isTrue);
    expect((await stored()).suggestsNewTargets, isTrue);

    await disposeTree(tester);
  });

  testWidgets('is hidden while reordering', (tester) async {
    final routine = await db.createRoutine('Push');
    await pump(tester, routineId: routine.syncId);
    expect(suggestSwitch, findsOneWidget);

    await tester.tap(find.byIcon(Icons.swap_vert));
    await tester.pumpAndSettle();

    expect(suggestSwitch, findsNothing);

    await disposeTree(tester);
  });

  testWidgets('a draft has none', (tester) async {
    await pump(tester);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);

    await disposeTree(tester);
  });
}
