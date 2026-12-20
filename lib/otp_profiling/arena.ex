defmodule OtpProfiling.Arena do
  @moduledoc """
  The checkout of [HTTP Arena](https://github.com/http-arena/HttpArena), in
  `_arena/`.

  The only module that knows the layout of that repository: a change of pin is
  read here. It is a checkout at one commit, never a fork. Files are added to
  it (a host profile, derived entries), and none of its own is changed:
  `changed_files/1` is how that is held.
  """

  @dir "_arena"

  # `site/` is the leaderboard and its published logs: nine tenths of the tree,
  # and nothing the driver reads when it runs under a host profile.
  @sparse ["/*", "!/site/"]

  # scripts/lib/common.sh: what a server of an entry listens on, on the host
  # network. Plain HTTP/1.1, the same over TLS, HTTP/2 in clear, HTTP/2 over TLS.
  @ports [8080, 8081, 8082, 8443]

  @type state :: :absent | :not_a_checkout | :at_pin | {:at, commit :: String.t()}

  @doc "The checkout, under the root of this project."
  @spec dir(Path.t()) :: Path.t()
  def dir(root \\ File.cwd!()), do: Path.join(root, @dir)

  @doc "The ports a server of HTTP Arena listens on."
  @spec ports() :: [pos_integer()]
  def ports, do: @ports

  @doc "The driver: one call builds an entry, starts it and measures it."
  @spec benchmark_script(Path.t()) :: Path.t()
  def benchmark_script(dir), do: Path.join(dir, "scripts/benchmark.sh")

  @doc "The script that checks an entry against the contract of its profiles."
  @spec validate_script(Path.t()) :: Path.t()
  def validate_script(dir), do: Path.join(dir, "scripts/validate.sh")

  @doc "Where the driver looks for the host profile named by `HOST_PROFILE`."
  @spec hosts_dir(Path.t()) :: Path.t()
  def hosts_dir(dir), do: Path.join(dir, "scripts/lib/hosts")

  @doc "The entries, one directory each."
  @spec frameworks_dir(Path.t()) :: Path.t()
  def frameworks_dir(dir), do: Path.join(dir, "frameworks")

  @doc "The Dockerfile of the load generator, and the directory it is built in."
  @spec gcannon_dockerfile(Path.t()) :: Path.t()
  def gcannon_dockerfile(dir), do: Path.join(dir, "docker/gcannon.Dockerfile")

  @spec docker_context(Path.t()) :: Path.t()
  def docker_context(dir), do: Path.join(dir, "docker")

  @doc """
  Where the checkout is, against the commit it is pinned to.
  """
  @spec state(Path.t(), String.t()) :: state()
  def state(dir, commit) do
    cond do
      not File.exists?(dir) ->
        :absent

      # Without this, git would answer for the repository the directory is in:
      # this project's, whose HEAD is not the question.
      not File.exists?(Path.join(dir, ".git")) ->
        :not_a_checkout

      true ->
        case git(dir, ["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]) do
          {^commit, 0} -> :at_pin
          {head, 0} -> {:at, head}
          _ -> :not_a_checkout
        end
    end
  end

  @doc """
  The tracked files of the checkout that differ from its commit.

  Files added to it do not count: a host profile and the derived entries are
  untracked there, by design.
  """
  @spec changed_files(Path.t()) :: [String.t()]
  def changed_files(dir) do
    case git(dir, ["diff", "--name-only", "HEAD"]) do
      {"", 0} -> []
      {out, 0} -> String.split(out, "\n")
      {out, _} -> raise "git diff failed in #{dir}: #{out}"
    end
  end

  @doc """
  Brings the checkout to `commit`.

  Clones `repository` when there is no checkout, without the blobs it does not
  check out. Moves a checkout that is at another commit, and refuses to when a
  tracked file was changed there: what was changed would be lost, and what was
  measured with it was not HTTP Arena. At the commit already, it does nothing,
  and nothing is fetched.
  """
  @spec fetch(Path.t(), String.t(), String.t()) ::
          {:ok, :at_pin | :cloned | :moved} | {:error, String.t()}
  def fetch(dir, repository, commit) do
    case state(dir, commit) do
      :at_pin ->
        {:ok, :at_pin}

      :absent ->
        with :ok <- run(nil, ["clone", "--filter=blob:none", "--no-checkout", repository, dir]),
             :ok <- checkout(dir, commit) do
          {:ok, :cloned}
        end

      {:at, _other} ->
        case changed_files(dir) do
          [] ->
            with :ok <- ensure_commit(dir, commit),
                 :ok <- checkout(dir, commit) do
              {:ok, :moved}
            end

          changed ->
            {:error,
             "#{dir} is not at #{commit}, and has changes to tracked files: " <>
               Enum.join(changed, ", ")}
        end

      :not_a_checkout ->
        {:error, "#{dir} exists and is not a git checkout: remove it or move it away"}
    end
  end

  defp checkout(dir, commit) do
    with :ok <- run(dir, ["sparse-checkout", "set", "--no-cone" | @sparse]) do
      run(dir, ["checkout", "--quiet", "--detach", commit])
    end
  end

  # A commit newer than the clone is fetched with its branch: asking a server
  # for one commit by its hash is something not every server allows.
  defp ensure_commit(dir, commit) do
    case git(dir, ["cat-file", "-e", commit <> "^{commit}"]) do
      {_, 0} -> :ok
      _ -> run(dir, ["fetch", "--quiet", "--filter=blob:none", "origin"])
    end
  end

  defp run(dir, args) do
    case git(dir, args) do
      {_, 0} -> :ok
      {out, status} -> {:error, "git #{Enum.join(args, " ")} exited #{status}: #{out}"}
    end
  end

  defp git(dir, args) do
    args = if dir, do: ["-C", dir | args], else: args

    {out, status} =
      System.cmd("git", args, stderr_to_stdout: true, env: [{"GIT_TERMINAL_PROMPT", "0"}])

    {String.trim(out), status}
  end
end
