/// Day types (runtime 0.18.0; docs/design/day-types.md): the type of a
/// participant's day, `workday` or `non_workday`, and the settings a script
/// sees for each type. Both hosts call these functions, so the server's
/// simulation and the phone decide the same way.
///
/// The rules (numbered as in docs/design/day-types.md §2):
///
///  1. A participant's day has a day type: [DayType.workday] (`workday`) or
///     [DayType.nonWorkday] (`non_workday`).
///  2. Default: Saturday and Sunday are non-workdays and every other weekday
///     is a workday, in every zone ([defaultNonWorkdayWeekdays]).
///  3. The participant's week: a set of non-workday weekdays replaces the
///     default; an override of a single local date (`YYYY-MM-DD`) wins over
///     both ([DayTypes]).
///  4. Variant fields: in a settings schema, a field `<base>_non_workday` is
///     the non-workday variant of the field `<base>` when both have the same
///     type and format ([nonWorkdayVariants]). `wake_time` and `sleep_time`
///     have one even when the schema does not declare it
///     ([dayTypedSettingNames], [withDayTypeVariants]).
///  5. The rule a script sees: [ruleForDayType].
///
/// Rule 6 (the day of a moment) is in `day_typed_merge.dart`. Rule 7 (the
/// scheduling input lists every day of the horizon with its type and rule;
/// one run) is in `scheduling_days.dart`.
library;

import 'schema.dart';

/// The type of a participant's day (rule 1).
enum DayType {
  /// A workday: the base fields of the settings apply.
  workday('workday'),

  /// A non-workday: the `_non_workday` variant fields apply.
  nonWorkday('non_workday');

  const DayType(this.wire);

  /// The wire string: `workday` or `non_workday`. It is the value of
  /// `signals.day_type`.
  final String wire;

  /// The day type whose [wire] string is [value], or null for any other
  /// value (including null and a value that is not a string).
  static DayType? tryParse(Object? value) {
    for (final type in values) {
      if (type.wire == value) return type;
    }
    return null;
  }
}

/// The wire strings of the day types, in the order of [DayType.values]:
/// `workday`, `non_workday`. The enumeration of `signals.day_type`.
final List<String> dayTypeWireValues = List.unmodifiable([
  for (final type in DayType.values) type.wire,
]);

/// The suffix of a variant field (rule 4): `wake_time_non_workday` is the
/// non-workday variant of `wake_time`.
const String nonWorkdaySuffix = '_non_workday';

/// The non-workdays of a participant who has no weekly pattern, in every
/// zone (rule 2): Saturday and Sunday, as ISO weekdays (1 = Monday to
/// 7 = Sunday, the numbering of `DateTime.weekday` and of
/// `local_time(ts).weekday`).
const Set<int> defaultNonWorkdayWeekdays = {6, 7};

/// The day types of the calendar dates of one participant (rules 2 and 3):
/// the participant's non-workday weekdays and their [overrides].
class DayTypes {
  /// The day types of a participant whose non-workdays are the ISO weekdays
  /// [nonWorkdayWeekdays] (1 = Monday to 7 = Sunday), with the participant's
  /// [overrides] (local date `YYYY-MM-DD` to day type).
  ///
  /// A null [nonWorkdayWeekdays] means the participant has no weekly
  /// pattern: [defaultNonWorkdayWeekdays] (Saturday and Sunday) applies. An
  /// empty set is a weekly pattern too: every weekday is a workday. A value
  /// outside 1..7 is dropped.
  ///
  /// A key of [overrides] that is not a strict `YYYY-MM-DD` calendar date
  /// (four-digit year, two-digit month and day, a date that exists) is
  /// ignored, not an error: the hosts validate the overrides where they
  /// accept them.
  DayTypes({
    Set<int>? nonWorkdayWeekdays,
    Map<String, DayType> overrides = const {},
  }) : nonWorkdayWeekdays = nonWorkdayWeekdays == null
           ? defaultNonWorkdayWeekdays
           : Set.unmodifiable({
               for (final day in nonWorkdayWeekdays)
                 if (day >= 1 && day <= 7) day,
             }),
       overrides = Map.unmodifiable({
         for (final entry in overrides.entries)
           if (isDateKey(entry.key)) entry.key: entry.value,
       });

