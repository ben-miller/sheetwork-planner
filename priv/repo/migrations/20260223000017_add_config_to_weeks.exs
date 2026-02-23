defmodule Sheetwork.Repo.Migrations.AddConfigToWeeks do
  use Ecto.Migration

  def change do
    alter table(:weeks) do
      add :config, :map, default: %{}
    end
  end
end
