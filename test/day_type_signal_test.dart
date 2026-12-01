import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// `signals.day_type` (0.16.0, day types rule 8): an optional, nullable
/// enumeration (`workday`, `non_workday`) on every contract with a `signals`
/// group. Additive: no contract version changes.
void main() {
  const runtime = LuaScriptRuntime();

  // The day type as the script reads it: "nil" when absent or null.
  const read =
      '(input.signals.day_type == nil and "nil" or input.signals.day_type)';

  final kinds = <_Kind>[
    _Kind(
      ScriptKind.scheduling,
      _schedulingInput,
      'function schedule(input) return { triggers = { '
      '{ trigger_at = input.now, tag = $read } } } end',
      (out) => ((out['triggers'] as List).single as Map)['tag'],
    ),
    _Kind(
      ScriptKind.questionSelection,
      _questionSelectionInput,
      'function select_questions(input) '
      'return { items = {}, reason = $read } end',
      (out) => out['reason'],
    ),
    _Kind(
      ScriptKind.followUp,
      _followUpInput,
      'function follow_up(input) return { follow_up = '
      '{ trigger_in_seconds = 60, tag = $read } } end',
      (out) => (out['follow_up'] as Map)['tag'],
    ),
    _Kind(
      ScriptKind.questionFollowUp,
      _questionFollowUpInput,
      'function follow_up_questions(input) return { reason = $read } end',
      (out) => out['reason'],
    ),
    _Kind(
      ScriptKind.questionDynamic,
      _questionDynamicInput,
      'function dynamic_questions(input) return { reason = $read } end',
      (out) => out['reason'],
    ),
  ];

  test('every contract with a signals group is covered', () {
    final withSignals = [
      for (final kind in ScriptKind.values)
        if (contractFor(kind)!.input.fields.any((f) => f.name == 'signals'))
          kind,
    ];
    expect(withSignals, [for (final k in kinds) k.kind]);
  });

  test('the additive change keeps every contract version', () {
    expect(schedulingContractVersion, 3);
    expect(questionSelectionContractVersion, 3);
    expect(followUpContractVersion, 3);
    expect(questionFollowUpContractVersion, 2);
    expect(questionDynamicContractVersion, 2);
  });

  for (final k in kinds) {
    group(k.kind.id, () {
      Map<String, Object?> input([Object? dayType = _absent]) {
        final input = k.input();
        if (!identical(dayType, _absent)) {
          (input['signals'] as Map<String, Object?>)['day_type'] = dayType;
        }
        return input;
      }

      Map<String, Object?> signalsOf(Map<String, Object?> validated) =>
          validated['signals'] as Map<String, Object?>;

      Map<String, Object?> validate(Map<String, Object?> raw) =>
          contractFor(k.kind)!.input.validate(raw, part: k.kind, input: true);

      test('an input without day_type validates as before', () {
        final out = validate(input());
        expect(signalsOf(out).containsKey('day_type'), isFalse);
        final r = runtime.run(k.kind, k.source, input());
        expect(r.ok, isTrue, reason: '${r.error}');
        expect(k.readBack(r.output!), 'nil');
      });

      for (final type in dayTypeWireValues) {
        test('day_type = $type validates and the script reads it', () {
          expect(signalsOf(validate(input(type)))['day_type'], type);
          final r = runtime.run(k.kind, k.source, input(type));
          expect(r.ok, isTrue, reason: '${r.error}');
          expect(k.readBack(r.output!), type);
        });
      }

      test('day_type = null is accepted and reaches Lua as nil', () {
        final out = validate(input(null));
        expect(signalsOf(out).containsKey('day_type'), isTrue);
        expect(signalsOf(out)['day_type'], isNull);
        final r = runtime.run(k.kind, k.source, input(null));
        expect(r.ok, isTrue, reason: '${r.error}');
        expect(k.readBack(r.output!), 'nil');
      });

      for (final bad in <Object>['holiday', 'Workday', 'nonWorkday', '', 1]) {
        test('day_type = ${bad is String ? '"$bad"' : bad} is inputInvalid '
            'at signals.day_type', () {
          final r = runtime.run(k.kind, k.source, input(bad));
          expect(r.ok, isFalse);
          expect(r.error!.type, ScriptErrorType.inputInvalid);
          expect(r.error!.path, 'signals.day_type');
        });
      }

      test('the descriptor lists day_type as an optional enumeration, last '
          'in signals', () {
        final json = contractFor(k.kind)!.toJson();
        final signals = ((json['input'] as Map)['fields'] as List)
            .cast<Map>()
            .firstWhere((f) => f['name'] == 'signals');
        final fields = ((signals['type'] as Map)['fields'] as List).cast<Map>();
        final dayType = fields.last;
        expect(dayType['name'], 'day_type');
        expect(dayType['required'], isFalse);
        expect(dayType['nullable'], isTrue);
        expect(dayType['type'], {
          'type': 'enum',
          'values': ['workday', 'non_workday'],
        });
      });
    });
  }
}