  /// The participant's non-workdays as ISO weekdays (1 = Monday to
  /// 7 = Sunday): their weekly pattern, or [defaultNonWorkdayWeekdays] when
  /// they have none. Empty when every weekday is a workday. Unmodifiable.
  final Set<int> nonWorkdayWeekdays;

  /// The valid overrides, keyed `YYYY-MM-DD`. Unmodifiable.
  final Map<String, DayType> overrides;

  /// The day type of the calendar date of [localDate].
  ///
  /// [localDate] is a wall-clock time as `LocalTimeCodec.toLocal` gives it
  /// (`isUtc` true, the fields are the local time); only its date fields
  /// (`year`, `month`, `day`, `weekday`) are read. An override of the date
  /// wins; otherwise a weekday in [nonWorkdayWeekdays] is
  /// [DayType.nonWorkday] and every other weekday is [DayType.workday].
  DayType of(DateTime localDate) {
    final override = overrides[keyOf(localDate)];
    if (override != null) return override;
    return nonWorkdayWeekdays.contains(localDate.weekday)
        ? DayType.nonWorkday
        : DayType.workday;
  }

  /// The non-workday weekdays of the wire value [value] (`non_workdays`): an
  /// unmodifiable set when [value] is a list of distinct whole numbers 1..7
  /// (a `num` with no fraction counts, so `6.0` is `6`). An empty list gives
  /// an empty set: every weekday is a workday.
  ///
  /// Null for anything else: not a list, an item that is not a number, a
  /// number with a fraction or outside 1..7, a duplicate. The hosts answer a
  /// null with their own error.
  static Set<int>? parseWeekdays(Object? value) {
    if (value is! List) return null;
    final out = <int>{};
    for (final item in value) {
      if (item is! num || !item.isFinite || item.truncate() != item) {
        return null;
      }
      final day = item.toInt();
      if (day < 1 || day > 7 || !out.add(day)) return null;
    }
    return Set.unmodifiable(out);
  }

  /// The override key of the date of [localDate]: `YYYY-MM-DD` of its date
  /// fields.
  static String keyOf(DateTime localDate) =>
      '${localDate.year.toString().padLeft(4, '0')}-'
      '${localDate.month.toString().padLeft(2, '0')}-'
      '${localDate.day.toString().padLeft(2, '0')}';

  /// True when [key] is a strict `YYYY-MM-DD` key of a date that exists.
  static bool isDateKey(String key) {
    final match = _dateKey.firstMatch(key);
    if (match == null) return false;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (month < 1 || month > 12 || day < 1) return false;
    final date = DateTime.utc(year, month, day);
    return date.month == month && date.day == day;
  }

  static final RegExp _dateKey = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
}

/// The settings that always have a non-workday variant (rule 4): a schema
/// that declares one of them as a top-level `string` field with
/// `format: time` gets the variant `<name>_non_workday` without declaring
/// it ([withDayTypeVariants]). The names are fixed: the start of a
/// participant's day is `wake_time` (rule 6, `participantDayOf`).
const List<String> dayTypedSettingNames = ['wake_time', 'sleep_time'];

/// The description of the automatic variant of each name of
/// [dayTypedSettingNames].
const Map<String, String> _automaticVariantDescriptions = {
  'wake_time': 'Wake time on non-workdays. Empty = same as workdays.',
  'sleep_time': 'Sleep time on non-workdays. Empty = same as workdays.',
};

/// [schema] with the automatic non-workday variants of
/// [dayTypedSettingNames] (rule 4). Null for null.
///
/// A top-level field named in [dayTypedSettingNames] qualifies when it is a
/// `string` with `format: time`. When it qualifies and [schema] has no
/// top-level field `<name>_non_workday` (of any type: a declared field
/// always wins), a field of that name is added directly after the base:
/// the base's type, `format: time`, `required: false`, `nullable: true`,
/// the base's [Field.constraint] and [Field.participantEditable], no
/// default, no `from_question`, and the description "Wake time on
/// non-workdays. Empty = same as workdays." (or "Sleep time on …").
///
/// Returns [schema] itself when nothing is added, else a new [Schema] with
/// the fields in order. [schema] is never changed.
Schema? withDayTypeVariants(Schema? schema) {
  if (schema == null) return null;
  final names = {for (final field in schema.fields) field.name};
  final variantAfter = Map<Field, Field>.identity();
  for (final name in dayTypedSettingNames) {
    final variantName = '$name$nonWorkdaySuffix';
    if (names.contains(variantName)) continue;
    final base = schema.fields.where((field) => field.name == name).firstOrNull;
    if (base == null ||
        base.type.type != SchemaType.string ||
        base.format != Field.formatTime) {
      continue;
    }
    variantAfter[base] = Field(
      variantName,
      base.type,
      required: false,
      nullable: true,
      constraint: base.constraint,
      description: _automaticVariantDescriptions[name],
      format: Field.formatTime,
      participantEditable: base.participantEditable,
    );
  }
  if (variantAfter.isEmpty) return schema;
  return Schema(
    List.unmodifiable([
      for (final field in schema.fields) ...[
        field,
        if (variantAfter[field] case final variant?) variant,
      ],
    ]),
  );
}

