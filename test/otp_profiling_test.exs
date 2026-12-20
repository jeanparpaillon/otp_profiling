defmodule OtpProfilingTest do
  use ExUnit.Case, async: true

  # Both are decisions of docs/benchmark.md (§3, decision 10): the tool has no
  # dependency, and OTP's own `json` is why it needs none.

  test "the OTP that runs the tool has the json module" do
    assert {:module, :json} = Code.ensure_loaded(:json)
    assert :json.decode(~s({"rps": 486848})) == %{"rps" => 486_848}
  end

  test "the project has no dependency" do
    assert Mix.Project.config()[:deps] == []
  end
end
