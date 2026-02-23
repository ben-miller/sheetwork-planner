defmodule Sheetwork.Repo.Migrations.CreateReflectionPrompts do
  use Ecto.Migration

  def change do
    create table(:reflection_prompts) do
      add :position, :integer, null: false
      add :text, :text, null: false
      add :week_id, references(:weeks, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:reflection_prompts, [:week_id])

    create table(:reflection_prompt_only_tags, primary_key: false) do
      add :reflection_prompt_id, references(:reflection_prompts, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:reflection_prompt_only_tags, [:reflection_prompt_id])
    create index(:reflection_prompt_only_tags, [:tag_id])

    create table(:reflection_prompt_except_tags, primary_key: false) do
      add :reflection_prompt_id, references(:reflection_prompts, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:reflection_prompt_except_tags, [:reflection_prompt_id])
    create index(:reflection_prompt_except_tags, [:tag_id])
  end
end
