# nasp_lua_runtime — Security Architecture

> **Version:** 1.1
> **Date:** 2026-12-01
> **Status:** Describes the code as built (runtime 0.16.0, tag `v0.16.0`).
> **Changed in 1.1 (2026-12-01):** §12 — the server now bounds every call
> from outside, as the mobile app does. The runtime did not change.
> **Audience:** Engineers who change the runtime or embed it in a host, and
> security reviewers of any nasp_waves repository
> **Related documents:** [README](../../README.md) ·
> [../design/time-model.md](../design/time-model.md) ·
> [../design/day-types.md](../design/day-types.md) ·
> `nasp_waves_server/docs/design/scripting.md` (the authoritative scripting
> spec; §6 is the sandbox) ·
> `nasp_waves_server/docs/security/security-architecture.md` ·
> `nasp_waves_mobile_app/docs/security/security-architecture.md`

---

## 1. Purpose and scope

`nasp_lua_runtime` executes script code inside two host processes: the server
(simulation) and the mobile app (live execution). It is the boundary between
that code and the host. This document states what the boundary guarantees,
how the code enforces each guarantee, what the runtime leaves to the host, and
what is not enforced.

The runtime is a library. It opens no network connection, reads no file,
stores nothing and authenticates nobody. These topics are out of scope here:

- who may write, publish or simulate a script: the server decides
  (`nasp_waves_server/docs/security/security-architecture.md`);
- how a device receives a script and when it runs it: the mobile app decides
  (`nasp_waves_mobile_app/docs/security/security-architecture.md`).

Every statement about this package is checked against the code under `lib/`
and `test/` at tag `v0.16.0`. Statements about the Lua engine
(`lua_dardo_plus`) come from its public changelog and API reference on
pub.dev, read on 2026-12-01. The source of the engine was not inspected. The
text says so where a statement rests on that.

---

## 2. Trust boundary

One run takes a script source and an input from the host, and gives back an
output or an error, with a trace. The script is the only untrusted party.

```mermaid
graph TB
    subgraph host["Host process: server or mobile app (trusted)"]
        CALL["Host code<br/>builds the input, chooses now, seed and budget"]
        subgraph rt["nasp_lua_runtime (trusted)"]
            VIN["Input validation<br/>Schema.validate"]
            HF["Host functions<br/>now, random, log, local-time helpers"]
            VOUT["Output validation<br/>readLuaValue, checkOutputRules"]
            subgraph vm["Lua state of one run (untrusted code)"]
                SRC["Script source<br/>one part"]
            end
        end
    end

    CALL -- "source and input" --> VIN
    VIN -- "declared fields only" --> SRC
    SRC -- "calls" --> HF
    SRC -- "return value" --> VOUT
    VOUT -- "output or ScriptError, with the trace" --> CALL
```

| Crossing | Direction | Control |
|---|---|---|
| Script source | host to Lua state | Compiled by the engine in a sealed state (§5). Source text only; `load` and `loadstring` do not exist in the state. |
| Input | host to Lua state | `Schema.validate` runs before a Lua state exists. Only declared fields reach the script (§7). |
| Host functions | Lua state to runtime | Seven functions. Each checks its arguments and counts against the budget (§5.4, §6). |
| Output | Lua state to host | Read by the declared type of each declared field, then checked against constraints and rules (§7). |
| Trace and error text | Lua state to host | Text that the script controls. The number of trace lines is capped; the length of a line is not (§6, §8). |

---

## 3. Assets and security goals

The runtime holds no data of its own. It protects the host that embeds it.

| # | Goal | Meaning | Status |
|---|---|---|---|
| G1 | Host integrity | A script changes nothing in the host except through its return value and its trace. | Met by the sandbox (§5), within the limits of §14. |
| G2 | Host availability | A script cannot take unbounded time or memory. | Partly met. A script that calls no host function is not bounded (§6). |
| G3 | Data minimisation | A script sees the declared input of its kind and nothing else of the host. | Met (§7). |
| G4 | Well-formed output | A host never receives an output that breaks the contract of the kind. | Met for shape. Meaning is the host's check (§7.3). |
| G5 | One behaviour everywhere | The same source, input, `now` and seed give the same output on the server and on the phone. | Met inside this package. It depends on versions that the tag does not pin (§9). |

