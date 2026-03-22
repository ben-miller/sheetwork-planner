defmodule SheetworkWeb.Admin.SlotTrackLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.SlotTrack,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.SlotTrack.changeset/3,
      create_changeset: &Sheetwork.Schema.SlotTrack.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Slot Track"

  @impl Backpex.LiveResource
  def plural_name, do: "Slot Tracks"

  @impl Backpex.LiveResource
  def fields do
    [
      name: %{module: Backpex.Fields.Text, label: "Name"},
      display_name: %{module: Backpex.Fields.Text, label: "Display Name"},
      scope: %{module: Backpex.Fields.Text, label: "Scope"}
    ]
  end
end
