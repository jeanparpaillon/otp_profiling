# otp_profiling

A tool for working on the performance of the BEAM. It runs an
[HTTP Arena](https://http-arena.com/) workload against a Phoenix/Bandit
application and shows where the VM spent its time during that run, next to a
JavaScript and a Rust baseline, so that a target can be picked and a change
proved with a before/after.

The whole story, and the features it is cut into, is
[#1](https://github.com/jeanparpaillon/otp_profiling/issues/1).

## State

**Nothing runs yet.** The repository holds the design of the first feature and
an empty Mix project:

- [docs/benchmark.md](docs/benchmark.md): benchmarking phoenix-bandit, express
  and axum on one machine, with the spread between runs
  ([#2](https://github.com/jeanparpaillon/otp_profiling/issues/2)).

## Requirements

- Erlang/OTP 27 or later, and Elixir 1.18 or later. The project has no
  dependency: JSON is read and written with the `json` module of OTP.
- The benchmark will also need Linux 6.1 or later and Docker 24 or later, as
  HTTP Arena does.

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
