defmodule Sheetwork.Factory do
  use ExMachina.Ecto, repo: Sheetwork.Repo

  alias Sheetwork.Accounts.User
  alias Sheetwork.Schema.{Container, ContextTag, Day, SlotTrack, Task, Week}

  def user_factory do
    %User{
      email: sequence(:email, &"user#{&1}@example.com"),
      confirmed_at: DateTime.utc_now(:second),
      hashed_password: Bcrypt.hash_pwd_salt("hello world!")
    }
  end

  def week_factory do
    start_date = ~D[2026-01-05]

    %Week{
      user: build(:user),
      start_date: start_date,
      end_date: Date.add(start_date, 6),
      config: %{},
      meta: %{}
    }
  end

  def container_factory do
    %Container{kind: "day_tags"}
  end

  def day_factory do
    date = ~D[2026-01-05]

    %Day{
      week: build(:week),
      date: date,
      day_of_week: Date.day_of_week(date),
      day_tags_container: build(:container, kind: "day_tags"),
      day_inbox_container: build(:container, kind: "day_inbox"),
      tags_customized: false
    }
  end

  def slot_track_factory do
    %SlotTrack{
      user: build(:user),
      name: sequence(:slot_track_name, &"track-#{&1}"),
      display_name: sequence(:slot_track_display_name, &"Track #{&1}"),
      scope: "day",
      offers: []
    }
  end

  def context_tag_factory do
    %ContextTag{name: sequence(:context_tag_name, &"tag-#{&1}")}
  end

  def task_factory do
    %Task{
      container: build(:container),
      kind: :item,
      text: sequence(:task_text, &"Task #{&1}"),
      order_key: Task.order_key(1)
    }
  end
end
