defmodule OtpProfiling.Check do
  @moduledoc """
  What the machine lacks to run the benchmark, and what will distort it.

  One line per check, in the order a failure would be met: the tools the
  driver of HTTP Arena calls, Docker, the checkout and the load generator that
  `mix otp_profiling.setup` leaves, then the machine itself. Nothing is
  changed, and no privilege is asked for.
  """

  alias OtpProfiling.{Arena, Docker, Host, Pins}

  @type line :: Host.check()

  @doc """
  Every check, run now.

  `root` is this project, `sys_root` where `/proc` and `/sys` are read.
  """
  @spec run(Path.t(), Path.t()) :: [line()]
  def run(root \\ File.cwd!(), sys_root \\ "/") do
    pins = Pins.read!(root)

    tools() ++
      docker(pins) ++
      [arena(Arena.dir(root), pins)] ++
      Host.checks(Host.facts(sys_root), Host.listening_ports(sys_root), Arena.ports())
  end

  @doc "Whether a line forbids a measurement."
  @spec blocking?([line()]) :: boolean()
  def blocking?(lines), do: Enum.any?(lines, &(&1.status == :blocking))

  @doc """
  A line as it is printed.

      iex> OtpProfiling.Check.format(%{status: :ok, name: "cgroup", detail: "v2"})
      "ok        cgroup     v2"
  """
  @spec format(line()) :: String.t()
  def format(%{status: status, name: name, detail: detail}) do
    String.pad_trailing(to_string(status), 10) <> String.pad_trailing(name, 11) <> detail
  end

  # scripts/benchmark.sh and its libraries: bash arrays as 4.4 has them, python3
  # to read a meta.json, curl to wait for a server. git is this tool's, for the
  # checkout.
  defp tools do
    bash =
      case System.find_executable("bash") do
        nil ->
          line(:blocking, "bash", "not found")

        bash ->
          {version, _} = System.cmd(bash, ["-c", "echo \"$BASH_VERSION\""])
          version = String.trim(version)

          if Host.version_at_least?(version, {4, 4}) do
            line(:ok, "bash", version)
          else
            line(:blocking, "bash", "#{version}: the driver needs 4.4")
          end
      end

    [bash | Enum.map(["python3", "curl", "git"], &tool/1)]
  end

  defp tool(name) do
    case System.find_executable(name) do
      nil -> line(:blocking, name, "not found")
      path -> line(:ok, name, path)
    end
  end

  defp docker(pins) do
    case Docker.server_version() do
      {:ok, version} ->
        daemon =
          if Host.version_at_least?(version, {24, 0}) do
            line(:ok, "docker", version)
          else
            line(:blocking, "docker", "#{version}: HTTP Arena needs 24")
          end

        image = Docker.gcannon_image(pins.gcannon_commit)

        generator =
          if Docker.image?(image) do
            line(:ok, "gcannon", image)
          else
            line(:blocking, "gcannon", "no image #{image}: run mix otp_profiling.setup")
          end

        [daemon, generator]

      {:error, reason} ->
        [line(:blocking, "docker", "the daemon does not answer this user: #{reason}")]
    end
  end

  defp arena(dir, pins) do
    short = String.slice(pins.arena_commit, 0, 7)

    case Arena.state(dir, pins.arena_commit) do
      :at_pin ->
        case Arena.changed_files(dir) do
          [] ->
            line(:ok, "http arena", "at #{short}")

          changed ->
            line(
              :blocking,
              "http arena",
              "at #{short}, with tracked files changed: #{Enum.join(changed, ", ")}"
            )
        end

      {:at, other} ->
        line(
          :blocking,
          "http arena",
          "at #{String.slice(other, 0, 7)}, not at #{short}: run mix otp_profiling.setup"
        )

      :absent ->
        line(:blocking, "http arena", "no checkout: run mix otp_profiling.setup")

      :not_a_checkout ->
        line(:blocking, "http arena", "#{dir} is not a git checkout")
    end
  end

  defp line(status, name, detail), do: %{status: status, name: name, detail: detail}
end
