## Wednesday, March 4
### Clarify context, intent
We're closing up this part of the project so that we can start focusing more on the backend model and web UI. So far what we have is a nicely formatted worksheet which is entirely defined by a special yaml format.

The instance data using this yaml is defined in the `worksheets` repo, but is loaded and transformed by the elixir code in the `sheetwork` repo.

Ultimately, we have a canonical daily routine that is defined in `weekly.yml`. This includes every item that might go into a typical day's routine, in order. But to this list, essentially we apply 2 core concepts:

1. Tag filtering (items are able to apply only/exclude to these tags such that they are shown/filtered)
2. Insertions, where it's possible to define a lists specific to a given day such that they are inserted into a certain point in the overall checklist.

Additionally, we have _hint blocks_ which in practice are used to define suggestions for what can be done with empty time after a given routine is finished and before the next one will begin.

In theory the model is not complex, but in practice it's easy to let it become that way anyway. What we have here is the result of probably hundreds of tiny changes, tweaks, and design decisions. It's still in pretty rough shape but we're trying to slow things down and get it into a nice, stable form for the time being.

This is my understanding of the weekly worksheets module thus far. If there is anything wrong or missing, please let me know.

Major refactors will be coming up, but I want to tie a bow on this so that I don't have to think about it as I focus on other things such as the backend model and web application.

Remaining issues that I'm aware of, or things that I want to do before calling this done.

Firstly, some low-hanging fruit:
- Yaml linter. The formatting is inconsistent, and that bothers me.
- Relatedly, having consistent use of "-" vs "\_".
- Naming. The naming of the _day_tags_ header probably doesn't make sense anymore.

Some other stuff that might require some thought and planning:
- Making use of insertions where possible. For example, we have a number of lists in the weekly.yml that _could_ be insertions, but aren't. Lists where you have the same tag being applied to several adjacent items. Should be easy to refactor, but this may involve adding a layer such that the insertion applies to the _week_ instead of the _day_ as it currently works.
- This the big one: simplify the typst interface. In particular, I mean the yaml format that the `render_weekly.typ` expects. For example, I don't think that the convenience syntax of `--- asdf --\\` makes sense to have anymore. Cleaning this up is probably an entire dev session in its own right. For now, I just want to get a clearer idea of what it actually looks like right now.
## Tuesday, March 6
Plan mode.

Wanting to implement some major UI features, and to do this I want to make sure we start on the right footing. Currently the main UI is here: http://localhost:4000/admin/inspect/2026-03-02. This is implemented using Phoenix LiveView. It's an "inspection" endpoint, which suggests that we're probably abusing the term and URL.

We're pretty early on into the project, so I'm open to a complete restructuring. Even abandoning Elixir/Phoenix if it makes sense to. I'm mostly happy with how the DB is, and so it should be easy to write a new application that wraps itself around our current schema.

What I envision for the UI:
- Quarterly View (by quarter)
	- Quarterly Overview
	- Quarterly Planner
- Weekly View (by week)
	- Weekly Overview
	- Weekly Planner
	- Weekly Audit/Reflection

Maybe also a daily view.

Anyway, this would essentially involve tabs. Not sure how to structure this because there are potentially many weeks, quarters, days. Does the daily/weekly/quarterly view focus on just the current day/week/quarter? What happens if we want to go back in time or into the future? Don't want to think too hard about this yet... but at least I want to get the model right.

Maybe for now just a flat list of tabs for the 5 views mentioned in that list. Within the day/week/quarter it should be possible to time travel to ones in the past/future. But the default would be today/this week/this quarter.

Currently focusing on the weekly view. In this view, I envision:
- Weekly Overview
	- Calendar (daily schedule)
	- The info we are currently displaying for "important", "week slots", and "week suggestions".
	- No PDF showing on the right.
- Weekly Planner
	- PDF showing on the right, as it is now in the inspection view.
	- The inbox and un-tagged containers we currently have in the inspection view.
	- A "next week" section, for dragging items into next week's inbox container.

