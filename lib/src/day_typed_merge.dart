/// Day types, rules 6 and 7 (runtime 0.16.0; docs/design/day-types.md §2):
/// the participant's day of a moment, and what a host keeps from the two
/// scheduling runs of a day-typed rule.
///
///  6. The day of a moment. A participant's day starts at its wake time:
///     the rule key `wake_time` as `HH:mm` (00:00 when absent or not
///     `HH:mm`). A local time `t` belongs to the calendar date of `t` when
///     its clock time is at or after the wake time of that date (from the
///     rule for that date's own type), else to the date before
///     ([participantDayOf], [dayTypeAt]).
///  7. Day-typed scheduling. When [hasDayTypedRule] is false the host makes
///     one run, as before. Otherwise it makes two runs with the same input
///     and seed, differing only in `settings.rule` ([ruleForDayType]) and
///     `signals.day_type`. In the run of type P, a trigger at `t` belongs to
///     the calendar date of `t` when its clock time is at or after the wake
///     time of that run's rule, else to the date before; the host keeps it
///     only when that date has type P ([mergeDayTyped]). `regenerate_after`
///     is the earlier of the two ([mergeRegenerateAfter]). If either run
///     fails, the whole run fails.
///
/// A local time is a [DateTime] whose fields are the wall-clock time in the
/// zone of the run, as `LocalTimeCodec.toLocal` gives it (`isUtc` true). Only
/// its fields are read.
library;

import 'day_types.dart';
import 'schema.dart';

/// The date of the participant's day that the moment [local] belongs to
/// (rule 6): a [DateTime] at 00:00 with `isUtc` true.
///
/// Let D0 be the calendar date of [local] and W the wake time of
/// `ruleForDayType(rule, schema, days.of(D0))`. The day is D0 when the clock
/// time of [local] is at or after W, else the date before D0 (one step back
/// only). So 00:40 after a late evening belongs to the day before.
DateTime participantDayOf(
  DateTime local, {
  required DayTypes days,
  required Map<String, Object?> rule,
  required Schema? schema,
}) {
  final date = _dateOf(local);
  final wake = _wakeMicros(ruleForDayType(rule, schema, days.of(date)));
  return _clockMicros(local) >= wake ? date : _dayBefore(date);
}

/// The day type of the participant's day that the moment [local] belongs to
/// (rule 6): `days.of(participantDayOf(...))`. A host sends it as
/// `signals.day_type` of a round, with the `settings.rule` of that type.
DayType dayTypeAt(
  DateTime local, {
  required DayTypes days,
  required Map<String, Object?> rule,
  required Schema? schema,
}) => days.of(participantDayOf(local, days: days, rule: rule, schema: schema));

/// The triggers a host keeps from the two runs of a day-typed rule
/// (rule 7). [T] is the host's trigger type.
///
/// [workday] and [nonWorkday] are the triggers of the run with the rule of
/// that type; [localTimeOf] gives the wall-clock time of a trigger in the
/// zone of the run; [rule] is the full rule, with the variant keys.
///
/// Each run is read in its own day structure. For the run of type P, with WP
/// the wake time of `ruleForDayType(rule, schema, P)`, the day of a trigger
/// at `t` is the calendar date of `t` when its clock time is at or after WP,
/// else the date before; the trigger is kept when `days.of(thatDay)` is P.
/// This is not rule 6: under rule 6 a trigger of the workday run at Saturday
/// 08:00 (after the workday wake, before the non-workday wake) would count
/// as Friday's and leak into the plan.
///
/// The result is a new list ordered by the wall-clock time of the triggers;
/// equal times keep their order, the workday run first. The two lists are
/// not changed.
List<T> mergeDayTyped<T>({
  required List<T> workday,
  required List<T> nonWorkday,
  required DateTime Function(T) localTimeOf,
  required DayTypes days,
  required Map<String, Object?> rule,
  required Schema? schema,
}) {
  // `order` runs over both runs, the workday run first: the tie-break of
  // equal times (List.sort is not stable).
  final kept = <({int at, int order, T trigger})>[];
  void keep(List<T> run, DayType type) {
    final wake = _wakeMicros(ruleForDayType(rule, schema, type));
    for (final trigger in run) {
      final local = localTimeOf(trigger);
      final date = _dateOf(local);
      final day = _clockMicros(local) >= wake ? date : _dayBefore(date);
      if (days.of(day) == type) {
        kept.add((
          at: _wallMicros(local),
          order: kept.length,
          trigger: trigger,
        ));
      }
    }
  }

  keep(workday, DayType.workday);
  keep(nonWorkday, DayType.nonWorkday);
  kept.sort((a, b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.order.compareTo(b.order);
  });
  return [for (final k in kept) k.trigger];
}

/// The `regenerate_after` of the merged run (rule 7): the earlier of the two
/// when both are set, else the one that is set, else null. Equal values give
/// [workday].
DateTime? mergeRegenerateAfter(DateTime? workday, DateTime? nonWorkday) {
  if (workday == null) return nonWorkday;
  if (nonWorkday == null) return workday;
  return nonWorkday.isBefore(workday) ? nonWorkday : workday;
}

/// The wake time of [rule] in microseconds after midnight: the key
/// `wake_time` as strict `HH:mm` (two digits each, 00-23 and 00-59); 0
/// (00:00) when it is absent or not `HH:mm`.
int _wakeMicros(Map<String, Object?> rule) {
  final value = rule['wake_time'];
  if (value is! String) return 0;
  final match = _hhmm.firstMatch(value);
  if (match == null) return 0;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return 0;
  return (hour * 60 + minute) * Duration.microsecondsPerMinute;
}

final RegExp _hhmm = RegExp(r'^(\d{2}):(\d{2})$');

/// The calendar date of the fields of [local], at 00:00 with `isUtc` true.
DateTime _dateOf(DateTime local) =>
    DateTime.utc(local.year, local.month, local.day);

/// The date before [date] (a date at 00:00, `isUtc` true).
DateTime _dayBefore(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day - 1);

/// The clock time of the fields of [local], in microseconds after midnight.
int _clockMicros(DateTime local) =>
    ((local.hour * 60 + local.minute) * 60 + local.second) *
        Duration.microsecondsPerSecond +
    local.millisecond * Duration.microsecondsPerMillisecond +
    local.microsecond;

/// The fields of [local] as one number, for ordering wall-clock times.
int _wallMicros(DateTime local) => DateTime.utc(
  local.year,
  local.month,
  local.day,
  local.hour,
  local.minute,
  local.second,
  local.millisecond,
  local.microsecond,
).microsecondsSinceEpoch;