/// A marker for "leave day_type out of the input".
const Object _absent = Object();

/// One contract kind: a valid input without day_type, a script that returns
/// the day type it reads, and where the output carries it back.
class _Kind {
  _Kind(this.kind, this.input, this.source, this.readBack);

  final ScriptKind kind;
  final Map<String, Object?> Function() input;
  final String source;
  final Object? Function(Map<String, Object?> output) readBack;
}

Map<String, Object?> _schedulingInput() => {
  'study': <String, Object?>{
    'zone': 'Europe/Stockholm',
    'window': <String, Object?>{
      'start': '2026-01-01T00:00:00Z',
      'end': '2026-12-31T00:00:00Z',
    },
    'horizon_days': 7,
  },
  'settings': <String, Object?>{
    'id': 's1',
    'scope': 'study',
    'version': 1,
    'state': 'published',
    'rule': <String, Object?>{'wake_time': '07:30'},
  },
  'signals': <String, Object?>{
    'participant_id': 'p1',
    'enrolment_date': '2026-01-01T09:00:00Z',
  },
  'now': '2026-06-01T00:00:00Z',
};

Map<String, Object?> _questionSelectionInput() => {
  'study': <String, Object?>{
    'zone': 'Europe/Stockholm',
    'question_sets': <Object?>[
      <String, Object?>{'id': 'set1', 'name': 'Daily', 'state': 'published'},
    ],
    'questions': <Object?>[
      <String, Object?>{'id': 'q1', 'question_set_id': 'set1'},
    ],
  },
  'signals': <String, Object?>{'participant_id': 'p1', 'answers': <Object?>[]},
  'trigger': <String, Object?>{
    'time': '2026-06-01T09:00:00Z',
    'tag': 'morning',
  },
  'seed': 42,
};

Map<String, Object?> _round() => {
  'scheduled_at': '2026-06-01T09:00:00Z',
  'answered_at': '2026-06-01T09:05:00Z',
  'delta_seconds': 300,
  'type': 'beep',
  'tag': 'morning',
  'answers': <Object?>[
    <String, Object?>{
      'question_id': 'q1',
      'values': <Object?>['3'],
      'answered_at': '2026-06-01T09:05:00Z',
    },
  ],
};

Map<String, Object?> _followUpInput() => {
  'study': <String, Object?>{'zone': 'Europe/Stockholm'},
  'signals': <String, Object?>{
    'participant_id': 'p1',
    'current_round': _round(),
    'recent_rounds': <Object?>[_round()],
    'schedule': <Object?>[
      <String, Object?>{
        'trigger_at': '2026-06-01T09:00:00Z',
        'tag': 'morning',
        'type': 'beep',
        'answered': true,
        'answered_at': '2026-06-01T09:05:00Z',
        'delta_seconds': 300,
      },
    ],
  },
  'now': '2026-06-01T09:05:00Z',
  'seed': 42,
};

Map<String, Object?> _questionFollowUpInput() => {
  'question': <String, Object?>{
    'id': 'bq1',
    'root_question_id': 'r1',
    'questions': <Object?>[
      <String, Object?>{
        'id': 'r1',
        'role': 'root',
        'type': 'likert',
        'tags': <Object?>[],
        'position': 0,
      },
    ],
  },
  'signals': <String, Object?>{
    'participant_id': 'p1',
    'answers': <Object?>[
      <String, Object?>{
        'question_id': 'r1',
        'values': <Object?>['4'],
        'answered_at': '2026-06-01T09:05:00Z',
      },
    ],
  },
  'now': '2026-06-01T09:05:00Z',
  'zone': 'Europe/Stockholm',
  'seed': 42,
};

Map<String, Object?> _questionDynamicInput() => {
  'question': <String, Object?>{
    'id': 'bq1',
    'root_question_id': 'r1',
    'questions': <Object?>[
      <String, Object?>{
        'id': 'r1',
        'role': 'root',
        'type': 'text',
        'tags': <Object?>[],
        'position': 0,
        'dynamic': true,
        'text': 'How are you?',
        'options': <Object?>[],
      },
    ],
  },
  'step': <String, Object?>{
    'index': 0,
    'question_ids': <Object?>['r1'],
  },
  'signals': <String, Object?>{
    'participant_id': 'p1',
    'answers': <Object?>[],
    'earlier_presentations': <Object?>[],
  },
  'now': '2026-06-01T09:05:00Z',
  'zone': 'Europe/Stockholm',
  'seed': 42,
};
