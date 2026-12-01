# nasp_lua_runtime — Day types: workdays and non-workdays

> **Version:** 1.0
> **Date:** 2026-12-01
> **Status:** Describes the code as built (runtime 0.16.0, tag `v0.16.0`).
> **Authority:** `nasp_waves_server/docs/design/scripting.md` §9.4 (the
> day-type rules of both hosts). This document describes the part that lives
> in this package.

---

## 1. Purpose

A participant can have a second wake time and sleep time for non-workdays.
By default the non-workdays are the weekend days of the country the
participant is in; the participant can change the type of a single day in
the mobile app.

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
2. **Default.** A local calendar date is a `non_workday` when its weekday is
   a weekend day of the country of the zone of the run (§3), else a
   `workday`. An unknown zone, `UTC` and `Etc/*` use Saturday and Sunday.
3. **Override.** A map of local date (`YYYY-MM-DD`) to day type; an entry
   wins over the default (`DayTypes`).
4. **Variant fields.** In a settings schema, a top-level field named
   `<base>_non_workday` is the non-workday variant of the declared top-level
   field `<base>` when both have the same type and format (for example
   `wake_time_non_workday` for `wake_time`). A `_non_workday` field without
   such a base is an ordinary field. A bundle opts in by declaring the
   variant fields; a bundle that declares none behaves exactly as before
   (§4).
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

## 3. The weekend table

`weekendWeekdaysOf(String zone) -> Set<int>` (`lib/src/weekend_days.dart`)
gives the weekend of the country of an IANA zone as ISO weekdays, 1 = Monday
to 7 = Sunday (the numbering of `local_time(ts).weekday` and of Dart's
`DateTime.weekday`). The set is unmodifiable.

The data is a `const Map<String, Set<int>> weekendExceptions` that holds
only the zones whose weekend is not Saturday and Sunday. Every other id
gives `defaultWeekendWeekdays` (`{6, 7}`): a zone with a Saturday-Sunday
weekend, an unknown id, the empty string, `UTC` and `Etc/*`. The id is
matched exactly (case-sensitive, no trimming), as `LocalTimeCodec` matches
it. The lookup does not load the tz database.

**The sources.** The file is generated, not typed, by
`bin/generate_weekend_days.dart` from:

| source | version | URL |
|---|---|---|
| CLDR supplemental week data (`weekendStart`, `weekendEnd`) | `49.0.0` | `https://raw.githubusercontent.com/unicode-org/cldr-json/49.0.0/cldr-json/cldr-core/supplemental/weekData.json` |
| IANA tzdb `zone1970.tab` (zone → country codes) | `2026e` | `https://raw.githubusercontent.com/eggert/tz/2026e/zone1970.tab` |
| IANA tzdb `backward` (link names) | `2026e` | `https://raw.githubusercontent.com/eggert/tz/2026e/backward` |

tzdb 2026e is the tz data of `package:timezone` 0.11.2, the database that
`LocalTimeCodec` loads, so the zone names of the table and of the codec
agree (a test checks that every key is a valid zone of the codec). The
header of `lib/src/weekend_days.dart` records the versions and URLs.

**The join.**

1. The weekend of a territory runs from its `weekendStart` to its
   `weekendEnd`, inclusive, forward through the week. A territory without a
   value takes the value of the world (`001`: `sat`, `sun`), separately for
   the start and the end. `weekendStart == weekendEnd` is a one-day weekend
   (`IN` has `weekendStart: sun` and no end, so `{7}`; `IR` is `fri`/`fri`,
   so `{5}`).
2. The country of a zone is the **first** country code of its line in
   `zone1970.tab`.
3. A link name of `backward` takes the weekend of its target zone.
   `package:timezone` stores a link as a location of its own name and knows
   no canonical name, so the table lists the link names of the exception
   zones itself. A link name therefore gives the answer of its canonical
   zone.

**The table of 0.16.0**: 13 zones and 10 link names.

