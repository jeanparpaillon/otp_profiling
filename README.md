# otp_profiling

A tool for working on the performance of the BEAM. It runs an
[HTTP Arena](https://http-arena.com/) workload against a Phoenix/Bandit
application and shows where the VM spent its time during that run, next to a
JavaScript and a Rust baseline, so that a target can be picked and a change
proved with a before/after.

The whole story, and the features it is cut into, is
[#1](https://github.com/jeanparpaillon/otp_profiling/issues/1).

## State

**No benchmark runs yet.** The first feature is under way: benchmarking
phoenix-bandit, express and axum on one machine, with the spread between runs
([#2](https://github.com/jeanparpaillon/otp_profiling/issues/2), designed in
[docs/benchmark.md](docs/benchmark.md)). What works today:

```sh
mix otp_profiling.setup   # HTTP Arena and its load generator, at the commits of pins.json
mix otp_profiling.check   # what the machine lacks to run the benchmark, or will distort
```

`setup` clones HTTP Arena into `_arena/` and builds one Docker image, that of
the load generator. `check` prints one line per check and exits non-zero when
one is blocking: a missing tool, a port in use, a machine on battery. Neither
changes a setting of the machine nor asks for a privilege.

## Requirements

- Erlang/OTP 27 or later, and Elixir 1.18 or later. The project has no
  dependency: JSON is read and written with the `json` module of OTP.
- Linux 6.1 or later with cgroup v2, and Docker 24 or later that answers
  your user, as HTTP Arena needs them. `mix otp_profiling.check` says the rest.

## Development

```sh
mix format --check-formatted
mix compile --warnings-as-errors
mix test                 # the tests that need no Docker
mix test --only docker   # the ones that build images and start containers
```

## Licence

Apache-2.0: see [LICENSE](LICENSE). HTTP Arena is MIT, is fetched and not
copied here, and is not affiliated with this project.
