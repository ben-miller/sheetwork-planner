defmodule SheetworkWeb.Admin.Fields.PdfLink do
  use Backpex.Field, config_schema: []

  @impl Backpex.Field
  def render_value(assigns) do
    assigns = assign(assigns, :url, "/worksheets/weekly/week-#{assigns.item.start_date}")

    ~H"""
    <div>
      <.link href={@url} target="_blank" class="text-blue-600 underline">
        View PDF
      </.link>
    </div>
    """
  end

  @impl Backpex.Field
  def render_form(assigns) do
    ~H""
  end
end
