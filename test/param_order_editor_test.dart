import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_params.dart';
import 'package:gym_tracker/phone/exercises/param_order_editor.dart';

void main() {
  Future<List<List<ParamEntry>>> pumpEditor(
    WidgetTester tester,
    List<ParamEntry> order,
  ) async {
    final changes = <List<ParamEntry>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ParamOrderEditor(order: order, onChanged: changes.add),
          ),
        ),
      ),
    );
    return changes;
  }

  Finder switchOfRow(String title) => find.descendant(
    of: find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
    matching: find.byType(Switch),
  );

  testWidgets('toggling Difficulty calls onChanged with the flag flipped', (
    tester,
  ) async {
    const order = [WeightEntry(), CustomParam(id: 'level', name: 'Level')];
    final changes = await pumpEditor(tester, order);

    await tester.tap(switchOfRow('Weight'));
    await tester.tap(switchOfRow('Level'));

    expect(changes, [
      const [
        WeightEntry(isDifficulty: false),
        CustomParam(id: 'level', name: 'Level'),
      ],
      const [
        WeightEntry(),
        CustomParam(id: 'level', name: 'Level', isDifficulty: true),
      ],
    ]);
  });

  testWidgets('a Choice row lists its options; the hint explains Last', (
    tester,
  ) async {
    await pumpEditor(tester, const [
      CustomParam(
        id: 'intensity',
        name: 'Intensity',
        isDifficulty: true,
        kind: ParamKind.choice,
        options: [
          ParamOption(id: 1, name: 'Performance'),
          ParamOption(id: 2, name: 'Recovery'),
          ParamOption(id: 3, name: 'Old', removed: true),
        ],
      ),
      WeightEntry(),
    ]);

    expect(
      find.text('Choice: Performance, Recovery · On the watch face'),
      findsOneWidget,
    );
    expect(
      find.text(
        '"Last" shows what you did at the same values of the Difficulty '
        'parameters.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('adding a Choice parameter saves its options with fresh ids', (
    tester,
  ) async {
    final changes = await pumpEditor(tester, const [WeightEntry()]);

    await tester.tap(find.text('Add parameter'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Parameter name'),
      'Intensity',
    );
    await tester.tap(find.text('Choice'));
    await tester.pumpAndSettle();
    for (final name in ['Performance', 'Recovery']) {
      await tester.tap(find.text('Add option'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Option').last, name);
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = changes.single.last as CustomParam;
    expect(added.name, 'Intensity');
    expect(added.kind, ParamKind.choice);
    expect(added.isDifficulty, isFalse);
    expect(added.options, const [
      ParamOption(id: 1, name: 'Performance'),
      ParamOption(id: 2, name: 'Recovery'),
    ]);
  });

  testWidgets('removing a stored option keeps it in the definition, removed', (
    tester,
  ) async {
    const intensity = CustomParam(
      id: 'intensity',
      name: 'Intensity',
      kind: ParamKind.choice,
      options: [
        ParamOption(id: 1, name: 'Performance'),
        ParamOption(id: 2, name: 'Recovery'),
      ],
    );
    final changes = await pumpEditor(tester, const [intensity, WeightEntry()]);

    await tester.tap(find.text('Intensity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove option').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(changes.single.first, isA<CustomParam>());
    expect((changes.single.first as CustomParam).options, const [
      ParamOption(id: 1, name: 'Performance'),
      ParamOption(id: 2, name: 'Recovery', removed: true),
    ]);
  });
}
