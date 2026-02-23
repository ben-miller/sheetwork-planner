defmodule SheetworkWeb.Admin.Fields.HasOne do
  @moduledoc """
  A display-only Backpex field for `has_one` associations.
  Backpex does not ship a HasOne field, so we implement one here.
  Use with `except: [:index, :new, :edit]` — form rendering is not supported.
  """
  use Backpex.Field, config_schema: [
    display_field: [type: :atom, required: true],
    live_resource: [type: :atom]
  ]

  alias Backpex.Router

  @impl Phoenix.LiveComponent
  def update(assigns, socket) do
    {_name, field_options} = assigns.field
    display_field = Map.fetch!(field_options, :display_field)

    socket
    |> assign(assigns)
    |> assign(:display_field, display_field)
    |> ok()
  end

  @impl Backpex.Field
  def render_value(%{value: nil} = assigns) do
    ~H"""
    <div>{Backpex.HTML.pretty_value(nil)}</div>
    """
  end

  def render_value(%{value: %Ecto.Association.NotLoaded{}} = assigns) do
    ~H"""
    <div>{Backpex.HTML.pretty_value(nil)}</div>
    """
  end

  @impl Backpex.Field
  def render_value(assigns) do
    assigns =
      assigns
      |> assign(:display_text, Map.get(assigns.value, assigns.display_field))
      |> assign_link()

    ~H"""
    <div>
      <%= if @link do %>
        <.link navigate={@link} class="hover:underline">{@display_text}</.link>
      <% else %>
        {Backpex.HTML.pretty_value(@display_text)}
      <% end %>
    </div>
    """
  end

  @impl Backpex.Field
  def render_form(assigns) do
    ~H""
  end

  # Tell Backpex this is an association so it gets preloaded automatically.
  @impl Backpex.Field
  def association?(_field), do: true

  # Return the queryable schema for this association.
  @impl Backpex.Field
  def schema({name, _field_options}, schema) do
    schema.__schema__(:association, name)
    |> Map.get(:queryable)
  end

  defp assign_link(assigns) do
    %{socket: socket, field_options: field_options, value: value, params: params} = assigns
    live_resource = Map.get(field_options, :live_resource)

    link =
      if live_resource && live_resource.can?(assigns, :show, value) do
        Router.get_path(socket, live_resource, params, :show, value)
      end

    assign(assigns, :link, link)
  end
end
