defmodule OtpProfiling.ShimTest do
  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  @shim Path.expand("../priv/shim", __DIR__)

  # A stand-in for the real docker: one line per argument it is given.
  setup %{tmp_dir: dir} do
    bin = Path.join(dir, "bin")
    log = Path.join(dir, "calls")
    File.mkdir_p!(bin)

    File.write!(Path.join(bin, "docker"), """
    #!/usr/bin/env bash
    printf '<%s>\\n' "$@" >>"#{log}"
    echo answered
    exit 3
    """)

    File.chmod!(Path.join(bin, "docker"), 0o755)
    %{path: "#{@shim}:#{bin}:#{System.get_env("PATH")}", log: log}
  end

  defp docker(path, args) do
    System.cmd(Path.join(@shim, "docker"), args, env: [{"PATH", path}], stderr_to_stdout: true)
  end

  test "the two prunes succeed and never reach docker", %{path: path, log: log} do
    assert docker(path, ["volume", "prune", "-f"]) == {"", 0}
    assert docker(path, ["image", "prune", "-f"]) == {"", 0}
    refute File.exists?(log)
  end

  test "any other call goes through: arguments, output and status", %{path: path, log: log} do
    args = ["run", "-e", "A=two words", "", "volume", "prune"]

    assert docker(path, args) == {"answered\n", 3}
    assert File.read!(log) == Enum.map_join(args, &"<#{&1}>\n")
  end

  test "it does not call itself, however the PATH names its directory", %{path: path, log: log} do
    assert docker("#{@shim}/../shim:#{path}", ["ps"]) == {"answered\n", 3}
    assert File.read!(log) == "<ps>\n"
  end

  # Docker removes the unused volumes that have no name, and only those. The
  # filter keeps the prune on the volume of this test: a shim that is broken
  # must not cost the machine its own.
  @tag :docker
  test "with it, a prune leaves a volume in place" do
    label = "otp_profiling.test=#{System.unique_integer([:positive])}-#{System.os_time()}"
    prune = ["volume", "prune", "-f", "--filter", "label=#{label}"]
    {volume, 0} = System.cmd("docker", ["volume", "create", "--label", label])
    volume = String.trim(volume)

    there? = fn ->
      match?({_, 0}, System.cmd("docker", ["volume", "inspect", volume], stderr_to_stdout: true))
    end

    assert docker("#{@shim}:#{System.get_env("PATH")}", prune) == {"", 0}
    assert there?.()

    # The same prune without the shim removes it: the test proves something.
    {_, 0} = System.cmd("docker", prune)
    refute there?.()
  end
end
