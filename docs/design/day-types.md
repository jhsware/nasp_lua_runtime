# nasp_lua_runtime — Day types: workdays and non-workdays

> **Version:** 1.1
> **Date:** 2026-12-02
> **Status:** Describes the code as built (runtime 0.17.0, tag `v0.17.0`).
> **Authority:** `nasp_waves_server/docs/design/scripting.md` §9.4 (the
> day-type rules of both hosts). This document describes the part that lives
> in this package.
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

The scripts do not change. A script still reads only `wake_time` and
`sleep_time` from `settings.rule`; the host decides which pair it gets. The
host can also tell the script the type of the day in the optional
`signals.day_type`, which an older script ignores.

The scheduling part runs once for the whole planning horizon with one
`settings.rule`, so a host cannot give it different times per day. It makes
two runs instead, one per day type, and keeps the triggers of each run on
the days of its type. The server's simulation and the phone must decide this
the same way, so the rules live here, next to `LocalTimeCodec` and the tz
data, and ride on the tag.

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
7. **Day-typed scheduling.** When the two rules of rule 5 are equal, the
   host makes one run, as before. Otherwise it makes two runs with the same
   input and seed, differing only in `settings.rule` and
   `signals.day_type`. Each run is read in its own day structure: in the
   run of type P, a trigger at `t` belongs to the calendar date of `t` when
   its clock time is at or after that run's wake time, else to the date
   before; the host keeps the trigger only when that date has type P. The
   kept triggers are ordered by time; `regenerate_after` is the earlier of
   the two when both are set, else the one that is set. If either run fails
   the whole run fails (§6).
8. **`signals.day_type`.** An optional string, `workday` or `non_workday`,
   on every contract with a `signals` group. On `scheduling` it is the type
   of the run; on the other kinds it is the type of the day (rule 6) of the
   round, and their `settings.rule` is the rule of that type. Additive: no
   contract version changes (§7).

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

## 6. Day-typed scheduling (rule 7)

The host procedure for one scheduling run:

1. Resolve `rule` (with the variant keys) and the bundle's settings
   `schema`, and build `days = DayTypes(nonWorkdayWeekdays: <the
   participant's week, or null>, overrides: <the participant's
   overrides>)`. The host passes the schema as the bundle declares it; the
   functions add the automatic variants themselves.
2. When `hasDayTypedRule(rule, schema)` is false, make one run, as before,
   with `settings.rule = ruleForDayType(rule, schema, DayType.workday)` (the
   rule without variant keys) and no `signals.day_type`.
3. Otherwise make two runs with the same input and the same seed: the run
   of type P has `settings.rule = ruleForDayType(rule, schema, P)` and
   `signals.day_type = P.wire`. If either run fails, the whole run fails.
4. Keep `mergeDayTyped<T>(workday: ..., nonWorkday: ..., localTimeOf: ...,
   days: days, rule: rule, schema: schema)` and
   `mergeRegenerateAfter(workdayRegenerateAfter, nonWorkdayRegenerateAfter)`.

`mergeDayTyped` is generic over the host's trigger type: the server works on
local values, the phone's engine holds instants and passes
`(t) => LocalTimeCodec.toLocal(t.at, zone)` as `localTimeOf`. The result is a
new list ordered by the wall-clock time; equal times keep their order, the
workday run first.

Each run is read in its own day structure, which is deliberately not rule 6:
under rule 6 a trigger of the workday run at Saturday 08:00 (after the
workday wake, before the non-workday wake) would count as Friday's and leak
into the plan. With the rule of §5:

| run | trigger | its day in this run | kept |
|---|---|---|---|
| workday | Friday 10:00 | Friday | yes |
| workday | Saturday 00:10 | Friday (late beep) | yes |
| workday | Saturday 08:00 | Saturday | no |
| workday | Sunday 12:00 | Sunday | no |
| workday | Monday 08:00 | Monday | yes |
| non-workday | Friday 10:00 | Friday | no |
| non-workday | Saturday 08:00 | Friday (before 09:00) | no |
| non-workday | Saturday 09:30 | Saturday | yes |
| non-workday | Monday 00:40 | Sunday (late beep) | yes |
| non-workday | Monday 10:00 | Monday | no |

A moment between the two wake times on the morning after a non-workday
(Monday 08:00 above) is Monday's in the workday run and Sunday's in the
non-workday run, so a trigger there is kept from both runs. A scheduling
script that keeps its beeps between wake and sleep does not place one there.

`mergeRegenerateAfter(workday, nonWorkday)`: the earlier of the two when
both are set, else the one that is set, else null.

## 7. `signals.day_type` (rule 8)

The last field of the `signals` group of `scheduling`, `question_selection`,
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
| `scheduling` | the type of the run (§6); absent when the host makes one run | `ruleForDayType(rule, schema, that type)` |
| `question_selection` | `dayTypeAt(trigger time)` | the rule of that type |
| `follow_up` | `dayTypeAt` of the answered round | the rule of that type |
| `question_follow_up` | `dayTypeAt` of the presentation | (no settings) |
| `question_dynamic` | `dayTypeAt` of the presentation | (no settings) |

No contract version changes: the bundle kinds stay at 3, the branch kinds
at 2. A host that knows no day types sends no `day_type`.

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

// lib/src/day_typed_merge.dart (rules 6-7)
DateTime participantDayOf(DateTime local,
    {required DayTypes days, required Map<String, Object?> rule,
     required Schema? schema});
DayType dayTypeAt(DateTime local,
    {required DayTypes days, required Map<String, Object?> rule,
     required Schema? schema});
List<T> mergeDayTyped<T>({required List<T> workday,
    required List<T> nonWorkday, required DateTime Function(T) localTimeOf,
    required DayTypes days, required Map<String, Object?> rule,
    required Schema? schema});
DateTime? mergeRegenerateAfter(DateTime? workday, DateTime? nonWorkday);
```

## 9. Compatibility

No contract version changes, no change to the validator, the marshaller,
the sandbox or `lib/src/schema.dart`. A rule without a non-null variant
value runs exactly as on 0.15.0: `ruleForDayType` returns it unchanged,
`hasDayTypedRule` is false, so a host makes one run, and
`signals.day_type` is optional. A bundle with `wake_time` / `sleep_time`
whose rule has a non-null `wake_time_non_workday` or
`sleep_time_non_workday` is day-typed without declaring anything.

0.17.0 is **not source compatible** with 0.16.0: `DayTypes(zone:)`,
`DayTypes.zone`, `DayTypes.weekendWeekdays`, `weekendWeekdaysOf`,
`weekendExceptions` and `defaultWeekendWeekdays` are gone. The day-type
rules ride on the tag: the server and the phone must pin the same tag, so
both move to `v0.17.0` together.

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
- `test/day_typed_merge_test.dart`: rules 6-7 by the examples of §5 and §6,
  a Friday-to-Monday span, the overrides, a rule without `wake_time`, an
  invalid `wake_time`, the order of equal times, instants converted with
  `LocalTimeCodec`, `mergeRegenerateAfter`.
- `test/day_type_signal_test.dart`: rule 8 on each of the five kinds
  (absent, both values, null, invalid values, the descriptor, the contract
  versions).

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