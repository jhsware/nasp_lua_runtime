# nasp_lua_runtime — Day types: workdays and non-workdays

> **Version:** 1.2
> **Date:** 2026-12-03
> **Status:** Describes the code as built (runtime 0.18.0, tag `v0.18.0`).
> **Authority:** `nasp_waves_server/docs/design/scripting.md` §9.4 (the
> day-type rules of both hosts). This document describes the part that lives
> in this package.
> **Changed in 1.2 (0.18.0):** the `scheduling` input lists every day of the
> horizon with its type and rule (`signals.days`, contract 4); the host
> makes one run; `mergeDayTyped` and `mergeRegenerateAfter` are removed;
> `signals.day_type` is gone from `scheduling`.
> **Changed in 1.1 (0.17.0):** Saturday and Sunday are the default
> non-workdays in every zone (the zone-based weekend table is removed); a
> participant can state their own week; `wake_time` and `sleep_time` have
> their non-workday variants without a declaration.

---

## 1. Purpose

A participant can have a second wake time and sleep time for non-workdays.
By default the non-workdays are Saturday and Sunday, for everyone. The
participant can set their own week (which weekdays are non-workdays), in the
mobile app or through the study team, and can still change the type of a
single day in the mobile app. Every bundle whose settings schema has
`wake_time` / `sleep_time` has the non-workday times; no bundle has to
declare them.

The round scripts do not change. A `question_selection` or `follow_up`
script still reads `wake_time` and `sleep_time` from `settings.rule`; the
host gives it the rule of the round's day, and the type of that day in the
optional `signals.day_type`, which an older script ignores.

