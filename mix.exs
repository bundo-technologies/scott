defmodule Scott.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    [
      app: :scott,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      escript: [main_module: Scott.CLI, name: "scott"],
      dialyzer: [plt_add_apps: [:mix]]
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {Scott.Application, []}
    ]
  end

  defp deps do
    [
      {:req, "~> 0.5"},
      {:term_ui, "~> 2.0.0-rc.1"}
    ]
  end
end
