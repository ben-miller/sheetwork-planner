defmodule SheetworkWeb.Admin.WeekLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.Week,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.Week.changeset/3,
      create_changeset: &Sheetwork.Schema.Week.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Week"

  @impl Backpex.LiveResource
  def plural_name, do: "Weeks"

  @impl Backpex.LiveResource
  def fields do
    [
      start_date: %{module: Backpex.Fields.Date, label: "Start Date"},
      end_date: %{module: Backpex.Fields.Date, label: "End Date"},
      quote_text: %{module: Backpex.Fields.Textarea, label: "Quote"},
      quote_author: %{module: Backpex.Fields.Text, label: "Quote Author"},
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
