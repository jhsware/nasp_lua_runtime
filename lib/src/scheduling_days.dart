/// The per-day list of the `scheduling` input (runtime 0.18.0, contract 4;
/// docs/design/day-types.md rule 7): `signals.days`, one entry per local date
/// of the planning horizon with the participant's day type and the rule of
/// that day. Both hosts build the list with [schedulingDays], so the phone and
/// the server's simulation send the same input.
library;

import 'day_types.dart';
import 'schema.dart';

/// The `signals.days` of a `scheduling` input (rule 7): one entry per local
/// date, ascending, from the day before the date of [nowLocal] through the
/// date of [nowLocal] plus [horizonDays]. That is `horizonDays + 2` entries.
///
/// Yesterday is in the list because a participant's day that started
/// yesterday can still be running after midnight, when the sleep time is
/// after midnight.
///
/// [nowLocal] is the `now` of the run as a local wall-clock time, as
/// `LocalTimeCodec.toLocal` gives it (`isUtc` true, the fields are the local
/// time). Only its date fields are read. [horizonDays] is `study.horizon_days`
/// (0 or more). [days] gives each date its type (an override, else the
/// participant's week, else Saturday and Sunday). [rule] is the full settings
/// rule, variant keys included, and [schema] is the bundle's settings schema.
///
/// Each entry is a new map with the keys in this fixed order, so that both
/// hosts serialise it identically:
///
///  - `date`: the date as `YYYY-MM-DD` ([DayTypes.keyOf]).
///  - `midnight`: 00:00 of the date as a local timestamp, in the form the
///    hosts use for every timestamp of an input: the ISO-8601 string with
///    `Z` whose fields are the wall-clock time (`2026-12-05T00:00:00.000Z`).
///    It reaches the script as local epoch seconds, so
///    `at_clock(day.midnight, day.rule.wake_time)` is the wake time of the
///    day.
///  - `day_type`: the wire value of `days.of(date)` (`workday` or
///    `non_workday`).
///  - `rule`: `ruleForDayType(rule, schema, days.of(date))`: the rule of that
///    day, with every variant resolved and no variant key.
///
/// The dates are calendar arithmetic on the date of [nowLocal], so a DST
/// change in the zone of the run does not move them. [rule] is never
/// changed. Throws [ArgumentError] when [horizonDays] is negative.
List<Map<String, Object?>> schedulingDays({
  required DateTime nowLocal,
  required int horizonDays,
  required DayTypes days,
  required Map<String, Object?> rule,
  required Schema? schema,
}) {
  if (horizonDays < 0) {
    throw ArgumentError.value(horizonDays, 'horizonDays', 'must be >= 0');
  }
  return <Map<String, Object?>>[
    for (var offset = -1; offset <= horizonDays; offset++)
      _entry(
        DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day + offset),
        days,
        rule,
        schema,
      ),
  ];
}

/// The entry of the local date [date] (00:00, `isUtc` true).
Map<String, Object?> _entry(
  DateTime date,
  DayTypes days,
  Map<String, Object?> rule,
  Schema? schema,
) {
  final type = days.of(date);
  return <String, Object?>{
    'date': DayTypes.keyOf(date),
    'midnight': date.toIso8601String(),
    'day_type': type.wire,
    'rule': ruleForDayType(rule, schema, type),
  };
}