G5 is a security property and not only a convenience. An operator reviews a
script in the server's simulation. If a phone decides differently, the study
runs a protocol that nobody reviewed.

---

## 4. Threat actors

| Actor | Example | Likelihood |
|---|---|---|
| A faulty script | An operator writes a loop that never ends, or builds a very large table. | High. |
| A hostile or manipulated author | An operator account is taken over. The authoring agent follows text that it read in study content (prompt injection) and writes a harmful script. | Low. The server limits who can write and publish. |
| Hostile data | A participant types text into an answer; the text arrives in `signals.answers`. | High, by design. The text is data: nothing in the sandbox turns a string into code. |

Scripts are semi-trusted. An authorised operator writes them, alone or with
the authoring agent, and a human publishes them. The sandbox is defence in
depth: it reduces a script to a function of its input. It is not built to
stop a deliberate denial of service (§6.2).

The host process and the operating system under it are trusted here.

---

## 5. The sandbox surface

### 5.1 Construction

`LuaScriptRuntime.run`, `compile` and `declarations` (`lib/src/vm.dart`) each
build a new Lua state in the same order:

1. `LuaState.newState()` and `openLibs()` — the engine opens its standard
   libraries.
2. `_sealSandbox` (`lib/src/vm_support.dart`) sets the names of §5.3 to nil
   and calls `installStringGuards` (`lib/src/string_guards.dart`).
3. The runtime sets the host functions `now`, `random` and `log` as globals
   (`run` sets the real ones; `compile` and `declarations` set stubs that do
   nothing).
4. `registerHostHelpers` (`lib/src/host_helpers.dart`) sets the four
   local-time helpers.
5. Only then does `loadString` compile the script.

The seal is a deny-list. It removes named globals from what `openLibs()`
opened. It does not build the global table from an allow-list. A global that
a later engine version adds stays reachable until the list names it (§14,
gap 5).

### 5.2 What a script can reach

| Group | Members | Basis |
|---|---|---|
| Lua base library | What the engine's base library defines, minus §5.3. The tests of this package use `pcall`, `pairs`, `type`, `tostring`, `error`, `rawget`, `getmetatable` and `_G` inside the sandbox. | `test/host_helpers_test.dart`, `test/string_guards_test.dart` |
| `math` | All functions except `random` and `randomseed`. | `_sealSandbox` |
| `string` | All functions. Those that would use a Lua pattern raise an error (§5.5). | `installStringGuards` |
| `table` | All functions. | Not changed by the seal. |
| Host functions | `now`, `random`, `log`, `local_time`, `at_clock`, `add_days`, `add_seconds`. | `run`, `registerHostHelpers` |
| `coroutine` | Unknown. The changelog of `lua_dardo_plus` 0.2.0 adds the coroutine library. `_sealSandbox` does not name `coroutine`, and no test checks whether a script can reach it. | pub.dev changelog; see §14, gap 5 |

The README states the surface as "base + `math`/`string`/`table`". That
sentence describes the intent. The code guarantees only the removals of
§5.3.

A script can change its own globals, the `string` table and the string
metatable. The change lives in the Lua state of that run and ends with it
(§10).

### 5.3 What the seal removes

| Name | Capability that is removed |
|---|---|
| `io`, `os` | Files, processes, the environment and the real clock. |
| `package`, `require` | Loading a module from a file. |
| `dofile`, `loadfile` | Running a file. |
| `load`, `loadstring` | Compiling a string at run time. Without them, input data cannot become code. |
| `debug` | Access to upvalues and the registry. The guarded originals of §5.4 and §5.5 live in upvalues. |
| `print` | Writing to the standard output of the host. |
| `collectgarbage` | Control of the garbage collector. |
| `math.random`, `math.randomseed` | A random source that the host does not seed. |

