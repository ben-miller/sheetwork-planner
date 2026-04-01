defmodule SheetworkWeb.Admin.DayTagRegistryLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.DayTagRegistry,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.DayTagRegistry.changeset/3,
      create_changeset: &Sheetwork.Schema.DayTagRegistry.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Day Tag"

  @impl Backpex.LiveResource
  def plural_name, do: "Day Tags"

  @impl Backpex.LiveResource
  def fields do
    [
      name: %{module: Backpex.Fields.Text, label: "Name"}
    ]
  end
end
