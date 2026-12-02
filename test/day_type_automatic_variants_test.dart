import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// Day types 0.17.0, rule 4: a schema that declares `wake_time` /
/// `sleep_time` as a top-level `string` with `format: time` has their
/// non-workday variants without declaring them ([withDayTypeVariants]).
void main() {
  test('the names are fixed', () {
    expect(dayTypedSettingNames, ['wake_time', 'sleep_time']);
  });

  group('withDayTypeVariants', () {
    final declared = _schema([
      {
        ..._time('wake_time'),
        'required': true,
        'nullable': false,
        'default': '07:30',
        'description': 'When you wake up.',
        'constraint': {'min': '05:00', 'max': '11:00'},
        'participant_editable': true,
      },
      _field('beeps', 'int'),
      _time('sleep_time'),
    ]);

    test('each base gets its variant directly after it', () {
      final full = withDayTypeVariants(declared)!;
      expect(full.fields.map((f) => f.name), [
        'wake_time',
        'wake_time_non_workday',
        'beeps',
        'sleep_time',
        'sleep_time_non_workday',
      ]);
      expect(declared.fields, hasLength(3), reason: 'the input is unchanged');
    });

    test('the variant of wake_time takes the bounds and the flag', () {
      final wake = withDayTypeVariants(declared)!.fields[1];
      expect(wake.toJson(), {
        'name': 'wake_time_non_workday',
        'type': {'type': 'string'},
        'required': false,
        'nullable': true,
        'constraint': {'min': '05:00', 'max': '11:00'},
        'description': 'Wake time on non-workdays. Empty = same as workdays.',
        'format': 'time',
        'participant_editable': true,
      });
    });

    test('the variant of sleep_time', () {
      final sleep = withDayTypeVariants(declared)!.fields[4];
      expect(sleep.toJson(), {
        'name': 'sleep_time_non_workday',
        'type': {'type': 'string'},
        'required': false,
        'nullable': true,
        'description': 'Sleep time on non-workdays. Empty = same as workdays.',
        'format': 'time',
      });
    });

    test('the result round-trips through the wire shape', () {
      final json = withDayTypeVariants(declared)!.toJson();
      expect(Schema.fromJson(json).toJson(), json);
    });

    test('a declared variant wins; the other base still gets its own', () {
      final schema = _schema([
        _time('wake_time'),
        _time('sleep_time'),
        {..._time('wake_time_non_workday'), 'description': 'Weekend wake.'},
      ]);
      final full = withDayTypeVariants(schema)!;
      expect(full.fields.map((f) => f.name), [
        'wake_time',
        'sleep_time',
        'sleep_time_non_workday',
        'wake_time_non_workday',
      ]);
      expect(identical(full.fields[3], schema.fields[2]), isTrue);
      expect(full.fields[3].description, 'Weekend wake.');
    });

    test('a schema that declares both variants is returned as is', () {
      final schema = _schema([
        _time('wake_time'),
        _time('wake_time_non_workday'),
        _time('sleep_time'),
        _time('sleep_time_non_workday'),
      ]);
      expect(identical(withDayTypeVariants(schema), schema), isTrue);
    });

    test('a base of another type or format gets no variant', () {
      final other = _schema([
        _field('wake_time', 'int'),
        _field('sleep_time', 'string'),
      ]);
      expect(identical(withDayTypeVariants(other), other), isTrue);
      final dated = _schema([_field('wake_time', 'string', format: 'date')]);
      expect(identical(withDayTypeVariants(dated), dated), isTrue);
      expect(nonWorkdayVariants(other), isEmpty);
    });

    test('a schema without the two names is returned as is', () {
      final schema = _schema([_time('lunch_time'), _field('beeps', 'int')]);
      expect(identical(withDayTypeVariants(schema), schema), isTrue);
    });

    test('a nested wake_time is not a top-level field', () {
      final schema = _schema([
        {
          'name': 'profile',
          'type': {
            'type': 'object',
            'fields': [_time('wake_time')],
          },
          'required': false,
          'nullable': true,
        },
      ]);
      expect(identical(withDayTypeVariants(schema), schema), isTrue);
    });

    test('null gives null', () {
      expect(withDayTypeVariants(null), isNull);
    });

    test('a declared variant of another type blocks the automatic one and '
        'is an ordinary field', () {
      final schema = _schema([
        _time('wake_time'),
        _field('wake_time_non_workday', 'int'),
      ]);
      expect(identical(withDayTypeVariants(schema), schema), isTrue);
      expect(nonWorkdayVariants(schema), isEmpty);
      final rule = {'wake_time': '07:30', 'wake_time_non_workday': 3};
      for (final type in DayType.values) {
        expect(ruleForDayType(rule, schema, type), rule, reason: type.wire);
      }
      expect(hasDayTypedRule(rule, schema), isFalse);
    });
  });
}

Schema _schema(List<Map<String, Object?>> fields) =>
    Schema.fromJson({'type': 'object', 'fields': fields});

Map<String, Object?> _time(String name) =>
    _field(name, 'string', format: 'time');

Map<String, Object?> _field(String name, String type, {String? format}) => {
  'name': name,
  'type': {'type': type},
  'required': false,
  'nullable': true,
  if (format != null) 'format': format,
};