One test covers a removal: `ambient os is not reachable` in
`test/runtime_test.dart`. No test covers the other names (§14, gap 6).

### 5.4 Host functions

| Function | Behaviour | Code |
|---|---|---|
| `now()` | Returns the `now` that the host passed, in epoch seconds. It never reads the clock of the process. Without a `now`, the value is 0. | `run` in `lib/src/vm.dart` |
| `random([m[, n]])` | A `dart:math` `Random` seeded with the host's `seed`. It is deterministic and not a cryptographic source. | `run` |
| `log(msg)` | Appends one line to the trace of the run. It writes nothing to the standard output. Lines after the cap are dropped. | `run` |
| `local_time`, `at_clock`, `add_days`, `add_seconds` | Pure functions on integers. An argument that is not an integer, a value outside ±8,640,000,000,000 seconds and a clock text that is not `HH:mm` raise a Lua error. The tz database is not involved. | `lib/src/host_helpers.dart` |

Each call counts as one host call (§6).

The Dart implementations of the four helpers reach the Lua state through a
temporary global, `__nasp_time_impl`. A Lua prelude copies them into local
upvalues, and the runtime sets the global to nil before the script loads.
`test/host_helpers_test.dart` checks that `rawget(_G, "__nasp_time_impl")` is
nil. The string guards use the same technique with `__nasp_is_pattern`.

### 5.5 String guards

The engine does not implement Lua patterns. `installStringGuards` wraps
`string.find`, `string.match`, `string.gmatch`, `string.gsub` and
`string.reverse`. A call that would use a pattern raises
`string.<name>: Lua patterns are not supported; use <hint>` in place of a
wrong result. The method form (`s:find(...)`) reads the same table through
the string metatable, so one wrapper covers both forms. The README section
"String functions" has the rules, and `test/string_guards_test.dart` pins
them.

The guards are a correctness control. They also mean that the engine never
runs a pattern that a script supplies.

---

## 6. Budgets and resource limits

### 6.1 What is enforced

`RuntimeBudget` (`lib/src/vm.dart`) holds four limits for one `run`. A limit
that is passed ends the run with the error type `budgetExceeded`.

| Limit | Default | Where it is checked | Note |
|---|---|---|---|
| `maxHostCalls` | 100,000 | `checkBudget`, on every host call | Counts `now`, `random`, `log` and the four helpers. |
| `timeout` | 2 seconds | `checkBudget`, on every host call | Cooperative. The clock is read only when the script calls a host function. |
| `maxTraceEntries` | 1,000 lines | In `log` | Later lines are dropped without an error. |
| `maxOutputBytes` | 1,048,576 | After the output is read and validated | The size of the output as UTF-8 JSON. The memory is already in use when the check runs. |

Tests cover `maxHostCalls` (`host-call budget aborts a runaway loop` in
`test/runtime_test.dart`, and the helper tests in
`test/host_helpers_test.dart`). No test covers `timeout`, `maxTraceEntries`
or `maxOutputBytes` (§14, gap 7).

### 6.2 What is not enforced

1. **No instruction budget.** A script that calls no host function is never
   checked. `while true do end` does not return. `run` is synchronous, so it
   blocks the isolate that called it. The class comment of `RuntimeBudget`
   and the README say the same.
2. **No memory limit.** A table or a string grows until the host process has
   no memory left. `maxOutputBytes` does not prevent this.
3. **The abort is raised once.** `checkBudget` returns at once when a limit
   was already passed. The first abort is an exception from a host function.
   A script that wraps the host call in `pcall` receives it as an ordinary
   error and can continue. The run still ends as `budgetExceeded` when the
   script returns, because `run` checks the flag and not the script's return
   value. This follows from reading `checkBudget` and `protectedCall`; no
   test covers it.
