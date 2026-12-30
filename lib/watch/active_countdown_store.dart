import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ActiveCountdown {
  const ActiveCountdown({
    required this.workoutId,
    required this.kind,
    required this.setId,
    required this.end,
    this.raisedTarget,
  });

  final String workoutId;

  /// `kTimerKindRest` or `kTimerKindTime`.
  final String kind;

  /// The timed set, or the set that follows the rest.
  final String setId;
  final DateTime end;

  /// The timed set's target in seconds, when it was changed on the run page.
  final int? raisedTarget;

  Map<String, Object?> toJson() => {
    'workoutId': workoutId,
    'kind': kind,
    'setId': setId,
    'endMs': end.millisecondsSinceEpoch,
    'raisedTarget': raisedTarget,
  };

  factory ActiveCountdown.fromJson(Map<String, Object?> json) =>
      ActiveCountdown(
        workoutId: json['workoutId'] as String,
        kind: json['kind'] as String,
        setId: json['setId'] as String,
        end: DateTime.fromMillisecondsSinceEpoch(json['endMs'] as int),
        raisedTarget: json['raisedTarget'] as int?,
      );
}

/// The one countdown running on this watch, kept so that Resume can bring it
/// back after the run page or the whole app went away.
class ActiveCountdownStore {
  const ActiveCountdownStore();

  static const prefsKey = 'active_countdown';

  Future<ActiveCountdown?> readFor(String workoutId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (raw == null) return null;
      final countdown = ActiveCountdown.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      return countdown.workoutId == workoutId ? countdown : null;
    } catch (e, st) {
      debugPrint('active countdown read failed: $e\n$st');
      return null;
    }
  }

  Future<void> save(ActiveCountdown countdown) => _write(
    (prefs) => prefs.setString(prefsKey, jsonEncode(countdown.toJson())),
  );

  Future<void> clear() => _write((prefs) => prefs.remove(prefsKey));

  Future<void> _write(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (e, st) {
      debugPrint('active countdown write failed: $e\n$st');
    }
  }
}
