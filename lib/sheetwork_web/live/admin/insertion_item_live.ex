defmodule SheetworkWeb.Admin.InsertionItemLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.ChecklistItem,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.ChecklistItem.changeset/3,
      create_changeset: &Sheetwork.Schema.ChecklistItem.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Insertion Item"

  @impl Backpex.LiveResource
  def plural_name, do: "Insertion Items"

  @impl Backpex.LiveResource
  def fields do
    [
      position: %{module: Backpex.Fields.Number, label: "Position"},
      text: %{module: Backpex.Fields.Text, label: "Text"},
      important: %{module: Backpex.Fields.Boolean, label: "Important"},
      insertion: %{
        module: Backpex.Fields.BelongsTo,
        label: "Insertion",
        display_field: :name,
        live_resource: SheetworkWeb.Admin.InsertionLive
      }
    ]
  end
end
