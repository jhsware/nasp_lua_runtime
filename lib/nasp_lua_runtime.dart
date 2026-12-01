/// nasp_lua_runtime — the one runtime that runs script parts everywhere.
///
/// This package is the shared seam that guarantees the subsystem's core
/// promise: "one script, one behaviour, everywhere" (docs/design/scripting.md
/// §2). Both executing hosts — the server (simulation) and the mobile app
/// (live execution) — embed this exact code, so a simulation is a faithful
/// prediction of what a device will do.
///
/// Public surface:
///  - [LuaScriptRuntime] — the sandboxed, deterministic execution engine.
///    The sandbox has base + `math` + `string` + `table`, the host
///    functions `now`, `random`, `log`, and the local-time helpers
///    `local_time`, `at_clock`, `add_days`, `add_seconds` (pure functions on
///    local epoch seconds; each counts as a host call). The engine does not
///    support the Lua patterns: a string function that would use one
///    (`find`/`match` with a pattern and not plain, `gmatch`, `gsub` with a
///    pattern, a function, a table or `%` in the replacement, `reverse`)
///    raises a clear error
///    (`string.<name>: Lua patterns are not supported; use <hint>`).
///  - [LocalTimeCodec] — the conversion between an instant and the local
///    wall-clock time in an IANA zone (the tz database of
///    `package:timezone`), with the gap and overlap rules. Both hosts use it
///    before and after a run (docs/design/time-model.md).
///  - [weekendWeekdaysOf] — the weekend days of the country of an IANA zone
///    (ISO weekdays), generated from the CLDR week data and the tzdb
///    (`bin/generate_weekend_days.dart`). Saturday and Sunday unless the
///    table says otherwise. Like the tz data, it rides on the tag.
///  - Day types (docs/design/day-types.md) — [DayType] (`workday`,
///    `non_workday`), [DayTypes] (the weekend of the zone plus the
///    participant's overrides by `YYYY-MM-DD`), [nonWorkdayVariants] (the
///    `<base>_non_workday` fields of a settings schema), [ruleForDayType]
///    (the `settings.rule` a script sees on a day of a type; it never holds
///    a variant key), [hasDayTypedRule] (whether a host needs two
///    scheduling runs), [participantDayOf] and [dayTypeAt] (the
///    participant's day of a moment, which starts at the wake time: the
///    `signals.day_type` of a round), [mergeDayTyped] and
///    [mergeRegenerateAfter] (what a host keeps from the two runs). A bundle
///    that declares no variant field runs exactly as before.
///  - [ScriptError] / [ScriptErrorType] / [ScriptKind] — the cross-host error
///    taxonomy (§6.4).
///  - The schema types ([Schema], [TypeSpec], [Field], [Constraint]) and the
///    per-kind [ContractDescriptor]s consumed by `GET /script-bundles/contracts`.
///  - [SettingsEditKind] — the six kinds of a participant-editable settings
///    field (see [Field.editKind]).
///    The bundle kinds (contract v3) group every input by provenance: `study`
///    (study variables, with the `zone` of the run), `settings` (the
///    resolved script settings), `signals` (participant-specific data —
///    anything participant-specific is a signal) and top-level invocation
///    values (`now`, `seed`, `trigger`). The round type ([roundTypes]:
///    `beep`, `follow_up`, `participant` for a self check-in) is set by the
///    host: it is the optional `trigger.type` of `question_selection` and the
///    `type` of every round and schedule entry of `follow_up`.
///    The `question_follow_up` kind (contract v2, never a bundle part; see
///    [ScriptKind.bundleParts]) has the group `question` (the branched
///    question and its members), `signals`, `now`, `zone` and `seed`.
///    The `question_dynamic` kind (contract v2, never a bundle part) has the
///    groups `question` (the members with `dynamic`, the base `text` and the
///    base `options`), `step` (`index`, `question_ids`), `signals` (with
///    `earlier_presentations`), `now`, `zone` and `seed`.
///    Every kind takes a `seed`: required on `question_selection`,
///    `follow_up`, `question_follow_up` and `question_dynamic`, optional on
///    `scheduling`.
///    Every kind's `signals` takes the optional `day_type` (0.16.0,
///    additive; [dayTypeWireValues]: `workday` or `non_workday`): on
///    `scheduling` the type of the run, on the other kinds the type of the
///    participant's day of the round ([dayTypeAt]), with the `settings.rule`
///    of that type. A host that knows no day types leaves it out.
///    Every timestamp of every contract is local epoch seconds in the zone
///    of the run; the host converts with [LocalTimeCodec]. The `follow_up`
///    output is `{trigger_at, tag}` or `{trigger_in_seconds, tag}`.
library;

export 'src/contracts/contracts.dart';
export 'src/day_typed_merge.dart';
export 'src/day_types.dart';
export 'src/errors.dart';
export 'src/local_time.dart';
export 'src/schema.dart';
export 'src/vm.dart';
export 'src/weekend_days.dart';
