defmodule OtpProfiling.MixProject do
  use Mix.Project

  @source_url "https://github.com/jeanparpaillon/otp_profiling"

  # JSON is read and written with the `json` module, which came with OTP 27:
  # it stands for the one dependency the project would otherwise have.
  @min_otp 27

  if String.to_integer(System.otp_release()) < @min_otp do
    Mix.raise(
      "otp_profiling needs Erlang/OTP #{@min_otp} or later, and this is #{System.otp_release()}"
    )
  end

  def project do
    [
      app: :otp_profiling,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: [],
      description:
        "Benchmarks a Phoenix/Bandit application under an HTTP Arena workload " <>
          "and shows where the BEAM spent its time",
      source_url: @source_url,
      package: [licenses: ["Apache-2.0"], links: %{"GitHub" => @source_url}]
    ]
  end

  def application do
    [extra_applications: [:logger, :crypto]]
  end
end
