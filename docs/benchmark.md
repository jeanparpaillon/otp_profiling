# Benchmarking the three entries on one machine

**Feature:** [#2](https://github.com/jeanparpaillon/otp_profiling/issues/2), of story [#1](https://github.com/jeanparpaillon/otp_profiling/issues/1)
**State:** proposed

## 1. Goal

One command runs the `baseline` workload of [HTTP Arena](https://http-arena.com/)
against phoenix-bandit, express and axum on the machine at hand, several times
each, and prints one table: requests per second, latency, CPU and memory, each
as a median with the spread between its runs.

Every later feature of the story measures with this one, so what it leaves on
disk for a run is a contract: the profile features add files to a run, and the
before/after feature compares two sets of runs.

Out of scope: any other workload; looking inside a server; comparing two
variants of one entry; changing a system setting; running in CI.

## 2. What HTTP Arena gives

Read at commit
[`3433ebf`](https://github.com/http-arena/HttpArena/tree/3433ebf3eb09a8be177a36f4fe1f0b130abbd6f9)
(2026-12-19). Paths are from the root of that repository; when this page and
that tree disagree, the tree is right.

- **The driver**, [`scripts/benchmark.sh <entry> [profile] [--save]`](https://github.com/http-arena/HttpArena/blob/3433ebf3eb09a8be177a36f4fe1f0b130abbd6f9/scripts/benchmark.sh):
  builds the image of the entry from `frameworks/<entry>/`, starts it on the
  host network pinned to the CPUs of the profile, waits for it to answer, runs
  the load generator `RUNS` times, and keeps **the best run**. With `--save` it
  writes that run as `<results>/<profile>/<connections>/<entry>.json`.
- **A host profile** adapts the driver to a machine
  ([documentation](https://http-arena.com/docs/running-locally/host-profiles/)):
  a shell file `scripts/lib/hosts/<name>.sh`, chosen with
  `HOST_PROFILE=<name>`. It sets the CPUs of the server and of the generator,
  the threads of the generator, the connections of each profile, and which
  profiles run. Its results go to `results-hosts/<name>/`. Three ship: `lite`
  (no pinning), `rpi`, and `gpu51`, an 8-core machine split in two halves.
- **What a run reports:** `rps` (the 2xx answers alone, over the measured
  time), `avg_latency`, `p99_latency`, `cpu` (the mean of `docker stats`
  samples, a few per run), `memory` (their peak), and the count of answers by
  status class. A run with less than 99.9% of 2xx is rejected.
- **Settings read from the environment**
  ([`scripts/lib/common.sh`](https://github.com/http-arena/HttpArena/blob/3433ebf3eb09a8be177a36f4fe1f0b130abbd6f9/scripts/lib/common.sh)):
  `RUNS` (3), `DURATION` (5s), `COOLDOWN_TEST` (30 s before a test),
  `COOLDOWN_RUN` (15 s between runs), `SKIP_TUNE`. A profile can have warm-up
  rounds, run and thrown away (`PROFILE_WARMUP`); `baseline` has none.
- **The `baseline` load:** the generator
  [gcannon](https://github.com/MDA2AV/gcannon) (`io_uring`) rotates three
  requests per connection, a `GET` and two `POST` of `/baseline11`
  ([contract](https://http-arena.com/docs/test-profiles/h1/baseline/implementation/)),
  over 4,096 connections on the reference host.
- **The three entries size themselves from the CPUs they are given:** the
  BEAM by its schedulers, express by `os.availableParallelism()` workers, axum
  by `available_parallelism()` threads. None is told a number.

Four things the driver does that the design must work around:

1. **It tunes the host** unless `SKIP_TUNE=true`: governor, `sysctl`, the MTU
   of the loopback, a restart of the Docker daemon, all with `sudo`
   ([`scripts/lib/system.sh`](https://github.com/http-arena/HttpArena/blob/3433ebf3eb09a8be177a36f4fe1f0b130abbd6f9/scripts/lib/system.sh)).
2. **It prunes the Docker of the whole machine**, at the start and at the end
   of every call: `docker volume prune -f` and `docker image prune -f`. No
   setting turns it off. Since Docker 23 the first removes the unused volumes
   that have no name, and leaves the named ones; the second removes every
   untagged image nothing uses.
3. **It starts a Postgres on port 5432 of the host** as soon as the entry
   *subscribes* to a database profile in its `meta.json`, whichever profile is
   asked for. phoenix-bandit and express subscribe to one. On a machine where
   5432 is taken, the call fails; elsewhere, an idle Postgres shares the cores.
4. **It builds gcannon from the head of its repository** when the image is
   missing: the generator is not pinned by the commit of HTTP Arena.

## 3. Model

1. **Where the code is.** **Decided:** all of it in this repository. HTTP
   Arena is a checkout at a pinned commit, never a fork. Two things are added
   to that checkout, and nothing in it is changed: a host profile, and the
   derived entries below.
2. **The contract.** **Decided:** what is measured is the contract of HTTP
   Arena, unchanged: its requests, its rule on 2xx answers, its validation
   script. An entry that fails `scripts/validate.sh` is not measured.
3. **A run is one call of the driver, with `RUNS=1`.** **Decided.** The other
   way, one call with `RUNS=N` and its output parsed, keeps one server for all
   the runs of an entry. One call per run gives each run a fresh server, which
   is what a later before/after has to be robust to, lets the runs of the
   three entries be interleaved, and gives one result file per run with
   nothing to parse. It costs a container start and a cool-down per run.
4. **The spread.** **Decided:** for each figure, the median, the minimum and
   the maximum of the valid runs, and the spread as `(max - min) / median`. No
   standard deviation: five values do not carry one. Fewer than three valid
   runs give no spread, and the table says so.
5. **Cores.** **Decided:** the server and the generator have disjoint CPUs,
   set in a host profile of this repository, and the driver itself runs on the
   generator's. **Open** until measured (task 1.4): which cores go to which.
   The rule that decides is in §4.4.
6. **The host is not tuned.** **Decided:** `SKIP_TUNE=true`, always. The tool
   changes no system setting and asks for no privilege; it records the ones
   that move the numbers (governor, energy preference, turbo, mains or
   battery, kernel) with every session, and refuses to measure on battery
   unless forced. The README says what to set by hand, and why.
7. **The entries are not edited.** **Decided:** a *derived entry* is a copy of
   an upstream entry directory in which only `meta.json` differs: it
   subscribes to `baseline`, which is measured, and to `json-tls`, which is
   not. `validate.sh` mounts the certificates only for an entry that
   subscribes to a TLS profile, when the driver always does, and
   phoenix-bandit does not start without them. The application and its `Dockerfile` are the same bytes. Its `meta.json` also
   names the entry it was made from and the hash of its files
   (`derived_from`), which is what tells it from an upstream directory. This
   removes the Postgres of point 3 above, and is the form the before/after
   feature needs for a variant: an upstream entry plus one stated difference.
   The derived entry of `<entry>` as upstream ships it is named `<entry>-ref`.
8. **The Docker of the machine is not pruned.** **Decided:** the driver is
   run with a `docker` in front of the real one that answers `volume prune`
   and `image prune` without doing them, and passes everything else through:
   a developer's machine holds volumes and images that are not the
   benchmark's. The README says how to remove the images the tool built.
9. **The generator is pinned.** **Decided:** setup builds the gcannon image
   at a ref written beside the commit of HTTP Arena, before the driver can
   build it from the head.
10. **The form of the tool.** **Decided:** an Elixir Mix project with no
    dependency (OTP 27 has `json`), run as Mix tasks. The profile feature
    will have to talk to a running VM and read terms back, which a node does
    and a shell script does not; a BEAM developer has Elixir.
11. **CPU of a saturated run is context, not a result.** **Decided:** the
    driver samples it a few times per run, and writes the exact figure of the
    cgroup only for its fixed-rate profiles. For `baseline` the table shows
    the sampled figure and says so. The fixed-rate profile `latency-10k`,
    where CPU is the result, is one line of the host profile away: the
    profile feature decides whether it comes in.

## 4. Design

### 4.1 Layout

```text
pins.json                 the commits of HTTP Arena and of gcannon
priv/hosts/<name>.sh      one host profile per machine
priv/shim/docker          the docker that does not prune
lib/                      the modules of 4.5
docs/benchmark.md         this page, then the calibration of 4.4
_arena/                   the checkout of HTTP Arena, without site/ (ignored)
runs/                     the sessions (ignored)
```

### 4.2 Commands

| Command | Does |
|---|---|
| `mix otp_profiling.setup` | Fetches HTTP Arena at the pin into `_arena/`, installs the host profile and the derived entries in it, builds gcannon at its ref. Safe to run again. |
| `mix otp_profiling.check` | Says what the machine lacks or will distort: Docker, kernel, cgroup v2, `io_uring`, a port in use among 8080, 8081, 8082 and 8443, battery, the frequency settings. Changes nothing. |
| `mix otp_profiling.bench` | Runs a session and prints the table. Options: the entries, `--runs N` (5), `--host <name>`, `--force`. |

### 4.3 A session on disk

```text
runs/<utc time>-<host>/
  session.json            what was asked, and on what
  <entry>/<nn>/result.json   the file of the driver, byte for byte
  <entry>/<nn>/driver.log    what the driver printed
  <entry>/<nn>/server.log    the log of the container, as the driver saved it
  <entry>/<nn>/run.json      ours: times, exit status, valid or not and why,
                             the throttle counters of the CPU before and after
  summary.json            per entry and figure: the values, median, min, max
  summary.md              the table
```

- `session.json` identifies what was measured: the commit of this repository,
  the two pins, the host profile and its hash, each entry with the id of its
  image and the versions its runtime reports, the machine (CPU model, the two
  sets of cores, kernel, governor, energy preference, turbo, power source,
  memory), and the parameters.
- **A run directory is the unit the other features extend.** The profile
  features add files to it; the before/after feature reads `result.json` and
  `run.json` of two entries. Nothing is renamed after this feature.
- The file of the driver is kept as it is and never rewritten: latencies are
  strings with a unit there, and are converted when the summary is computed.
- **Order of the runs:** by rounds, each entry once per round, the first
  entry of a round rotating. No entry always runs after the same one, and a
  drift of the machine is spread over the three.
- One session at a time on a machine: the driver stops every container named
  `httparena-*` when it starts. A lock in `runs/` refuses a second session.

### 4.4 The host profile, and how it is chosen

The profile for the first machine, 4 fast cores (0-3) and 4 slow ones (4-7)
without SMT, has the shape upstream documents for "your own": Docker load
generators, no HTTP/3 generator, the two sets of CPUs, one generator thread per
generator CPU, `baseline` alone in the order, and one warm-up round.

Its values are not chosen by reasoning. Task 1.4 measures them, and writes the
figures in a *Calibration* section of this page:

- **The split.** First candidate: server on the fast cores, generator on the
  slow ones. It stands if *the server is what limits the result*, tested with
  the fastest entry, axum: with half the server's cores, its req/s must fall
  by about half. If they barely move, the generator was the limit, and the
  next candidate is tried: server on the slow cores and generator on the fast
  ones, then server on two fast cores and generator on the six others.
- **The connections.** 4,096, as on the reference host, if the generator
  holds them with no connect error: for Bandit, the number of connections is
  the number of processes, and is part of what is measured. Otherwise 512, as
  `lite`.
- **The length of a run**, among 5, 15 and 30 s, and the two cool-downs: the
  shortest values that do not widen the spread. A laptop that runs 5 s after
  a pause measures its turbo; one that runs 30 s measures its cooling.
- **The method, tested on itself:** two sessions in a row must give medians
  within each other's spread, for each entry. If they do not, the machine is
  not a bench machine with these settings, and the page says so.

### 4.5 Modules

| Module | Holds |
|---|---|
| `OtpProfiling.Pins` | `pins.json`: the two commits, full hashes or nothing |
| `OtpProfiling.Arena` | The checkout: where it is, its commit against the pin, the paths of its scripts, the ports its servers listen on |
| `OtpProfiling.Docker` | The few calls of `docker` the tool makes itself: is the daemon there, is an image there, build one |
| `OtpProfiling.Entry` | Derived entries: written from an upstream entry and a list of profiles, with the hash of what they were made from |
| `OtpProfiling.Host` | The facts of the machine, read from `/proc` and `/sys`, and what they allow |
| `OtpProfiling.Check` | The lines of `check`: the tools, Docker, the checkout and the generator, then the machine |
| `OtpProfiling.Driver` | One call of `benchmark.sh`: its environment, the shim in its `PATH`, its CPUs, a time limit |
| `OtpProfiling.Run` | One run: calls the driver, moves its files into the run directory, decides valid or not |
| `OtpProfiling.Session` | The order of the runs, the lock, `session.json`, and resuming nothing: an interrupted session stays incomplete |
| `OtpProfiling.Stats` | Median, minimum, maximum, spread; the units of the latencies |
| `OtpProfiling.Report` | `summary.json` and the table |

`Driver` is the only module that knows a script of HTTP Arena by name, and
`Arena` the only one that knows its layout: a change of pin is read there.

The checkout leaves `site/` out: the leaderboard and its published logs are
nine tenths of the tree (677 MiB of 743 at the pin), and the driver reads
nothing there when it runs under a host profile.

### 4.6 Failure

| What | Then |
|---|---|
| Docker absent, the checkout not at the pin, a port in use, a session locked | `bench` stops before any run, with the line of `check` that says why |
| On battery | The same, unless `--force`; the session records it |
| An image does not build, or the server does not answer | The driver exits non-zero: the run is recorded as failed with the end of its log, and the session goes on |
| A run rejected for its share of 2xx | The same. A failed run is never run again in its place: the table shows how many of N are valid |
| The CPU throttled during a run | The run stays valid and is marked; the table counts the marked runs |
| Interrupted | The driver removes its containers on exit; the session is kept and marked incomplete |
| The driver's layout changed after a new pin | `Run` finds no result file: failed, with the path it looked for |

While a run lasts, the server listens on every interface of the machine, on
8080 and, for phoenix-bandit, 8443: the README says so.

### 4.7 Tests and checks

- **ExUnit, without Docker.** `Stats` on fixed values; the reading of result
  files of the driver kept as fixtures, one per entry; `Entry` on a copy of an
  upstream `meta.json`; `Session` and `Run` against a stand-in for
  `benchmark.sh` that writes a result file, fails, or writes nothing.
- **One test with Docker**, excluded by default: a session of one run of one
  entry against the real driver.
- **The shim** is tested for what it must not do: with it, `docker volume
  prune` leaves a volume created by the test in place.
- A task passes `mix format --check-formatted`, `mix compile
  --warnings-as-errors` and `mix test`, in CI. The two tasks that measure
  (1.3, 1.4) pass by the figures they write on this page.

## 5. Could go upstream, later

Not tasks of this feature, and each is the maintainer's to send: a setting
that turns the pruning off; the exact CPU of the cgroup written for every
profile, since the driver already reads it; the Postgres started for the
profiles that run, not for those subscribed to.

## 6. Open questions

None. Settled with the maintainer on 2026-12-20: the tool is in Elixir; the
shim stays; the licence is Apache-2.0; `runs/` is out of git, which is cheap to
change.

## 7. Tasks

Workstream 1, *Benchmark*. Workstreams follow the features of the story: 2 the
coarse profile, 3 the before/after, 4 the flame graph, 5 the own OTP.

| Task | Outcome | Requires |
|---|---|---|
| 1.1 | The repository is a Mix project with no dependency; format, warnings and tests run in CI; the README says what the project is | none |
| 1.2 | `setup` fetches HTTP Arena at the pin and builds gcannon at its ref; `check` says what the machine lacks or will distort, and changes nothing | 1.1 |
| 1.3 | Derived entries exist for the three, pass `validate.sh`, and `baseline` has run once for each with the `lite` profile through the shim: the first figures are on this page, and no volume of the machine was removed | 1.2 |
| 1.4 | The host profile of the first machine is chosen by the four measurements of §4.4, and the *Calibration* section gives their figures | 1.3 |
| 1.5 | One run is one directory: the driver called with `RUNS=1`, its files kept, the run valid or failed with its reason | 1.2 |
| 1.6 | A session interleaves N runs of each entry under a lock, survives a failed run, and writes `session.json` and `summary.json` | 1.5 |
| 1.7 | `bench` prints the table of the three with their spread; two sessions in a row agree; the README says how to run it and what the figures may be compared with. Closes #2 | 1.4, 1.6 |

1.3 then 1.4 are measurements on the machine; 1.5 then 1.6 are code and need
no Docker to test. The two chains run in parallel after 1.2.

## First figures

Taken on 2026-12-20 to learn whether the first machine can do this at all.
**They are not results**: the server and the generator share every core, and
the machine was a desktop in use (load average of 4 to 5 before each entry).

- **Machine:** Intel Core Ultra 5 226V, 4 fast cores and 4 slow ones, 15 GiB;
  Linux 7.0; on mains, governor `powersave`, energy preference
  `balance_performance`, turbo on. No thermal throttling during the runs.
- **Load:** `baseline` with the `lite` host profile of HTTP Arena: 512
  connections, 4 generator threads, no pinning, 3 runs of 5 s, no warm-up.

What the driver kept, the best of the three runs:

| Entry | req/s | average | p99 | CPU (sampled) | memory |
|---|---|---|---|---|---|
| phoenix-bandit-ref | 133,047 | 3.86 ms | 13.00 ms | 544.7% | 221 MiB |
| express-ref | 206,227 | 2.49 ms | 13.50 ms | 537.3% | 1.1 GiB |
| axum-ref | 468,161 | 1.09 ms | 4.94 ms | 425.4% | 28 MiB |

The three runs, from its log, every answer a 2xx:

| Entry | run 1 | run 2 | run 3 | median | spread |
|---|---|---|---|---|---|
| phoenix-bandit-ref | 112,925 | 118,583 | 133,047 | 118,583 | 17.0% |
| express-ref | 203,023 | 206,227 | 202,371 | 203,023 | 1.9% |
| axum-ref | 463,090 | 466,677 | 468,161 | 466,677 | 1.1% |

What they say for the calibration:

- The machine can run it: no error, no reconnect, no throttling.
- phoenix-bandit gets faster at each run, on one server kept for the three.
  The best of three hides it. Whether it is a warm-up, and how long it lasts,
  comes before the length of a run: here each run has a fresh server.
- axum leaves the server at 4.3 cores of 8 while the generator has 4 threads:
  the generator may be what limits it. The split of §4.4 is the test.

**Validation:** `scripts/validate.sh` gives 30 passed and 0 failed for each of
the three. It leaves two things behind: a shell that sleeps for 800 s, and
`site/data/tls/<entry>.json` in the checkout.

**Docker:** 30 volumes before the first call and the same 30 after the last;
no Postgres was started. Building took 103 s for phoenix-bandit-ref, 47 s for
express-ref and 54 s for axum-ref, the three at once, then 68 s for h2load,
wrk and zrk at once. `baseline` uses none of these last three, and the driver
builds them when they are missing. Nothing failed.
