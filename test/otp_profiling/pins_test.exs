defmodule OtpProfiling.PinsTest do
  use ExUnit.Case, async: true

  alias OtpProfiling.Pins

  @hash String.duplicate("0123456789", 4)

  defp write(dir, json) do
    File.write!(Path.join(dir, "pins.json"), json)
    dir
  end

  test "the pins of this repository are full commit hashes" do
    pins = Pins.read!()

    assert pins.arena_repository =~ "HttpArena"
    assert byte_size(pins.arena_commit) == 40
    assert byte_size(pins.gcannon_commit) == 40
  end

  @tag :tmp_dir
  test "a branch is not a pin", %{tmp_dir: dir} do
    write(dir, ~s({"http_arena": {"repository": "r", "commit": "#{@hash}"},
                   "gcannon": {"commit": "main"}}))

    assert_raise ArgumentError, ~r/"main" is not a full commit hash/, fn -> Pins.read!(dir) end
  end

  @tag :tmp_dir
  test "a short hash is not a pin", %{tmp_dir: dir} do
    write(dir, ~s({"http_arena": {"repository": "r", "commit": "3433ebf"},
                   "gcannon": {"commit": "#{@hash}"}}))

    assert_raise ArgumentError, ~r/"3433ebf" is not a full commit hash/, fn -> Pins.read!(dir) end
  end

  @tag :tmp_dir
  test "a missing pin is named", %{tmp_dir: dir} do
    write(dir, ~s({"http_arena": {"repository": "r", "commit": "#{@hash}"}}))

    assert_raise ArgumentError, ~r/no gcannon.commit/, fn -> Pins.read!(dir) end
  end
end
