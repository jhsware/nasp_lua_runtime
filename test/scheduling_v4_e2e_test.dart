import 'package:nasp_lua_runtime/nasp_lua_runtime.dart';
import 'package:test/test.dart';

/// End to end (contract 4, 0.18.0): a real scheduling script that loops over
/// `input.signals.days`, run once with an input built by [schedulingDays].
///
/// The rule: wake 07:30 / sleep 22:30 on workdays, wake 09:00 / sleep 00:30
/// on non-workdays, the default week (Saturday and Sunday are non-workdays).
/// `now` is Thursday 2026-12-03 10:00 local and the horizon is 5 days, so
/// the days are Wednesday 12-02 (yesterday) to Tuesday 12-08.
///
/// Per day the script places a fixed 08:00 beep, a beep 30 minutes after
/// the wake time, a "weekend" beep at 12:00 on a non-workday only, and a
/// beep 20 minutes before the sleep time (on the next date when the sleep
/// time is after midnight). It skips every beep at or before `now`. The tag
/// is the date of the participant's day and the kind of the beep.
///
/// Under the two-run merge of 0.16.0 / 0.17.0 the fixed 08:00 beep was
/// dropped on Saturday (before the non-workday wake, so the non-workday run
/// read it as Friday's; the workday run dropped Saturday) and doubled on
/// Monday (after the workday wake, and before the non-workday wake so the
/// non-workday run read it as Sunday's).
void main() {
  const runtime = LuaScriptRuntime();

  const source = '''
function schedule(input)
  local triggers = {}
  local function beep(at, day, kind)
    if at > input.now then
      triggers[#triggers + 1] = { trigger_at = at, tag = day.date .. " " .. kind }
    end
  end
  for _, day in ipairs(input.signals.days) do
    local wake = at_clock(day.midnight, day.rule.wake_time)
    local sleep = at_clock(day.midnight, day.rule.sleep_time)
    if sleep <= wake then sleep = add_days(sleep, 1) end
    beep(at_clock(day.midnight, "08:00"), day, "fixed")
    beep(add_seconds(wake, 30 * 60), day, "wake")
    if day.day_type == "non_workday" then
      beep(at_clock(day.midnight, "12:00"), day, "weekend")
    end
    beep(add_seconds(sleep, -20 * 60), day, "sleep")
  end
  return { triggers = triggers }
end
''';

  final settingsSchema = Schema.fromJson({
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

  Map<String, Object?> input(DateTime now, {int horizonDays = 5}) => {
    'study': <String, Object?>{
      'zone': 'Europe/Stockholm',
      'window': <String, Object?>{
        'start': '2026-11-01T00:00:00.000Z',
        'end': '2027-01-31T00:00:00.000Z',
      },
      'horizon_days': horizonDays,
    },
    'settings': <String, Object?>{
      'id': 's1',
      'scope': 'study',
      'version': 1,
      'state': 'published',
      'rule': ruleForDayType(rule, settingsSchema, DayType.workday),
    },
    'signals': <String, Object?>{
      'participant_id': 'p1',
      'enrolment_date': '2026-11-01T09:00:00.000Z',
      'days': schedulingDays(
        nowLocal: now,
        horizonDays: horizonDays,
        days: DayTypes(),
        rule: rule,
        schema: settingsSchema,
      ),
    },
    'now': now.toIso8601String(),
    'seed': 7,
  };

  /// The triggers of one run as `MM-DD HH:mm <tag>` lines.
  List<String> run(DateTime now, {String script = source}) {
    final r = runtime.run(
      ScriptKind.scheduling,
      script,
      input(now),
      now: now,
      seed: 7,
    );
    expect(r.ok, isTrue, reason: '${r.error}');
    return [
      for (final t in (r.output!['triggers'] as List).cast<Map>())
        '${_clock(t['trigger_at'] as DateTime)} ${t['tag']}',
    ];
  }

  final thursday = DateTime.utc(2026, 12, 3, 10);

  test('one run gives every day its own beeps', () {
    expect(run(thursday), [
      // Thursday: the morning beeps are before now.
      '12-03 22:10 2026-12-03 sleep',
      // Friday (workday).
      '12-04 08:00 2026-12-04 fixed',
      '12-04 08:00 2026-12-04 wake',
      '12-04 22:10 2026-12-04 sleep',
      // Saturday (non-workday); its sleep beep is on Sunday's date.
      '12-05 08:00 2026-12-05 fixed',
      '12-05 09:30 2026-12-05 wake',
      '12-05 12:00 2026-12-05 weekend',
      '12-06 00:10 2026-12-05 sleep',
      // Sunday (non-workday); its sleep beep is on Monday's date.
      '12-06 08:00 2026-12-06 fixed',
      '12-06 09:30 2026-12-06 wake',
      '12-06 12:00 2026-12-06 weekend',
      '12-07 00:10 2026-12-06 sleep',
      // Monday (workday).
      '12-07 08:00 2026-12-07 fixed',
      '12-07 08:00 2026-12-07 wake',
      '12-07 22:10 2026-12-07 sleep',
      // Tuesday (workday), the last day of the horizon.
      '12-08 08:00 2026-12-08 fixed',
      '12-08 08:00 2026-12-08 wake',
      '12-08 22:10 2026-12-08 sleep',
    ]);
  });

  test('Friday to Monday: exactly one fixed 08:00 beep a day', () {
    final beeps = run(thursday);
    for (final date in ['12-04', '12-05', '12-06', '12-07']) {
      expect(
        beeps.where((b) => b.startsWith('$date 08:00') && b.endsWith('fixed')),
        hasLength(1),
        reason: date,
      );
    }
  });

  test('Saturday has its 08:00 beep (the old merge dropped it)', () {
    expect(run(thursday), contains('12-05 08:00 2026-12-05 fixed'));
  });

  test('Monday has one 08:00 fixed beep, not two (the old merge doubled '
      'it)', () {
    expect(
      run(thursday).where((b) => b == '12-07 08:00 2026-12-07 fixed'),
      hasLength(1),
    );
  });

  test("Sunday's 00:10 beep belongs to Saturday's day", () {
    final beeps = run(thursday);
    expect(beeps, contains('12-06 00:10 2026-12-05 sleep'));
    expect(beeps.where((b) => b.startsWith('12-06 00:10')), hasLength(1));
  });

  test('the weekend beep appears only on Saturday and Sunday', () {
    expect(run(thursday).where((b) => b.endsWith('weekend')), [
      '12-05 12:00 2026-12-05 weekend',
      '12-06 12:00 2026-12-06 weekend',
    ]);
  });

  test("yesterday's day can still be running after midnight", () {
    // Sunday 00:05: Saturday's day runs until its sleep at 00:30, so its
    // 00:10 beep is still ahead. Only yesterday's entry can place it.
    final sunday = DateTime.utc(2026, 12, 6, 0, 5);
    expect(run(sunday).first, '12-06 00:10 2026-12-05 sleep');
  });

  test('the same input and seed give the same output', () {
    expect(run(thursday), run(thursday));
    // With randomness too: the seed of the run fixes random().
    final jittered = source.replaceFirst(
      'add_seconds(wake, 30 * 60)',
      'add_seconds(wake, (30 + random(0, 10)) * 60)',
    );
    expect(jittered, isNot(source));
    final first = run(thursday, script: jittered);
    expect(run(thursday, script: jittered), first);
    expect(first, hasLength(18));
  });
}

/// `MM-DD HH:mm` of a local time.
String _clock(DateTime local) =>
    '${_two(local.month)}-${_two(local.day)} '
    '${_two(local.hour)}:${_two(local.minute)}';

String _two(int value) => value.toString().padLeft(2, '0');
