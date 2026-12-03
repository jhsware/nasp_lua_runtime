/// Day types, rule 6 (runtime 0.16.0; docs/design/day-types.md §2): the
/// participant's day of a moment.
///
///  6. The day of a moment. A participant's day starts at its wake time:
///     the rule key `wake_time` as `HH:mm` (00:00 when absent or not
///     `HH:mm`). A local time `t` belongs to the calendar date of `t` when
///     its clock time is at or after the wake time of that date (from the
///     rule for that date's own type), else to the date before
///     ([participantDayOf], [dayTypeAt]). A host sends that day's type as
///     `signals.day_type` of a round (`question_selection`, `follow_up` and
///     the branch kinds), with the `settings.rule` of that type.
///
/// Rule 7 (the scheduling input lists the days of the horizon) is
/// `schedulingDays` in `scheduling_days.dart`. Until 0.18.0 this file also
/// held the merge of two scheduling runs (`mergeDayTyped`,
/// `mergeRegenerateAfter`); contract 4 makes one run, so they are gone. The
/// file keeps its name so that the history stays easy to follow.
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
