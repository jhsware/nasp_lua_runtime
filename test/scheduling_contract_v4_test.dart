import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// The `scheduling` contract 4 (0.18.0, day types rule 7): the required
/// `signals.days`, one entry per local date of the horizon with its
/// `date`, `midnight`, `day_type` and `rule`; `signals.day_type` is gone.
///
/// `now` is Thursday 2026-12-03 10:00 local, the horizon is 3 days, so the
/// days are Wednesday 12-02 to Sunday 12-06.
void main() {
  const runtime = LuaScriptRuntime();
  final schema = contractFor(ScriptKind.scheduling)!.input;

  Map<String, Object?> validate(Map<String, Object?> input) =>
      schema.validate(input, part: ScriptKind.scheduling, input: true);

  Map<String, Object?> signalsOf(Map<String, Object?> input) =>
      input['signals'] as Map<String, Object?>;

  List<Map<String, Object?>> daysOf(Map<String, Object?> input) =>
      (signalsOf(input)['days'] as List).cast<Map<String, Object?>>();

  Matcher invalidAt(String path) => throwsA(
    isA<ScriptError>()
        .having((e) => e.type, 'type', ScriptErrorType.inputInvalid)
        .having((e) => e.path, 'path', path),
  );

  /// One trigger per day at [expression] (Lua, with `day` in scope), tagged
  /// with [tag] (Lua).
  String perDay(String expression, {String tag = 'day.date'}) =>
      '''
function schedule(input)
  local triggers = {}
  for _, day in ipairs(input.signals.days) do
    triggers[#triggers + 1] = { trigger_at = $expression, tag = $tag }
  end
  return { triggers = triggers }
end
''';

  List<Map<String, Object?>> triggersOf(ScriptRunResult r) {
    expect(r.ok, isTrue, reason: '${r.error}');
    return (r.output!['triggers'] as List).cast<Map<String, Object?>>();
  }

  test('the contract version is 4', () {
    expect(schedulingContractVersion, 4);
    expect(contractFor(ScriptKind.scheduling)!.ioContractVersion, 4);
  });

  test('the descriptor lists signals.days as a required list of objects', () {
    final fields = (schema.toJson()['fields'] as List).cast<Map>();
    final signals = fields.firstWhere((f) => f['name'] == 'signals');
    final signalFields = ((signals['type'] as Map)['fields'] as List)
        .cast<Map>();
    expect(signalFields.map((f) => f['name']), [
      'participant_id',
      'enrolment_date',
      'days',
    ]);
    final days = signalFields.last;
    expect(days['required'], isTrue);
    expect(days['nullable'], isFalse);
    expect(days['type'], {
      'type': 'list',
      'element': {
        'type': 'object',
        'fields': [
          {
            'name': 'date',
            'type': {'type': 'string'},
            'required': true,
            'nullable': false,
            'constraint': {'non_empty': true},
          },
          {
            'name': 'midnight',
            'type': {'type': 'timestamp'},
            'required': true,
            'nullable': false,
          },
          {
            'name': 'day_type',
            'type': {
              'type': 'enum',
              'values': ['workday', 'non_workday'],
            },
            'required': true,
            'nullable': false,
          },
          {
            'name': 'rule',
            'type': {'type': 'json'},
            'required': true,
            'nullable': false,
          },
        ],
      },
    });
  });

  group('validation', () {
    test('a v4 input with signals.days validates', () {
      final out = validate(_input());
      final days = daysOf(out);
      expect(days, hasLength(5));
      expect(days.first['date'], '2026-12-02');
      // The validator coerces midnight like every other timestamp.
      expect(days.first['midnight'], DateTime.utc(2026, 12, 2));
      expect(days.first['day_type'], 'workday');
      expect(days[3]['day_type'], 'non_workday');
      expect(days[3]['rule'], {'wake_time': '09:00', 'sleep_time': '00:30'});
    });

    test('a missing signals.days is inputInvalid at signals.days', () {
      final input = _input();
      signalsOf(input).remove('days');
      expect(() => validate(input), invalidAt('signals.days'));
      final r = runtime.run(ScriptKind.scheduling, perDay('input.now'), input);
      expect(r.ok, isFalse);
      expect(r.error!.type, ScriptErrorType.inputInvalid);
      expect(r.error!.path, 'signals.days');
    });

    test('a null signals.days is refused', () {
      final input = _input();
      signalsOf(input)['days'] = null;
      expect(() => validate(input), invalidAt('signals.days'));
    });

    test('an entry without midnight is refused with its index', () {
      final input = _input();
      daysOf(input)[2].remove('midnight');
      expect(() => validate(input), invalidAt('signals.days[2].midnight'));
    });

    test('a midnight without Z is refused', () {
      final input = _input();
      daysOf(input)[0]['midnight'] = '2026-12-02T00:00:00';
      expect(() => validate(input), invalidAt('signals.days[0].midnight'));
    });

    test('an unknown day_type is refused', () {
      final input = _input();
      daysOf(input)[1]['day_type'] = 'holiday';
      expect(() => validate(input), invalidAt('signals.days[1].day_type'));
    });

    test('an empty date is refused', () {
      final input = _input();
      daysOf(input)[0]['date'] = '';
      expect(() => validate(input), invalidAt('signals.days[0].date'));
    });

    test('an entry without a rule is refused', () {
      final input = _input();
      daysOf(input)[4].remove('rule');
      expect(() => validate(input), invalidAt('signals.days[4].rule'));
    });

    test('signals.day_type on scheduling is ignored: the validator drops it '
        'and the script reads nil', () {
      final input = _input();
      signalsOf(input)['day_type'] = 'non_workday';
      expect(signalsOf(validate(input)).containsKey('day_type'), isFalse);
      const source = '''
function schedule(input)
  local t = input.signals.day_type == nil and "nil" or input.signals.day_type
  return { triggers = { { trigger_at = input.now, tag = t } } }
end
''';
      final triggers = triggersOf(
        runtime.run(ScriptKind.scheduling, source, input),
      );
      expect(triggers.single['tag'], 'nil');
    });
  });

  group('the script', () {
    test('midnight reaches Lua as local epoch seconds (an integer)', () {
      final r = runtime.run(
        ScriptKind.scheduling,
        perDay('day.midnight', tag: 'tostring(day.midnight)'),
        _input(),
      );
      final triggers = triggersOf(r);
      expect(
        [for (final t in triggers) t['tag']],
        [
          for (var d = 2; d <= 6; d++)
            '${DateTime.utc(2026, 12, d).millisecondsSinceEpoch ~/ 1000}',
        ],
      );
      expect(
        [for (final t in triggers) t['trigger_at']],
        [for (var d = 2; d <= 6; d++) DateTime.utc(2026, 12, d)],
      );
    });

    test('at_clock(day.midnight, day.rule.wake_time) is the wake time of '
        'that day', () {
      final r = runtime.run(
        ScriptKind.scheduling,
        perDay('at_clock(day.midnight, day.rule.wake_time)'),
        _input(),
      );
      expect(
        [for (final t in triggersOf(r)) t['trigger_at']],
        [
          DateTime.utc(2026, 12, 2, 7, 30), // Wednesday
          DateTime.utc(2026, 12, 3, 7, 30), // Thursday
          DateTime.utc(2026, 12, 4, 7, 30), // Friday
          DateTime.utc(2026, 12, 5, 9), // Saturday
          DateTime.utc(2026, 12, 6, 9), // Sunday
        ],
      );
    });

    test('day.day_type and day.date reach the script', () {
      final r = runtime.run(
        ScriptKind.scheduling,
        perDay('day.midnight', tag: 'day.date .. "/" .. day.day_type'),
        _input(),
      );
      expect(
        [for (final t in triggersOf(r)) t['tag']],
        [
          '2026-12-02/workday',
          '2026-12-03/workday',
          '2026-12-04/workday',
          '2026-12-05/non_workday',
          '2026-12-06/non_workday',
        ],
      );
    });

    test('settings.rule stays the workday rule', () {
      const source = '''
function schedule(input)
  return { triggers = { {
    trigger_at = input.now,
    tag = input.settings.rule.wake_time,
  } } }
end
''';
      final r = runtime.run(ScriptKind.scheduling, source, _input());
      expect(triggersOf(r).single['tag'], '07:30');
    });
  });
}

