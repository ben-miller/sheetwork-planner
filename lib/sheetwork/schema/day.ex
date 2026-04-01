defmodule Sheetwork.Schema.Day do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, ContextTag, DayTagRegistry, Container}

  schema "days" do
    field :date, :date
    field :day_of_week, :integer
    field :layout, :string
    field :exclude_agenda, :boolean, default: false
    # Virtual — populated by Builder.normalize_week before scheduling.
    field :schedule, :map, virtual: true

    belongs_to :week, Week
    belongs_to :day_tags_container, Container
    has_many :insertion_containers, Container, foreign_key: :day_id, where: [kind: "insertion"]
    many_to_many :context_tags, ContextTag,
      join_through: "day_context_tags",
      join_keys: [day_id: :id, context_tag_id: :id]
    many_to_many :day_tags, DayTagRegistry,
      join_through: "day_day_tags",
      join_keys: [day_id: :id, day_tag_registry_id: :id]

    timestamps(type: :utc_datetime)
  end

  def changeset(day, attrs, _metadata), do: changeset(day, attrs)

  def changeset(day, attrs) do
    day
    |> cast(attrs, [:date, :day_of_week, :week_id, :day_tags_container_id, :layout, :exclude_agenda])
    |> validate_required([:date, :day_of_week, :week_id])
    |> validate_inclusion(:day_of_week, 1..7)
    |> foreign_key_constraint(:week_id)
  end
end
