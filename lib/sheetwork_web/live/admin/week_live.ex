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
      quote: %{
        module: SheetworkWeb.Admin.Fields.HasOne,
        label: "Quote",
        display_field: :text,
        live_resource: SheetworkWeb.Admin.QuoteLive,
        except: [:index, :new, :edit]
      },
      pdf: %{
        module: SheetworkWeb.Admin.Fields.PdfLink,
        label: "PDF",
        except: [:new, :edit]
      },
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