4. **`compile` and `declarations` have no budget.** `_loadChecked` runs the
   top-level chunk of the script with stub host functions. The two methods
   take no `RuntimeBudget`. A loop at the top level of a script blocks them
   as it blocks `run`. `compile` is the check behind the server's validate
   route, so it runs on text that is not yet published.
5. **A trace line has no length limit.** The cap is 1,000 lines of any
   length.
6. **No limit on the size or the depth of the input.** The host builds the
   input.

The consequence is the first duty of a host in §12: run the three methods
where a hard time limit can stop them.

---

## 7. Input and output validation

### 7.1 Input

`run` validates the input against the contract of the kind before it creates
a Lua state (`Schema.validate` in `lib/src/schema.dart`). An unknown kind is
`contractUnsupported`. The first violation is `inputInvalid`, with the path
of the field.

`_Validator._object` copies the declared fields of an object and no other
key. An undeclared key in the host's input never reaches the script. The one
free-form value is `settings.rule` (`resolvedSettingsSpec` in
`lib/src/contracts/scheduling.dart`): its type is `json`, and the script
receives it as the host gave it.

A timestamp is an integer, a double, or an ISO-8601 text that ends with `Z`.
A text with an offset or without a zone is refused, because the parser would
read it in the zone of the host process.

### 7.2 Marshalling

`pushDartValue` (`lib/src/marshal.dart`) turns the validated input into Lua
values: maps and lists become tables, a `DateTime` becomes epoch seconds,
integers stay integers. A value of another Dart type is an `ArgumentError`,
which `run` returns as a `runtime` error. Input values arrive in Lua as
values. No path evaluates them.

### 7.3 Output

`readLuaValue` (`lib/src/marshal.dart`) reads the return value by the output
schema of the kind:

- it reads declared fields only; any other key of the returned table is
  dropped;
- each value must have the declared type (an integer is not a double, a
  number is not a string, an enumeration value must be in the list);
- a missing required field, a bound (`min`, `max`) or the non-empty rule
  that fails is `outputInvalid`, with the path;
- `checkOutputRules` (`lib/src/output_rules.dart`) then applies the rules
  that a schema cannot state, for example that a `follow_up` has exactly one
  of `trigger_at` and `trigger_in_seconds`.

The runtime checks shape, not meaning. It does not check that a question id
exists, that a trigger lies in the study window, or how many triggers a
schedule has. It does not enforce `mandatory`. These checks belong to the
host.

`run` reads the output after the protected call has returned, and
`readLuaValue` reads a field with `getField`, which is not a raw access. In
Lua, such an access calls an `__index` metamethod when the table has one, so
script code may run while the output is read. No test pins what happens when
that code raises an error or does not return. `run` catches a `ScriptError`
in this step and no other exception (§14, gap 8).

---

## 8. Errors and traces

`run` returns a failure as a value, a `ScriptError` (`lib/src/errors.dart`)
with one of six types: `compile`, `inputInvalid`, `runtime`,
`outputInvalid`, `budgetExceeded`, `contractUnsupported`. Each error names
the kind it arose in. `toJson` is the form that the server puts in its error
envelope and in its events.

What the text can contain:

| Text | Origin | Who controls it |
|---|---|---|
| `ScriptError.message` of a `compile` or `runtime` error | The message of the engine, or the argument of `error()` in the script. | The script. |
| `ScriptError.message` of `inputInvalid` and `outputInvalid` | A fixed sentence of the validator, with the path. An enumeration error lists the allowed values. | The runtime. |
| A trace line | The argument of `log()`. | The script. |

Three consequences for a host:

1. A script receives participant data (`signals`). It can put that data in a
   trace line or in an error message. A host stores, shows and logs the trace
   and the error text under the same rules as the input.
2. Both texts are untrusted. A host shows them as plain text. On the server
   they also reach the authoring agent as tool results, which makes them a
   path from script text and participant text to the agent's context.
3. The texts hold no internals of the host. `_luaMessage` uses the
   `toString()` of the exception; no Dart stack trace is added.

