import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/sync/workout_bridge.dart';
import 'package:gym_tracker/watch/active_countdown_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const store = ActiveCountdownStore();
  final hold = ActiveCountdown(
    workoutId: 'w1',
    kind: kTimerKindTime,
    setId: 's1',
    end: DateTime.fromMillisecondsSinceEpoch(1798628400123),
    raisedTarget: 35,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a saved countdown comes back whole', () async {
    await store.save(hold);

    final read = (await store.readFor('w1'))!;
    expect(read.workoutId, 'w1');
    expect(read.kind, kTimerKindTime);
    expect(read.setId, 's1');
    expect(read.end, hold.end);
    expect(read.raisedTarget, 35);
  });

  test("another workout's countdown reads as none", () async {
    await store.save(hold);

    expect(await store.readFor('w2'), isNull);
  });

  test('a cleared countdown reads as none', () async {
    await store.save(hold);
    await store.clear();

    expect(await store.readFor('w1'), isNull);
  });

  test('a broken record reads as none', () async {
    for (final broken in ['not json', '[]', '{"workoutId":"w1"}']) {
      SharedPreferences.setMockInitialValues({
        ActiveCountdownStore.prefsKey: broken,
      });

      expect(await store.readFor('w1'), isNull, reason: broken);
    }
  });
}
