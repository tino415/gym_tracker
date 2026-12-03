import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/data/exercise_params.dart';

void main() {
  group('Difficulty flag', () {
    test('round-trips weight off and a custom parameter on', () {
      const order = [
        CustomParam(id: 'level', name: 'Level', isDifficulty: true),
        WeightEntry(isDifficulty: false),
      ];

      expect(decodeParamOrder(encodeParamOrder(order)), order);
    });

    test('weight on and a custom parameter off add no key', () {
      expect(
        encodeParamOrder(const [
          WeightEntry(),
          CustomParam(id: 'level', name: 'Level'),
        ]),
        '[{"builtin":"weight"},{"id":"level","name":"Level"}]',
      );
    });

    test("'[]' decodes to weight, on", () {
      expect(decodeParamOrder('[]'), [const WeightEntry(isDifficulty: true)]);
    });

    test('pre-change JSON decodes with weight on and custom parameters off', () {
      final order = decodeParamOrder(
        '[{"id":"level","name":"Level"},{"builtin":"weight"}]',
      );

      expect(order, [
        const CustomParam(id: 'level', name: 'Level', isDifficulty: false),
        const WeightEntry(isDifficulty: true),
      ]);
    });
  });

  group('Choice parameter', () {
    const intensity = CustomParam(
      id: 'intensity',
      name: 'Intensity',
      kind: ParamKind.choice,
      options: [
        ParamOption(id: 1, name: 'Performance'),
        ParamOption(id: 2, name: 'Recovery', removed: true),
        ParamOption(id: 3, name: 'Easy'),
      ],
    );

    test('round-trips kind, options and a removed option', () {
      final decoded = decodeParamOrder(encodeParamOrder([intensity]));

      expect(decoded.custom.single, intensity);
      expect(decoded.custom.single.pickableOptions.map((o) => o.name), [
        'Performance',
        'Easy',
      ]);
    });

    test('pre-change JSON decodes as Number', () {
      final param = decodeParamOrder('[{"id":"level","name":"Level"}]')
          .custom
          .single;

      expect(param.kind, ParamKind.number);
      expect(param.options, isEmpty);
    });

    test("a value prints its option's name, a removed option's too", () {
      expect(paramLabel({'intensity': 2}, [intensity]), 'Intensity Recovery');
      expect(namedParamValues({'intensity': 1}, [intensity]), {
        'Intensity': 'Performance',
      });
    });

    test('a new option never reuses a removed id', () {
      expect(intensity.nextOptionId, 4);
    });
  });

  group('DifficultyValues.of', () {
    test('leaves out a flagged parameter with no value on the set', () {
      const order = [
        WeightEntry(),
        CustomParam(id: 'level', name: 'Level', isDifficulty: true),
        CustomParam(id: 'seat', name: 'Seat'),
      ];

      expect(
        DifficultyValues.of(order, weightKg: 0, values: {'seat': 3}),
        DifficultyValues.none,
      );
      expect(
        DifficultyValues.of(order, weightKg: 80, values: {'level': 2, 'seat': 3}),
        const DifficultyValues(weightKg: 80, params: {'level': 2}),
      );
    });

    test('compares values within 0.001', () {
      const wanted = DifficultyValues(weightKg: 80, params: {'level': 2.5});

      expect(wanted.matches(weightKg: 80.0004, params: {'level': 2.5}), isTrue);
      expect(wanted.matches(weightKg: 80.01, params: {'level': 2.5}), isFalse);
      expect(wanted.matches(weightKg: 80, params: null), isFalse);
    });
  });
}
