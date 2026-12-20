defmodule OtpProfiling.Pins do
  @moduledoc """
  What is measured with, and at which commit: `pins.json`, at the root.

  HTTP Arena is a checkout at one commit. Its load generator, gcannon, is not
  pinned by that commit: the driver builds it from the head of another
  repository when its image is missing. Both are pinned here, by a full commit
  hash, so that two sessions on different days measure with the same code.
  """

  @enforce_keys [:arena_repository, :arena_commit, :gcannon_commit]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          arena_repository: String.t(),
          arena_commit: String.t(),
          gcannon_commit: String.t()
        }

  @file_name "pins.json"

  @doc """
  Reads `pins.json` under `root`.

  Raises when a pin is missing, or is not a full commit hash: a branch or a tag
  moves, and a short hash is ambiguous one day.
  """
  @spec read!(Path.t()) :: t()
  def read!(root \\ File.cwd!()) do
    path = Path.join(root, @file_name)
    json = path |> File.read!() |> :json.decode()

    %__MODULE__{
      arena_repository: fetch!(json, ["http_arena", "repository"], path),
      arena_commit: json |> fetch!(["http_arena", "commit"], path) |> hash!(path),
      gcannon_commit: json |> fetch!(["gcannon", "commit"], path) |> hash!(path)
    }
  end

  defp fetch!(json, keys, path) do
    case get_in(json, keys) do
      value when is_binary(value) and value != "" -> value
      _ -> raise ArgumentError, "#{path}: no #{Enum.join(keys, ".")}"
    end
  end

  defp hash!(value, path) do
    if value =~ ~r/\A[0-9a-f]{40}\z/ do
      value
    else
      raise ArgumentError, "#{path}: #{inspect(value)} is not a full commit hash"
    end
  end
end
