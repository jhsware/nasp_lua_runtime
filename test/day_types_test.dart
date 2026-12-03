import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// Day types (0.17.0), rules 1-3: the day type, the default (Saturday and
/// Sunday), the participant's week and the overrides of single dates. The
/// variant fields and the rule a script sees (rules 4 and 5) are in
/// `day_type_variants_test.dart`.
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

  group('DayTypes: the default and the week (rules 2 and 3)', () {
    // Monday 2026-11-30 to Sunday 2026-12-06.
    List<DayType> week(DayTypes days) => [
      for (var i = 0; i < 7; i++) days.of(DateTime.utc(2026, 11, 30 + i)),
    ];
    const w = DayType.workday;
    const n = DayType.nonWorkday;

    test('the default is Saturday and Sunday', () {
      expect(defaultNonWorkdayWeekdays, {6, 7});
      expect(DayTypes().nonWorkdayWeekdays, {6, 7});
      expect(week(DayTypes()), [w, w, w, w, w, n, n]);
    });

    test("the participant's week replaces the default", () {
      expect(week(DayTypes(nonWorkdayWeekdays: {1, 7})), [n, w, w, w, w, w, n]);
      expect(week(DayTypes(nonWorkdayWeekdays: {5, 6})), [w, w, w, w, n, n, w]);
    });

    test('an empty week makes every day a workday', () {
      final days = DayTypes(nonWorkdayWeekdays: {});
      expect(days.nonWorkdayWeekdays, isEmpty);
      expect(week(days), [w, w, w, w, w, w, w]);
    });

    test('values outside 1..7 are dropped', () {
      final days = DayTypes(nonWorkdayWeekdays: {0, 3, 8, -1, 7});
      expect(days.nonWorkdayWeekdays, {3, 7});
      expect(week(days), [w, w, n, w, w, w, n]);
      expect(DayTypes(nonWorkdayWeekdays: {0, 8}).nonWorkdayWeekdays, isEmpty);
    });

    test('the week is an unmodifiable copy', () {
      final input = {6};
      final days = DayTypes(nonWorkdayWeekdays: input);
      input.add(1);
      expect(days.nonWorkdayWeekdays, {6});
      expect(() => days.nonWorkdayWeekdays.add(2), throwsUnsupportedError);
      expect(
        () => DayTypes().nonWorkdayWeekdays.add(1),
        throwsUnsupportedError,
      );
    });

    test('only the date is read, not the clock time', () {
      final days = DayTypes();
      expect(days.of(DateTime.utc(2026, 12, 5)), n);
      expect(days.of(DateTime.utc(2026, 12, 5, 23, 59, 59)), n);
      expect(days.of(DateTime.utc(2026, 12, 4, 23, 59, 59)), w);
      expect(days.of(DateTime.utc(2026, 12, 7, 0, 0, 1)), w);
    });
  });

  group('DayTypes.parseWeekdays', () {
    test('a list of distinct weekdays', () {
      expect(DayTypes.parseWeekdays([6, 7]), {6, 7});
      expect(DayTypes.parseWeekdays([7, 1, 3]), {1, 3, 7});
      expect(DayTypes.parseWeekdays([1, 2, 3, 4, 5, 6, 7]), hasLength(7));
      expect(DayTypes.parseWeekdays([6.0, 7]), {6, 7});
    });

    test('an empty list is an empty week', () {
      expect(DayTypes.parseWeekdays(<Object?>[]), allOf(isNotNull, isEmpty));
    });

    test('anything else gives null', () {
      for (final value in <Object?>[
        [6, 6],
        [0],
        [8],
        [-1],
        [6.5],
        [double.nan],
        [double.infinity],
        ['6'],
        [6, null],
        '6,7',
        6,
        {6, 7},
        {'6': true},
        null,
      ]) {
        expect(DayTypes.parseWeekdays(value), isNull, reason: '$value');
      }
    });

    test('the result is unmodifiable and fits the constructor', () {
      final parsed = DayTypes.parseWeekdays([1, 7])!;
      expect(() => parsed.add(2), throwsUnsupportedError);
      expect(DayTypes(nonWorkdayWeekdays: parsed).nonWorkdayWeekdays, {1, 7});
    });
  });

  group('DayTypes: the overrides (rule 3)', () {
    test('an override wins over the default in each direction', () {
      final days = DayTypes(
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

    test('an override wins over the week in each direction', () {
      final days = DayTypes(
        nonWorkdayWeekdays: {1, 3}, // Monday and Wednesday
        overrides: {
          '2026-12-02': DayType.workday, // a Wednesday
          '2026-12-03': DayType.nonWorkday, // a Thursday
        },
      );
      expect(days.of(DateTime.utc(2026, 12, 2, 10)), DayType.workday);
      expect(days.of(DateTime.utc(2026, 12, 3, 10)), DayType.nonWorkday);
      // The neighbours keep the week, not the default.
      expect(days.of(DateTime.utc(2026, 11, 30)), DayType.nonWorkday);
      expect(days.of(DateTime.utc(2026, 12, 4)), DayType.workday);
      expect(days.of(DateTime.utc(2026, 12, 5)), DayType.workday);
      // An empty week still takes a non-workday override.
      final none = DayTypes(
        nonWorkdayWeekdays: {},
        overrides: {'2026-12-06': DayType.nonWorkday},
      );
      expect(none.of(DateTime.utc(2026, 12, 6)), DayType.nonWorkday);
      expect(none.of(DateTime.utc(2026, 12, 5)), DayType.workday);
    });

    test('an override that equals the default changes nothing', () {
      final days = DayTypes(overrides: {'2026-12-05': DayType.nonWorkday});
      expect(days.of(DateTime.utc(2026, 12, 5)), DayType.nonWorkday);
    });

    test('a malformed key is ignored, not an error', () {
      final days = DayTypes(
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
        overrides: {'2028-02-29': DayType.nonWorkday}, // a Tuesday
      );
      expect(days.overrides.keys, ['2028-02-29']);
      expect(days.of(DateTime.utc(2028, 2, 29, 12)), DayType.nonWorkday);
    });

    test('the overrides are an unmodifiable copy', () {
      final input = {'2026-12-05': DayType.workday};
      final days = DayTypes(overrides: input);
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
}
