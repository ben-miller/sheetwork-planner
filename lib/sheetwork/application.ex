defmodule Sheetwork.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        SheetworkWeb.Telemetry,
        Sheetwork.Repo,
        {DNSCluster, query: Application.get_env(:sheetwork, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Sheetwork.PubSub},
        Sheetwork.PdfWorker,
        # Start a worker by calling: Sheetwork.Worker.start_link(arg)
        # {Sheetwork.Worker, arg},
        # Start to serve requests, typically the last entry
        SheetworkWeb.Endpoint
      ]
      |> maybe_add_file_watcher()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Sheetwork.Supervisor]

    Supervisor.start_link(children, opts)
  end

  # Live-reload broadcasting is dev-only; its FileSystem dependency isn't
  # even present in non-dev builds.
  if Mix.env() == :dev do
    defp maybe_add_file_watcher(children), do: children ++ [Sheetwork.FileWatcher]
  else
    defp maybe_add_file_watcher(children), do: children
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SheetworkWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
