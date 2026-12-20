defmodule OtpProfiling.EntryTest do
  use ExUnit.Case, async: true

  alias OtpProfiling.{Arena, Entry}

  doctest OtpProfiling.Entry

  @moduletag :tmp_dir

  # A copy of an upstream entry, as small as one can be: a file with a leading
  # dot, a script that is executable, a directory.
  setup %{tmp_dir: arena} do
    source = Path.join(Arena.frameworks_dir(arena), "axum")
    File.mkdir_p!(Path.join(source, "src"))
    File.write!(Path.join(source, "Dockerfile"), "FROM rust:1.94\n")
    File.write!(Path.join(source, ".dockerignore"), "target\n")
    File.write!(Path.join(source, "src/main.rs"), "fn main() {}\n")
    File.write!(Path.join(source, "build.sh"), "#!/bin/sh\n")
    File.chmod!(Path.join(source, "build.sh"), 0o755)

    File.write!(Path.join(source, "meta.json"), """
    {"display_name": "axum", "language": "Rust", "engine": "hyper", "enabled": true,
     "tests": ["baseline", "async-db", "json"], "maintainers": []}
    """)

    %{arena: arena, source: source, target: Path.join(Arena.frameworks_dir(arena), "axum-ref")}
  end

  defp derive(arena), do: Entry.derive(arena, "axum", "axum-ref", ["baseline"])

  defp files(dir) do
    for path <- Path.wildcard(Path.join(dir, "**"), match_dot: true),
        File.regular?(path),
        into: %{},
        do: {Path.relative_to(path, dir), {File.read!(path), File.stat!(path).mode}}
  end

  defp meta(dir), do: dir |> Path.join("meta.json") |> File.read!() |> :json.decode()

  test "a derived entry differs by its meta.json alone", context do
    before = files(context.source)
    assert {:ok, %{name: "axum-ref", from: "axum"}} = derive(context.arena)

    assert Map.delete(files(context.target), "meta.json") == Map.delete(before, "meta.json")
    assert files(context.source) == before
  end

  test "its meta.json differs by the name, the profiles and the mark", context do
    assert {:ok, %{hash: hash}} = derive(context.arena)
    derived = meta(context.target)

    assert derived["display_name"] == "axum-ref"
    assert derived["tests"] == ["baseline"]
    assert derived["derived_from"] == %{"entry" => "axum", "hash" => hash}

    changed = ["display_name", "tests", "derived_from"]
    assert Map.drop(derived, changed) == Map.drop(meta(context.source), changed)
  end

  test "the hash changes with a content, a name, or an executable bit", context do
    main = Path.join(context.source, "src/main.rs")
    hashes = [Entry.hash(context.source)]

    File.write!(main, "fn main() { }\n")
    hashes = [Entry.hash(context.source) | hashes]

    File.rename!(main, Path.join(context.source, "src/lib.rs"))
    hashes = [Entry.hash(context.source) | hashes]

    File.chmod!(Path.join(context.source, "build.sh"), 0o644)
    hashes = [Entry.hash(context.source) | hashes]

    assert hashes == Enum.uniq(hashes)
  end

  test "deriving again starts from scratch", context do
    assert {:ok, first} = derive(context.arena)
    File.write!(Path.join(context.target, "left-over"), "")

    assert derive(context.arena) == {:ok, first}
    refute File.exists?(Path.join(context.target, "left-over"))
  end

  test "a name upstream uses is refused, and left as it is", context do
    File.cp_r!(context.source, context.target)
    before = files(context.target)

    assert {:error, reason} = derive(context.arena)
    assert reason =~ "is not a derived entry"
    assert files(context.target) == before
  end

  test "a profile the entry does not subscribe to is refused", context do
    assert {:error, reason} =
             Entry.derive(context.arena, "axum", "axum-ref", ["baseline", "grpc"])

    assert reason =~ "axum does not subscribe to grpc"
    refute File.exists?(context.target)
  end

  test "an entry that does not exist is refused", context do
    assert {:error, reason} = Entry.derive(context.arena, "nope", "nope-ref", ["baseline"])
    assert reason =~ "is not an entry"
  end
end