---

## 9. Determinism

The same source, input, `now` and seed give the same output (G5). The
controls inside this package:

| Source of variation | Control |
|---|---|
| The clock | `now()` returns the host's value. `os` does not exist. |
| Random numbers | `random()` is seeded by the host. `math.random` and `math.randomseed` do not exist. |
| The zone of the process | Every timestamp is local epoch seconds that the host computes with `LocalTimeCodec` (`lib/src/local_time.dart`). The helpers work on integers. A timestamp text must end with `Z`. |
| State of an earlier run | Each run has a new Lua state (§10). |
| Native code | None. `test/no_native_deps_test.dart` fails when `pubspec.yaml` names Flutter, FFI or a native toolchain. |

What the property depends on outside this package:

- **The engine and the tz data.** `pubspec.yaml` gives ranges:
  `lua_dardo_plus: ^0.3.0` and `timezone: ^0.11.0`. A host that pins the tag
  of this package pins this source. The lock file of each host decides the
  versions of the two dependencies. The README says that the tz data "rides
  on the tag"; that holds only while both hosts resolve the same `timezone`
  version. The lock files of the hosts were not read for this document.
- **The Dart SDK.** `random()` uses `Random(seed)` of `dart:math`. The Dart
  API reference says that the implementation of the random stream can change
  between releases. The tests compare two runs in one process; no test pins
  the first values of a seed. Two hosts built with different SDKs rely on
  the stream being the same in both.

---

## 10. State between runs

`LuaScriptRuntime` is a `const` class without fields. Each `run`, `compile`
and `declarations` builds its own Lua state and drops it on return. Globals,
metatables and upvalues of one run do not exist in the next. Two runs share
no interpreter state, also when they run at the same time in different
isolates.

One piece of state is global to the process: the tz database of
`package:timezone`, which `LocalTimeCodec` loads on its first call. A script
cannot reach it; the four helpers do not use it. A host must not load a
smaller tz variant later (README, "The tz database").

---

## 11. Supply chain

| Dependency | Constraint | Role | Notes |
|---|---|---|---|
| `lua_dardo_plus` | `^0.3.0` | The Lua 5.3 virtual machine. It executes the untrusted code. | Pure Dart, a fork of LuaDardo. On pub.dev (2026-12-01): latest 0.3.1, published 2026-09-13; the publisher is listed as an unverified uploader; the changelog of 0.3.1 moves the repository to another hosting service. It depends on `sprintf`. |
| `timezone` | `^0.11.0` | The tz database of `LocalTimeCodec`. | Pure Dart. The data file `latest_all` is part of the package. |
| `test` | `^1.25.6` | Tests only. | A dev dependency. |

- The package is not published (`publish_to: none`). A host takes it as a
  git dependency with a `ref` (README, "Consuming"). The README asks for a
  tag or a commit. A tag can be moved; a commit hash cannot.
- The weekend table (`lib/src/weekend_days.dart`) is generated by
  `bin/generate_weekend_days.dart` from three files that a developer
  downloads (the CLDR week data, and `zone1970.tab` and `backward` of the
  tzdb). The generator reads local files and makes no request. The generated
  file is committed, so a host builds from reviewed text.
- The conformance suite (`dart test`) is the gate for a change of engine:
  the same fixtures and inputs must give the same outputs.

---

## 12. Responsibilities of a host

The runtime gives these duties to the code that embeds it. The two host
documents say what each host does as built.

1. **Bound the run from outside.** Call `run`, `compile` and `declarations`
   where a hard time limit can end them, for example in an isolate that the
   host kills. The budgets of §6 do not stop a script that calls no host
   function.
2. **Decide who writes and who publishes.** The runtime runs any source it
   is given.
3. **Pass `now`, `seed` and a budget on purpose.** The defaults (`now` at
   the epoch, seed 0, the default budget) exist for tests.
4. **Build the input from data the script may see.** The runtime passes
   every declared field to the script.
