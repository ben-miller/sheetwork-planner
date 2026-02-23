defmodule SheetworkWeb.Admin.TagLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.Tag,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.Tag.changeset/3,
      create_changeset: &Sheetwork.Schema.Tag.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Tag"

  @impl Backpex.LiveResource
  def plural_name, do: "Tags"

  @impl Backpex.LiveResource
  def fields do
    [
      name: %{module: Backpex.Fields.Text, label: "Name"},
      label: %{module: Backpex.Fields.Text, label: "Label"},
      days: %{
        module: Backpex.Fields.HasMany,
        label: "Days",
        display_field: :date,
        live_resource: SheetworkWeb.Admin.DayLive,
        except: [:index, :new, :edit]
      }
    ]
  end
end
