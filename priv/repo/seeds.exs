# Script for populating the database with demo users and data.
#
# Run with:  mix run priv/repo/seeds.exs
#
# This script is idempotent — safe to run multiple times.
# Existing users are left untouched; task containers that already
# contain tasks are skipped.
#
# Demo accounts (all use password: "demopassword!"):
#   leslie@pawnee.gov        – Leslie Knope (Parks & Recreation)
#   hermione@hogwarts.edu    – Hermione Granger (Harry Potter)
#   scully@fbi.gov           – Dana Scully (The X-Files)
#   tony@stark.industries    – Tony Stark (Iron Man)

defmodule Seeds do
  import Ecto.Query

  alias Sheetwork.{Repo, Accounts, WeekFactory}
  alias Sheetwork.Accounts.User
  alias Sheetwork.Schema.{Container, Day, Task, RoutineTemplate, SlotTrack, Week}

  @demo_password "demopassword!"

  def run do
    leslie   = create_leslie()
    hermione = create_hermione()
    scully   = create_scully()
    tony     = create_tony()

    IO.puts("\n✓ Seed complete.\n")
    IO.puts("  Email / Password:")
    for u <- [leslie, hermione, scully, tony] do
      IO.puts("  #{String.pad_trailing(u.email, 26)} / #{@demo_password}")
    end
    IO.puts("")
  end

  # Returns the Monday of the current week.
  def current_monday do
    today = Date.utc_today()
    Date.add(today, 1 - Date.day_of_week(today))
  end

  # ── Leslie Knope ─────────────────────────────────────────────────────────────

  def create_leslie do
    IO.puts("\n🧇  Leslie Knope (leslie@pawnee.gov)")
    user = find_or_create_user("leslie@pawnee.gov", @demo_password)

    create_slot_track(user.id, "morning_tasks", "Morning Prep",         "day",  [])
    create_slot_track(user.id, "main_tasks",    "Main Work",            "day",  ["*"])
    create_slot_track(user.id, "council_work",  "Council Work",         "day",  [])
    create_slot_track(user.id, "projects_week", "This Week's Projects", "week", [])

    create_routine_template(user.id, [
      {"🧇 Morning Routine", [
        {:item, "Confirm waffle order at J.J.'s Diner", [core_task: true]},
        {:item, "Read Pawnee Journal — circle all Parks mentions", []},
        {:slot, "morning_tasks", []}
      ], [highlight: true]},
      {"Main Work", [
        {:slot, "main_tasks", []}
      ], []},
      {"City Council", [
        {:slot, "council_work", []},
        {:item, "Practice impassioned speech in mirror", []}
      ], [only_tags: ["weekday"]]},
      {"Community & Team", [
        {:item, "Morning huddle — Tom, Ann, Ben, Chris, April, Donna, Jerry", []},
        {:item, "Update team compliments board", []},
        {:item, "Send appreciation email to one team member (rotate schedule)", []}
      ], []}
    ])

    monday = current_monday()
    create_week_for(user.id, monday)
    create_week_for(user.id, Date.add(monday, 7))
    seed_tasks(user, :leslie)
    user
  end

  # ── Hermione Granger ─────────────────────────────────────────────────────────

  def create_hermione do
    IO.puts("\n📚  Hermione Granger (hermione@hogwarts.edu)")
    user = find_or_create_user("hermione@hogwarts.edu", @demo_password)

    create_slot_track(user.id, "morning_tasks", "Morning Study",      "day",  [])
    create_slot_track(user.id, "main_tasks",    "Core Study",         "day",  ["*"])
    create_slot_track(user.id, "spellwork",     "Spellwork",          "day",  [])
    create_slot_track(user.id, "revision_week", "This Week's Revision","week", [])

    create_routine_template(user.id, [
      {"Morning Study", [
        {:item, "Review previous day's notes — highlight key theorems", [core_task: true]},
        {:item, "Read ahead in 'Magical Theory' — at least two chapters", []},
        {:slot, "morning_tasks", []}
      ], [highlight: true]},
      {"Core Study Block", [
        {:slot, "main_tasks", []}
      ], []},
      {"Spellwork", [
        {:item, "Wand-work warm-up (correct pronunciation is non-negotiable)", []},
        {:slot, "spellwork", []},
        {:item, "Document results in spell journal", []}
      ], []},
      {"S.P.E.W. & Reading", [
        {:item, "Draft S.P.E.W. membership pamphlet revision", []},
        {:item, "Recreational reading — 'Hogwarts: A History' (any edition)", []}
      ], [only_tags: ["weekend"]]}
    ])

    monday = current_monday()
    create_week_for(user.id, monday)
    create_week_for(user.id, Date.add(monday, 7))
    seed_tasks(user, :hermione)
    user
  end

  # ── Dana Scully ──────────────────────────────────────────────────────────────

  def create_scully do
    IO.puts("\n🔬  Dana Scully (scully@fbi.gov)")
    user = find_or_create_user("scully@fbi.gov", @demo_password)

    create_slot_track(user.id, "morning_tasks", "Field Prep",          "day",  [])
    create_slot_track(user.id, "main_tasks",    "Investigation",       "day",  ["*"])
    create_slot_track(user.id, "lab_work",      "Lab Work",            "day",  [])
    create_slot_track(user.id, "reports_week",  "This Week's Reports", "week", [])

    create_routine_template(user.id, [
      {"Morning Field Readiness", [
        {:item, "Verify sidearm (Glock 19, holster, two spare magazines)", [core_task: true]},
        {:item, "Check FBI badge and credentials", []},
        {:slot, "morning_tasks", []}
      ], [highlight: true]},
      {"Investigation", [
        {:slot, "main_tasks", []}
      ], []},
      {"Lab Work", [
        {:item, "Prepare specimen slides (properly labeled)", []},
        {:slot, "lab_work", []},
        {:item, "Document findings with scientific precision", []}
      ], []},
      {"End-of-Day Report", [
        {:item, "Submit case report to Assistant Director Skinner", []},
        {:item, "Back up investigation files (classified servers only)", []}
      ], [only_tags: ["weekday"]]}
    ])

    monday = current_monday()
    create_week_for(user.id, monday)
    create_week_for(user.id, Date.add(monday, 7))
    seed_tasks(user, :scully)
    user
  end

  # ── Tony Stark ───────────────────────────────────────────────────────────────

  def create_tony do
    IO.puts("\n🦾  Tony Stark (tony@stark.industries)")
    user = find_or_create_user("tony@stark.industries", @demo_password)

    create_slot_track(user.id, "morning_tasks", "JARVIS Brief",      "day",  [])
    create_slot_track(user.id, "main_tasks",    "R&D Lab",           "day",  ["*"])
    create_slot_track(user.id, "suit_work",     "Suit Work",         "day",  [])
    create_slot_track(user.id, "ops_week",      "This Week's Ops",   "week", [])

    create_routine_template(user.id, [
      {"JARVIS Morning Brief", [
        {:item, "JARVIS diagnostics: all systems nominal", [core_task: true]},
        {:item, "Arc reactor output check — 3 GJ minimum", []},
        {:slot, "morning_tasks", []}
      ], [highlight: true]},
      {"R&D Lab", [
        {:slot, "main_tasks", []}
      ], []},
      {"Suit Work", [
        {:item, "Run Mark L diagnostic cycle", [core_task: true]},
        {:slot, "suit_work", []},
        {:item, "Document everything. Pepper will ask.", []}
      ], []},
      {"Avengers & Ops", [
        {:item, "Review mission debrief: what went well, what exploded unnecessarily", []},
        {:item, "Brief Pepper on anything she'll find out about anyway", []}
      ], [only_tags: ["weekday"]]}
    ])

    monday = current_monday()
    create_week_for(user.id, monday)
    create_week_for(user.id, Date.add(monday, 7))
    seed_tasks(user, :tony)
    user
  end

  # ── Task seeding ─────────────────────────────────────────────────────────────

  def seed_tasks(user, character) do
    today  = Date.utc_today()
    monday = current_monday()

    [monday, Date.add(monday, 7)]
    |> Enum.with_index(1)
    |> Enum.each(fn {week_start, week_num} ->
      week = Repo.get_by(Week, user_id: user.id, start_date: week_start)

      if week do
        # Day-level tasks
        Date.range(week_start, Date.add(week_start, 6))
        |> Enum.each(fn date ->
          if Date.compare(date, today) != :lt do
            day = Repo.get_by(Day, week_id: week.id, date: date)

            if day do
              dow = Date.day_of_week(date)
              IO.puts("    tasks: #{date}")

              insert_tasks_into(inbox_tasks(character, dow, week_num), day.day_inbox_container_id)

              Enum.each(day_slot_tasks(character, dow, week_num), fn {track_name, tasks} ->
                track = Repo.get_by(SlotTrack, name: track_name, user_id: user.id)
                if track do
                  container = Repo.one(
                    from c in Container,
                    where: c.kind == "insertion" and c.slot_track_id == ^track.id and c.day_id == ^day.id
                  )
                  if container, do: insert_tasks_into(tasks, container.id)
                end
              end)
            end
          end
        end)

        # Week-scope slot tasks
        Enum.each(week_slot_tasks(character, week_num), fn {track_name, tasks} ->
          track = Repo.get_by(SlotTrack, name: track_name, user_id: user.id)
          if track do
            container = Repo.one(
              from c in Container,
              where: c.kind == "week_slot" and c.slot_track_id == ^track.id and c.week_id == ^week.id
            )
            if container, do: insert_tasks_into(tasks, container.id)
          end
        end)
      end
    end)
  end

  defp insert_tasks_into([], _container_id), do: :ok
  defp insert_tasks_into(tasks, container_id) do
    existing = Repo.one(from t in Task, where: t.container_id == ^container_id, limit: 1)
    unless existing do
      Enum.with_index(tasks, 1) |> Enum.each(fn {t, i} ->
        Repo.insert!(%Task{
          kind: :item,
          text: t[:text],
          container_id: container_id,
          order_key: String.pad_leading(Integer.to_string(i), 6, "0"),
          important:   !!t[:important],
          appointment: !!t[:appointment],
          core_task:   !!t[:core_task],
          only_tags:   [],
          except_tags: []
        })
      end)
    end
  end

  # ── Leslie tasks ─────────────────────────────────────────────────────────────

  # inbox: appointments + one-off day-specific tasks
  defp inbox_tasks(:leslie, 1, 1) do
    [
      [text: "10:00am — Parks Dept. all-hands", appointment: true],
      [text: "Clear weekend voicemails from constituent hotline"],
      [text: "Submit outstanding parks maintenance work orders"]
    ]
  end
  defp inbox_tasks(:leslie, 1, 2) do
    [
      [text: "10:00am — Parks Dept. all-hands", appointment: true],
      [text: "Follow up: Harvest Festival vendor contracts (3 outstanding)", important: true],
      [text: "Update community bulletin boards across all 7 parks"]
    ]
  end
  defp inbox_tasks(:leslie, 2, _wk) do
    [
      [text: "2:30pm — 1:1 with Ben", appointment: true],
      [text: "Site visit: Ramsett Park playground equipment"],
      [text: "Call Ann — community health fair logistics"]
    ]
  end
  defp inbox_tasks(:leslie, 3, 1) do
    [
      [text: "3:00pm — Sweetums community liaison meeting", appointment: true],
      [text: "Pull zoning records from floor 3 archives (8 years)"]
    ]
  end
  defp inbox_tasks(:leslie, 3, 2) do
    [
      [text: "3:00pm — Sweetums liaison follow-up", appointment: true],
      [text: "Write draft of Pawnee Commons groundbreaking press release"]
    ]
  end
  defp inbox_tasks(:leslie, 4, _wk) do
    [
      [text: "12:00pm — Lunch with parks advisory board rep", appointment: true],
      [text: "6:00pm — City Council session (Chamber A)", appointment: true]
    ]
  end
  defp inbox_tasks(:leslie, 5, _wk) do
    [
      [text: "Order waffles for next Monday team breakfast"],
      [text: "Clear constituent correspondence — target inbox zero"]
    ]
  end
  defp inbox_tasks(:leslie, 6, 1) do
    [
      [text: "Community garden volunteer check-in (9:00am)"],
      [text: "Pawnee Sun weekend edition — clip all parks mentions"]
    ]
  end
  defp inbox_tasks(:leslie, 6, 2) do
    [
      [text: "Farmers market — represent Parks Dept. information booth"],
      [text: "Nature trail cleanup: coordinate volunteer schedule"]
    ]
  end
  defp inbox_tasks(:leslie, 7, wk) do
    [
      [text: "Call Ben — weekend recap and Monday preview"],
      [text: "Prep Monday briefing binder for week #{wk + 1}"]
    ]
  end
  defp inbox_tasks(:leslie, _, _), do: []

  # morning_tasks: recurring morning prep (weekdays)
  defp day_slot_tasks(:leslie, dow, _wk) when dow in 1..5 do
    [
      {"morning_tasks", [
        [text: "Review briefing binder — check color-coded action items", core_task: true],
        [text: "Triage department inbox — flag items for Ben or Chris"],
        [text: "Check Pawnee Citizens Suggestion Box"]
      ]},
      {"main_tasks", main_tasks_leslie(dow)},
      {"council_work", [
        [text: "Update position paper on current council agenda items"],
        [text: "Review Councilman Jamm opposition research"]
      ]}
    ]
  end
  defp day_slot_tasks(:leslie, _, _), do: []

  defp main_tasks_leslie(1) do
    [
      [text: "Update Pawnee Commons project tracker", important: true],
      [text: "Confirm waffle order coordination for team events"],
      [text: "Review this week's project deadlines"]
    ]
  end
  defp main_tasks_leslie(2) do
    [
      [text: "Draft agenda for Thursday's council session", core_task: true],
      [text: "Follow up on pending vendor outreach"],
      [text: "Coordinate with Ben on budget projections"]
    ]
  end
  defp main_tasks_leslie(3) do
    [
      [text: "Harvest Festival: vendor outreach — 12 vendors minimum", important: true],
      [text: "Write appreciation notes for department volunteers"],
      [text: "Review Lot 48 development proposal"]
    ]
  end
  defp main_tasks_leslie(4) do
    [
      [text: "Prepare council testimony — 3 talking points minimum", core_task: true, important: true],
      [text: "Print backup binder (and backup to the backup)"],
      [text: "Brief Jerry/Garry on Friday's permit filing deadlines"]
    ]
  end
  defp main_tasks_leslie(5) do
    [
      [text: "Weekly wrap-up report to City Manager's office", important: true],
      [text: "Update project tracker: Commons, Harvest Fest, Bike Lane"],
      [text: "Write next week's goals (minimum 12, ideally more)"]
    ]
  end
  defp main_tasks_leslie(_), do: []

  defp week_slot_tasks(:leslie, 1) do
    [
      {"projects_week", [
        [text: "Pawnee Commons: confirm landscaping contractor bid", important: true],
        [text: "Harvest Festival: finalize site map and stage layout"],
        [text: "Bike Lane Initiative: follow up with City Streets dept."],
        [text: "Draft community newsletter — Pawnee Sunrise edition"],
        [text: "Constituent correspondence: respond to 5 outstanding letters"]
      ]}
    ]
  end
  defp week_slot_tasks(:leslie, 2) do
    [
      {"projects_week", [
        [text: "Pawnee Commons: review revised site plan with Ben", important: true],
        [text: "Harvest Festival: stage rental confirmation + vendor map"],
        [text: "Bike Lane Initiative: review Streets dept. response"],
        [text: "Finalize community newsletter — submit to print"],
        [text: "Plan next community event: brainstorm 3 options with April"]
      ]}
    ]
  end

  # ── Hermione tasks ────────────────────────────────────────────────────────────

  defp inbox_tasks(:hermione, 1, wk) do
    [
      [text: "10:00am — Study group: Charms (Harry's study room)", appointment: true],
      [text: "Remind Ron about Tuesday's Transfiguration essay. Again."],
      [text: if(wk == 1, do: "Plan week 1 study schedule — all subjects, colour-coded", else: "Plan week 2 schedule — prioritize N.E.W.T. subjects"), core_task: true]
    ]
  end
  defp inbox_tasks(:hermione, 2, wk) do
    [
      [text: "2:00pm — Arithmancy tutorial", appointment: true],
      [text: "Return three overdue library books (Madam Pince is watching)"],
      [text: if(wk == 1, do: "Renew Restricted Section borrowing rights", else: "Collect library holds — Alchemy and Advanced Runes")]
    ]
  end
  defp inbox_tasks(:hermione, 3, wk) do
    [
      [text: if(wk == 1, do: "3:00pm — Full study group (Harry's study room)", else: "3:00pm — Study group: N.E.W.T. mock paper, timed"), appointment: true],
      [text: "Write up three open research questions from this week's reading"]
    ]
  end
  defp inbox_tasks(:hermione, 4, wk) do
    [
      [text: "4:00pm — S.P.E.W. awareness table, main corridor", appointment: true],
      [text: if(wk == 1, do: "Submit Transfiguration essay to Prof. McGonagall", else: "Submit Potions report to Prof. Slughorn"), core_task: true],
      [text: "Check notice board — any updates to exam schedule"]
    ]
  end
  defp inbox_tasks(:hermione, 5, _wk) do
    [
      [text: "Draft study group agenda and reading list for next week"],
      [text: "Arithmancy problem set — finish before the weekend"]
    ]
  end
  defp inbox_tasks(:hermione, 6, _wk) do
    [
      [text: "Recreational reading — 'Hogwarts: A History' (any chapter)"],
      [text: "S.P.E.W. pamphlet: final proof and corrections"]
    ]
  end
  defp inbox_tasks(:hermione, 7, wk) do
    [
      [text: "Plan week #{wk + 1} revision schedule", core_task: true],
      [text: "Personal journal — non-academic entry (Dumbledore would approve)"]
    ]
  end
  defp inbox_tasks(:hermione, _, _), do: []

  defp day_slot_tasks(:hermione, dow, wk) when dow in 1..5 do
    [
      {"morning_tasks", [
        [text: "Review previous day's notes — highlight key theorems", core_task: true],
        [text: "Mark questions for study group discussion"],
        [text: if(dow in [1, 3, 5], do: "Potions chapter reading — annotate thoroughly", else: "Transfiguration problem sets — timed conditions")]
      ]},
      {"main_tasks", main_tasks_hermione(dow, wk)},
      {"spellwork", [
        [text: "Wand-work warm-up: pronunciation drill, no shortcuts"],
        [text: if(dow in [1, 3, 5], do: "Test new incantation from research — document results", else: "Transfiguration precision drill: complex object targets")]
      ]}
    ]
  end
  defp day_slot_tasks(:hermione, _, _), do: []

  defp main_tasks_hermione(1, wk) do
    [
      [text: if(wk == 1, do: "Potions: read Chapters 14–15, annotate thoroughly", else: "Potions: full revision of advanced brewing — timed conditions"), core_task: true],
      [text: "Update subject-by-subject revision tracker"],
      [text: "Cross-reference Spellman's Syllabary with revision notes"]
    ]
  end
  defp main_tasks_hermione(2, wk) do
    [
      [text: if(wk == 1, do: "Transfiguration essay: 'Non-human Targets' (due Thursday)", else: "Transfiguration past paper: 1987 Outstanding-benchmark"), core_task: true],
      [text: "S.P.E.W.: draft revised membership pamphlet introduction"],
      [text: "Compile bibliography for current essay submissions"]
    ]
  end
  defp main_tasks_hermione(3, _wk) do
    [
      [text: "N.E.W.T. past paper: Defense Against the Dark Arts", core_task: true, important: true],
      [text: "Organize study group — remind Ron and Harry THREE TIMES"],
      [text: "Research: 'Counter-Curses and Reversibility' — Restricted Section"]
    ]
  end
  defp main_tasks_hermione(4, wk) do
    [
      [text: if(wk == 1, do: "Begin Herbology extra-credit assignment", else: "Herbology: finalise rare plants identification notes"), important: true],
      [text: "Full subject revision: Charms and Transfiguration"],
      [text: "Timed mock paper — one subject, exam conditions"]
    ]
  end
  defp main_tasks_hermione(5, _wk) do
    [
      [text: "Weekly study review — gap analysis vs revision schedule", important: true],
      [text: "Update spell journal with this week's practice results"],
      [text: "Score and review mock papers — identify weak areas"]
    ]
  end
  defp main_tasks_hermione(_, _), do: []

  defp week_slot_tasks(:hermione, 1) do
    [
      {"revision_week", [
        [text: "Full subject revision: Charms (timed conditions)", important: true],
        [text: "Full subject revision: Transfiguration (timed conditions)", important: true],
        [text: "Research: Ancient Runes cross-reference for DADA essay"],
        [text: "Compile two-week revision summary for study group"],
        [text: "Score and review — document weak areas for next week"]
      ]}
    ]
  end
  defp week_slot_tasks(:hermione, 2) do
    [
      {"revision_week", [
        [text: "Full subject revision: Potions and Herbology", important: true],
        [text: "Timed mock paper: DADA, exam conditions", important: true],
        [text: "Return week 1 books — collect week 2 library holds"],
        [text: "Compile two-week revision summary for study group"],
        [text: "Research: 'Counter-Curses and Reversibility' — Restricted Section"]
      ]}
    ]
  end

  # ── Scully tasks ──────────────────────────────────────────────────────────────

  defp inbox_tasks(:scully, 1, wk) do
    [
      [text: if(wk == 1, do: "9:00am — Case briefing with Mulder (Case X-411)", else: "9:00am — Case briefing: X-422 (unexplained tissue degradation)"), appointment: true],
      [text: if(wk == 1, do: "Review weekend case updates — log material changes", else: "Review week 1 case status — prepare week 2 priorities"), core_task: true],
      [text: "Catch up on FBI forensic database updates"]
    ]
  end
  defp inbox_tasks(:scully, 2, wk) do
    [
      [text: if(wk == 1, do: "10:30am — Witness interview: Ms. Patterson (X-411)", else: "10:30am — Witness re-interview: confirm X-422 timeline"), appointment: true],
      [text: "Verify credentials and field kit inventory"],
      [text: "Document chain of custody for all current evidence items"]
    ]
  end
  defp inbox_tasks(:scully, 3, _wk) do
    [
      [text: "2:00pm — Forensics lab: review preliminary toxicology", appointment: true],
      [text: "Locate Mulder — check basement, roof, and the parking garage"]
    ]
  end
  defp inbox_tasks(:scully, 4, wk) do
    [
      [text: "3:00pm — Briefing with AD Skinner", appointment: true],
      [text: if(wk == 1, do: "Submit case report draft to AD Skinner (by 5pm)", else: "Submit final Case X-411 report to AD Skinner"), core_task: true, important: true]
    ]
  end
  defp inbox_tasks(:scully, 5, _wk) do
    [
      [text: "Field kit resupply — reorder consumables"],
      [text: "Close out outstanding lab requests before weekend"]
    ]
  end
  defp inbox_tasks(:scully, 6, _wk) do
    [
      [text: "Pathology journal reading — personal development, no cases"],
      [text: "Call Mom"]
    ]
  end
  defp inbox_tasks(:scully, 7, _wk) do
    [
      [text: "Draft Monday briefing questions for Mulder meeting"],
      [text: "Organize this week's field observation notes"]
    ]
  end
  defp inbox_tasks(:scully, _, _), do: []

  defp day_slot_tasks(:scully, dow, wk) when dow in 1..5 do
    [
      {"morning_tasks", [
        [text: "Review active case file — update status notes", core_task: true],
        [text: "Check FBI forensic database for overnight updates"],
        [text: "Prepare field kit and evidence log for the day"]
      ]},
      {"main_tasks", main_tasks_scully(dow, wk)},
      {"lab_work", [
        [text: "Prepare and label today's specimens"],
        [text: if(wk == 1, do: "Run analysis — document results with full scientific notation", else: "Close out processed evidence items from case log")]
      ]}
    ]
  end
  defp day_slot_tasks(:scully, _, _), do: []

  defp main_tasks_scully(1, wk) do
    [
      [text: if(wk == 1, do: "Begin preliminary autopsy write-up: Case X-411", else: "X-422: cross-reference tissue samples with environmental data"), important: true],
      [text: "Cross-reference symptoms with known pathological database"],
      [text: "Draft case summary for Skinner's weekly review"]
    ]
  end
  defp main_tasks_scully(2, wk) do
    [
      [text: if(wk == 1, do: "Draft autopsy report: subject from Friday's field recovery", else: "Finalize autopsy report X-411 — submit to Skinner"), core_task: true, important: true],
      [text: "Prepare and label specimen slides for this week's lab analysis"],
      [text: "Review Mulder's competing hypothesis (file under: implausible)"]
    ]
  end
  defp main_tasks_scully(3, wk) do
    [
      [text: if(wk == 1, do: "Full audit: Case X-411 physical evidence log", else: "X-422: compile physical evidence log"), important: true],
      [text: "Interview witnesses — ask for verifiable evidence, not feelings"],
      [text: "Check for natural phenomena explaining any 'paranormal' occurrences"]
    ]
  end
  defp main_tasks_scully(4, wk) do
    [
      [text: if(wk == 1, do: "Follow up with forensics: fiber analysis pending", else: "Confirm forensics close-out: X-411 fiber analysis complete")],
      [text: "Compile physical evidence log — flag anomalous findings"],
      [text: "File Mulder's competing hypothesis (under: implausible, but logged)"]
    ]
  end
  defp main_tasks_scully(5, wk) do
    [
      [text: "Weekly case file backup — classified servers only", important: true],
      [text: if(wk == 1, do: "Pathology journal: review latest issue, mark relevant articles", else: "Draft summary: key forensic findings across both case weeks")],
      [text: "Review and close out outstanding lab requests"]
    ]
  end
  defp main_tasks_scully(_, _), do: []

  defp week_slot_tasks(:scully, 1) do
    [
      {"reports_week", [
        [text: "Case X-411: complete autopsy write-up", important: true],
        [text: "Photo documentation: label and archive all autopsy images"],
        [text: "Compile field notes: Case X-411 site visit", important: true],
        [text: "Cross-check field observations against physical evidence log"],
        [text: "Flag anomalous findings for independent review"]
      ]}
    ]
  end
  defp week_slot_tasks(:scully, 2) do
    [
      {"reports_week", [
        [text: "Case X-422: preliminary autopsy findings write-up", important: true],
        [text: "Compare X-422 tissue profile against X-411 — document delta"],
        [text: "Compile field notes: X-422 location survey", important: true],
        [text: "Final cross-check: two-week field notes vs. physical evidence"],
        [text: "Draft comprehensive case summary for Skinner"]
      ]}
    ]
  end

  # ── Tony tasks ────────────────────────────────────────────────────────────────

  defp inbox_tasks(:tony, 1, wk) do
    [
      [text: if(wk == 1, do: "10:00am — Stark Industries weekly ops call", else: "10:00am — Q2 board preview with CFO"), appointment: true],
      [text: "DUM-E: recalibrate if still dropping the fire extinguisher"],
      [text: if(wk == 1, do: "Review weekend threat assessment (FRIDAY summary)", else: "Review week 1 mission telemetry — note anything worth iterating on")]
    ]
  end
  defp inbox_tasks(:tony, 2, _wk) do
    [
      [text: "2:00pm — Pepper debrief (she already knows, this is a formality)", appointment: true],
      [text: "Test titanium-gold alloy sample from Materials division"]
    ]
  end
  defp inbox_tasks(:tony, 3, _wk) do
    [
      [text: "9:00am — Materials division: new alloy presentation", appointment: true],
      [text: "FRIDAY: review pending SI contracts, flag anything suspicious"]
    ]
  end
  defp inbox_tasks(:tony, 4, wk) do
    [
      [text: "2:00pm — Board of Directors meeting", appointment: true],
      [text: "4:30pm — Avengers ops briefing (Rogers chairs, Stark reluctantly attends)", appointment: true],
      [text: if(wk == 1, do: "Review Avengers team equipment maintenance requests", else: "Approve Banner's lab upgrade specs — reasonable, say yes")]
    ]
  end
  defp inbox_tasks(:tony, 5, wk) do
    [
      [text: if(wk == 1, do: "Deliver updated suit tech to Avengers compound", else: "Avengers compound: full equipment audit, document gaps")],
      [text: "Approve outstanding Materials division purchase orders"]
    ]
  end
  defp inbox_tasks(:tony, 6, _wk) do
    [
      [text: "Lab time: personal project, no board, no Avengers, no Pepper"],
      [text: "DUM-E: recalibration check — also tell him he's doing fine"]
    ]
  end
  defp inbox_tasks(:tony, 7, _wk) do
    [
      [text: "JARVIS: full system backup and integrity verification"],
      [text: "Review week's mission telemetry — personal notes only"]
    ]
  end
  defp inbox_tasks(:tony, _, _), do: []

  defp day_slot_tasks(:tony, dow, wk) when dow in 1..5 do
    [
      {"morning_tasks", [
        [text: "JARVIS full diagnostic — confirm all systems nominal", core_task: true],
        [text: "Arc reactor output check — verify 3 GJ floor"],
        [text: if(dow in [1, 3, 5], do: "Review overnight threat assessment (FRIDAY summary)", else: "Check pending SI communications — flag for Pepper")]
      ]},
      {"main_tasks", main_tasks_tony(dow, wk)},
      {"suit_work", [
        [text: "Mark L full-system check — joints, repulsors, HUD calibration"],
        [text: if(dow in [1, 3, 5], do: "10-minute flight test — clear the airspace first", else: "Nanotech deployment drill — measure and log latency")]
      ]}
    ]
  end
  defp day_slot_tasks(:tony, _, _), do: []

  defp main_tasks_tony(1, wk) do
    [
      [text: if(wk == 1, do: "Review weekend threat assessment (FRIDAY summary)", else: "Review week 1 mission telemetry — note anything worth iterating on"), core_task: true],
      [text: "FRIDAY: capture all lab data, flag anomalies for review"],
      [text: "Update arc reactor thermal model with latest efficiency data"]
    ]
  end
  defp main_tasks_tony(2, wk) do
    [
      [text: if(wk == 1, do: "Mark L: full diagnostic, check repulsor calibration", else: "Mark L: fix nanotech deployment latency — target under 40ms"), core_task: true],
      [text: if(wk == 1, do: "Review FRIDAY's last mission performance analysis", else: "Mission debrief: compare engagement data vs. predictive model"), important: true],
      [text: "FRIDAY: capture all lab data, flag anomalies for review"]
    ]
  end
  defp main_tasks_tony(3, wk) do
    [
      [text: if(wk == 1, do: "R&D: repulsor frequency prototype — initial bench test", else: "R&D: repulsor prototype v2 — iterate on Tuesday's failure modes"), important: true],
      [text: "Run today's scheduled experiment — log all variables"],
      [text: if(wk == 1, do: "Update arc reactor thermal model with Q3 efficiency data", else: "Arc reactor: document thermal model improvements vs. Q3 baseline")]
    ]
  end
  defp main_tasks_tony(4, wk) do
    [
      [text: if(wk == 1, do: "Board meeting prep: Q2 projections (minimize boredom)", else: "Board meeting prep: R&D budget ask for new lab wing"), core_task: true],
      [text: "FRIDAY: full week review — flag outstanding action items"],
      [text: "Stark Industries: review and sign pending contracts"]
    ]
  end
  defp main_tasks_tony(5, _wk) do
    [
      [text: "Weekly R&D report — what shipped, what blew up, what's next", important: true],
      [text: "FRIDAY: full week backup — logs, schematics, flight telemetry"],
      [text: "Iterate on prototype — document every failure mode"]
    ]
  end
  defp main_tasks_tony(_, _), do: []

  defp week_slot_tasks(:tony, 1) do
    [
      {"ops_week", [
        [text: "Q2 financial summary — annotate for Thursday's board session", important: true],
        [text: "Pepper: pre-brief before Thursday (she'll have notes)"],
        [text: "Mission readiness: Mark L availability and status this week", important: true],
        [text: "Team equipment: triage and prioritize pending upgrade requests"],
        [text: "Thor comms: check in if Bifrost is available"]
      ]}
    ]
  end
  defp week_slot_tasks(:tony, 2) do
    [
      {"ops_week", [
        [text: "R&D budget request: compile supporting data for Thursday", important: true],
        [text: "Review CFO concerns from week 1 board call — prepare responses"],
        [text: "Update Avengers threat model with this week's intelligence", important: true],
        [text: "Equipment gaps from audit: draft procurement list for Pepper"],
        [text: "Avengers compound: full equipment audit, document gaps"]
      ]}
    ]
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  def find_or_create_user(email, password) do
    case Accounts.get_user_by_email(email) do
      %User{} = existing ->
        IO.puts("  → existing user #{email}")
        existing

      nil ->
        {:ok, user} = Accounts.register_user(%{email: email})
        now = DateTime.utc_now(:second)
        Repo.update_all(from(u in User, where: u.id == ^user.id), set: [confirmed_at: now])
        user = Accounts.get_user!(user.id)
        {:ok, {user, _tokens}} = Accounts.update_user_password(user, %{password: password})
        user = Accounts.get_user!(user.id)
        IO.puts("  → created #{email}")
        user
    end
  end

  def create_slot_track(user_id, name, display_name, scope, offers) do
    case Repo.get_by(SlotTrack, name: name, user_id: user_id) do
      %SlotTrack{} = existing -> existing
      nil ->
        {:ok, st} = Repo.insert(%SlotTrack{
          name: name,
          display_name: display_name,
          scope: scope,
          offers: offers,
          user_id: user_id
        })
        st
    end
  end

  def create_routine_template(user_id, routines) do
    existing_rt = Repo.one(from rt in RoutineTemplate, where: rt.user_id == ^user_id)

    if existing_rt do
      IO.puts("    routine template already exists, skipping")
      existing_rt
    else
      {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
      {:ok, rt} = Repo.insert(%RoutineTemplate{container_id: container.id, user_id: user_id})

      Enum.with_index(routines, 0)
      |> Enum.each(fn {{name, items, opts}, pos} ->
        parent_key = String.pad_leading(Integer.to_string(pos), 4, "0")

        {:ok, parent} = Repo.insert(%Task{
          kind: :routine,
          text: name,
          container_id: container.id,
          order_key: parent_key,
          only_tags: Keyword.get(opts, :only_tags, []),
          except_tags: Keyword.get(opts, :except_tags, []),
          highlight: Keyword.get(opts, :highlight, false)
        })

        Enum.with_index(items, 1)
        |> Enum.each(fn {{item_kind, item_text_or_name, item_opts}, child_pos} ->
          child_key = parent_key <> String.pad_leading(Integer.to_string(child_pos), 6, "0")

          case item_kind do
            :slot ->
              track = Repo.get_by(SlotTrack, name: item_text_or_name, user_id: user_id)
              Repo.insert!(%Task{
                kind: :slot,
                container_id: container.id,
                order_key: child_key,
                parent_id: parent.id,
                slot_track_id: track && track.id,
                only_tags: Keyword.get(item_opts, :only_tags, []),
                except_tags: Keyword.get(item_opts, :except_tags, [])
              })

            _ ->
              Repo.insert!(%Task{
                kind: item_kind,
                text: item_text_or_name,
                container_id: container.id,
                order_key: child_key,
                parent_id: parent.id,
                only_tags: Keyword.get(item_opts, :only_tags, []),
                except_tags: Keyword.get(item_opts, :except_tags, []),
                important: Keyword.get(item_opts, :important, false),
                appointment: Keyword.get(item_opts, :appointment, false),
                core_task: Keyword.get(item_opts, :core_task, false)
              })
          end
        end)
      end)

      rt
    end
  end

  def create_week_for(user_id, start_date) do
    case WeekFactory.create(user_id, start_date) do
      {:ok, _week} ->
        IO.puts("    week #{start_date} created")
      {:error, reason} ->
        IO.puts("    week #{start_date} skipped: #{inspect(reason)}")
    end
  end
end

Seeds.run()