5. **Check the meaning of the output.** Ids, time windows, counts and the
   mandatory rules are not checked here.
6. **Treat the trace and the error text as participant data and as
   untrusted text** (§8).
7. **Keep both hosts on the same versions:** the same tag of this package,
   the same resolved `lua_dardo_plus` and `timezone`, and Dart SDKs with the
   same random stream (§9).
8. **Do not assume that `run` never throws.** It returns every expected
   failure as a `ScriptError`; §7.3 names a step where another exception is
   not caught.

As built on 2026-12-01, both hosts meet duty 1 the same way. The mobile app
runs each call in a spawned isolate and kills it one second after the budget
timeout (`lib/core/scripts/script_engine_execute.dart` in
`nasp_waves_mobile_app`). The server does the same through the
`IsolateScriptRunner` of its package `nasp_script_runner`, for `run`,
`compile` and `declarations`, and lets a bounded number of script isolates
run at one time
(`nasp_waves_server/docs/security/security-architecture.md` §9.3). Neither
host bounds the memory of a script: the isolates share the heap of the
process.

---

## 13. Threat summary

| Threat | Control | Residual risk |
|---|---|---|
| A script reads files, the environment or the network of the host. | `io`, `os`, `package`, `require`, `dofile` and `loadfile` are removed. The engine is pure Dart, with no FFI. | The seal is a deny-list. One removal has a test. The engine's source was not reviewed. |
| Participant text becomes code. | `load` and `loadstring` are removed. Input is marshalled as values. | Same as above. |
| A script reaches the internals of the runtime. | `debug` is removed. The originals live in upvalues. The temporary globals are nil before the script loads. | Low. Tests cover the temporary globals. |
| A script reads data of another run. | A new Lua state per call. | None known. |
| A script loops for ever. | The host-call budget and the cooperative timeout. | Not contained for a script that calls no host function (§6.2). The host must bound the run. |
| A script uses all memory. | The output cap, after the fact. The trace line cap. | Not contained. |
| A malformed output drives the host. | The schema-driven read, the constraints and the output rules. | The meaning of the output is the host's check. |
| A script copies participant data into the output, the trace or an error. | Only declared output fields cross. | Free text fields (`tag`, `reason`), the trace and error messages can carry it. The data returns to parties that already hold it. |
| The phone decides differently from the simulation. | Host clock, seeded random, local-time model, a new state per run, the tag pin. | The versions of the engine and of the tz data, and the random stream of the SDK, are not pinned by the tag (§9). |
| A dependency is compromised. | Pure Dart. Each host resolves the versions in its own lock file. | The engine has a small publisher footprint (§11). The constraints are ranges. |

---

## 14. Known gaps and recommendations

| # | Gap | Impact | Recommendation |
|---|---|---|---|
| 1 | No instruction budget and no memory limit (§6.2, 1 and 2). | A faulty script can block or exhaust a host. | Keep the hard limit in the hosts (§12, 1). Evaluate the engine's debug hook (`setHook` in its API reference) as the carrier of a step counter and a wall-clock check. |
| 2 | The budget abort is raised once and a script can catch it (§6.2, 3). | A script that calls host functions can also run past its budget. | Raise the abort on every host call after a limit is passed. Add a test with `pcall` around `log`. |
| 3 | `compile` and `declarations` run the top-level chunk without a budget (§6.2, 4). | The validate path has the same exposure as `run`, on unpublished text. | Give both methods the budget of `run`. |
| 4 | A trace line has no length limit (§6.2, 5). | 1,000 lines can hold any amount of memory and of participant data. | Cap the bytes of one line and of the whole trace. |
| 5 | The seal is a deny-list, and the status of `coroutine` is unknown (§5.1, §5.2). | The surface can grow with an engine update. The README states a surface that the code does not guarantee. | Add a test that lists the globals a script can see and compares them with an expected set. Decide whether `coroutine` belongs to the surface; remove it or document it. |
| 6 | Only the removal of `os` has a test (§5.3). | A regression of the seal would not fail the suite. | One test per removed name, including `math.random`. |
| 7 | `timeout`, `maxTraceEntries` and `maxOutputBytes` have no test (§6.1). | A regression of a budget would not fail the suite. | One test per limit. |
| 8 | The output is read outside the protected call with a non-raw field access (§7.3). | Script code may run after the protected call. `run` may throw in place of returning an error. | Read the output with raw access, or refuse a returned table that has a metatable. Map any other exception of this step to `outputInvalid`. Add a test with an `__index` metamethod. |
| 9 | The tag does not pin the engine, the tz data or the random stream (§9). | The server and the phone can differ without a signal. | Use exact versions for `lua_dardo_plus` and `timezone` in `pubspec.yaml`. Add a test with the expected first values of `random()` for a fixed seed. |
| 10 | The provenance of the engine (§11). | The engine executes untrusted code in both hosts. | Read the diff of the engine on every version change. Consider a vendored copy at a reviewed version. |
| 11 | A host can pin a tag, and a tag can be moved (§11). | A host can build code that nobody reviewed for it. | Pin the commit hash in the hosts, or protect the tags of this repository. |

