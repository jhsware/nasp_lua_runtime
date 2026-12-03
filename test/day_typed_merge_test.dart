import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// Day types (0.16.0, 0.17.0), rule 6: the participant's day of a moment,
/// which gives a round its `signals.day_type`.
///
/// The merge of two scheduling runs (rule 7 until 0.18.0) is gone: contract
/// 4 makes one run with `signals.days` (`scheduling_days_test.dart`,
/// `scheduling_v4_e2e_test.dart`).
///
/// The rule: wake 07:30 / sleep 23:00 on a workday, wake 09:00 / sleep 01:00
/// on a non-workday, with the default week (Saturday and Sunday are
/// non-workdays). The days: Wednesday 2026-12-02, Friday 2026-12-04,
/// Saturday 12-05, Sunday 12-06, Monday 12-07.
void main() {
  final schema = Schema.fromJson({
    'type': 'object',
    'fields': [
      _time('wake_time'),
      _time('sleep_time'),
      _time('wake_time_non_workday'),
      _time('sleep_time_non_workday'),
    ],
  });
  const rule = <String, Object?>{
    'wake_time': '07:30',
    'sleep_time': '23:00',
    'wake_time_non_workday': '09:00',
    'sleep_time_non_workday': '01:00',
  };
  final days = DayTypes();

  group('the day of a moment (rule 6)', () {
    DayType typeAt(DateTime t) =>
        dayTypeAt(t, days: days, rule: rule, schema: schema);
    DateTime dayOf(DateTime t) =>
        participantDayOf(t, days: days, rule: rule, schema: schema);

    test("Saturday 08:00 is a workday (still Friday's day)", () {
      expect(typeAt(_at(5, 8, 0)), DayType.workday);
      expect(dayOf(_at(5, 8, 0)), DateTime.utc(2026, 12, 4));
    });

    test('Saturday 09:00 is a non_workday', () {
      expect(typeAt(_at(5, 9, 0)), DayType.nonWorkday);
      expect(dayOf(_at(5, 9, 0)), DateTime.utc(2026, 12, 5));
    });

    test("Saturday 00:10 is a workday (Friday's late evening)", () {
      expect(typeAt(_at(5, 0, 10)), DayType.workday);
      expect(dayOf(_at(5, 0, 10)), DateTime.utc(2026, 12, 4));
    });

    test("Monday 00:40 is a non_workday (Sunday's day)", () {
      expect(typeAt(_at(7, 0, 40)), DayType.nonWorkday);
      expect(dayOf(_at(7, 0, 40)), DateTime.utc(2026, 12, 6));
    });

    test('Monday 07:30 is a workday', () {
      expect(typeAt(_at(7, 7, 30)), DayType.workday);
      expect(dayOf(_at(7, 7, 30)), DateTime.utc(2026, 12, 7));
    });

    test('Monday 07:29 is still Sunday', () {
      expect(typeAt(_at(7, 7, 29)), DayType.nonWorkday);
      expect(
        typeAt(DateTime.utc(2026, 12, 7, 7, 29, 59, 999)),
        DayType.nonWorkday,
      );
    });

    test('one step back only', () {
      // Sunday 08:59: Sunday's wake is 09:00, so the day is Saturday; the
      // rule of Saturday is not consulted again.
      expect(dayOf(_at(6, 8, 59)), DateTime.utc(2026, 12, 5));
    });

    test('the day is a date at 00:00 with isUtc true', () {
      final d = dayOf(DateTime.utc(2026, 12, 1, 0, 5)); // Tuesday 00:05
      expect(d, DateTime.utc(2026, 11, 30));
      expect(d.isUtc, isTrue);
      expect([d.hour, d.minute, d.second, d.millisecond], [0, 0, 0, 0]);
    });

    test('across a month and a year end', () {
      expect(
        dayOf(DateTime.utc(2027, 1, 1, 0, 30)),
        DateTime.utc(2026, 12, 31),
      );
    });

    test('an override moves the wake time of that date', () {
      final overridden = DayTypes(
        overrides: {'2026-12-02': DayType.nonWorkday}, // a Wednesday
      );
      // Wednesday 08:00: Wednesday is a non-workday (wake 09:00), so the
      // moment is Tuesday's, a workday.
      expect(
        dayTypeAt(_at(2, 8, 0), days: overridden, rule: rule, schema: schema),
        DayType.workday,
      );
      expect(
        dayTypeAt(_at(2, 9, 0), days: overridden, rule: rule, schema: schema),
        DayType.nonWorkday,
      );
    });

    test('without a schema the base wake_time applies every day', () {
      expect(
        dayTypeAt(_at(5, 8, 0), days: days, rule: rule, schema: null),
        DayType.nonWorkday,
      );
    });

    test('a rule without variants: the base wake_time applies every day', () {
      const plain = <String, Object?>{'wake_time': '07:30'};
      expect(hasDayTypedRule(plain, schema), isFalse);
      expect(
        participantDayOf(_at(5, 8, 0), days: days, rule: plain, schema: schema),
        DateTime.utc(2026, 12, 5),
      );
      expect(
        participantDayOf(_at(7, 7, 0), days: days, rule: plain, schema: schema),
        DateTime.utc(2026, 12, 6),
      );
    });

    test('a rule without wake_time uses the calendar date', () {
      const noWake = <String, Object?>{
        'sleep_time': '23:00',
        'sleep_time_non_workday': '01:00',
      };
      expect(
        participantDayOf(
          _at(5, 0, 10),
          days: days,
          rule: noWake,
          schema: schema,
        ),
        DateTime.utc(2026, 12, 5),
      );
      expect(
        participantDayOf(
          DateTime.utc(2026, 12, 4, 23, 59),
          days: days,
          rule: noWake,
          schema: schema,
        ),
        DateTime.utc(2026, 12, 4),
      );
    });

    test('a wake_time that is not HH:mm counts as 00:00', () {
      for (final wake in ['7:30', '24:00', '07:60', '07:30:00', '', 730]) {
        final r = <String, Object?>{'wake_time': wake};
        expect(
          participantDayOf(_at(5, 0, 10), days: days, rule: r, schema: schema),
          DateTime.utc(2026, 12, 5),
          reason: '$wake',
        );
      }
    });

    test('a moment of the phone, an instant converted with LocalTimeCodec', () {
      const zone = 'Europe/Stockholm';
      // 2026-12-05 00:10 local is 2026-12-04T23:10Z (UTC+1 in winter):
      // Friday's late evening, a workday.
      final friLate = LocalTimeCodec.toLocal(
        DateTime.utc(2026, 12, 4, 23, 10),
        zone,
      );
      expect(typeAt(friLate), DayType.workday);
      // 2026-12-05 09:30 local is 08:30Z: Saturday, a non-workday.
      final satMorning = LocalTimeCodec.toLocal(
        DateTime.utc(2026, 12, 5, 8, 30),
        zone,
      );
      expect(typeAt(satMorning), DayType.nonWorkday);
    });
  });
}

/// December 2026, day [day], at [hour]:[minute] wall-clock time.
DateTime _at(int day, int hour, int minute) =>
    DateTime.utc(2026, 12, day, hour, minute);

Map<String, Object?> _time(String name) => {
  'name': name,
  'type': {'type': 'string'},
  'required': false,
  'nullable': true,
  'format': 'time',
};
