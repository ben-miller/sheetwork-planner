export type TaskKind = "item" | "hint" | "separator" | "slot";

export interface Task {
  id: number;
  kind: TaskKind;
  text: string | null;
  order_key: string;
  important: boolean;
  appointment: boolean;
  core_task: boolean;
  highlight: boolean;
  satisfies: string[];
  applies: string[];
  requires: string | null;
  short_name: string | null;
  slot_name: string | null;
  only_tags: string[];
  except_tags: string[];
  container_id: number;
  children: Task[];
}

export interface Insertion {
  id: number;
  name: string;
  display_name: string | null;
  container_id: number;
  tasks: Task[];
}

export interface Routine {
  id: number;
  name: string;
  kind: "routine" | "hint_block";
  position: number;
  only_tags: string[];
  except_tags: string[];
  column?: number | null;
  tasks: Task[];
}

export interface Day {
  id: number;
  date: string;
  day_of_week: number;
  tags: string[];
  layout: "pinned" | "crammed" | null;
  exclude_agenda: boolean;
  insertions: Insertion[];
  resolved_routines: Routine[];
  slot_order: string[];
  full_slot_order: string[];
  agenda_items: Array<{ text: string; bold: boolean }>;
  day_tags_container_id: number;
  day_tasks: Task[];
  day_inbox_container_id: number;
  day_inbox_tasks: Task[];
  hidden_gating_tags: string[];
}

export interface WeekSlot {
  id: number;
  slot_type: string;
  position: number;
  container_id: number;
  tasks: Task[];
}

export interface SlotTypeCfg {
  scope: "day" | "week";
  label?: string;
  target?: string | number;
  tags?: string[];
  important?: boolean;
  only_tags?: string[];
  except_tags?: string[];
}

export interface SlotTrackCfg {
  label?: string;
  scope: "day";
  tags: string[];
  offers: string[];
}

export interface Week {
  id: number;
  start_date: string;
  end_date: string;
  quote: { text: string; author: string | null } | null;
  config: Record<string, unknown>;
  slot_registry: Record<string, SlotTrackCfg>;
  slot_targets: Record<string, SlotTypeCfg>;
  days: Day[];
  week_slots: WeekSlot[];
  scheduled_counts: Record<string, number>;
  scheduled_items: Record<string, Task[]>;
  appointment_items: Array<{ date: string; task: Task }>;
  untagged_items: Task[];
}

export interface WeekSummary {
  start_date: string;
  end_date: string;
}
