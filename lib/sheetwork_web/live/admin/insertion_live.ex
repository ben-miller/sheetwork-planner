defmodule SheetworkWeb.Admin.InsertionLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.Insertion,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.Insertion.changeset/3,
      create_changeset: &Sheetwork.Schema.Insertion.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Insertion"

  @impl Backpex.LiveResource
  def plural_name, do: "Insertions"

  @impl Backpex.LiveResource
  def fields do
    [
      name: %{module: Backpex.Fields.Text, label: "Name"},
      display_name: %{module: Backpex.Fields.Text, label: "Display Name"},
      day: %{
        module: Backpex.Fields.BelongsTo,
        label: "Day",
        display_field: :date,
        live_resource: SheetworkWeb.Admin.DayLive
      },
      insertion_items: %{
        module: Backpex.Fields.HasMany,
        label: "Items",
        display_field: :text,
        live_resource: SheetworkWeb.Admin.InsertionItemLive,
        except: [:index, :new, :edit]
      }
    ]
  end
end
