/// The `scheduling` kind contract (docs/design/scripting.md §4.3).
///
/// Decide *when* to prompt a participant. The input is grouped by provenance
/// (contract v2), so the structure itself tells a script author where each
/// value comes from:
///
///  - `study` — study variables, the same for every participant of the study:
///    the `zone` of the run, the study `window` (`start`/`end`), the
///    `horizon_days` to plan ahead, and the optional participant-relative
///    `length_days`.
///  - `settings` — the resolved script settings: the same object the
///    `nasp_scheduling` domain versions (its `rule` is opaque JSON). A
///    participant-scope override wins over the study-scope settings.
///    `settings.rule` is the workday rule (no `_non_workday` variant key);
///    the values that depend on the day come from `signals.days[i].rule`.
///  - `signals` — participant-specific data the script analyses. Today the
///    participant's identity (`participant_id`), `enrolment_date`, the
///    moment the participant enrolled (a local time with a clock time, not
///    midnight of a date; a script can schedule relative to it, for example
///    `add_seconds(input.signals.enrolment_date, 300)`), and the `days` of
///    the planning horizon (contract 4, below); later device telemetry such
///    as location and usage (additive). Anything participant-specific is a
///    signal.
///  - top-level — invocation values from the host: the wall-clock `now` and
///    an optional `seed` for host-provided randomness.
///
/// Every timestamp is local epoch seconds in the zone of the run (contract
/// v3, docs/design/time-model.md): the script sees wall-clock time and never
/// a DST change. Use the helpers `at_clock`, `add_days`, `local_time` and
/// `add_seconds`.
///
/// When `study.length_days` is given, the participant's effective study end is
/// `signals.enrolment_date + study.length_days`, clamped to `study.window.end`;
/// when it is omitted, `study.window.end` remains the effective end. Hosts
/// must not schedule triggers past the effective end.
/// Output is an ordered list of tagged trigger times plus an optional
/// `regenerate_after` hint.
///
/// Day types (contract 4, 0.18.0, docs/design/day-types.md rule 7):
/// `signals.days` lists every local date of the planning horizon, from the
/// day before the date of `now` through the date of `now` +
/// `study.horizon_days` (`horizon_days + 2` entries, ascending). Yesterday is
/// in the list because a participant's day that started yesterday can still
/// be running after midnight. Each entry has the `date` (`YYYY-MM-DD`), its
/// `midnight` (local epoch seconds of 00:00), the participant's `day_type`
/// of that date (`workday` or `non_workday`) and the `rule` of that date
/// (`ruleForDayType`: `wake_time`, `sleep_time` and every declared
/// `<name>_non_workday` variant resolved). A script places the triggers of
/// a day with `at_clock(day.midnight, day.rule.wake_time)` and varies on
/// `day.day_type`. The host builds the list with `schedulingDays` and makes
/// exactly one run.
library;

import '../day_types.dart';
import '../errors.dart';
import '../schema.dart';

/// Contract revision (§4.5). Bump only on a breaking change.
///
/// 2 (0.6.0): grouped input — `study` / `settings` / `signals` / invocation
/// values; `signals.participant_id` added.
/// 2 (0.9.0): optional top-level `seed` added — additive, no bump.
/// 3 (0.13.0): every timestamp is local epoch seconds in the zone of the run;
/// `study.timezone` renamed `zone`.
/// 3 (0.16.0): optional `signals.day_type` added — additive, no bump.
/// 4 (0.18.0): required `signals.days` (date, midnight, day_type, rule per
/// local date from yesterday through now + horizon_days); `signals.day_type`
/// removed; the host makes one run.
const int schedulingContractVersion = 4;

/// The global Lua function the runtime invokes: `schedule(input) -> output`.
const String schedulingEntrypoint = 'schedule';

/// The resolved schedule settings object every kind can receive: the same
/// object the `nasp_scheduling` domain versions; its `rule` is opaque JSON
/// carrying the script-specific settings (BASSET). Required on the
/// `scheduling` input; optional (additive, non-breaking) on
/// `question_selection` and `follow_up`, where the server hosts supply it so
/// selection and follow-up decisions can read `settings.rule` too.
TypeSpec resolvedSettingsSpec() => TypeSpec.object([
  Field('id', TypeSpec.string()),
  Field('scope', TypeSpec.string()),
  Field('study_id', TypeSpec.string(), required: false, nullable: true),
  Field('participant_id', TypeSpec.string(), required: false, nullable: true),
  Field('version', TypeSpec.integer()),
  Field('state', TypeSpec.string()),
  // The resolved rule is free-form JSON owned by nasp_scheduling.
  Field('rule', TypeSpec.json()),
]);