---

## 15. Code map

| Guarantee | Code | Test |
|---|---|---|
| The seal | `_sealSandbox` in `lib/src/vm_support.dart` | `sandbox` group in `test/runtime_test.dart` (`os` only) |
| The host clock | `now` in `LuaScriptRuntime.run`, `lib/src/vm.dart` | `now() returns the host clock, not the wall clock` |
| Seeded random | `random` in `LuaScriptRuntime.run` | `determinism of seeded random()` group |
| The trace | `log` in `LuaScriptRuntime.run` | `log() is captured into the trace` |
| Budgets | `RuntimeBudget`, `checkBudget`, `protectedCall` in `lib/src/vm.dart` | `budgets` group (`maxHostCalls` only) |
| Local-time helpers | `registerHostHelpers` in `lib/src/host_helpers.dart` | `test/host_helpers_test.dart` |
| String guards | `installStringGuards` in `lib/src/string_guards.dart` | `test/string_guards_test.dart` |
| Input validation | `Schema.validate`, `_Validator` in `lib/src/schema.dart` | `test/schema_test.dart`, `error taxonomy` group |
| Marshalling and output read | `pushDartValue`, `readLuaValue` in `lib/src/marshal.dart` | The contract tests under `test/` |
| Output rules | `checkOutputRules` in `lib/src/output_rules.dart` | `test/follow_up_duration_test.dart` |
| Error taxonomy | `ScriptError`, `ScriptErrorType` in `lib/src/errors.dart` | `error taxonomy` group |
| Compile check and declarations | `_loadChecked` in `lib/src/vm.dart` | `test/declarations_test.dart` |
| The contracts | `lib/src/contracts/` | One test file per kind under `test/` |
| Local time | `LocalTimeCodec` in `lib/src/local_time.dart` | `test/local_time_test.dart` |
| No native dependency | `pubspec.yaml` | `test/no_native_deps_test.dart` |
| Version | `LuaScriptRuntime.version` | `test/version_test.dart` |

---

## 16. Related reading

- [README](../../README.md) — the public surface, "Sandbox guarantees",
  "String functions", "Local-time helpers" and "Consuming".
- [../design/time-model.md](../design/time-model.md) — local time in the
  scripts and the DST rules.
- [../design/day-types.md](../design/day-types.md) — workdays and
  non-workdays.
- `nasp_waves_server/docs/design/scripting.md` — the authoritative scripting
  spec: §6 the sandbox, the budgets and the error taxonomy; §9 the data flow
  to and from a script.
- `nasp_waves_server/docs/security/security-architecture.md` — who may
  write, publish and simulate a script, and how the server bounds a run.
- `nasp_waves_mobile_app/docs/security/security-architecture.md` — how a
  device receives a script and how it bounds a run.
