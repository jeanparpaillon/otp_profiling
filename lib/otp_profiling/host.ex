defmodule OtpProfiling.Host do
  @moduledoc """
  The facts of the machine that move a benchmark figure, and what they allow.

  Everything is read from `/proc` and `/sys`, under a root a test replaces.
  Nothing is ever written there: the tool changes no setting of the machine,
  it records them, and `checks/3` says which ones forbid a measurement and
  which ones only distort it.
  """

  @type check :: %{status: :ok | :warning | :blocking, name: String.t(), detail: String.t()}

  @type facts :: %{
          cpu_model: String.t() | nil,
          cores: %{fast: String.t(), slow: String.t()} | %{all: String.t() | nil},
          kernel: String.t() | nil,
          cgroup: 1 | 2 | nil,
          io_uring_disabled: non_neg_integer() | nil,
          governors: [String.t()],
          energy_preferences: [String.t()],
          turbo: boolean() | nil,
          power: :mains | :battery,
          memory_kib: non_neg_integer() | nil,
          throttle: %{core: non_neg_integer(), package: non_neg_integer()} | nil
        }

  @doc """
  The facts, read now.

  `cores` names two sets when the CPU has two kinds of cores, and one
  otherwise. `throttle` is the count of thermal throttling events since boot,
  summed over the CPUs: only its difference across a run means something. It
  is `nil` on a CPU that does not count them, which is not zero.
  """
  @spec facts(Path.t()) :: facts()
  def facts(root \\ "/") do
    %{
      cpu_model: cpu_model(root),
      cores: cores(root),
      kernel: read(root, "proc/sys/kernel/osrelease"),
      cgroup: cgroup(root),
      io_uring_disabled: integer(read(root, "proc/sys/kernel/io_uring_disabled")),
      governors: per_cpu(root, "cpufreq/scaling_governor"),
      energy_preferences: per_cpu(root, "cpufreq/energy_performance_preference"),
      turbo: turbo(root),
      power: power(root),
      memory_kib: memory_kib(root),
      throttle: throttle(root)
    }
  end

  @doc """
  The TCP ports something listens on, on any address.
  """
  @spec listening_ports(Path.t()) :: MapSet.t(pos_integer())
  def listening_ports(root \\ "/") do
    for file <- ["proc/net/tcp", "proc/net/tcp6"],
        {:ok, content} <- [File.read(Path.join(root, file))],
        line <- content |> String.split("\n") |> Enum.drop(1),
        # sl, local address, remote address, state: 0A is TCP_LISTEN.
        [_sl, local, _remote, "0A" | _] <- [String.split(line)],
        into: MapSet.new() do
      local |> String.split(":") |> List.last() |> String.to_integer(16)
    end
  end

  @doc """
  What the facts allow, one line each.

  `:blocking` is what makes a figure meaningless or the driver of HTTP Arena
  fail; `:warning` is what distorts a figure and is the user's to set.
  `ports` are the ones a server will listen on.
  """
  @spec checks(facts(), MapSet.t(pos_integer()), [pos_integer()]) :: [check()]
  def checks(facts, listening, ports) do
    [
      kernel_check(facts.kernel),
      cgroup_check(facts.cgroup),
      io_uring_check(facts.io_uring_disabled),
      ports_check(listening, ports),
      power_check(facts.power),
      frequency_check(facts)
    ]
  end

  @doc """
  Whether a version string starts with a version at or above `{major, minor}`.

      iex> OtpProfiling.Host.version_at_least?("7.0.0-48-generic", {6, 1})
      true
      iex> OtpProfiling.Host.version_at_least?("5.3.9(1)-release", {4, 4})
      true
      iex> OtpProfiling.Host.version_at_least?("23.0.6", {24, 0})
      false
  """
  @spec version_at_least?(String.t() | nil, {non_neg_integer(), non_neg_integer()}) :: boolean()
  def version_at_least?(nil, _minimum), do: false

  def version_at_least?(version, minimum) do
    case Regex.run(~r/\A(\d+)\.(\d+)/, version) do
      [_, major, minor] -> {String.to_integer(major), String.to_integer(minor)} >= minimum
      nil -> false
    end
  end

  # ── Checks ────────────────────────────────────────────────────────────────

  # gcannon, the load generator, is written on io_uring as Linux 6.1 has it.
  defp kernel_check(kernel) do
    if version_at_least?(kernel, {6, 1}) do
      line(:ok, "kernel", kernel)
    else
      line(:blocking, "kernel", "#{kernel || "unknown"}: the load generator needs Linux 6.1")
    end
  end

  # The driver pins a container to its CPUs with `--cpuset-cpus`, and reads the
  # CPU time of a server in its cgroup: both are cgroup v2 there.
  defp cgroup_check(2), do: line(:ok, "cgroup", "v2")

  defp cgroup_check(other) do
    found = if other, do: "v#{other}", else: "none found"
    line(:blocking, "cgroup", "#{found}: the driver pins and accounts with cgroup v2")
  end

  # 1 leaves io_uring to processes with CAP_SYS_ADMIN or of one group, which a
  # container is not; 2 leaves it to nobody. The file came with Linux 6.6.
  defp io_uring_check(disabled) when disabled in [nil, 0], do: line(:ok, "io_uring", "allowed")

  defp io_uring_check(disabled) do
    line(
      :blocking,
      "io_uring",
      "kernel.io_uring_disabled is #{disabled}: the load generator cannot start"
    )
  end

  defp ports_check(listening, ports) do
    case Enum.filter(ports, &MapSet.member?(listening, &1)) do
      [] ->
        line(:ok, "ports", "#{Enum.join(ports, ", ")} are free")

      taken ->
        line(
          :blocking,
          "ports",
          "#{Enum.join(taken, ", ")} in use: a server listens there, on the host network"
        )
    end
  end

  defp power_check(:mains), do: line(:ok, "power", "on mains")

  defp power_check(:battery) do
    line(:blocking, "power", "on battery: the CPU is held back, and no figure is worth keeping")
  end

  # With an energy preference, it decides and the governor says little: the
  # `powersave` of intel_pstate runs a CPU at full speed. Without one, the
  # governor is all there is.
  defp frequency_check(facts) do
    saving? =
      case facts.energy_preferences do
        [] -> facts.governors != ["performance"]
        preferences -> Enum.any?(preferences, &(&1 in ["power", "balance_power"]))
      end

    detail =
      [
        {"governor", Enum.join(facts.governors, "/")},
        {"energy preference", Enum.join(facts.energy_preferences, "/")},
        {"turbo", turbo_word(facts.turbo)}
      ]
      |> Enum.reject(fn {_, value} -> value == "" end)
      |> Enum.map_join(", ", fn {name, value} -> "#{name} #{value}" end)

    if saving? do
      line(:warning, "frequency", detail <> ": set for saving power, yours to change")
    else
      line(:ok, "frequency", detail)
    end
  end

  defp turbo_word(true), do: "on"
  defp turbo_word(false), do: "off"
  defp turbo_word(nil), do: ""

  defp line(status, name, detail), do: %{status: status, name: name, detail: detail}

  # ── Facts ─────────────────────────────────────────────────────────────────

  defp cpu_model(root) do
    with content when is_binary(content) <- read(root, "proc/cpuinfo"),
         [_, model] <- Regex.run(~r/^model name\s*:\s*(.+)$/m, content) do
      String.trim(model)
    else
      _ -> nil
    end
  end

  # A CPU with two kinds of cores has two PMUs, each naming its CPUs.
  defp cores(root) do
    fast = read(root, "sys/devices/cpu_core/cpus")
    slow = read(root, "sys/devices/cpu_atom/cpus")

    if fast && slow do
      %{fast: fast, slow: slow}
    else
      %{all: read(root, "sys/devices/system/cpu/online")}
    end
  end

  defp cgroup(root) do
    cond do
      File.exists?(Path.join(root, "sys/fs/cgroup/cgroup.controllers")) -> 2
      File.dir?(Path.join(root, "sys/fs/cgroup/cpu")) -> 1
      true -> nil
    end
  end

  defp turbo(root) do
    case {read(root, "sys/devices/system/cpu/intel_pstate/no_turbo"),
          read(root, "sys/devices/system/cpu/cpufreq/boost")} do
      {"0", _} -> true
      {"1", _} -> false
      {nil, "1"} -> true
      {nil, "0"} -> false
      _ -> nil
    end
  end

  # On battery when a battery of the machine discharges. A mouse has one too,
  # which always does: its scope is `Device`.
  defp power(root) do
    discharging? =
      root
      |> Path.join("sys/class/power_supply/*")
      |> Path.wildcard()
      |> Enum.any?(fn supply ->
        read(supply, "type") == "Battery" and read(supply, "scope") != "Device" and
          read(supply, "status") == "Discharging"
      end)

    if discharging?, do: :battery, else: :mains
  end

  defp memory_kib(root) do
    with content when is_binary(content) <- read(root, "proc/meminfo"),
         [_, kib] <- Regex.run(~r/^MemTotal:\s+(\d+) kB$/m, content) do
      String.to_integer(kib)
    else
      _ -> nil
    end
  end

  defp throttle(root) do
    core = per_cpu_counters(root, "thermal_throttle/core_throttle_count")
    package = per_cpu_counters(root, "thermal_throttle/package_throttle_count")

    if core == [] and package == [] do
      nil
    else
      %{core: Enum.sum(core), package: Enum.sum(package)}
    end
  end

  defp per_cpu_counters(root, file) do
    for path <- cpu_files(root, file), value = integer(read(path, "")), do: value
  end

  defp per_cpu(root, file) do
    for(path <- cpu_files(root, file), value = read(path, ""), do: value)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp cpu_files(root, file) do
    root |> Path.join("sys/devices/system/cpu/cpu[0-9]*/" <> file) |> Path.wildcard()
  end

  # The content of a file, trimmed; nil when it is absent, unreadable or empty.
  defp read(root, path) do
    case File.read(Path.join(root, path)) do
      {:ok, content} ->
        case String.trim(content) do
          "" -> nil
          trimmed -> trimmed
        end

      {:error, _} ->
        nil
    end
  end

  defp integer(nil), do: nil

  defp integer(text) do
    case Integer.parse(text) do
      {value, ""} -> value
      _ -> nil
    end
  end
end
