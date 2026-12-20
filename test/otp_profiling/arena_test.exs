defmodule OtpProfiling.ArenaTest do
  use ExUnit.Case, async: true

  alias OtpProfiling.Arena

  @moduletag :tmp_dir

  # A stand-in for the repository of HTTP Arena: two commits, a script, and a
  # `site/` that a checkout must leave out.
  setup %{tmp_dir: tmp} do
    upstream = Path.join(tmp, "upstream")
    File.mkdir_p!(Path.join(upstream, "scripts"))
    File.mkdir_p!(Path.join(upstream, "site"))
    git!(upstream, ["init", "--quiet", "--initial-branch=main"])

    File.write!(Path.join(upstream, "scripts/benchmark.sh"), "echo first\n")
    File.write!(Path.join(upstream, "site/leaderboard.json"), "{}\n")
    first = commit!(upstream, "first")

    File.write!(Path.join(upstream, "scripts/benchmark.sh"), "echo second\n")
    second = commit!(upstream, "second")

    %{upstream: upstream, first: first, second: second, dir: Path.join(tmp, "_arena")}
  end

  # The configuration of whoever runs the tests is kept out: a commit there
  # may be signed, or refused by a hook.
  defp git!(dir, args) do
    {out, 0} =
      System.cmd(
        "git",
        ["-C", dir, "-c", "user.name=test", "-c", "user.email=test@invalid"] ++ args,
        stderr_to_stdout: true,
        env: [{"GIT_CONFIG_GLOBAL", "/dev/null"}, {"GIT_CONFIG_SYSTEM", "/dev/null"}]
      )

    String.trim(out)
  end

  defp commit!(dir, message) do
    git!(dir, ["add", "--all"])
    git!(dir, ["commit", "--quiet", "--message", message])
    git!(dir, ["rev-parse", "HEAD"])
  end

  test "no checkout is absent, and a directory that is not one is said so", context do
    assert Arena.state(context.dir, context.first) == :absent

    # Inside a git repository, as `_arena/` is in this project: git must not
    # answer for the repository around it.
    inside = Path.join(context.upstream, "scripts")
    assert Arena.state(inside, context.first) == :not_a_checkout
    assert {:error, reason} = Arena.fetch(inside, context.upstream, context.first)
    assert reason =~ "is not a git checkout"
  end

  test "a clone is at the pin, without site/, and a second fetch does nothing", context do
    assert Arena.fetch(context.dir, context.upstream, context.first) == {:ok, :cloned}
    assert Arena.state(context.dir, context.first) == :at_pin
    assert File.read!(Arena.benchmark_script(context.dir)) == "echo first\n"
    refute File.exists?(Path.join(context.dir, "site"))
    assert Arena.changed_files(context.dir) == []

    assert Arena.fetch(context.dir, context.upstream, context.first) == {:ok, :at_pin}
  end

  test "a checkout that is not at the pin is found, and moved", context do
    assert Arena.fetch(context.dir, context.upstream, context.first) == {:ok, :cloned}
    assert Arena.state(context.dir, context.second) == {:at, context.first}

    assert Arena.fetch(context.dir, context.upstream, context.second) == {:ok, :moved}
    assert Arena.state(context.dir, context.second) == :at_pin
    assert File.read!(Arena.benchmark_script(context.dir)) == "echo second\n"
    refute File.exists?(Path.join(context.dir, "site"))
  end

  test "a pin newer than the clone is fetched", context do
    assert Arena.fetch(context.dir, context.upstream, context.second) == {:ok, :cloned}

    File.write!(Path.join(context.upstream, "scripts/benchmark.sh"), "echo third\n")
    third = commit!(context.upstream, "third")

    assert Arena.fetch(context.dir, context.upstream, third) == {:ok, :moved}
    assert File.read!(Arena.benchmark_script(context.dir)) == "echo third\n"
  end

  test "a checkout with a tracked file changed is not moved", context do
    assert Arena.fetch(context.dir, context.upstream, context.first) == {:ok, :cloned}
    File.write!(Arena.benchmark_script(context.dir), "echo mine\n")

    assert Arena.changed_files(context.dir) == ["scripts/benchmark.sh"]
    assert {:error, reason} = Arena.fetch(context.dir, context.upstream, context.second)
    assert reason =~ "scripts/benchmark.sh"
    assert File.read!(Arena.benchmark_script(context.dir)) == "echo mine\n"
  end

  test "a file added to the checkout is not a change", context do
    assert Arena.fetch(context.dir, context.upstream, context.first) == {:ok, :cloned}
    File.mkdir_p!(Arena.hosts_dir(context.dir))
    File.write!(Path.join(Arena.hosts_dir(context.dir), "mine.sh"), "THREADS=4\n")

    assert Arena.changed_files(context.dir) == []
    assert Arena.fetch(context.dir, context.upstream, context.second) == {:ok, :moved}
    assert File.exists?(Path.join(Arena.hosts_dir(context.dir), "mine.sh"))
  end
end
