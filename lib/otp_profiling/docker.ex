defmodule OtpProfiling.Docker do
  @moduledoc """
  The few calls of `docker` the tool makes itself.

  The driver of HTTP Arena makes its own, to build an entry and to run it.
  These are the ones around it: is there a daemon that answers, is an image
  there, build the load generator at its pin.
  """

  @doc """
  The version of the daemon, as it answers the user who runs the tool.

  An error when there is no `docker`, or when the daemon does not answer this
  user: the tool asks for no privilege to reach it.
  """
  @spec server_version() :: {:ok, String.t()} | {:error, String.t()}
  def server_version do
    case docker(["version", "--format", "{{.Server.Version}}"]) do
      {out, 0} -> {:ok, out}
      {out, _} -> {:error, out |> String.split("\n") |> List.last()}
      nil -> {:error, "no docker in the PATH"}
    end
  end

  @doc "Whether the image is on the machine."
  @spec image?(String.t()) :: boolean()
  def image?(name), do: match?({_, 0}, docker(["image", "inspect", name]))

  @doc """
  The image of gcannon built at one commit.

  The commit is the tag: an image built from another commit has another name,
  and the driver is told which one to run (`GCANNON_IMAGE`).
  """
  @spec gcannon_image(String.t()) :: String.t()
  def gcannon_image(commit), do: "gcannon:" <> commit

  @doc """
  Builds an image, its output going to the terminal as it comes.
  """
  @spec build(String.t(), Path.t(), Path.t(), [{String.t(), String.t()}]) ::
          :ok | {:error, String.t()}
  def build(tag, dockerfile, context, build_args \\ []) do
    args =
      ["build", "--tag", tag, "--file", dockerfile] ++
        Enum.flat_map(build_args, fn {name, value} -> ["--build-arg", "#{name}=#{value}"] end) ++
        [context]

    case System.find_executable("docker") do
      nil ->
        {:error, "no docker in the PATH"}

      docker ->
        case System.cmd(docker, args, into: IO.stream(:stdio, :line), stderr_to_stdout: true) do
          {_, 0} -> :ok
          {_, status} -> {:error, "docker build of #{tag} exited #{status}"}
        end
    end
  end

  defp docker(args) do
    with docker when is_binary(docker) <- System.find_executable("docker") do
      {out, status} = System.cmd(docker, args, stderr_to_stdout: true)
      {String.trim(out), status}
    end
  end
end