/// The frozen `scheduling` contract descriptor.
///
/// Every timestamp of the input and of the output is local epoch seconds in
/// the zone of the run (`study.zone`; `time-model.md` R5): `window.start`,
/// `window.end`, `signals.enrolment_date`, `signals.days[].midnight`, `now`,
/// `triggers[].trigger_at` and `regenerate_after`.
///
/// An input key the descriptor does not declare is dropped by the validator,
/// not refused: a `signals.day_type` sent by a host of contract 3 never
/// reaches the script.
final ContractDescriptor schedulingContract = ContractDescriptor(
  kind: ScriptKind.scheduling,
  entrypoint: schedulingEntrypoint,
  ioContractVersion: schedulingContractVersion,
  input: Schema([
    // Study variables — the same for every participant of the study.
    Field(
      'study',
      TypeSpec.object([
        // The IANA zone this run resolves local times in.
        Field(
          'zone',
          TypeSpec.string(),
          constraint: const Constraint(nonEmpty: true),
        ),
        // The study window; start and end are local epoch seconds in the
        // zone of the run.
        Field(
          'window',
          TypeSpec.object([
            Field('start', TypeSpec.timestamp()),
            Field('end', TypeSpec.timestamp()),
          ]),
        ),
        Field(
          'horizon_days',
          TypeSpec.integer(),
          constraint: const Constraint(min: 1),
        ),
        // Optional participant-relative study length. Effective study end =
        // signals.enrolment_date + study.length_days, clamped to
        // study.window.end; when omitted the effective end is study.window.end.
        Field(
          'length_days',
          TypeSpec.integer(),
          required: false,
          nullable: true,
          constraint: const Constraint(min: 1),
        ),
      ]),
    ),
    // The resolved script settings (participant-scope override wins over
    // study scope).
    Field('settings', resolvedSettingsSpec()),
    // Participant-specific data the script analyses.
    Field(
      'signals',
      TypeSpec.object([
        Field(
          'participant_id',
          TypeSpec.string(),
          constraint: const Constraint(nonEmpty: true),
        ),
        // The moment of enrolment, with its clock time. Local epoch seconds
        // in the zone of the run.
        Field('enrolment_date', TypeSpec.timestamp()),
        // The participant's days of the planning horizon (contract 4, day
        // types rule 7): one entry per local date, ascending, from the day
        // before the date of `now` through the date of `now` +
        // `study.horizon_days`. The hosts build it with `schedulingDays`.
        Field(
          'days',
          TypeSpec.list(
            TypeSpec.object([
              // The local date, `YYYY-MM-DD`.
              Field(
                'date',
                TypeSpec.string(),
                constraint: const Constraint(nonEmpty: true),
              ),
              // 00:00 of the date, local epoch seconds in the zone of the
              // run.
              Field('midnight', TypeSpec.timestamp()),
              // The participant's type of the date.
              Field('day_type', TypeSpec.enumeration(dayTypeWireValues)),
              // The rule of the date: `ruleForDayType` of its type, with
              // every variant resolved and no variant key.
              Field('rule', TypeSpec.json()),
            ]),
          ),
        ),
      ]),
    ),
    // Invocation values from the host: the current wall-clock time, as local
    // epoch seconds in the zone of the run.
    Field('now', TypeSpec.timestamp()),
    // Optional host seed for random(); the host also seeds the sandbox with it.
    Field('seed', TypeSpec.integer(), required: false, nullable: true),
  ]),
  output: Schema([
    // Each trigger_at is local epoch seconds in the zone of the run; the host
    // converts it to an instant with LocalTimeCodec.toInstant.
    Field(
      'triggers',
      TypeSpec.list(
        TypeSpec.object([
          Field('trigger_at', TypeSpec.timestamp()),
          Field('tag', TypeSpec.string(), required: false, nullable: true),
        ]),
      ),
    ),
    // Local epoch seconds in the zone of the run.
    Field(
      'regenerate_after',
      TypeSpec.timestamp(),
      required: false,
      nullable: true,
    ),
  ]),
);
