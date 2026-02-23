defmodule SheetworkWeb.Admin.QuoteLive do
  use Backpex.LiveResource,
    adapter_config: [
      schema: Sheetwork.Schema.Quote,
      repo: Sheetwork.Repo,
      update_changeset: &Sheetwork.Schema.Quote.changeset/3,
      create_changeset: &Sheetwork.Schema.Quote.changeset/3
    ],
    layout: {SheetworkWeb.Layouts, :admin}

  @impl Backpex.LiveResource
  def singular_name, do: "Quote"

  @impl Backpex.LiveResource
  def plural_name, do: "Quotes"

  @impl Backpex.LiveResource
  def fields do
    [
      text: %{module: Backpex.Fields.Textarea, label: "Quote"},
      author: %{module: Backpex.Fields.Text, label: "Author"},
      week: %{
        module: Backpex.Fields.BelongsTo,
        label: "Week",
        display_field: :start_date,
        live_resource: SheetworkWeb.Admin.WeekLive
      }
    ]
  end
end