/// A contract-4 scheduling input: `now` Thursday 2026-12-03 10:00 local,
/// horizon 3, wake 07:30 / sleep 22:30 on workdays and 09:00 / 00:30 on
/// non-workdays, the default week.
Map<String, Object?> _input() {
  final schema = Schema.fromJson({
    'type': 'object',
    'fields': [
      {
        'name': 'wake_time',
        'type': {'type': 'string'},
        'format': 'time',
      },
      {
        'name': 'sleep_time',
        'type': {'type': 'string'},
        'format': 'time',
      },
    ],
  });
  const rule = <String, Object?>{
    'wake_time': '07:30',
    'sleep_time': '22:30',
    'wake_time_non_workday': '09:00',
    'sleep_time_non_workday': '00:30',
  };
  final now = DateTime.utc(2026, 12, 3, 10);
  return <String, Object?>{
    'study': <String, Object?>{
      'zone': 'Europe/Stockholm',
      'window': <String, Object?>{
        'start': '2026-11-01T00:00:00.000Z',
        'end': '2027-01-31T00:00:00.000Z',
      },
      'horizon_days': 3,
    },
    'settings': <String, Object?>{
      'id': 's1',
      'scope': 'study',
      'version': 1,
      'state': 'published',
      'rule': ruleForDayType(rule, schema, DayType.workday),
    },
    'signals': <String, Object?>{
      'participant_id': 'p1',
      'enrolment_date': '2026-11-01T09:00:00.000Z',
      'days': schedulingDays(
        nowLocal: now,
        horizonDays: 3,
        days: DayTypes(),
        rule: rule,
        schema: schema,
      ),
    },
    'now': now.toIso8601String(),
    'seed': 7,
  };
}
