defmodule Sheetwork.Repo.Migrations.AddPdfCacheToWeeks do
  use Ecto.Migration

  def change do
    alter table(:weeks) do
      add :pdf_bytes, :binary
      add :pdf_cached_at, :utc_datetime
    end
  end
end