See how I'm using the word "container". Yesterday we made a model for "container", which is essentially a Trello-like space a "task" ("card") can be dragged into. See the schema/db model. So containers we might have for the weekly view:
- Inbox
- For each day this week (Mon,Tue,Wed,Thu,Fri,Sat,Sun) a set of the available "time slots":
	- morning_tasks
	- shibuya_am
	- shibuya_pm
	- kichijoji_am
	- at_school
	- kichijoji_pm
	- in_eifukucho
	- combini_pm
	- evening_tasks
	- outings
	- night-out
	- cook_dinner
- Next week (inbox of next week)

See how these slots are "registered" in the `weekly.yml`. We need logic to present the availability of these slots. So, for example, `night-out` makes sense to be available on a Saturday, and `shibuya_am` makes sense on M-F or when a day is tagged as `class`.

In general, I want to use tags as a way for _slots_ to advertise what they have to _offer_. Conversely, I want to use tags also for _tasks_ to define what criteria they _require_ in a time slot. For example, a task for a dev session might need 3+ hours of deep concentration and zero-distractions, and we might use a tag called `deep-work` to indicate this. Or maybe a task takes only 10 minutes but involves being in a certain location to be done - maybe this task would be "thrift store scan", and have tags like `requires:in_shibuya`, `requires:in_kichijoji`, `takes:10m`. Something like that. Still fleshing out the schema and naming but maybe you get the idea.

Maybe the slots themselves would have tags like `offers:in_shibuya` or `offers:3hrs`. Something like that. Seems like we're getting into predicate logic territory. Not sure if that's a good thing.

So the tags used to convey what _slots offer_ and what _tasks require_ will be used to create a tag-matching system, where _could-do lists_ can be naturally generated. This tag matching is out of the scope of the current change, but something to keep in mind and perhaps start writing a plan for.

For now, the main things I want to do:
- Discuss architecture, consider using a different stack.
- Separate out our current functionality into _weekly planning_ and a _weekly overview_ tabs.
- Define logic for filtering which slots are available which day of the week. This should be pretty straightforward, probably just some new logic configurable via some new yaml fields. (This is _not_ the full feature set of the slot matching concept I described.)

## Sunday, March 15, 2026

After much thought and research, I've decided to commit to Elixir until the completion of this project. With possibly some Gleam mixed in if that makes the domain modeling easier, but trying to avoid even that until I run into things that are unreasonably hard to do in Elixir.

What we have now _mostly_ works, but there are some pretty critical bugs indicating some deeper problems. I don't trust that the LLM is going to just figure these out. What's more, I don't have much of a clue about what we've written so far, which is why I've spent the last few days reading up on the Elixir ecosystem and internals. I'm by no means an expert yet, but at least I now have a vague idea of how to explore the codebase and architect things. Will still mostly rely heavily on the LLM to do most of the work. But at least now I have somewhat of a mental model of what's going on.

One principle I'd like to follow going forward: stick to what's working. If it's not a problem, or if it's not directly connected with some deeper problem, lean towards leaving it alone. There's always going to be un-pretty code sitting around, and I'm going to waste a lot of time if I take it upon myself to clean everything up before proceeding. Let's only focus on cleaning up what pertains to the change at-hand. Maybe at some point a kind of architecture / code quality audit will be in order, but we're not there yet.

Let's start thinking about my goals for this session. A few very concerning behaviors that are standing out to me: columns in the weekly PDF instances showing out of order. Is this a database thing? Is this an error in the Typst? I'm honestly shocked that there is an issue with this, and the fact that I don't know where to look is a sign that I have almost zero mental model of how the application works. That's why I decided to take some time to understand the underlying technology. A similar, equally concerning behavior is that _lots_ of tasks are (_also intermittently_) showing up out of order, within their individual routine blocks.

Now we _could_ address these bugs individually as bugs, and that might be the best way to start. But this is also the right time to re-design the routine model from scratch, in which case fixing those bugs would be redundant. So ignore those for now, but let's keep in mind whatever behavior might be underlying what's happening there. Worth mentioning that so far we've had a number of bugs resulting from database IDs not being configured or used correctly.

