import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// Day types (0.16.0), rules 6 and 7: the participant's day of a moment and
/// what a host keeps from the two scheduling runs of a day-typed rule.
///
/// The rule: wake 07:30 / sleep 23:00 on a workday, wake 09:00 / sleep 01:00
/// on a non-workday, in Europe/Stockholm (Saturday and Sunday). The days:
/// Wednesday 2026-12-02, Friday 2026-12-04, Saturday 12-05, Sunday 12-06,
/// Monday 12-07.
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
  final days = DayTypes(zone: 'Europe/Stockholm');

  List<String> merge(
    List<_Beep> workday,
    List<_Beep> nonWorkday, {
    DayTypes? dayTypes,
    Map<String, Object?> withRule = rule,
  }) => [
    for (final b in mergeDayTyped<_Beep>(
      workday: workday,
      nonWorkday: nonWorkday,
      localTimeOf: (b) => b.at,
      days: dayTypes ?? days,
      rule: withRule,
      schema: schema,
    ))
      b.id,
  ];

  group('the workday run (wake 07:30)', () {
    final cases = <String, (DateTime, bool)>{
      'Friday 10:00 is kept': (_at(4, 10, 0), true),
      "Saturday 00:10 is kept (Friday's late beep)": (_at(5, 0, 10), true),
      'Saturday 08:00 is dropped (Saturday is a non-workday)': (
        _at(5, 8, 0),
        false,
      ),
      'Monday 08:00 is kept': (_at(7, 8, 0), true),
      'Sunday 12:00 is dropped': (_at(6, 12, 0), false),
      'Monday 07:29:59 is dropped (still Sunday in this run)': (
        DateTime.utc(2026, 12, 7, 7, 29, 59),
        false,
      ),
      'Monday 07:30 is kept (the wake time itself)': (_at(7, 7, 30), true),
    };
    cases.forEach((name, c) {
      final (at, kept) = c;
      test(name, () {
        expect(merge([_Beep('w', at)], []), kept ? ['w'] : isEmpty);
      });
    });
  });

  group('the non-workday run (wake 09:00)', () {
    final cases = <String, (DateTime, bool)>{
      'Saturday 09:30 is kept': (_at(5, 9, 30), true),
      "Monday 00:40 is kept (Sunday's late beep)": (_at(7, 0, 40), true),
      'Friday 10:00 is dropped': (_at(4, 10, 0), false),
      'Monday 10:00 is dropped': (_at(7, 10, 0), false),
      'Saturday 08:00 is dropped (before 09:00, so it reads as Friday)': (
        _at(5, 8, 0),
        false,
      ),
      'Saturday 09:00 is kept (the wake time itself)': (_at(5, 9, 0), true),
    };
    cases.forEach((name, c) {
      final (at, kept) = c;
      test(name, () {
        expect(merge([], [_Beep('n', at)]), kept ? ['n'] : isEmpty);
      });
    });
  });

  test('Friday to Monday, three triggers a day in each run', () {
    final workday = [
      for (final d in [4, 5, 6, 7])
        for (final (h, m) in [(8, 0), (13, 0), (22, 30)])
          _Beep('w$d-$h', _at(d, h, m)),
    ];
    final nonWorkday = [
      for (final d in [4, 5, 6, 7])
        for (final (h, m) in [(9, 30), (14, 0), (23, 30)])
          _Beep('n$d-$h', _at(d, h, m)),
    ];
    expect(merge(workday, nonWorkday), [
      // Friday: the workday run.
      'w4-8', 'w4-13', 'w4-22',
      // Saturday and Sunday: the non-workday run.
      'n5-9', 'n5-14', 'n5-23',
      'n6-9', 'n6-14', 'n6-23',
      // Monday: the workday run.
      'w7-8', 'w7-13', 'w7-22',
    ]);
  });

  test('the result is ordered by time across the two runs', () {
    final workday = [
      _Beep('w-mon', _at(7, 8, 0)),
      _Beep('w-fri-late', _at(5, 0, 10)),
      _Beep('w-fri', _at(4, 10, 0)),
    ];
    final nonWorkday = [
      _Beep('n-sun-late', _at(7, 0, 40)),
      _Beep('n-sat', _at(5, 9, 30)),
    ];
    expect(merge(workday, nonWorkday), [
      'w-fri',
      'w-fri-late',
      'n-sat',
      'n-sun-late',
      'w-mon',
    ]);
  });

  test('equal times keep their order, the workday run first', () {
    // Monday 08:00 is Monday's in the workday run (after 07:30) and
    // Sunday's in the non-workday run (before 09:00): both runs keep it.
    final workday = [_Beep('w1', _at(7, 8, 0)), _Beep('w2', _at(7, 8, 0))];
    final nonWorkday = [_Beep('n1', _at(7, 8, 0)), _Beep('n2', _at(7, 8, 0))];
    expect(merge(workday, nonWorkday), ['w1', 'w2', 'n1', 'n2']);
    expect(merge(workday.reversed.toList(), nonWorkday.reversed.toList()), [
      'w2',
      'w1',
      'n2',
      'n1',
    ]);
  });

  test('the input lists are not changed', () {
    final workday = [_Beep('w2', _at(7, 8, 0)), _Beep('w1', _at(4, 10, 0))];
    final nonWorkday = [_Beep('n1', _at(5, 9, 30))];
    merge(workday, nonWorkday);
    expect(workday.map((b) => b.id), ['w2', 'w1']);
    expect(nonWorkday.map((b) => b.id), ['n1']);
  });

  test('an override makes a Wednesday a non-workday and a Saturday a '
      'workday', () {
    final overridden = DayTypes(
      zone: 'Europe/Stockholm',
      overrides: {
        '2026-12-02': DayType.nonWorkday,
        '2026-12-05': DayType.workday,
      },
    );
    final workday = [
      _Beep('w-wed', _at(2, 10, 0)),
      _Beep('w-sat-0800', _at(5, 8, 0)),
      _Beep('w-sat', _at(5, 10, 0)),
      _Beep('w-sun', _at(6, 10, 0)),
    ];
    final nonWorkday = [
      _Beep('n-wed-0800', _at(2, 8, 0)), // before 09:00: Tuesday's
      _Beep('n-wed', _at(2, 10, 0)),
      _Beep('n-thu-late', _at(3, 0, 30)), // Wednesday's late beep
      _Beep('n-sat', _at(5, 10, 0)),
      _Beep('n-sun', _at(6, 10, 0)),
    ];
    expect(merge(workday, nonWorkday, dayTypes: overridden), [
      'n-wed',
      'n-thu-late',
      'w-sat-0800',
      'w-sat',
      'n-sun',
    ]);
  });

  test('a rule without wake_time uses the calendar date in both runs', () {
    const noWake = <String, Object?>{
      'sleep_time': '23:00',
      'sleep_time_non_workday': '01:00',
    };
    final workday = [
      _Beep('w-fri-2359', DateTime.utc(2026, 12, 4, 23, 59)),
      _Beep('w-sat-0010', _at(5, 0, 10)), // Saturday's now: dropped
      _Beep('w-mon-0000', _at(7, 0, 0)),
    ];
    final nonWorkday = [
      _Beep('n-sat-0000', _at(5, 0, 0)),
      _Beep('n-sun-2359', DateTime.utc(2026, 12, 6, 23, 59)),
      _Beep('n-mon-0040', _at(7, 0, 40)), // Monday's now: dropped
    ];
    expect(merge(workday, nonWorkday, withRule: noWake), [
      'w-fri-2359',
      'n-sat-0000',
      'n-sun-2359',
      'w-mon-0000',
    ]);
  });

  test('a wake_time that is not HH:mm counts as 00:00', () {
    for (final wake in ['7:30', '24:00', '07:60', '07:30:00', '', 730]) {
      final r = <String, Object?>{'wake_time': wake};
      expect(
        merge([_Beep('w-sat-0010', _at(5, 0, 10))], [], withRule: r),
        isEmpty,
        reason: '$wake',
      );
      expect(
        participantDayOf(_at(5, 0, 10), days: days, rule: r, schema: schema),
        DateTime.utc(2026, 12, 5),
        reason: '$wake',
      );
    }
  });

  test('a rule without variants: the two runs read the same day', () {
    // A host makes one run then (hasDayTypedRule is false); the merge of two
    // equal runs still gives that run.
    const plain = <String, Object?>{'wake_time': '07:30'};
    expect(hasDayTypedRule(plain, schema), isFalse);
    final run = [
      _Beep('fri', _at(4, 10, 0)),
      _Beep('sat-late', _at(5, 0, 10)),
      _Beep('sat', _at(5, 10, 0)),
      _Beep('mon-late', _at(7, 0, 40)),
      _Beep('mon', _at(7, 10, 0)),
    ];
    final merged = mergeDayTyped<_Beep>(
      workday: run,
      nonWorkday: run,
      localTimeOf: (b) => b.at,
      days: days,
      rule: plain,
      schema: schema,
    );
    expect(merged.map((b) => b.id), [
      'fri',
      'sat-late',
      'sat',
      'mon-late',
      'mon',
    ]);
  });

  test('the phone holds instants and converts them with LocalTimeCodec', () {
    const zone = 'Europe/Stockholm';
    // 2026-12-05 00:10 local is 2026-12-04T23:10Z (UTC+1 in winter).
    final friLate = DateTime.utc(2026, 12, 4, 23, 10);
    final satMorning = DateTime.utc(2026, 12, 5, 7, 0); // 08:00 local
    final merged = mergeDayTyped<DateTime>(
      workday: [satMorning, friLate],
      nonWorkday: [satMorning],
      localTimeOf: (instant) => LocalTimeCodec.toLocal(instant, zone),
      days: DayTypes(zone: zone),
      rule: rule,
      schema: schema,
    );
    expect(merged, [friLate]);
  });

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
        zone: 'Europe/Stockholm',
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
  });

  group('mergeRegenerateAfter', () {
    final a = DateTime.utc(2026, 12, 4, 6);
    final b = DateTime.utc(2026, 12, 5, 6);

    test('(null, null) is null', () {
      expect(mergeRegenerateAfter(null, null), isNull);
    });

    test('(a, null) is a', () {
      expect(mergeRegenerateAfter(a, null), a);
    });

    test('(null, b) is b', () {
      expect(mergeRegenerateAfter(null, b), b);
    });

    test('(a, b) is the earlier', () {
      expect(mergeRegenerateAfter(a, b), a);
      expect(mergeRegenerateAfter(b, a), a);
      expect(mergeRegenerateAfter(a, a), a);
    });
  });
}

/// A trigger of a host: an id and its wall-clock time.
class _Beep {
  _Beep(this.id, this.at);

  final String id;
  final DateTime at;

  @override
  String toString() => '$id@$at';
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
