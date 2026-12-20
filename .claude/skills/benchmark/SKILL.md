---
name: benchmark
description: Use when working on a workstream 1 task (Benchmark) in otp_profiling - running the baseline workload of HTTP Arena against phoenix-bandit, express and axum on one machine, the pinned checkout in _arena/ and pins.json, gcannon and its pinned image, derived entries (<entry>-ref) and their meta.json, the docker shim that does not prune, host profiles in priv/hosts/ and the calibration of the cores, connections and run length, mix otp_profiling.setup, check and bench, OtpProfiling.Arena, Entry, Host, Driver, Run, Session, Stats and Report, the layout of a session under runs/ (result.json, run.json, session.json, summary.json), the spread between runs.
---

# Workstream 1: Benchmark

The feature is [#2](https://github.com/jeanparpaillon/otp_profiling/issues/2),
of story [#1](https://github.com/jeanparpaillon/otp_profiling/issues/1).

## Read first

1. The task: `gh issue view <n> -R jeanparpaillon/otp_profiling`. Its number
   is in its title (`1.5 — …`); its blockers are GitHub's blocked-by links.
   Assign it to yourself before the first change.
2. The plan, `docs/benchmark.md`, whole. Its §2 is what HTTP Arena does, read
   at the pinned commit; its §3 is what is decided.
3. The code of HTTP Arena itself, in `_arena/` once `mix otp_profiling.setup`
   has run: `scripts/benchmark.sh`, `scripts/lib/`, and
   `site/content/docs/running-locally/host-profiles.md`. **That tree wins over
   the plan**, and the code of this repository wins over the plan once a task
   is merged.

Whether a task is open or done is asked of `gh`, never read here.

## Decided, not to reopen

- HTTP Arena is a checkout at a pinned commit, never a fork. Two things are
  added to it and nothing in it is changed: a host profile and derived entries.
- An upstream entry is not edited. A derived entry differs by its `meta.json`
  alone.
- A run is one call of the driver with `RUNS=1`. Its `result.json` is the
  driver's file, byte for byte.
- The tool changes no system setting and never calls `sudo`:
  `SKIP_TUNE=true`, always. It records the settings instead.
- The driver is run behind the shim: the Docker of the machine is not pruned.
- The server and the load generator never share CPUs.
- The spread is `(max - min) / median`; fewer than three valid runs give none.
- Elixir, with no dependency. Apache-2.0. `runs/` and `_arena/` are not in git.
- Out of scope: any workload but `baseline`, looking inside a server,
  comparing two variants, running the benchmark in CI.

## Easy to break

- **The layout of a run directory is a contract** (plan §4.3): workstreams 2
  to 5 add files to it and read it. Add, do not rename.
- **Only `OtpProfiling.Driver` names a script of HTTP Arena, and only
  `OtpProfiling.Arena` knows its layout.** A change of pin is then read in two
  modules.
- **A new pin is a task**, not a side effect: the driver's behaviour (what it
  prunes, when it starts Postgres, where it writes) is re-read at the new
  commit, and §2 of the plan is updated.
- **A failed run is never run again in its place**, and a run under any
  profiler is never reported as a benchmark figure.
- **Measure on mains.** A figure taken on battery, or while the machine does
  something else, goes in no document.
- A test needs no Docker unless it is tagged `:docker`; those are excluded by
  default and run with `mix test --only docker`.
- The repository is public: no path, name or address of a private machine in
  code, docs, commits or issues.

## Order, and before a task is done

1.1, then 1.2. After it, two chains in parallel: 1.3 then 1.4 (measurements on
the machine), 1.5 then 1.6 (code). 1.7 needs both.

A task passes `mix format --check-formatted`, `mix compile
--warnings-as-errors` and `mix test`; 1.3 and 1.4 pass by the figures they
write in the plan. The commit that finishes a task ends with `Closes #NN`.

## When the workstream is done

`docs/benchmark.md` stays as the design, with its *First figures* and
*Calibration* sections; its task list is removed. The README is the user's way
in. This skill stays for as long as the other workstreams build on the run
directory, cut down to *Decided* and *Easy to break*.