Before deciding what to make, I want to make sure that I've answered all my questions regarding the current application:
1. How are we interfacing with Ecto / the database?
2. What does the boundary between the FE/React and the BE/Elixir look like, and does this boundary still make sense? In what cases are we using channels vs HTTP, and does this also make sense?
3. How does it interface with Rust/GIL? Is this potentially problematic, could it possibly take down BEAM, and does it allow for multi threading (i.e. is it a singleton)?

Plan mode. For now just help me answer these questions. Following this I'll get into what I want the next changes to be.

## Thursday, April 16, 2026
So I just want to try an experiment having to do with how I develop. For a while I had a process of starting each session where I just sort of sit down and type out the current context of the project and what I intend to work on during this dev session. I sort of stopped doing that but I'd like to get back into it again, only this time using the dictation software WisprFlow, which I currently am using. 

So let's see, what are the things that I'm most frustrated by right now?

1. I think the Sheetwork project has gotten way out of hand.
2. I tried doing an overnight agent to gloop. I gave it a big, ambitious set of tasks to do and let it run for a couple of hours. I don't know how long it even took to do the tasks. It might have just taken like under 20 minutes but still it was a lot of changes all at once and it created a kind of a drift, which I'm still partially recovering from. Basically I produced all this code that I had to review and clean up and stuff and it, because of how far it drifted from the main branch, almost took more time than it would have if I had been at the wheel the entire time, defaulting it. With each small change I could have made sure that it didn't drift off too far from my intentions.

So I'm just trying to lay out what's sort of on my mind about this project: the things that are bothering me, the things that are slowing me down, the things that are distracting me. It just feels like kind of like brain mush right now whenever I sit down at my computer because there are so many moving parts, so many things going on, so many projects that I start and don't end up finishing.

Let's just highlight what I've been distracted by lately. Mainly it's two things. I don't even know if we call them distractions but basically as I develop on this project, it's easy to run into certain obstacles. The main obstacle is what I do in the time when a given prompt is running. I don't want to sit there watching the prompt, of course. It's better to context switch and focus on something else for the time being and so that's maybe kind of the problem I'm trying to solve: in context switch between projects or I can read stuff between or whatever. Even then it's like, weird, reading stuff in between. There's this kind of shallow focus that I can only have access to when I'm doing something like this if I need to actually read something or to do something that actually requires a deep sense of focus. It would have to be when I'm not actually vibe coding. 

so anyway what I've sort of been working on in parallel to this is a project called Lanes (I've been calling it Lanes in reference to the various lanes in the highway). The idea is like switching between lanes. It's basically a context switcher or a workspace switcher only applied to the broader scope of applications and windows within applications, panes within applications, or tabs within applications, or whatever I can access and control. It is just having a kind of way of defining these things, saving them, and switching between them. It's nothing fundamentally new really but only in this case the main differentiating factors are that it's all backed up by an Elixir server, so it maybe could go beyond the scope of just what's on the desktop. It also maybe could control what you have on your phone or in the browser and web apps, stuff like that 

So that definitely has capacity to grow in scope indefinitely. It's the kind of thing that's fairly easy to vibe code so it's kind of like a huge distraction risk if I'm being honest about it. 

But in any case a smaller component of this project and actually the original thing I was working on that sort of started to turn into this project is a utility I'm calling Spinner, which basically allows me to spin up web servers per work tree. For example in the Sheetwork application, create a work tree, CD into it, run Spinner up. It'll promise me to run Spinner set up, which basically:

- creates a test database
- creates a local database configuration
- seeds the data

It makes it so that I can run the application from that directory and also within a namespace specific to that directory or work tree.

So the Spinner script itself is fairly narrow in scope. It's also the sort of thing where I'm honestly surprised that nothing like it exists and maybe I just haven't looked hard enough for something. Though I did run it past the AI multiple times, since I was building it or before I built it, in order to sort of confirm that I wasn't just reinventing the wheel. From what I can tell nothing quite like what I need it exists and it's also again fairly small scoped so I'm not so worried about that particular project blowing up out of scope 