/// The non-workday variants of [schema] (rule 4), declared or automatic:
/// base field name to variant field name, in the order of the variant
/// fields in `withDayTypeVariants(schema)`. Empty for a null schema.
///
/// A top-level field `X_non_workday` is the variant of `X` only when `X` is
/// a top-level field with the same type kind ([TypeSpec.type]) and the same
/// [Field.format]. A `_non_workday` field without such a base is an
/// ordinary field and passes to the script as before. The automatic
/// variants of [dayTypedSettingNames] always match their base; a declared
/// `wake_time_non_workday` or `sleep_time_non_workday` that does not match
/// blocks the automatic one and is not a variant.
Map<String, String> nonWorkdayVariants(Schema? schema) {
  final full = withDayTypeVariants(schema);
  if (full == null) return const {};
  final byName = {for (final field in full.fields) field.name: field};
  final out = <String, String>{};
  for (final field in full.fields) {
    final name = field.name;
    if (!name.endsWith(nonWorkdaySuffix)) continue;
    final baseName = name.substring(0, name.length - nonWorkdaySuffix.length);
    final base = byName[baseName];
    if (baseName.isEmpty || base == null) continue;
    if (base.type.type != field.type.type || base.format != field.format) {
      continue;
    }
    out[baseName] = name;
  }
  return out;
}

/// The rule a script sees on a day of [type] (rule 5): a new map, a shallow
/// copy of [rule] without any variant key of [schema]. For
/// [DayType.nonWorkday] each base field takes the value of its variant when
/// [rule] has a non-null one; a null or absent variant means "the same as
/// the base".
///
/// The keys keep the order of [rule]; a variant key is left out, and a base
/// that [rule] lacks takes the place of its variant. Without a schema, or
/// with a schema without a variant (declared or automatic,
/// [nonWorkdayVariants]), the result equals [rule]. [rule] is never
/// changed.
Map<String, Object?> ruleForDayType(
  Map<String, Object?> rule,
  Schema? schema,
  DayType type,
) {
  final variants = nonWorkdayVariants(schema);
  if (variants.isEmpty) return Map<String, Object?>.of(rule);
  final baseOf = {for (final entry in variants.entries) entry.value: entry.key};
  final nonWorkday = type == DayType.nonWorkday;
  final out = <String, Object?>{};
  rule.forEach((key, value) {
    final base = baseOf[key];
    if (base != null) {
      // A variant key. On a non-workday it fills a base that the rule lacks.
      if (nonWorkday && value != null && !rule.containsKey(base)) {
        out[base] = value;
      }
      return;
    }
    final variant = variants[key];
    if (nonWorkday && variant != null && rule[variant] != null) {
      out[key] = rule[variant];
    } else {
      out[key] = value;
    }
  });
  return out;
}

/// True when the rules of the two day types differ (rule 5). The hosts
/// report it as `day_typed`; it no longer decides how a host runs the
/// scheduling part (contract 4 makes one run with `signals.days`, rule 7).
/// The two results of [ruleForDayType] are compared structurally: maps by
/// their entries (in any order), lists element by element, an `int` never
/// equal to a `double`.
bool hasDayTypedRule(Map<String, Object?> rule, Schema? schema) {
  if (nonWorkdayVariants(schema).isEmpty) return false;
  return !_jsonEquals(
    ruleForDayType(rule, schema, DayType.workday),
    ruleForDayType(rule, schema, DayType.nonWorkday),
  );
}

/// Structural equality of two JSON values: maps by their entries (in any
/// order), lists element by element; an `int` is never equal to a `double`,
/// because a script sees the difference (the marshaller keeps it).
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_jsonEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) {
    return (a is int) == (b is int) && a == b;
  }
  return a == b;
}
