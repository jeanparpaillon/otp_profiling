defmodule OtpProfiling.CheckTest do
  use ExUnit.Case, async: true

  alias OtpProfiling.Check

  doctest OtpProfiling.Check

  test "a blocking line, and only one, forbids a measurement" do
    ok = %{status: :ok, name: "cgroup", detail: "v2"}
    warning = %{status: :warning, name: "frequency", detail: "governor powersave"}
    blocking = %{status: :blocking, name: "power", detail: "on battery"}

    refute Check.blocking?([ok, warning])
    assert Check.blocking?([ok, warning, blocking])
  end

  test "the lines are aligned whatever their status" do
    assert Check.format(%{status: :blocking, name: "http arena", detail: "no checkout"}) ==
             "blocking  http arena no checkout"

    assert Check.format(%{status: :warning, name: "frequency", detail: "governor powersave"}) ==
             "warning   frequency  governor powersave"
  end
end