| zone | country | weekend | link names |
|---|---|---|---|
| `Africa/Algiers` | DZ | {5, 6} | |
| `Africa/Cairo` | EG | {5, 6} | `Egypt` |
| `Africa/Khartoum` | SD | {5, 6} | |
| `Africa/Tripoli` | LY | {5, 6} | `Libya` |
| `Asia/Amman` | JO | {5, 6} | |
| `Asia/Baghdad` | IQ | {5, 6} | |
| `Asia/Damascus` | SY | {5, 6} | |
| `Asia/Jerusalem` | IL | {5, 6} | `Asia/Tel_Aviv`, `Israel` |
| `Asia/Kabul` | AF | {4, 5} | |
| `Asia/Kolkata` | IN | {7} | `Asia/Calcutta` |
| `Asia/Qatar` | QA | {5, 6} | `Asia/Bahrain` |
| `Asia/Riyadh` | SA | {5, 6} | `Asia/Aden`, `Asia/Kuwait`, `Antarctica/Syowa` |
| `Asia/Tehran` | IR | {5} | `Iran` |

A consequence of rule 2 of the join: a zone shared by several countries
takes the weekend of the first one. `Asia/Muscat` (Oman, `fri`/`sat` in
CLDR) is a link of `Asia/Dubai`, whose first country is `AE` (no CLDR
entry, so Saturday and Sunday); `Africa/Kampala` (Uganda, `sun`) is a link
of `Africa/Nairobi` (`KE`). Both give `{6, 7}`. A participant there can
override single days (rule 3).

**Regenerating.** Download the three files at the new versions (do not add
them to the package), then

```sh
dart run bin/generate_weekend_days.dart <weekData.json> <zone1970.tab> \
    <backward> <cldr-version> <tzdb-version> > lib/src/weekend_days.dart
dart format lib/src/weekend_days.dart
```

The generator checks that `weekData.json` is of the major CLDR version
given. A new table comes with a new runtime tag. Like the tz data, the table
rides on the tag: the server and the phone that pin the same tag read the
same weekends.

## 4. Variant fields and the rule a script sees (rules 4 and 5)

A bundle opts in by declaring the variants in its `settings_schema`:

```json
{"name": "wake_time", "type": {"type": "string"}, "required": true, "nullable": false, "format": "time", "participant_editable": true},
{"name": "sleep_time", "type": {"type": "string"}, "required": true, "nullable": false, "format": "time", "participant_editable": true},
{"name": "wake_time_non_workday", "type": {"type": "string"}, "required": false, "nullable": true, "format": "time", "participant_editable": true},
{"name": "sleep_time_non_workday", "type": {"type": "string"}, "required": false, "nullable": true, "format": "time", "participant_editable": true}
```

- `nonWorkdayVariants(Schema? schema) -> Map<String, String>`: base name to
  variant name, in the order of the variant fields. A top-level field
  `X_non_workday` counts when `X` is a declared top-level field with the
  same type kind (`TypeSpec.type`) and the same `Field.format`. Any kind of
  field can have a variant (a `time` string, an `int`, a `time_span`
  object, ...). Empty for a null schema. `Field` has no new state.
- `ruleForDayType(rule, schema, type) -> Map<String, Object?>`: always a new
  map (a shallow copy); `rule` is never changed.
  - Every variant key is left out, for both types.
  - On a non-workday a base takes the variant's value when the variant is
    non-null. A null or absent variant means "the same as the base".
  - The keys keep the order of `rule`. A base that `rule` lacks, with a
    non-null variant, takes the place of the variant on a non-workday.
  - An ordinary `_non_workday` field (no matching base) passes through.
  - Without a schema, or with a schema that declares no variant, the result
    equals `rule`.
- `hasDayTypedRule(rule, schema) -> bool`: true when the two results of
  `ruleForDayType` differ. The comparison is structural (maps by their
  entries in any order, lists element by element) and an `int` is never
  equal to a `double`, because a script sees the difference. False without
  variants.

With the rule `{wake_time: 07:30, wake_time_non_workday: 09:00, sleep_time:
23:00, sleep_time_non_workday: 01:00, beeps: 6}`:

