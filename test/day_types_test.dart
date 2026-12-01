import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// Day types (0.16.0), rules 1-5: the default by the weekend of the zone,
/// the overrides, the `_non_workday` variant fields and the rule a script
/// sees on a day of each type.
void main() {
  group('DayType', () {
    test('the wire strings', () {
      expect(DayType.workday.wire, 'workday');
      expect(DayType.nonWorkday.wire, 'non_workday');
      expect(dayTypeWireValues, ['workday', 'non_workday']);
    });

    test('tryParse', () {
      expect(DayType.tryParse('workday'), DayType.workday);
      expect(DayType.tryParse('non_workday'), DayType.nonWorkday);
      expect(DayType.tryParse('nonWorkday'), isNull);
      expect(DayType.tryParse('holiday'), isNull);
      expect(DayType.tryParse(''), isNull);
      expect(DayType.tryParse(null), isNull);
      expect(DayType.tryParse(1), isNull);
    });

    test('the suffix of a variant field', () {
      expect(nonWorkdaySuffix, '_non_workday');
    });
  });

  group('DayTypes: the default (rule 2)', () {
    // Monday 2026-11-30 to Sunday 2026-12-06.
    List<DayType> week(DayTypes days) => [
      for (var i = 0; i < 7; i++) days.of(DateTime.utc(2026, 11, 30 + i)),
    ];
    const w = DayType.workday;
    const n = DayType.nonWorkday;

    test('a Saturday-Sunday zone', () {
      expect(week(DayTypes(zone: 'Europe/Stockholm')), [w, w, w, w, w, n, n]);
      expect(week(DayTypes(zone: 'America/New_York')), [w, w, w, w, w, n, n]);
    });

    test('a Friday-Saturday zone', () {
      expect(week(DayTypes(zone: 'Asia/Riyadh')), [w, w, w, w, n, n, w]);
    });

    test('one-day weekends', () {
      expect(week(DayTypes(zone: 'Asia/Tehran')), [w, w, w, w, n, w, w]);
      expect(week(DayTypes(zone: 'Asia/Kolkata')), [w, w, w, w, w, w, n]);
    });

    test('an unknown zone and UTC use Saturday and Sunday', () {
      expect(week(DayTypes(zone: 'Nope/Nowhere')), [w, w, w, w, w, n, n]);
      expect(week(DayTypes(zone: 'UTC')), [w, w, w, w, w, n, n]);
    });

    test('only the date is read, not the clock time', () {
      final days = DayTypes(zone: 'Europe/Stockholm');
      expect(days.of(DateTime.utc(2026, 12, 5)), n);
      expect(days.of(DateTime.utc(2026, 12, 5, 23, 59, 59)), n);
      expect(days.of(DateTime.utc(2026, 12, 4, 23, 59, 59)), w);
      expect(days.of(DateTime.utc(2026, 12, 7, 0, 0, 1)), w);
    });

    test('the weekend of the zone is exposed', () {
      expect(DayTypes(zone: 'Asia/Kabul').weekendWeekdays, {4, 5});
      expect(DayTypes(zone: 'Europe/Stockholm').weekendWeekdays, {6, 7});
    });
  });

  group('DayTypes: the overrides (rule 3)', () {
    test('an override wins in each direction', () {
      final days = DayTypes(
        zone: 'Europe/Stockholm',
        overrides: {
          '2026-12-05': DayType.workday, // a Saturday
          '2026-12-02': DayType.nonWorkday, // a Wednesday
        },
      );
      expect(days.of(DateTime.utc(2026, 12, 5, 10)), DayType.workday);
      expect(days.of(DateTime.utc(2026, 12, 2, 10)), DayType.nonWorkday);
      // The neighbours keep the default.
      expect(days.of(DateTime.utc(2026, 12, 6)), DayType.nonWorkday);
      expect(days.of(DateTime.utc(2026, 12, 1)), DayType.workday);
      expect(days.of(DateTime.utc(2026, 12, 3)), DayType.workday);
    });

    test('an override that equals the default changes nothing', () {
      final days = DayTypes(
        zone: 'Europe/Stockholm',
        overrides: {'2026-12-05': DayType.nonWorkday},
      );
      expect(days.of(DateTime.utc(2026, 12, 5)), DayType.nonWorkday);
    });

    test('a malformed key is ignored, not an error', () {
      final days = DayTypes(
        zone: 'Europe/Stockholm',
        overrides: {
          '2026-12-5': DayType.workday,
          '2026/12/05': DayType.workday,
          '2026-12-05T00:00': DayType.workday,
          ' 2026-12-05': DayType.workday,
          '2026-02-30': DayType.nonWorkday,
          '2026-13-01': DayType.nonWorkday,
          '2026-00-10': DayType.nonWorkday,
          '': DayType.workday,
          'saturday': DayType.workday,
        },
      );
      expect(days.overrides, isEmpty);
      expect(days.of(DateTime.utc(2026, 12, 5)), DayType.nonWorkday);
    });

    test('a leap day is a valid key', () {
      final days = DayTypes(
        zone: 'Europe/Stockholm',
        overrides: {'2028-02-29': DayType.nonWorkday}, // a Tuesday
      );
      expect(days.overrides.keys, ['2028-02-29']);
      expect(days.of(DateTime.utc(2028, 2, 29, 12)), DayType.nonWorkday);
    });

    test('the overrides are an unmodifiable copy', () {
      final input = {'2026-12-05': DayType.workday};
      final days = DayTypes(zone: 'Europe/Stockholm', overrides: input);
      input['2026-12-06'] = DayType.workday;
      expect(days.of(DateTime.utc(2026, 12, 6)), DayType.nonWorkday);
      expect(
        () => days.overrides['2026-12-07'] = DayType.nonWorkday,
        throwsUnsupportedError,
      );
    });

    test('keyOf and isDateKey', () {
      expect(DayTypes.keyOf(DateTime.utc(2026, 1, 5, 23, 59)), '2026-01-05');
      expect(DayTypes.keyOf(DateTime.utc(999, 12, 31)), '0999-12-31');
      expect(DayTypes.isDateKey('2026-01-05'), isTrue);
      expect(DayTypes.isDateKey('2026-1-05'), isFalse);
      expect(DayTypes.isDateKey('2027-02-29'), isFalse);
    });
  });

  group('nonWorkdayVariants (rule 4)', () {
    test('wake / sleep variants', () {
      expect(nonWorkdayVariants(_schema(_wakeSleepFields)), {
        'wake_time': 'wake_time_non_workday',
        'sleep_time': 'sleep_time_non_workday',
      });
    });

    test('a variant without a base is an ordinary field', () {
      final schema = _schema([
        _time('wake_time'),
        _field('beeps_non_workday', 'int'),
        _time('_non_workday'),
      ]);
      expect(nonWorkdayVariants(schema), isEmpty);
    });

    test('a variant whose type differs from the base is not a variant', () {
      final schema = _schema([
        _field('beeps', 'int'),
        _field('beeps_non_workday', 'double'),
      ]);
      expect(nonWorkdayVariants(schema), isEmpty);
    });

    test('a variant whose format differs from the base is not a variant', () {
      final schema = _schema([
        _time('wake_time'),
        _field('wake_time_non_workday', 'string'),
        _field('start_date', 'string', format: 'date'),
        _time('start_date_non_workday'),
      ]);
      expect(nonWorkdayVariants(schema), isEmpty);
    });

    test('other kinds of field can have a variant', () {
      final schema = _schema([
        _field('beeps', 'int'),
        _field('beeps_non_workday', 'int'),
        _field('quiet', 'bool'),
        _field('quiet_non_workday', 'bool'),
      ]);
      expect(nonWorkdayVariants(schema), {
        'beeps': 'beeps_non_workday',
        'quiet': 'quiet_non_workday',
      });
    });

    test('a null schema has no variants', () {
      expect(nonWorkdayVariants(null), isEmpty);
    });

    test('a schema without variants has none', () {
      expect(
        nonWorkdayVariants(_schema([_time('wake_time'), _time('sleep_time')])),
        isEmpty,
      );
    });
  });

  group('ruleForDayType (rule 5)', () {
    final schema = _schema(_wakeSleepFields);
    Map<String, Object?> fullRule() => {
      'wake_time': '07:30',
      'wake_time_non_workday': '09:00',
      'sleep_time': '23:00',
      'sleep_time_non_workday': '01:00',
      'beeps': 6,
    };

    test('workday: the variant keys are removed, the order is kept', () {
      final r = ruleForDayType(fullRule(), schema, DayType.workday);
      expect(r, {'wake_time': '07:30', 'sleep_time': '23:00', 'beeps': 6});
      expect(r.keys, ['wake_time', 'sleep_time', 'beeps']);
    });

    test('non_workday: the bases take the variant values', () {
      final r = ruleForDayType(fullRule(), schema, DayType.nonWorkday);
      expect(r, {'wake_time': '09:00', 'sleep_time': '01:00', 'beeps': 6});
      expect(r.keys, ['wake_time', 'sleep_time', 'beeps']);
    });

    test('a null variant means the same as the base', () {
      final rule = fullRule()
        ..['wake_time_non_workday'] = null
        ..['sleep_time_non_workday'] = null;
      for (final type in DayType.values) {
        expect(ruleForDayType(rule, schema, type), {
          'wake_time': '07:30',
          'sleep_time': '23:00',
          'beeps': 6,
        }, reason: type.wire);
      }
    });

    test('an absent variant means the same as the base', () {
      final rule = <String, Object?>{
        'wake_time': '07:30',
        'sleep_time': '23:00',
        'sleep_time_non_workday': '00:30',
      };
      expect(ruleForDayType(rule, schema, DayType.workday), {
        'wake_time': '07:30',
        'sleep_time': '23:00',
      });
      expect(ruleForDayType(rule, schema, DayType.nonWorkday), {
        'wake_time': '07:30',
        'sleep_time': '00:30',
      });
    });

    test('a base that the rule lacks takes the place of its variant', () {
      final rule = <String, Object?>{
        'beeps': 6,
        'wake_time_non_workday': '09:00',
        'sleep_time': '23:00',
      };
      expect(ruleForDayType(rule, schema, DayType.workday).keys, [
        'beeps',
        'sleep_time',
      ]);
      final r = ruleForDayType(rule, schema, DayType.nonWorkday);
      expect(r, {'beeps': 6, 'wake_time': '09:00', 'sleep_time': '23:00'});
      expect(r.keys, ['beeps', 'wake_time', 'sleep_time']);
    });

    test('without a schema the rule is returned unchanged', () {
      for (final type in DayType.values) {
        final r = ruleForDayType(fullRule(), null, type);
        expect(r, fullRule(), reason: type.wire);
        expect(r.keys, fullRule().keys, reason: type.wire);
      }
    });

    test('a schema without variants returns the rule unchanged', () {
      final plain = _schema([_time('wake_time'), _time('sleep_time')]);
      final rule = {'wake_time': '07:30', 'wake_time_non_workday': '09:00'};
      for (final type in DayType.values) {
        expect(ruleForDayType(rule, plain, type), rule, reason: type.wire);
      }
    });

    test('an ordinary _non_workday field passes through', () {
      final s = _schema([
        _time('wake_time'),
        _time('wake_time_non_workday'),
        _field('beeps_non_workday', 'int'),
      ]);
      final rule = {
        'wake_time': '07:30',
        'wake_time_non_workday': '09:00',
        'beeps_non_workday': 3,
      };
      expect(ruleForDayType(rule, s, DayType.workday), {
        'wake_time': '07:30',
        'beeps_non_workday': 3,
      });
      expect(ruleForDayType(rule, s, DayType.nonWorkday), {
        'wake_time': '09:00',
        'beeps_non_workday': 3,
      });
    });

    test('the input map is unchanged and the result is a new map', () {
      final rule = fullRule();
      for (final type in DayType.values) {
        final r = ruleForDayType(rule, schema, type);
        expect(identical(r, rule), isFalse);
        r['extra'] = true;
      }
      final unchangedWithoutSchema = ruleForDayType(
        rule,
        null,
        DayType.workday,
      );
      expect(identical(unchangedWithoutSchema, rule), isFalse);
      expect(rule, fullRule());
      expect(rule.keys, fullRule().keys);
    });
  });

  group('hasDayTypedRule', () {
    final schema = _schema(_wakeSleepFields);

    test('true when a variant differs from its base', () {
      expect(
        hasDayTypedRule({
          'wake_time': '07:30',
          'wake_time_non_workday': '09:00',
        }, schema),
        isTrue,
      );
      expect(
        hasDayTypedRule({'sleep_time_non_workday': '01:00'}, schema),
        isTrue,
      );
    });

    test('false when every variant equals its base, is null or absent', () {
      expect(
        hasDayTypedRule({
          'wake_time': '07:30',
          'wake_time_non_workday': '07:30',
          'sleep_time': '23:00',
          'sleep_time_non_workday': null,
        }, schema),
        isFalse,
      );
      expect(
        hasDayTypedRule({'wake_time': '07:30', 'sleep_time': '23:00'}, schema),
        isFalse,
      );
    });

    test('false without a schema or without variants', () {
      final rule = {'wake_time': '07:30', 'wake_time_non_workday': '09:00'};
      expect(hasDayTypedRule(rule, null), isFalse);
      expect(hasDayTypedRule(rule, _schema([_time('wake_time')])), isFalse);
    });

    test('lists and maps are compared structurally', () {
      final s = _schema([
        _field('slots', 'list', element: 'string'),
        _field('slots_non_workday', 'list', element: 'string'),
        _timeSpan('quiet_hours'),
        _timeSpan('quiet_hours_non_workday'),
      ]);
      expect(
        hasDayTypedRule({
          'slots': ['09:00', '12:00'],
          'slots_non_workday': ['09:00', '12:00'],
          'quiet_hours': {'start': '22:00', 'end': '06:00'},
          'quiet_hours_non_workday': {'end': '06:00', 'start': '22:00'},
        }, s),
        isFalse,
      );
      expect(
        hasDayTypedRule({
          'slots': ['09:00', '12:00'],
          'slots_non_workday': ['10:00', '12:00'],
        }, s),
        isTrue,
      );
      expect(
        hasDayTypedRule({
          'quiet_hours': {'start': '22:00', 'end': '06:00'},
          'quiet_hours_non_workday': {'start': '23:00', 'end': '06:00'},
        }, s),
        isTrue,
      );
    });

    test('an int is not equal to a double (a script sees the difference)', () {
      final s = _schema([
        _field('gap', 'double'),
        _field('gap_non_workday', 'double'),
      ]);
      expect(hasDayTypedRule({'gap': 1, 'gap_non_workday': 1.0}, s), isTrue);
      expect(hasDayTypedRule({'gap': 1.5, 'gap_non_workday': 1.5}, s), isFalse);
    });
  });
}

/// The settings schema of a bundle with wake / sleep times and their
/// non-workday variants, in the wire shape a bundle declares.
final List<Map<String, Object?>> _wakeSleepFields = [
  _time('wake_time'),
  _time('sleep_time'),
  _time('wake_time_non_workday'),
  _time('sleep_time_non_workday'),
  _field('beeps', 'int'),
];

Schema _schema(List<Map<String, Object?>> fields) =>
    Schema.fromJson({'type': 'object', 'fields': fields});

Map<String, Object?> _time(String name) =>
    _field(name, 'string', format: 'time');

Map<String, Object?> _timeSpan(String name) => {
  'name': name,
  'type': {
    'type': 'object',
    'fields': [
      _time('start')..['required'] = true,
      _time('end')..['required'] = true,
    ],
  },
  'required': false,
  'nullable': true,
  'format': 'time_span',
};

Map<String, Object?> _field(
  String name,
  String type, {
  String? format,
  String? element,
}) => {
  'name': name,
  'type': {
    'type': type,
    if (element != null) 'element': {'type': element},
  },
  'required': false,
  'nullable': true,
  if (format != null) 'format': format,
};