The scheduling part plans the whole horizon in one run. Its input lists
every day of the horizon with the participant's type of that date and the
rule of that date (`signals.days`, contract 4), so a script places each
day's triggers from that day's own wake and sleep times, and can vary on
the type of a date ("fewer beeps on non-workdays", "the evening before a
workday"). The server's simulation and the phone must build the same list,
so the rules live here, next to `LocalTimeCodec` and the tz data, and ride
on the tag.

## 2. The rules

1. **Day type.** A participant's day has a day type: `workday` or
   `non_workday` (the wire strings; `DayType`).
2. **Default.** Saturday and Sunday are non-workdays and every other weekday
   is a workday, in every zone (`defaultNonWorkdayWeekdays`, §3).
3. **The participant's week and single dates.** A participant's week is a
   set of non-workday weekdays; it replaces the default. An override is a
   map of local date (`YYYY-MM-DD`) to day type; an entry wins over the week
   and over the default. So the order is: the date, else the week, else the
   default (`DayTypes`, §3).
4. **Variant fields.** In a settings schema, a top-level field named
   `<base>_non_workday` is the non-workday variant of the top-level field
   `<base>` when both have the same type and format (for example
   `wake_time_non_workday` for `wake_time`). A `_non_workday` field without
   such a base is an ordinary field. `wake_time` and `sleep_time`
   (`dayTypedSettingNames`) have their variant automatically when they are a
   `string` with `format: time` and the schema declares no field of the
   variant's name; a declared field always wins (§4).
5. **The rule a script sees.** `ruleForDayType(rule, schema, type)`: a copy
   of `rule` without any variant key; for `non_workday`, each base takes the
   variant's value when the rule has a non-null one. Without a schema, or
   without variants, the rule is returned unchanged. A script never sees a
   variant key (§4).
6. **The day of a moment.** A participant's day starts at its wake time:
   the rule key `wake_time` as `HH:mm` (00:00 when absent or not `HH:mm`). A
   local time `t` belongs to the calendar date of `t` when its clock time is
   at or after the wake time of that date (from the rule of that date's own
   type), else to the date before. So 00:40 after a late evening belongs to
   the day before (§5).
7. **The scheduling input lists the days.** The `scheduling` input
   (contract 4) has `signals.days`: one entry per local date from the day
   before the date of `now` through the date of `now` + `horizon_days`
   (yesterday is included because a day that started yesterday can still
   be running after midnight), each with its `date`, `midnight`,
   `day_type` and `rule` (`schedulingDays`). `settings.rule` is the
   workday rule. The host makes exactly one run (§6).
8. **`signals.day_type`.** An optional string, `workday` or `non_workday`,
   on the round kinds only: `question_selection`, `follow_up`,
   `question_follow_up` and `question_dynamic`. It is the type of the day
   (rule 6) of the round, and their `settings.rule` is the rule of that
   type. `scheduling` has none since contract 4 (§7).

## 3. The week (rules 2 and 3)

The weekdays are ISO weekdays, 1 = Monday to 7 = Sunday: the numbering of
`local_time(ts).weekday` and of Dart's `DateTime.weekday`.

- `const Set<int> defaultNonWorkdayWeekdays = {6, 7}`: the non-workdays of a
  participant who has no week of their own, in every zone.
- `DayTypes({Set<int>? nonWorkdayWeekdays, Map<String, DayType> overrides =
  const {}})`:
  - `nonWorkdayWeekdays` null: the participant has no week, and the field
    `nonWorkdayWeekdays` is `defaultNonWorkdayWeekdays`. Otherwise the field
    is an unmodifiable copy of the values that are 1..7 (another value is
    dropped). An empty set is a week too: every weekday is a workday.
  - `overrides`: an unmodifiable copy of the entries whose key is a strict
    `YYYY-MM-DD` date that exists; another key (`2026-12-5`, `2026-02-30`,
    ...) is ignored, not an error: the hosts validate the overrides where
    they accept them.
  - `of(localDate)`: the override of the date, else `non_workday` when the
    weekday is in `nonWorkdayWeekdays`, else `workday`. Only the date
    fields are read.
- `static Set<int>? DayTypes.parseWeekdays(Object? value)`: the wire value
  `non_workdays`. A `List` of distinct whole numbers 1..7 gives an
  unmodifiable set (a `num` without a fraction counts, so `6.0` is `6`); an
  empty list gives an empty set. Anything else gives null: not a list (a
  string `"6,7"`, a number, a map, a set), an item that is not a number, a
  number with a fraction or outside 1..7, a duplicate. A host answers a
  null with its own error (the server with a `400`).

**Why the zone table was removed.** Runtime 0.16.0 took the default from the
country of the zone of the run (a table generated from the CLDR week data
and the tzdb). The product decision of 2026-12-02 is one default for
everyone, Saturday and Sunday, with the participant stating their own week
when it differs. A zone says little about a participant's working week, and
a table that guessed it would disagree with the week the participant
states. The table, its generator and its test are gone.

## 4. Variant fields and the rule a script sees (rules 4 and 5)

A bundle that declares `wake_time` and `sleep_time` as `HH:mm` times:

```json
{"name": "wake_time", "type": {"type": "string"}, "required": true, "nullable": false, "constraint": {"min": "05:00", "max": "11:00"}, "format": "time", "participant_editable": true},
{"name": "sleep_time", "type": {"type": "string"}, "required": true, "nullable": false, "format": "time", "participant_editable": true}
```

has, by `withDayTypeVariants(schema)`, the schema

```json
{"name": "wake_time", ...},
{"name": "wake_time_non_workday", "type": {"type": "string"}, "required": false, "nullable": true, "constraint": {"min": "05:00", "max": "11:00"}, "description": "Wake time on non-workdays. Empty = same as workdays.", "format": "time", "participant_editable": true},
{"name": "sleep_time", ...},
{"name": "sleep_time_non_workday", "type": {"type": "string"}, "required": false, "nullable": true, "description": "Sleep time on non-workdays. Empty = same as workdays.", "format": "time", "participant_editable": true}
```

- `const List<String> dayTypedSettingNames = ['wake_time', 'sleep_time']`:
  the settings that always have a non-workday variant. The names are fixed
  (the start of a participant's day is `wake_time`, §5).
- `Schema? withDayTypeVariants(Schema? schema)`: for each name of
  `dayTypedSettingNames`, in that order, the first top-level field of that
  name qualifies when its `type.type` is `string` and its `format` is
  `time`. When it qualifies and the schema has no top-level field named
  `<name>_non_workday` (of any type), a field is added directly after the
  base: that name, the base's `type`, `required: false`, `nullable: true`,
  the base's `constraint`, `format: time`, the base's `participant_editable`,
  no `default`, no `from_question`, and the description above. Nothing is
  added for a base of another type or format, for a nested field, or when a
  field of the variant's name is declared; a declared field of another type
  or format then blocks the automatic one and is not a variant (it passes
  to the script as an ordinary field). The result is `schema` itself when
  nothing is added, else a new `Schema` with the fields in order; null for
  null. The added fields pass `Schema.fromJson` (`participant_editable` is
  valid on a `string` with `format: time`).
- `nonWorkdayVariants(Schema? schema) -> Map<String, String>`: base name to
  variant name, in the order of the variant fields of
  `withDayTypeVariants(schema)`, so the declared and the automatic ones. A
  top-level field `X_non_workday` counts when `X` is a top-level field with
  the same type kind (`TypeSpec.type`) and the same `Field.format`. Any kind
  of field can have a declared variant (a `time` string, an `int`, a
  `time_span` object, ...). Empty for a null schema.
- `ruleForDayType(rule, schema, type) -> Map<String, Object?>`: always a new
  map (a shallow copy); `rule` is never changed.
  - Every variant key is left out, for both types.
  - On a non-workday a base takes the variant's value when the variant is
    non-null. A null or absent variant means "the same as the base".
  - The keys keep the order of `rule`. A base that `rule` lacks, with a
    non-null variant, takes the place of the variant on a non-workday.
  - An ordinary `_non_workday` field (no matching base) passes through.
  - Without a schema, or with a schema without a variant (declared or
    automatic), the result equals `rule`.
- `hasDayTypedRule(rule, schema) -> bool`: true when the two results of
  `ruleForDayType` differ. The comparison is structural (maps by their
  entries in any order, lists element by element) and an `int` is never
  equal to a `double`, because a script sees the difference. False without
  variants, and false for a rule without a non-null variant value.

With the rule `{wake_time: 07:30, sleep_time: 23:00, wake_time_non_workday:
09:00}` and the schema above:

| type | the rule a script sees |
|---|---|
| `workday` | `{wake_time: 07:30, sleep_time: 23:00}` |
| `non_workday` | `{wake_time: 09:00, sleep_time: 23:00}` |
## 5. The day of a moment (rule 6)

The wake time of a rule is its key `wake_time` as strict `HH:mm` (two digits
each, 00–23 and 00–59); anything else (absent, `7:30`, `24:00`,
`07:30:00`, a number) is 00:00, which makes the day the calendar date.

- `participantDayOf(local, {days, rule, schema}) -> DateTime`: let D0 be the
  calendar date of `local` and W the wake time of
  `ruleForDayType(rule, schema, days.of(D0))`. The day is D0 when the clock
  time of `local` is at or after W, else the date before D0 (one step back
  only). The result is the date at 00:00 with `isUtc` true.
- `dayTypeAt(local, {days, rule, schema}) -> DayType`:
  `days.of(participantDayOf(...))`. This is what a host sends as
  `signals.day_type` of a round.

The clock time is compared to the microsecond (07:29:59 is before 07:30).
A local time is a `DateTime` whose fields are the wall-clock time, as
`LocalTimeCodec.toLocal` gives it; only the fields are read.

With wake 07:30 on a workday and 09:00 on a non-workday, Saturday and
Sunday non-workdays:

| moment | day | type |
|---|---|---|
| Saturday 08:00 | Friday | `workday` |
| Saturday 09:00 | Saturday | `non_workday` |
| Monday 00:40 | Sunday | `non_workday` |
| Monday 07:29 | Sunday | `non_workday` |
| Monday 07:30 | Monday | `workday` |

`DayTypes` (§3) holds rules 2 and 3: `of(localDate)` reads only the date
fields. `DayTypes.keyOf(date)` gives the override key of a date.

## 6. The scheduling input lists the days (rule 7)

The scheduling part plans the whole horizon in one run. Contract 4 gives it
every day of the horizon in `signals.days`, so each day has its own wake and
sleep times and its own type.

```dart
List<Map<String, Object?>> schedulingDays({
  required DateTime nowLocal,          // `now` as a local time (LocalTimeCodec.toLocal)
  required int horizonDays,            // study.horizon_days
  required DayTypes days,              // the participant's week and overrides
  required Map<String, Object?> rule,  // the full rule, variant keys included
  required Schema? schema,             // the bundle's settings schema
})
```

It returns one entry per local date, ascending, from the day before the
date of `nowLocal` through the date of `nowLocal` + `horizonDays`: that is
`horizonDays + 2` entries. Each entry is a new map with the keys in this
order, so both hosts serialise it the same way:

| key | value |
|---|---|
| `date` | the date, `YYYY-MM-DD` (`DayTypes.keyOf`) |
| `midnight` | 00:00 of the date as the ISO-8601 string with `Z` of the local time (`2026-12-05T00:00:00.000Z`), the form of every timestamp of an input; the script sees local epoch seconds |
| `day_type` | `days.of(date).wire`: the override, else the week, else Saturday and Sunday |
| `rule` | `ruleForDayType(rule, schema, days.of(date))`: every variant resolved, no variant key |

**Why yesterday.** A participant's day that started yesterday can still be
running after midnight, when the sleep time is after midnight. At Sunday
00:05 with a Saturday sleep time of 00:30, only Saturday's entry can place
the beep before sleep at 00:10.

The dates are calendar arithmetic on the date of `nowLocal`
(`DateTime.utc(y, m, d + i)`), so a DST change in the zone of the run does
not move them; consecutive `midnight`s are always 86400 local seconds apart.
`schedulingDays` throws `ArgumentError` for a negative `horizonDays`.

The host procedure for one scheduling run:

1. Resolve `rule` (with the variant keys) and the bundle's settings
   `schema`, and build `days = DayTypes(nonWorkdayWeekdays: <the
   participant's week, or null>, overrides: <the participant's
   overrides>)`. The host passes the schema as the bundle declares it; the
   functions add the automatic variants themselves.
2. Send `settings.rule = ruleForDayType(rule, schema, DayType.workday)`
   (the workday rule, no variant key) and `signals.days = schedulingDays(...)`
   with the local `now` of the run.
3. Make exactly one run.

A script places the triggers of each day from that day's entry:

```lua
for _, day in ipairs(input.signals.days) do
  local wake = at_clock(day.midnight, day.rule.wake_time)
  local sleep = at_clock(day.midnight, day.rule.sleep_time)
  if sleep <= wake then sleep = add_days(sleep, 1) end
  -- ... place the beeps of this day between wake and sleep
  if day.day_type == "non_workday" then
    -- ... a non-workday variation
  end
end
```

**Worked example** (`test/scheduling_v4_e2e_test.dart`). Wake 07:30 /
sleep 22:30 on workdays, wake 09:00 / sleep 00:30 on non-workdays, the
default week, `now` Thursday 2026-12-03 10:00, horizon 5. Per day the script
places a fixed 08:00 beep, a beep 30 minutes after wake, a "weekend" beep at
12:00 on a non-workday only and a beep 20 minutes before sleep, and skips
every beep at or before `now`. Friday to Monday:

| day | beeps (local time) |
|---|---|
| Friday (workday) | Fri 08:00 fixed, Fri 08:00 wake, Fri 22:10 sleep |
| Saturday (non-workday) | Sat 08:00 fixed, Sat 09:30 wake, Sat 12:00 weekend, **Sun 00:10** sleep |
| Sunday (non-workday) | Sun 08:00 fixed, Sun 09:30 wake, Sun 12:00 weekend, **Mon 00:10** sleep |
| Monday (workday) | Mon 08:00 fixed, Mon 08:00 wake, Mon 22:10 sleep |

Every day has exactly one fixed 08:00 beep. Under the two-run merge of
0.16.0 / 0.17.0 Saturday had none (the workday run dropped Saturday, and the
non-workday run read Saturday 08:00, before its 09:00 wake, as Friday's) and
Monday had two (Monday's in the workday run, and Sunday's in the non-workday
run because it is before 09:00). Nothing downstream removed the double.

**Why not two runs.** Until 0.18.0 a host made two runs, one with the rule
of each day type, and kept each run's triggers on the days of its type
(`mergeDayTyped`). Besides the dropped and doubled triggers above, the
merged plan was not the output of any single run: a horizon-wide rule (N
beeps a week, randomly chosen days, a minimum gap across midnight) was not
guaranteed, and the two runs' `random()` streams diverged when the number
of draws per day depended on the length of the window. And a script could
not see the type of a given date, only the type the whole run pretended
every day was. Contract 4 removes the merge.

**Why not ask the host per day.** A helper such as `day_of(ts)` would be a
host query. The Lua-to-Dart helpers are synchronous inside
`LuaScriptRuntime.run`, so the answer would come from data loaded before
the run but outside the validated `input`. Then the same source, input,
`now` and seed would no longer fix the output, the server could not
reproduce a phone run from its input, and the data would escape the
contract's validation. `study.horizon_days` already bounds the list, so it
goes in the input.

**Migration for script authors (contract 3 → 4).** A scheduling part pinned
to contract 3 is refused until it is rewritten and saved, as for the
earlier bumps (server `docs/design/scripting.md` §4.5).

| contract 3 | contract 4 |
|---|---|
| `input.settings.rule.wake_time` (the rule of the run's type) | `day.rule.wake_time` for each `day` of `input.signals.days` |
| `at_clock(add_days(input.now, i), wake)` | `at_clock(day.midnight, day.rule.wake_time)` |
| `input.signals.day_type` (the type of the whole run) | `day.day_type` (the type of that date) |
| two runs, merged by the host | one run; the script decides per day |

`input.settings.rule` is still there and is the workday rule, so a value
that does not depend on the day can still be read from it.

## 7. `signals.day_type` (rule 8)

The last field of the `signals` group of `question_selection`,
`follow_up`, `question_follow_up` and `question_dynamic`:

```json
{"name": "day_type", "type": {"type": "enum", "values": ["workday", "non_workday"]}, "required": false, "nullable": true}
```

The schema expresses an enumeration of strings as a type
(`TypeSpec.enumeration`, as `trigger.type`), built from `dayTypeWireValues`.
A value outside the two strings is `inputInvalid` at `signals.day_type`;
absent or null reaches Lua as nil.

| kind | `signals.day_type` | `settings.rule` |
|---|---|---|
| `question_selection` | `dayTypeAt(trigger time)` | the rule of that type |
| `follow_up` | `dayTypeAt` of the answered round | the rule of that type |
| `question_follow_up` | `dayTypeAt` of the presentation | (no settings) |
| `question_dynamic` | `dayTypeAt` of the presentation | (no settings) |

`scheduling` has no `signals.day_type` since contract 4: the type of each
date is `signals.days[i].day_type` (§6). The validator drops an input key
that the descriptor does not declare, so a `day_type` that a host still
sends on `scheduling` never reaches the script; it is not an error. The
other kinds keep their versions: `question_selection` and `follow_up` at 3,
the branch kinds at 2. A host that knows no day types sends no `day_type`.

## 8. The API

All exported from `package:nasp_lua_runtime/nasp_lua_runtime.dart`:

```dart
// lib/src/day_types.dart (rules 1-5)
enum DayType { workday('workday'), nonWorkday('non_workday');
  final String wire; static DayType? tryParse(Object? value); }
final List<String> dayTypeWireValues; // ['workday', 'non_workday']
const String nonWorkdaySuffix = '_non_workday';
const Set<int> defaultNonWorkdayWeekdays = {6, 7};
class DayTypes {
  DayTypes({Set<int>? nonWorkdayWeekdays,
      Map<String, DayType> overrides = const {}});
  final Set<int> nonWorkdayWeekdays; // the week or the default, unmodifiable
  final Map<String, DayType> overrides; // the valid keys, unmodifiable
  DayType of(DateTime localDate);
  static Set<int>? parseWeekdays(Object? value);
  static String keyOf(DateTime localDate);
  static bool isDateKey(String key);
}
const List<String> dayTypedSettingNames = ['wake_time', 'sleep_time'];
Schema? withDayTypeVariants(Schema? schema);
Map<String, String> nonWorkdayVariants(Schema? schema);
Map<String, Object?> ruleForDayType(
    Map<String, Object?> rule, Schema? schema, DayType type);
bool hasDayTypedRule(Map<String, Object?> rule, Schema? schema);

// lib/src/day_typed_merge.dart (rule 6; the name is historical)
DateTime participantDayOf(DateTime local,
    {required DayTypes days, required Map<String, Object?> rule,
     required Schema? schema});
DayType dayTypeAt(DateTime local,
    {required DayTypes days, required Map<String, Object?> rule,
     required Schema? schema});

// lib/src/scheduling_days.dart (rule 7)
List<Map<String, Object?>> schedulingDays({required DateTime nowLocal,
    required int horizonDays, required DayTypes days,
    required Map<String, Object?> rule, required Schema? schema});
```

`hasDayTypedRule` is true when the two rules of rule 5 differ. The hosts
report it as `day_typed`; since 0.18.0 it no longer decides how many runs a
host makes.

## 9. Compatibility

0.18.0 is a **breaking** release:

- The `scheduling` contract is 4. `signals.days` is required, so an input
  of contract 3 is `inputInvalid` at `signals.days`. A scheduling part
  pinned to contract 3 is refused until it is rewritten (§6, migration).
- `signals.day_type` is gone from `scheduling`; the other kinds keep it.
- `mergeDayTyped` and `mergeRegenerateAfter` are removed. A host makes one
  run.
- The output of `scheduling`, every other contract, the validator, the
  marshaller and the sandbox are unchanged.

The day-type rules ride on the tag: the server and the phone must pin the
same tag, so both move to `v0.18.0` together.

0.17.0 was not source compatible with 0.16.0: `DayTypes(zone:)`,
`DayTypes.zone`, `DayTypes.weekendWeekdays`, `weekendWeekdaysOf`,
`weekendExceptions` and `defaultWeekendWeekdays` are gone.

## 10. The tests

- `test/day_types_test.dart`: rules 1-3 (the default over a full week, the
  participant's week, an empty week, values outside 1..7, the copies are
  unmodifiable, `parseWeekdays`, the overrides over the default and over a
  week in both directions, malformed keys).
- `test/day_type_variants_test.dart`: rules 4 and 5 (declared and
  automatic variants, the rule of each type, the input map unchanged,
  `hasDayTypedRule`).
- `test/day_type_automatic_variants_test.dart`: `withDayTypeVariants` (the
  added fields, their place and their wire shape, the round trip through
  `Schema.fromJson`, a declared variant wins, a base of another type or
  format or a nested one gets none, the same instance when nothing is
  added).
- `test/day_typed_merge_test.dart`: rule 6 by the examples of §5, the
  overrides, a rule without variants, a rule without `wake_time`, an
  invalid `wake_time`, instants converted with `LocalTimeCodec`.
- `test/scheduling_days_test.dart`: `schedulingDays` (the count, the order
  and the keys, `midnight`, month, year, leap-day and DST boundaries, the
  default week, a week with only Sunday, an override over the week, the
  rule of each day with declared and automatic variants, a rule without
  variants, the input rule unchanged).
- `test/scheduling_contract_v4_test.dart`: contract 4 (the descriptor, a
  valid input, a missing or malformed `signals.days`, a `signals.day_type`
  on scheduling is dropped, `midnight` reaches Lua as local epoch seconds,
  `at_clock(day.midnight, day.rule.wake_time)`).
- `test/scheduling_v4_e2e_test.dart`: the worked example of §6 and
  determinism.
- `test/day_type_signal_test.dart`: rule 8 on each of the four round kinds
  (absent, both values, null, invalid values, the descriptor, the contract
  versions), and that scheduling no longer declares it.

## 11. Differences from the tasks

- **`signals.day_type`** (0.16.0) is `TypeSpec.enumeration` (descriptor
  type `enum`), the mechanism the contracts already use for an enumeration
  of strings (`trigger.type`); the schema has no enum constraint on a
  `string`.
- **Extra public names**: `dayTypeWireValues`, `DayTypes.overrides`,
  `DayTypes.isDateKey`.
- **`parseWeekdays`** (0.17.0) takes a `List` only: a Dart `Set` gives
  null, since a JSON value is never a set.
- **The tests of rules 4 and 5** (0.17.0) moved from
  `test/day_types_test.dart` to `test/day_type_variants_test.dart`, and the
  automatic variants have their own file, to keep each file under 500
  lines.
- **`midnight`** (0.18.0) is the ISO-8601 string with `Z` in the list that
  `schedulingDays` returns, not a `DateTime`: the validator accepts a
  timestamp only in its wire forms (a string with `Z` or a number), and
  the hosts render every other timestamp of an input the same way.
- **`day_typed_merge.dart`** (0.18.0) keeps its name; it now holds rule 6
  only. Renaming it to `participant_day.dart` needs a file deletion, which
  is left for a later clean-up.
- **`signals.day_type` on scheduling** (0.18.0) is dropped by the
  validator, not refused: the validator drops every undeclared key.