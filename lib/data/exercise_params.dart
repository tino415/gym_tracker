import 'dart:convert';

/// One entry of an exercise's ordered parameter list. Weight is always in the
/// list, in the place the user ordered it; reps and time are not entries, they
/// stay the main value of a set.
///
/// An entry flagged [isDifficulty] decides which past sets "Last" compares
/// with: only sets logged at the same values of every flagged entry.
sealed class ParamEntry {
  const ParamEntry({required this.isDifficulty});

  final bool isDifficulty;

  ParamEntry withDifficulty(bool isDifficulty);
}

final class WeightEntry extends ParamEntry {
  const WeightEntry({super.isDifficulty = true});

  @override
  WeightEntry withDifficulty(bool isDifficulty) =>
      WeightEntry(isDifficulty: isDifficulty);

  @override
  bool operator ==(Object other) =>
      other is WeightEntry && other.isDifficulty == isDifficulty;

  @override
  int get hashCode => Object.hash('weight', isDifficulty);
}

enum ParamKind { number, choice }

/// One answer of a Choice parameter. Its [id] is what a set stores as the
/// parameter's value, so it is never reused: a removed option stays in the
/// definition, hidden from pickers, and history keeps its name.
final class ParamOption {
  const ParamOption({
    required this.id,
    required this.name,
    this.removed = false,
  });

  final int id;
  final String name;
  final bool removed;

  ParamOption renamed(String name) =>
      ParamOption(id: id, name: name, removed: removed);

  ParamOption get asRemoved => ParamOption(id: id, name: name, removed: true);

  @override
  bool operator ==(Object other) =>
      other is ParamOption &&
      other.id == id &&
      other.name == name &&
      other.removed == removed;

  @override
  int get hashCode => Object.hash(id, name, removed);
}

final class CustomParam extends ParamEntry {
  const CustomParam({
    required this.id,
    required this.name,
    super.isDifficulty = false,
    this.kind = ParamKind.number,
    this.options = const [],
  });

  final String id;
  final String name;
  final ParamKind kind;

  /// Every option ever defined, removed ones included; empty for a Number.
  final List<ParamOption> options;

  bool get isChoice => kind == ParamKind.choice;

  Iterable<ParamOption> get pickableOptions => options.where((o) => !o.removed);

  int get nextOptionId =>
      options.fold(0, (highest, o) => o.id > highest ? o.id : highest) + 1;

  ParamOption? optionWithId(double value) {
    for (final o in options) {
      if (o.id == value) return o;
    }
    return null;
  }

  /// A pickable option wins over a removed one of the same name.
  ParamOption? optionNamed(String name) =>
      pickableOptions.where((o) => o.name == name).firstOrNull ??
      options.where((o) => o.name == name).firstOrNull;

  /// A Choice prints its option's name, a Number the number itself.
  String format(double value) => isChoice
      ? optionWithId(value)?.name ?? formatParamValue(value)
      : formatParamValue(value);

  CustomParam renamed(String name) => copyWith(name: name);

  CustomParam copyWith({String? name, List<ParamOption>? options}) =>
      CustomParam(
        id: id,
        name: name ?? this.name,
        isDifficulty: isDifficulty,
        kind: kind,
        options: options ?? this.options,
      );

  @override
  CustomParam withDifficulty(bool isDifficulty) => CustomParam(
    id: id,
    name: name,
    isDifficulty: isDifficulty,
    kind: kind,
    options: options,
  );

  @override
  bool operator ==(Object other) =>
      other is CustomParam &&
      other.id == id &&
      other.name == name &&
      other.isDifficulty == isDifficulty &&
      other.kind == kind &&
      _sameOptions(other.options, options);

  @override
  int get hashCode =>
      Object.hash(id, name, isDifficulty, kind, Object.hashAll(options));
}