So anyway that's maybe the general state of things. I think in terms of the lanes project, of course it has the capacity to have a massive scope. I think the killer feature that I wanted for right now was just the ability to hook into Claude. The way I have configured it is a hook that I plug into to run a bell sound whenever the prompt returns, which is super useful because I don't have to sit there checking every session that I have running and looking at it visually to see if it's returned the prompt yet. I can basically just listen for it when I hear it then return to it. It's really nice because then I can kind of focus on other things as the prompt runs.

I was sort of thinking it is possible to hook into that, but instead of just hearing the bell, having it automatically take you to that context could turn out to be kind of annoying. It is not even that itself, not necessarily forcing the context, but rather adding it to a kind of cue where these contexts would build up. Whenever I'm ready to look at another Claude window, I just hit a shortcut and then I'm at the next one that is demanding my attention.

So that by itself would be really nice to have but the more I think about it, the more I realize it's kind of gonna need to be its own project. As tempting as it is, I think I should defer digging my teeth into that, at least until the Sheetwork project is in a better state.

But again I think the spinner utility is worth getting right and it's basically mostly there already. If I see bugs in it or if I have small things I need to address in it, then I should let myself put my attention to that. In terms of the broader lanes project I think it's time to put that on the back log for now. 

So what to do from here?

1. Probably clean up the spinner project and keep it separate from the broader lanes project.
2. The next thing maybe would be that that's resolved so basically I'm just going to abandon the lanes project for now.
3. The other thing I was doing was setting up Zellege Again to make the context switching easier.

I think that's the big problem that I'm facing now: just constant context switching.

But again this is all infrastructure that is only coincidental to the main thing that I need to be working on, which is finishing up Sheetwork. 

And so Sheetwork merits some discussion. Sheetwork has been an interesting development process, a combination of vibe coding and occasionally drilling in to see what's actually going on. It's been in part an experiment, in part just an exercise, in part a hopeful portfolio piece. It's evolved in sort of a weird way. I'm definitely facing, I think, some degree of that AI coding, vibe coding hangover that people talk of. Although I've somewhat avoided it as well. I can sort of see the hangover before it comes and get a sense for when it's time to refactor or when it's time to understand some critical piece of code.

It's been interesting to see that development process unfold. In a way it's sort of like having access to a genie developer who is a lot smarter than me and can do things a lot faster than me but still doesn't have quite the right judgement to do things. Even if he did he still would lack the ability to read my mind about what I want. 

Well actually now this is more getting into what I even want this project to do for me. I'm thinking of one major thing that I'm neglecting, which is the learning in public aspect. If the purpose of this project were to deploy it and try to turn it into a product, then that would merit one approach but that's not actually what I'm intending to do with it. I'm intending to use it as a portfolio piece and as a learning project. It might not even be that impressive as a portfolio piece but if I am able to document the journey somehow and develop this somewhat in public (for example by making blog posts per release, things like that), I think that's where the main value would come to me for doing it.

I'm not doing any of those things and I think I need to fix that. I think that's maybe one of the major things that is sort of lacking here, which is just any kind of process around learning in public, publishing results, and publishing my thought process. 

What I'm actually thinking is that now that I have access to WisprFlow, it opens up a lot of opportunities for this thinking in public. I think this is maybe the time to get a personal blog set up and start posting every day. not necessarily every day but once a week every release, whatever.  and I think it is starting, it is definitely time to start thinking about releasing this. I think that's the next main thing I need to do. As part of that I need to start thinking about the release process itself. At least have some basic process template in place for when I do these releases. Maybe it'll just be one release; I don't know. In general even when it's not this project, I do want to have some kind of meta process for releasing things into the public in such a way that it can be demonstrated to people and has value as a way of promoting myself or demonstrating my thought process.

So I think that's more than enough to go on for now. To summarize mainly I'm going to ditch the lanes project or at least put it in the backlog for now. I'm going to allow myself to continue working on the spinner tool because it's very minimal in scope. I'm going to make a point of learning in public more especially now that I have access to effective speech-to-text software, which lets me get my thoughts out much more quickly than I ever have been able to before.

I'm going to clean up Sheetwork, get it into a state that it can be released, doing that alongside documenting my thought process and development process so I'm not only going to release Sheetwork; I'm also going to release and get a personal web set up and running. None of this really is going to be that hard at this point; this is all really straightforward.

