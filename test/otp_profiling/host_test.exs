defmodule OtpProfiling.HostTest do
  use ExUnit.Case, async: true

  alias OtpProfiling.Host

  doctest OtpProfiling.Host

  @moduletag :tmp_dir

  # A tree of `/proc` and `/sys` under the directory of the test.
  defp tree(root, files) do
    for {path, content} <- files do
      full = Path.join(root, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, content <> "\n")
    end

    root
  end

  @cpu "sys/devices/system/cpu"
  @supply "sys/class/power_supply"

  # A laptop with two kinds of cores, on cgroup v2, as the first machine is.
  defp laptop(extra) do
    Map.merge(
      %{
        "proc/cpuinfo" => "processor\t: 0\nmodel name\t: Some CPU 226V\nflags\t\t: fpu",
        "proc/meminfo" => "MemTotal:       15368804 kB\nMemFree:         3000000 kB",
        "proc/sys/kernel/osrelease" => "7.0.0-48-generic",
        "proc/sys/kernel/io_uring_disabled" => "0",
        "sys/fs/cgroup/cgroup.controllers" => "cpuset cpu io memory pids",
        "sys/devices/cpu_core/cpus" => "0-1",
        "sys/devices/cpu_atom/cpus" => "2-3",
        "#{@cpu}/online" => "0-3",
        "#{@cpu}/intel_pstate/no_turbo" => "0",
        "#{@cpu}/cpu0/cpufreq/scaling_governor" => "powersave",
        "#{@cpu}/cpu1/cpufreq/scaling_governor" => "powersave",
        "#{@cpu}/cpu0/cpufreq/energy_performance_preference" => "balance_power",
        "#{@cpu}/cpu1/cpufreq/energy_performance_preference" => "balance_power",
        "#{@cpu}/cpu0/thermal_throttle/core_throttle_count" => "1235",
        "#{@cpu}/cpu1/thermal_throttle/core_throttle_count" => "0",
        "#{@cpu}/cpu0/thermal_throttle/package_throttle_count" => "2783",
        "#{@cpu}/cpu1/thermal_throttle/package_throttle_count" => "386",
        "#{@supply}/ADP1/type" => "Mains",
        "#{@supply}/ADP1/online" => "1",
        "#{@supply}/BAT1/type" => "Battery",
        "#{@supply}/BAT1/status" => "Charging"
      },
      extra
    )
  end

  # A server: one kind of cores, cgroup v1, no battery, no energy preference,
  # no thermal counters, a kernel from before `io_uring_disabled`.
  defp server do
    %{
      "proc/cpuinfo" => "processor\t: 0\nmodel name\t: Some Server CPU",
      "proc/meminfo" => "MemTotal:       263000000 kB",
      "proc/sys/kernel/osrelease" => "5.15.0-100-generic",
      "sys/fs/cgroup/cpu/tasks" => "1",
      "#{@cpu}/online" => "0-127",
      "#{@cpu}/cpufreq/boost" => "0",
      "#{@cpu}/cpu0/cpufreq/scaling_governor" => "performance"
    }
  end

  defp check(lines, name), do: Enum.find(lines, &(&1.name == name))

  describe "facts/1" do
    test "of a laptop with two kinds of cores, on mains", %{tmp_dir: root} do
      assert Host.facts(tree(root, laptop(%{}))) == %{
               cpu_model: "Some CPU 226V",
               cores: %{fast: "0-1", slow: "2-3"},
               kernel: "7.0.0-48-generic",
               cgroup: 2,
               io_uring_disabled: 0,
               governors: ["powersave"],
               energy_preferences: ["balance_power"],
               turbo: true,
               power: :mains,
               memory_kib: 15_368_804,
               throttle: %{core: 1235, package: 3169}
             }
    end

    test "of a machine with one kind of cores, on cgroup v1", %{tmp_dir: root} do
      assert Host.facts(tree(root, server())) == %{
               cpu_model: "Some Server CPU",
               cores: %{all: "0-127"},
               kernel: "5.15.0-100-generic",
               cgroup: 1,
               io_uring_disabled: nil,
               governors: ["performance"],
               energy_preferences: [],
               turbo: false,
               power: :mains,
               memory_kib: 263_000_000,
               throttle: nil
             }
    end

    test "on battery when the battery of the machine discharges", %{tmp_dir: root} do
      files =
        laptop(%{"#{@supply}/ADP1/online" => "0", "#{@supply}/BAT1/status" => "Discharging"})

      assert Host.facts(tree(root, files)).power == :battery
    end

    test "the battery of a mouse does not put the machine on battery", %{tmp_dir: root} do
      files =
        laptop(%{
          "#{@supply}/hidpp_battery_9/type" => "Battery",
          "#{@supply}/hidpp_battery_9/scope" => "Device",
          "#{@supply}/hidpp_battery_9/status" => "Discharging"
        })

      assert Host.facts(tree(root, files)).power == :mains
    end

    test "of nothing at all: every fact is unknown, and none raises", %{tmp_dir: root} do
      facts = Host.facts(root)

      assert facts.kernel == nil
      assert facts.cgroup == nil
      assert facts.cores == %{all: nil}
      assert facts.governors == []
      assert facts.power == :mains
    end
  end

  describe "listening_ports/1" do
    test "the ports in the LISTEN state, over IPv4 and IPv6", %{tmp_dir: root} do
      tree(root, %{
        "proc/net/tcp" =>
          "  sl  local_address rem_address   st tx_queue rx_queue\n" <>
            "   0: 0100007F:1F90 00000000:0000 0A 00000000:00000000\n" <>
            "   1: 0100007F:9C40 0100007F:1F91 01 00000000:00000000",
        "proc/net/tcp6" =>
          "  sl  local_address                         remote_address                        st\n" <>
            "   0: 00000000000000000000000000000000:20FB 00000000000000000000000000000000:0000 0A"
      })

      # 0x1F90 is 8080 and listens; 0x9C40 is a connection, to 8081 on the
      # other side; 0x20FB is 8443.
      assert Host.listening_ports(root) == MapSet.new([8080, 8443])
    end

    test "none when the files are not there", %{tmp_dir: root} do
      assert Host.listening_ports(root) == MapSet.new()
    end
  end

  describe "checks/3" do
    @ports [8080, 8081, 8082, 8443]

    test "a laptop on mains is blocked by nothing, and warned of its frequency", %{tmp_dir: root} do
      lines = root |> tree(laptop(%{})) |> Host.facts() |> Host.checks(MapSet.new(), @ports)

      assert Enum.map(lines, & &1.name) ==
               ["kernel", "cgroup", "io_uring", "ports", "power", "frequency"]

      assert Enum.map(lines, & &1.status) == [:ok, :ok, :ok, :ok, :ok, :warning]

      assert check(lines, "frequency").detail =~
               "governor powersave, energy preference balance_power, turbo on"
    end

    test "on battery, the power line is blocking", %{tmp_dir: root} do
      files = laptop(%{"#{@supply}/BAT1/status" => "Discharging"})
      lines = root |> tree(files) |> Host.facts() |> Host.checks(MapSet.new(), @ports)

      assert %{status: :blocking, detail: "on battery" <> _} = check(lines, "power")
    end

    test "an old kernel and cgroup v1 are blocking", %{tmp_dir: root} do
      lines = root |> tree(server()) |> Host.facts() |> Host.checks(MapSet.new(), @ports)

      assert %{status: :blocking, detail: "5.15.0-100-generic" <> _} = check(lines, "kernel")
      assert %{status: :blocking, detail: "v1" <> _} = check(lines, "cgroup")
      # No file to say so: io_uring is not disabled.
      assert check(lines, "io_uring").status == :ok
      # No energy preference: the governor decides, and it is `performance`.
      assert %{status: :ok, detail: "governor performance, turbo off"} = check(lines, "frequency")
    end

    test "io_uring kept from containers is blocking", %{tmp_dir: root} do
      files = laptop(%{"proc/sys/kernel/io_uring_disabled" => "1"})
      lines = root |> tree(files) |> Host.facts() |> Host.checks(MapSet.new(), @ports)

      assert check(lines, "io_uring").status == :blocking
    end

    test "a port in use is blocking, and named", %{tmp_dir: root} do
      lines =
        root |> tree(laptop(%{})) |> Host.facts() |> Host.checks(MapSet.new([5432, 8443]), @ports)

      assert %{status: :blocking, detail: "8443 in use" <> _} = check(lines, "ports")
    end

    test "an energy preference for performance is no warning", %{tmp_dir: root} do
      files =
        laptop(%{
          "#{@cpu}/cpu0/cpufreq/energy_performance_preference" => "balance_performance",
          "#{@cpu}/cpu1/cpufreq/energy_performance_preference" => "performance"
        })

      lines = root |> tree(files) |> Host.facts() |> Host.checks(MapSet.new(), @ports)

      assert check(lines, "frequency").status == :ok
    end
  end
end
