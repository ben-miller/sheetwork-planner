defmodule Sheetwork.SlotTracks do
  @moduledoc """
  Helpers for managing SlotTrack insertion containers across a user's days.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Container, Day, Week}

  @doc "Ensure every existing day belonging to `user_id` has an insertion container for the given slot track, creating any that are missing."
  def ensure_insertion_containers_for_track(user_id, slot_track_id) do
    all_day_ids =
      Repo.all(
        from d in Day,
          join: w in Week, on: d.week_id == w.id,
          where: w.user_id == ^user_id,
          select: d.id
      )

    existing_day_ids =
      Repo.all(
        from c in Container,
          where: c.kind == "insertion" and c.slot_track_id == ^slot_track_id,
          select: c.day_id
      )
      |> MapSet.new()

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    missing_rows =
      Enum.reject(all_day_ids, &MapSet.member?(existing_day_ids, &1))
      |> Enum.map(fn day_id ->
        %{kind: "insertion", slot_track_id: slot_track_id, day_id: day_id,
          inserted_at: now, updated_at: now}
      end)

    if missing_rows != [] do
      Repo.insert_all(Container, missing_rows)
    end
  end
end
