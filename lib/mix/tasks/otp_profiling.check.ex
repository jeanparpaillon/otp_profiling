defmodule Mix.Tasks.OtpProfiling.Check do
  @shortdoc "Says what the machine lacks to run the benchmark, or will distort"

  @moduledoc """
  Prints one line per check, each `ok`, `warning` or `blocking`:

      mix otp_profiling.check

  A `blocking` line is what makes the driver of HTTP Arena fail or a figure
  meaningless: a missing tool, a port in use, a machine on battery. A
  `warning` is what distorts a figure and is yours to set. The task exits
  non-zero when a line is blocking, and changes nothing.
  """

  use Mix.Task

  alias OtpProfiling.Check

  @requirements ["app.config"]

  @impl Mix.Task
  def run(_args) do
    lines = Check.run()
    Enum.each(lines, &Mix.shell().info(Check.format(&1)))

    if Check.blocking?(lines) do
      exit({:shutdown, 1})
    end
  end
end
