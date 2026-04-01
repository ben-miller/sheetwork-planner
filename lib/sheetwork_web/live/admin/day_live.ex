defmodule SheetworkWeb.Admin.DayLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.Day,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.Day.changeset/3,
      create_changeset: &Sheetwork.Schema.Day.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Day"

  @impl Backpex.LiveResource
  def plural_name, do: "Days"

  @impl Backpex.LiveResource
  def fields do
    [
      date: %{module: Backpex.Fields.Date, label: "Date"},
      day_of_week: %{module: Backpex.Fields.Number, label: "Day of Week"},
      week: %{
        module: Backpex.Fields.BelongsTo,
        label: "Week",
        display_field: :start_date,
        live_resource: SheetworkWeb.Admin.WeekLive
      },
      context_tags: %{
        module: Backpex.Fields.HasMany,
        label: "Context Tags",
        display_field: :name,
        live_resource: SheetworkWeb.Admin.TagLive,
        except: [:new, :edit]
      },
      insertions: %{
        module: Backpex.Fields.HasMany,
        label: "Insertions",
        display_field: :name,
        live_resource: SheetworkWeb.Admin.InsertionLive,
        except: [:index, :new, :edit]
      }
    ]
  end
end