bool _sameOptions(List<ParamOption> a, List<ParamOption> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Values keyed by [CustomParam.id]. Weight is not in here: it keeps its own
/// column on every table that carries a target or an actual. A Choice value is
/// its option's [ParamOption.id].
typedef ParamValues = Map<String, double>;

const List<ParamEntry> defaultParamOrder = [WeightEntry()];

const _weightKey = 'builtin';
const _weightValue = 'weight';
const _difficultyKey = 'difficulty';
const _choiceKind = 'choice';

/// The single place an order is parsed: a list without Weight reads as having
/// it first, so `'[]'` (the column default) is `[weight]`.
List<ParamEntry> decodeParamOrder(String? json) {
  final decoded = json == null || json.isEmpty
      ? const []
      : jsonDecode(json) as List<dynamic>;
  final entries = <ParamEntry>[
    for (final raw in decoded.cast<Map<String, dynamic>>())
      if (raw[_weightKey] == _weightValue)
        WeightEntry(isDifficulty: raw[_difficultyKey] != false)
      else
        _decodeCustomParam(raw),
  ];
  if (entries.any((e) => e is WeightEntry)) return entries;
  return [const WeightEntry(), ...entries];
}

CustomParam _decodeCustomParam(Map<String, dynamic> raw) {
  final isChoice = raw['kind'] == _choiceKind;
  return CustomParam(
    id: raw['id'] as String,
    name: raw['name'] as String,
    isDifficulty: raw[_difficultyKey] == true,
    kind: isChoice ? ParamKind.choice : ParamKind.number,
    options: isChoice
        ? [
            for (final o
                in (raw['options'] as List? ?? const [])
                    .cast<Map<String, dynamic>>())
              ParamOption(
                id: (o['id'] as num).toInt(),
                name: o['name'] as String,
                removed: o['removed'] == true,
              ),
          ]
        : const [],
  );
}

String encodeParamOrder(List<ParamEntry> order) => jsonEncode([
  for (final entry in order)
    switch (entry) {
      WeightEntry(:final isDifficulty) => {
        _weightKey: _weightValue,
        if (!isDifficulty) _difficultyKey: false,
      },
      CustomParam() => _encodeCustomParam(entry),
    },
]);

Map<String, Object> _encodeCustomParam(CustomParam p) => {
  'id': p.id,
  'name': p.name,
  if (p.isDifficulty) _difficultyKey: true,
  if (p.isChoice) ...{
    'kind': _choiceKind,
    'options': [
      for (final o in p.options)
        {'id': o.id, 'name': o.name, if (o.removed) 'removed': true},
    ],
  },
};

List<Map<String, dynamic>> paramOrderToJson(List<ParamEntry> order) =>
    (jsonDecode(encodeParamOrder(order)) as List).cast<Map<String, dynamic>>();

List<ParamEntry> paramOrderFromJson(Object? json) =>
    decodeParamOrder(json == null ? null : jsonEncode(json));

ParamValues? decodeParamValues(String? json) {
  if (json == null || json.isEmpty) return null;
  final decoded = jsonDecode(json) as Map<String, dynamic>;
  if (decoded.isEmpty) return null;
  return {for (final e in decoded.entries) e.key: (e.value as num).toDouble()};
}

String? encodeParamValues(ParamValues? values) =>
    values == null || values.isEmpty ? null : jsonEncode(values);

ParamValues? paramValuesFromJson(Object? json) =>
    json == null ? null : decodeParamValues(jsonEncode(json));

extension ParamOrderReading on List<ParamEntry> {
  Iterable<CustomParam> get custom => whereType<CustomParam>();

  bool get hasCustom => any((e) => e is CustomParam);

  bool get weightIsDifficulty =>
      whereType<WeightEntry>().firstOrNull?.isDifficulty ?? true;

  /// What the watch face shows beside the main value.
  ParamEntry get onFace => first;

  /// The third page: every entry but the one on the face.
  List<ParamEntry> get onSwipePage => skip(1).toList();
}

/// A completed set of a past workout, as "Last" weighs it.
typedef PastSet<T> = ({
  int setIndex,
  double? weightKg,
  ParamValues? params,
  T completion,
});

/// The current values of an exercise's Difficulty parameters on one set. A
/// flagged parameter with no value on the set is left out, so a past set
/// matches when it carries the same value for every parameter kept here.
final class DifficultyValues {
  const DifficultyValues({this.weightKg, this.params = const {}});

  /// No parameter to match: every past set at the set number qualifies.
  static const none = DifficultyValues();

  factory DifficultyValues.of(
    List<ParamEntry> order, {
    required double? weightKg,
    required ParamValues? values,
  }) => DifficultyValues(
    weightKg: order.weightIsDifficulty && weightKg != null && weightKg != 0
        ? weightKg
        : null,
    params: {
      for (final p in order.custom)
        if (p.isDifficulty) p.id: ?values?[p.id],
    },
  );

  final double? weightKg;
  final ParamValues params;

  /// The past set "Last" shows: among [newestFirst], the first at
  /// [setIndex] whose values match, else the first match at any set number.
  T? lastOf<T>(Iterable<PastSet<T>> newestFirst, {required int setIndex}) {
    final matching = newestFirst
        .where((s) => matches(weightKg: s.weightKg, params: s.params))
        .toList();
    final atSetIndex = matching.where((s) => s.setIndex == setIndex);
    return (atSetIndex.firstOrNull ?? matching.firstOrNull)?.completion;
  }

  bool matches({required double? weightKg, required ParamValues? params}) =>
      (this.weightKg == null || _equalValues(this.weightKg!, weightKg)) &&
      this.params.entries.every((e) => _equalValues(e.value, params?[e.key]));

  @override
  bool operator ==(Object other) =>
      other is DifficultyValues &&
      other.weightKg == weightKg &&
      other.params.length == params.length &&
      params.entries.every((e) => other.params[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    weightKg,
    Object.hashAllUnordered(params.entries.map((e) => (e.key, e.value))),
  );

  @override
  String toString() => 'DifficultyValues(weightKg: $weightKg, params: $params)';
}

const _valueTolerance = 0.001;

bool _equalValues(double wanted, double? actual) =>
    actual != null && (wanted - actual).abs() < _valueTolerance;

/// Displays a parameter value without a trailing `.0`.
String formatParamValue(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : '$value';

/// The editor's step: 0.5 when the value carries a fraction, else 1.
double paramStep(double? value) =>
    value != null && value != value.roundToDouble() ? 0.5 : 1;

/// Values with entries of [kept] only, null when none is left.
ParamValues? keepOnly(ParamValues? values, Set<String> kept) {
  if (values == null) return null;
  final filtered = {
    for (final e in values.entries)
      if (kept.contains(e.key)) e.key: e.value,
  };
  return filtered.isEmpty ? null : filtered;
}

/// Values by parameter name, for readers that never see ids; a Choice reads
/// as its option's name. Null when none.
Map<String, Object>? namedParamValues(
  ParamValues? values,
  List<ParamEntry> order,
) {
  final named = <String, Object>{
    for (final p in order.custom)
      if (values?[p.id] case final value?)
        p.name: p.isChoice ? p.format(value) : value,
  };
  return named.isEmpty ? null : named;
}

String paramLabel(ParamValues? values, List<ParamEntry> order) => [
  for (final p in order.custom)
    if (values?[p.id] case final value?) '${p.name} ${p.format(value)}',
].join(' · ');
