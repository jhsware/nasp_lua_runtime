import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// `schedulingDays` (0.18.0, day types rule 7): the `signals.days` of a
/// `scheduling` input, one entry per local date from the day before `now`
/// through `now` + `horizon_days`.
///
/// `now` is Thursday 2026-12-03 10:00 local unless a test says otherwise.
void main() {
  final schema = Schema.fromJson({
    'type': 'object',
    'fields': [
      _time('wake_time'),
      _time('sleep_time'),
      {
        'name': 'beeps',
        'type': {'type': 'int'},
      },
    ],
  });
  const rule = <String, Object?>{
    'wake_time': '07:30',
    'sleep_time': '22:30',
    'wake_time_non_workday': '09:00',
    'sleep_time_non_workday': '00:30',
    'beeps': 3,
  };
  final thursday = DateTime.utc(2026, 12, 3, 10);

  List<Map<String, Object?>> build({
    DateTime? now,
    int horizonDays = 7,
    DayTypes? days,
    Map<String, Object?> withRule = rule,
    Schema? withSchema,
    bool noSchema = false,
  }) => schedulingDays(
    nowLocal: now ?? thursday,
    horizonDays: horizonDays,
    days: days ?? DayTypes(),
    rule: withRule,
    schema: noSchema ? null : (withSchema ?? schema),
  );

  List<Object?> field(List<Map<String, Object?>> list, String key) => [
    for (final day in list) day[key],
  ];

  const w = 'workday';
  const n = 'non_workday';

  group('count and order', () {
    test('horizon_days + 2 entries, yesterday through now + horizon', () {
      final list = build();
      expect(list, hasLength(9));
      expect(field(list, 'date'), [
        '2026-12-02',
        '2026-12-03',
        '2026-12-04',
        '2026-12-05',
        '2026-12-06',
        '2026-12-07',
        '2026-12-08',
        '2026-12-09',
        '2026-12-10',
      ]);
    });

    test('horizon_days 0 gives yesterday and today', () {
      expect(field(build(horizonDays: 0), 'date'), [
        '2026-12-02',
        '2026-12-03',
      ]);
    });

    test('a negative horizon is an ArgumentError', () {
      expect(() => build(horizonDays: -1), throwsArgumentError);
    });

    test('the keys are in the fixed order date, midnight, day_type, rule', () {
      for (final day in build()) {
        expect(day.keys.toList(), ['date', 'midnight', 'day_type', 'rule']);
      }
    });

    test('midnight is the local 00:00 of the date as ISO-8601 with Z', () {
      final list = build(horizonDays: 1);
      expect(field(list, 'midnight'), [
        '2026-12-02T00:00:00.000Z',
        '2026-12-03T00:00:00.000Z',
        '2026-12-04T00:00:00.000Z',
      ]);
    });

    test('only the date of now is read', () {
      for (final now in [
        DateTime.utc(2026, 12, 3),
        DateTime.utc(2026, 12, 3, 0, 0, 1),
        DateTime.utc(2026, 12, 3, 23, 59, 59, 999),
      ]) {
        expect(build(now: now), build(), reason: '$now');
      }
    });
  });

  group('calendar boundaries', () {
    test('across a month and a year end', () {
      final list = build(now: DateTime.utc(2026, 12, 31, 12), horizonDays: 2);
      expect(field(list, 'date'), [
        '2026-12-30',
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
      ]);
      expect(list[2]['midnight'], '2027-01-01T00:00:00.000Z');
    });

    test('yesterday of the first of a year is in the year before', () {
      final list = build(now: DateTime.utc(2027, 1, 1, 0, 30), horizonDays: 0);
      expect(field(list, 'date'), ['2026-12-31', '2027-01-01']);
    });

    test('across the end of February in a leap year', () {
      final list = build(now: DateTime.utc(2028, 2, 28, 9), horizonDays: 2);
      expect(field(list, 'date'), [
        '2028-02-27',
        '2028-02-28',
        '2028-02-29',
        '2028-03-01',
      ]);
    });

    for (final (name, instant) in [
      // Europe/Stockholm moves to summer time on 2026-03-29 02:00 and back
      // to winter time on 2026-10-25 03:00.
      ('spring forward', DateTime.utc(2026, 3, 28, 22, 30)),
      ('fall back', DateTime.utc(2026, 10, 24, 21, 30)),
    ]) {
      test('across a DST change in the zone of the run ($name)', () {
        final now = LocalTimeCodec.toLocal(instant, 'Europe/Stockholm');
        expect(now.hour, 23);
        final list = build(now: now, horizonDays: 3);
        final first = DateTime.utc(now.year, now.month, now.day - 1);
        expect(field(list, 'date'), [
          for (var i = 0; i < 5; i++)
            DayTypes.keyOf(
              DateTime.utc(first.year, first.month, first.day + i),
            ),
        ]);
        // Consecutive midnights are exactly one local day apart, the DST
        // day included.
        final seconds = [
          for (final day in list)
            DateTime.parse(day['midnight']! as String).millisecondsSinceEpoch ~/
                1000,
        ];
        for (var i = 1; i < seconds.length; i++) {
          expect(seconds[i] - seconds[i - 1], 86400);
        }
      });
    }
  });

  group('day_type follows override > week > default', () {
    test('the default week: Saturday and Sunday', () {
      expect(field(build(), 'day_type'), [w, w, w, n, n, w, w, w, w]);
    });

    test('a week with only Sunday as a non-workday', () {
      final list = build(days: DayTypes(nonWorkdayWeekdays: {7}));
      expect(field(list, 'day_type'), [w, w, w, w, n, w, w, w, w]);
    });

    test('an override wins over the week', () {
      final list = build(
        days: DayTypes(
          nonWorkdayWeekdays: {7},
          overrides: {
            '2026-12-06': DayType.workday,
            '2026-12-08': DayType.nonWorkday,
          },
        ),
      );
      expect(field(list, 'day_type'), [w, w, w, w, w, w, n, w, w]);
    });

    test('an override of yesterday and of the last day applies', () {
      final list = build(
        days: DayTypes(
          overrides: {
            '2026-12-02': DayType.nonWorkday,
            '2026-12-10': DayType.nonWorkday,
          },
        ),
      );
      expect(list.first['day_type'], n);
      expect(list.last['day_type'], n);
    });
  });

  group('rule', () {
    test("equals ruleForDayType of the day's type", () {
      final days = DayTypes(overrides: {'2026-12-08': DayType.nonWorkday});
      for (final day in build(days: days)) {
        final type = DayType.tryParse(day['day_type'])!;
        expect(day['rule'], ruleForDayType(rule, schema, type));
      }
    });

    test('a non-workday carries the variant values, with no variant key', () {
      final list = build();
      const workdayRule = {
        'wake_time': '07:30',
        'sleep_time': '22:30',
        'beeps': 3,
      };
      const nonWorkdayRule = {
        'wake_time': '09:00',
        'sleep_time': '00:30',
        'beeps': 3,
      };
      expect(field(list, 'rule'), [
        workdayRule, // Wed
        workdayRule, // Thu
        workdayRule, // Fri
        nonWorkdayRule, // Sat
        nonWorkdayRule, // Sun
        workdayRule, // Mon
        workdayRule, // Tue
        workdayRule, // Wed
        workdayRule, // Thu
      ]);
      for (final day in list) {
        final keys = (day['rule']! as Map).keys;
        expect(keys.where((k) => '$k'.endsWith(nonWorkdaySuffix)), isEmpty);
      }
    });

    test('a declared variant of another field is resolved too', () {
      final declared = Schema.fromJson({
        'type': 'object',
        'fields': [
          {
            'name': 'beeps',
            'type': {'type': 'int'},
          },
          {
            'name': 'beeps_non_workday',
            'type': {'type': 'int'},
            'required': false,
            'nullable': true,
          },
        ],
      });
      final list = build(
        withRule: const {'beeps': 5, 'beeps_non_workday': 2},
        withSchema: declared,
      );
      expect(field(list, 'rule'), [
        for (final type in [w, w, w, n, n, w, w, w, w])
          {'beeps': type == n ? 2 : 5},
      ]);
    });

    test('a rule without variant values: every rule equals the workday '
        'rule while day_type varies', () {
      const plain = <String, Object?>{'wake_time': '07:30', 'beeps': 3};
      for (final list in [
        build(withRule: plain),
        build(withRule: plain, noSchema: true),
      ]) {
        expect(field(list, 'rule'), everyElement(plain));
        expect(field(list, 'day_type').toSet(), {w, n});
      }
    });

    test('without a schema the variant keys are not variants', () {
      // No schema declares a variant, so the rule passes as it is.
      final list = build(noSchema: true);
      expect(field(list, 'rule'), everyElement(rule));
    });

    test('the input rule is never changed', () {
      final input = <String, Object?>{
        ...rule,
        'nested': <String, Object?>{'a': 1},
      };
      final before = <String, Object?>{
        ...input,
        'nested': <String, Object?>{'a': 1},
      };
      final list = build(withRule: input);
      expect(input, before);
      for (final day in list) {
        expect(identical(day['rule'], input), isFalse);
        (day['rule']! as Map<String, Object?>)['wake_time'] = 'changed';
      }
      expect(input, before);
      // Every entry has its own map.
      expect(identical(list[0]['rule'], list[1]['rule']), isFalse);
    });
  });
}

Map<String, Object?> _time(String name) => {
  'name': name,
  'type': {'type': 'string'},
  'format': 'time',
};
