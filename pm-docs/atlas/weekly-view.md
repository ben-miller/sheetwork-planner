## Inbox
- Refactor into calendar with extensions (instead of hard-coded PDF feature)
- Structure editor next to PDF. Maybe full YAML rather than draggable pieces.
- If your email is in our system? Makes no sense for new sign in
- Per-day PDF. Click somewhere on the day column, show PDF in modal or sth.
- Make them checkable
- Fixed/min col width, support side-scrolling/dragging
- Also highlight column when dragged over (or, rather, when target slot is in that column)
## Bulletin
- [[Sheetwork - Slots, Tracks, Feeds, Targets]]
- [[Sheetwork - Tasks, Calendar]]

## Sprints
### UI Polishing
- “Failed to load week” on left
- Imitate WisprFlow styling
- Worksheet is the wrong word
- Get rid of day tags slots, card applies field?
- Planner modals: cancel/save should be consistent.
- Task edit modal tag autocomplete. After adding a tag via "enter", the text should clear out.
- If a day in planner has no tags, the tag section should still render (empty).
- Editing task in modal: hitting enter should save, not create a newline. Again, match Trello.
- PDF: multiline checklist items should wrap vertically flush w/ first letter
- In planner's "hide" mode (eye clicked), dragging should temporarily un-hide the slots until the item is dropped into one or let go of.
- Fix task editing modal. E.g. hitting enter should save, not insert a newline. In general make it match Trello.
- Fix the PDF printing flow. Should be able to print off by the day without scrolling around and printing custom page numbers.
- Stable weekname next prev thing. The triangles shouldn't shift around.
- Don't let it go below a certain width. At that point require side scrolling.
- We should know when we’ve applied a tag which ends up being ignored in the PDF. For example, haircut
- Task edit modal should expand when title is multi-line
- Routine template editor should render blanks as "- """, not "-"
- March 18 PDF agenda line should wrap more evenly
- Removing day-tag from item in day tags slot should cause it to highlight red
- Why do LR columns in weekly view render slightly after other columns sometimes
- Filling in a note should cause wrap to happen as you're filling it in
- What happened to the glove cursor. Make it all consistent.
## Later
- Task archiving
	- Should be able to delete (archive) tasks from modal
	- Should probably implement this as a log structured system
- Link view. How to represent as card vs in PDF.
- Tasks requiring nothing... should they still highlight somehow (probably yes), and be placable anywhere (probably no)?
### Essential Features
- Differentiate between routine time and title. Routines should not be called according to when they start, even if start time is useful in the pdf.
- Individually printable PDFs, single page view. And once we have this, we can save PDF per day and completely divorce ourselves from supporting compatibility w/ past days
- Fix or remove weekly overview tab. [[Sheetwork - Slots, Tracks, Feeds, Targets]] might fix it.
- Agenda tab needs to have tag-based items too. For example, currently it does not include Komazawa gym
- Weekly audit/reflection view (flow)
	- Include here the weekly reflection questions checklist.
	- Print habit grid during weekend reflection. Retroactively has what habits should have been hit. In this include reflection questions.
	- Weekly audit checklist page. Groceries, cooked stuff, etc.
## Optional Features
- Multiline notes field (below day tags).