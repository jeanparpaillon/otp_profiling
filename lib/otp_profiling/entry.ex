defmodule OtpProfiling.Entry do
  @moduledoc """
  Derived entries: an entry of HTTP Arena, plus one stated difference.

  An upstream entry is never edited. Its copy differs by `meta.json` alone:

    * `tests` is cut to what is measured and validated. The driver starts a
      Postgres on port 5432 of the host for an entry that only *subscribes* to
      a database profile, whichever profile is asked for;
    * `display_name` is the name of the copy, so that a result says which one
      it is;
    * `derived_from` names the entry it was made from and the hash of its
      files. It is also what marks the directory as this tool's: one without it
      is upstream's, and is never written over.

  The application and its `Dockerfile` are the same bytes: what is measured is
  what upstream publishes.
  """

  alias OtpProfiling.Arena

  @meta "meta.json"
  @mark "derived_from"

  @upstream ["phoenix-bandit", "express", "axum"]

  # `baseline` is the one that is measured: the driver is asked for it by name.
  # `json-tls` is there for `validate.sh`, which mounts the certificates only for
  # an entry that subscribes to a TLS profile, when the driver always does.
  # phoenix-bandit opens its HTTPS listener whatever it subscribes to, and does
  # not start without them.
  @profiles ["baseline", "json-tls"]

  @type derived :: %{name: String.t(), from: String.t(), hash: String.t()}

  @doc "The entries compared, as upstream names them."
  @spec upstream() :: [String.t()]
  def upstream, do: @upstream

  @doc "The profiles the derived entries subscribe to."
  @spec profiles() :: [String.t()]
  def profiles, do: @profiles

  @doc """
  The name of the derived entry that changes nothing in the application.

      iex> OtpProfiling.Entry.reference("axum")
      "axum-ref"
  """
  @spec reference(String.t()) :: String.t()
  def reference(entry), do: entry <> "-ref"

  @doc """
  Writes the derived entry `name` from the entry `from`, in the checkout `arena`.

  A derived entry of that name is written again from scratch: nothing in it is
  anybody's work. A directory of that name that is not one is refused.
  """
  @spec derive(Path.t(), String.t(), String.t(), [String.t()]) ::
          {:ok, derived()} | {:error, String.t()}
  def derive(arena, from, name, profiles) do
    source = Path.join(Arena.frameworks_dir(arena), from)
    target = Path.join(Arena.frameworks_dir(arena), name)

    with {:ok, meta} <- read_meta(source),
         :ok <- subscribed(meta, from, profiles),
         :ok <- ours_or_absent(target) do
      hash = hash(source)

      File.rm_rf!(target)
      File.cp_r!(source, target)

      meta =
        Map.merge(meta, %{
          "display_name" => name,
          "tests" => profiles,
          @mark => %{"entry" => from, "hash" => hash}
        })

      File.write!(Path.join(target, @meta), [:json.encode(meta), "\n"])
      {:ok, %{name: name, from: from, hash: hash}}
    end
  end

  @doc """
  The hash of the files of an entry: their paths, whether they are executable,
  and their content.
  """
  @spec hash(Path.t()) :: String.t()
  def hash(dir) do
    dir
    |> files()
    |> Enum.reduce(:crypto.hash_init(:sha256), fn file, context ->
      path = Path.join(dir, file)
      content = File.read!(path)
      executable? = Bitwise.band(File.stat!(path).mode, 0o111) != 0

      # The size separates a content from the name that follows it.
      :crypto.hash_update(context, [file, 0, "#{executable?} #{byte_size(content)}", 0, content])
    end)
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end

  # Relative and sorted, the files with a leading dot among them.
  defp files(dir) do
    dir
    |> Path.join("**")
    |> Path.wildcard(match_dot: true)
    |> Enum.filter(&File.regular?/1)
    |> Enum.map(&Path.relative_to(&1, dir))
    |> Enum.sort()
  end

  defp read_meta(dir) do
    case File.read(Path.join(dir, @meta)) do
      {:ok, json} -> {:ok, :json.decode(json)}
      {:error, _} -> {:error, "#{dir} is not an entry: it has no #{@meta}"}
    end
  end

  # The driver skips a profile an entry does not subscribe to, and succeeds. A
  # profile upstream does not claim for the entry is one nobody has validated.
  defp subscribed(meta, from, profiles) do
    case profiles -- Map.get(meta, "tests", []) do
      [] -> :ok
      missing -> {:error, "#{from} does not subscribe to #{Enum.join(missing, ", ")}"}
    end
  end

  defp ours_or_absent(target) do
    if File.exists?(target) do
      case read_meta(target) do
        {:ok, %{@mark => _}} -> :ok
        _ -> {:error, "#{target} exists and is not a derived entry: choose another name"}
      end
    else
      :ok
    end
  end
end
