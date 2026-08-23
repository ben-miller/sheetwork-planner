defmodule Mix.Tasks.Sheetwork.DeployWorker do
  use Mix.Task

  @shortdoc "Deploys the sheetwork.app offline-fallback Cloudflare Worker"

  @moduledoc """
  Regenerates offline-status-page/src/theme.json from the app's daisyUI theme
  (assets/css/app.css) and runs `wrangler deploy`. Requires wrangler on PATH
  and an authenticated session (`wrangler login`).

      mix sheetwork.deploy_worker
  """

  @impl Mix.Task
  def run(_args) do
    dir = Path.join(File.cwd!(), "offline-status-page")

    unless File.dir?(dir) do
      Mix.raise("offline-status-page/ not found — run this from the repo root")
    end

    if System.find_executable("wrangler") == nil do
      Mix.raise("wrangler not found on PATH (npm install -g wrangler)")
    end

    write_theme_json(dir)

    case System.cmd("wrangler", ["deploy"], cd: dir, into: IO.stream(:stdio, :line)) do
      {_, 0} -> Mix.shell().info("Deployed.")
      {_, status} -> Mix.raise("wrangler deploy failed (exit #{status})")
    end
  end

  # Pulls the light/dark daisyUI color tokens out of app.css, plus the
  # actual visible page background out of theme-default.css — the app's
  # real background (the light blue you see) comes from --sw-app-bg there,
  # not from daisyUI's --color-base-100 (which only styles component
  # surfaces, not the page itself). Missing that the first time round is why
  # the offline page looked nothing like the real app.
  defp write_theme_json(worker_dir) do
    css_path = Path.join(File.cwd!(), "assets/css/app.css")
    css = File.read!(css_path)

    themes =
      Regex.scan(~r/@plugin "\.\.\/vendor\/daisyui-theme" \{([^}]*)\}/s, css, capture: :all_but_first)
      |> Enum.map(fn [block] -> parse_theme_block(block) end)
      |> Map.new(fn theme -> {theme.name, theme} end)

    light = Map.fetch!(themes, "light")
    dark = Map.fetch!(themes, "dark")

    default_theme_path = Path.join(File.cwd!(), "assets/css/theme-default.css")
    app_bg = parse_app_background(File.read!(default_theme_path))

    theme_json = Path.join([worker_dir, "src", "theme.json"])

    File.write!(
      theme_json,
      Jason.encode!(%{light: light, dark: dark, app_bg: app_bg}, pretty: true) <> "\n"
    )

    Mix.shell().info("Wrote #{Path.relative_to_cwd(theme_json)} from #{Path.relative_to_cwd(css_path)}")
  end

  defp parse_app_background(css) do
    [_, value] = Regex.run(~r/--sw-app-bg:\s*([^;]+);/, css)
    String.trim(value)
  end

  @tokens ~w(base-100 base-200 base-300 base-content primary primary-content)

  defp parse_theme_block(block) do
    name =
      Regex.run(~r/name:\s*"([^"]+)"/, block) |> Enum.at(1)

    colors =
      for token <- @tokens, into: %{} do
        [_, value] = Regex.run(~r/--color-#{token}:\s*([^;]+);/, block)
        {token, String.trim(value)}
      end

    Map.put(colors, :name, name)
  end
end
