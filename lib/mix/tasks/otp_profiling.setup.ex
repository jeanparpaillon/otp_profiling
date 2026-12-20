defmodule Mix.Tasks.OtpProfiling.Setup do
  @shortdoc "Fetches HTTP Arena and builds its load generator, at the pins"

  @moduledoc """
  Leaves on the machine what a benchmark is run with, at the commits of
  `pins.json`:

    * HTTP Arena, checked out in `_arena/` without its `site/` directory;
    * the derived entries in that checkout (`OtpProfiling.Entry`), written again
      each time;
    * the image of gcannon, its load generator, named `gcannon:<commit>`.

      mix otp_profiling.setup

  Run again, it fetches nothing and builds nothing. It changes no setting of
  the machine and asks for no privilege.
  """

  use Mix.Task

  alias OtpProfiling.{Arena, Docker, Entry, Pins}

  @requirements ["app.config"]

  @impl Mix.Task
  def run(_args) do
    pins = Pins.read!()
    arena(pins)
    entries()
    gcannon(pins)
  end

  defp arena(pins) do
    dir = Arena.dir()
    short = String.slice(pins.arena_commit, 0, 7)

    if Arena.state(dir, pins.arena_commit) == :absent do
      info("HTTP Arena: cloning #{pins.arena_repository}")
    end

    case Arena.fetch(dir, pins.arena_repository, pins.arena_commit) do
      {:ok, :at_pin} -> info("HTTP Arena: already at #{short}, nothing fetched")
      {:ok, :cloned} -> info("HTTP Arena: cloned at #{short}")
      {:ok, :moved} -> info("HTTP Arena: moved to #{short}")
      {:error, reason} -> Mix.raise("HTTP Arena: " <> reason)
    end
  end

  defp entries do
    for from <- Entry.upstream() do
      name = Entry.reference(from)

      case Entry.derive(Arena.dir(), from, name, Entry.profiles()) do
        {:ok, %{hash: hash}} ->
          info("entry: #{name}, from #{from} (#{String.slice(hash, 0, 12)})")

        {:error, reason} ->
          Mix.raise("entry: " <> reason)
      end
    end
  end

  defp gcannon(pins) do
    image = Docker.gcannon_image(pins.gcannon_commit)

    if Docker.image?(image) do
      info("gcannon: #{image} is there, nothing built")
    else
      info("gcannon: building #{image}")
      dir = Arena.dir()

      # The Dockerfile is upstream's. Without this argument it builds the head
      # of gcannon's repository, which is what the driver does when the image
      # is missing.
      case Docker.build(image, Arena.gcannon_dockerfile(dir), Arena.docker_context(dir), [
             {"GCANNON_REF", pins.gcannon_commit}
           ]) do
        :ok -> info("gcannon: built #{image}")
        {:error, reason} -> Mix.raise("gcannon: " <> reason)
      end
    end
  end

  defp info(message), do: Mix.shell().info(message)
end