| type | the rule a script sees |
|---|---|
| `workday` | `{wake_time: 07:30, sleep_time: 23:00, beeps: 6}` |
| `non_workday` | `{wake_time: 09:00, sleep_time: 01:00, beeps: 6}` |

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

`DayTypes({required String zone, Map<String, DayType> overrides})` holds
rules 2 and 3: `of(localDate)` reads only the date fields; an override wins.
An override key that is not a strict `YYYY-MM-DD` date that exists
(`2026-12-5`, `2026-02-30`, ...) is ignored, not an error: the hosts
validate the overrides where they accept them. `DayTypes.keyOf(date)` gives
the key of a date.

## 6. Day-typed scheduling (rule 7)

The host procedure for one scheduling run:

1. Resolve `rule` (with the variant keys) and the bundle's settings
   `schema`, and build `days = DayTypes(zone: <zone of the run>, overrides:
   <the participant's overrides>)`.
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
// lib/src/weekend_days.dart (generated)
const Set<int> defaultWeekendWeekdays; // {6, 7}
const Map<String, Set<int>> weekendExceptions;
Set<int> weekendWeekdaysOf(String zone);

// lib/src/day_types.dart (rules 1-5)
enum DayType { workday('workday'), nonWorkday('non_workday');
  final String wire; static DayType? tryParse(Object? value); }
final List<String> dayTypeWireValues; // ['workday', 'non_workday']
const String nonWorkdaySuffix = '_non_workday';
class DayTypes {
  DayTypes({required String zone, Map<String, DayType> overrides = const {}});
  final String zone;
  final Set<int> weekendWeekdays;
  final Map<String, DayType> overrides; // the valid keys, unmodifiable
  DayType of(DateTime localDate);
  static String keyOf(DateTime localDate);
  static bool isDateKey(String key);
}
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

Additive. No contract version changes, no change to the validator, the
marshaller, the sandbox or `lib/src/schema.dart`. A bundle that declares no
variant field runs exactly as on 0.15.0: `ruleForDayType` returns its rule
unchanged, `hasDayTypedRule` is false, so a host makes one run, and
`signals.day_type` is optional. The weekend table rides on the tag like the
tz data: the server and the phone must pin the same tag.

## 10. The tests

- `test/weekend_days_test.dart`: Saturday-Sunday zones; the exceptions
  against CLDR 49 (Friday-Saturday, Thursday-Friday, one-day weekends);
  link names equal their canonical zone (including `Asia/Muscat` =
  `Asia/Dubai`); unknown ids, `UTC`, `Etc/*`; the table holds no
  `{6, 7}` entry and only zones of the codec's tz database.
- `test/day_types_test.dart`: rules 1-5 (the default over a full week in
  four zones, the overrides and malformed keys, the variants, the rule of
  each type, the input map unchanged, `hasDayTypedRule`).
- `test/day_typed_merge_test.dart`: rules 6-7 by the examples of §5 and §6,
  a Friday-to-Monday span, the overrides, a rule without `wake_time`, an
  invalid `wake_time`, the order of equal times, instants converted with
  `LocalTimeCodec`, `mergeRegenerateAfter`.
- `test/day_type_signal_test.dart`: rule 8 on each of the five kinds
  (absent, both values, null, invalid values, the descriptor, the contract
  versions).

## 11. Differences from the task

- **The generator** is `bin/generate_weekend_days.dart`, next to
  `bin/print_contracts.dart`, not under `tool/`.
- **Link names** are in the table: `package:timezone` gives no canonical
  name for a link (each link is a location of its own name), so the
  generator also reads `backward`.
- **`signals.day_type`** is `TypeSpec.enumeration` (descriptor type
  `enum`), the mechanism the contracts already use for an enumeration of
  strings (`trigger.type`); the schema has no enum constraint on a
  `string`.
- **Extra public names**: `dayTypeWireValues`, `DayTypes.zone`,
  `DayTypes.weekendWeekdays`, `DayTypes.overrides`, `DayTypes.isDateKey`,
  `defaultWeekendWeekdays`, `weekendExceptions`.
