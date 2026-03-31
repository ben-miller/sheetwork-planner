defmodule Sheetwork.Schema.Routine do
  @moduledoc "In-memory struct representing a resolved routine (never stored in DB)."

  defstruct [
    :id, :position, :name,
    kind: :routine,
    tasks: [],
    only_tags: [],
    except_tags: [],
    highlight: false,
    important: false,
    new_column: false
  ]
end
