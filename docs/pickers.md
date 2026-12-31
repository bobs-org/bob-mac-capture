---
title: "Mac Capture pickers"
description: "Every Bob Mac Capture picker and the shared card lifecycle: browse, insert, and capture from the keyboard."
---

Pickers browse what `bob` returns and insert exactly its replacement range. One large elevated card serves every context: a filter bar with a scope token, the task count, a scrollable list with pinned headers, a detail strip with the insert outcome, and key-hint chips. Empty states explain what a task needs to appear. Filtering is local (spaces are AND terms); the snapshot, ordering, replacements, and intents are all `bob`'s. Go To Tasks, Duplicate, `((`, `~`, and `~~` start Open and share one [Open ⇄ Closed scope](https://bobs-org.github.io/capture/#task-picker-scope) (Command-X, amber archivebox); `&`, `*`, `:`, `^`, `!`, and `+` stay open-only; Go To Notes keeps Archive ⇄ Notes. Go To is a Control-F card over the draft, not a trigger you type, and it never changes the draft. Command-D shows the same task list to copy a task into the draft instead.

- [Task pickers](task-pickers.md): Task Link (`:`), Go To Tasks (Control-Shift-F, or Control-F in an empty draft), Parent Task (`@file+` and vault `+`), Active Task (`^`), Move (`- ^` / `- :` in a project-note item), and Block ID (`@route:` / `@route^`), plus Name Pomodoro and named-start lists.
- [Duplicate](duplicate-task.md): copy a saved task into the draft with Command-D or **Edit → Duplicate Task…**.
- [Go To Notes](go-to-notes.md): browse and open Bob's read-only note catalog with Control-F in the Go To card.
- [Relationship pickers](relationship-pickers.md): Dependency (`&`), Blocks (`*`), Complete (`!`), and Relations (`~` / `~~`), with the draft's own tasks first under **In this capture**.
- [Wikilink completion](wikilink-completion.md): Obsidian note, heading, block, and alias completion, plus the Task Wikilink picker (`((`) that links any task in the vault or in this capture and names a block ID when the task has none.
- File under: a Return-opened card for a queued reference that still needs a named parent. It lists area and project rows (never inboxes), filters locally without editing the draft, splices ` @<route>` at Bob's `insert_at`, and then captures, or asks again for the next link in a list. It remembers a parent only when this vault's current targets list it as an area or project that is not an inbox. When macOS would hand Bob other bytes than the draft holds (it decomposes `é`), Bob's offsets do not fit, so the card shows Bob's message on typing a route by hand. Escape dismisses; the next Return reopens it. Keys are in [Keyboard](keyboard.md#file-under). The same card asks for [the home and the name of an agent task](agent-homes.md).

Cards that only pick a destination or an ID never capture on their own: Return inserts and returns to the editor, Shift-Return variants stay in the draft where documented, and Command-Return / Control-Return capture with the inserted result. In a `~` / `~~` relation picker, Control-Return inserts the token and opens the relation card instead of capturing and opening; Return then Control-Return in the editor still captures and opens. ID-less rows open the Add block ID prompt, which names the task through `bob capture-task-id` and splices the returned canonical ID; Name Pomodoro rows name through `bob capture-pomodoro-name`. Cancel and every failure keep the draft unchanged. Rendered results are in [Capture previews](capture-previews.md).

## Find a task by its agent {#find-by-agent}

Type a bead or an agent's name in any task filter and its task comes first: `sase-281`,
`sase-28`, or `sase-281--review` all find the task whose line reads `🤖 sase-281`, however
long its title is. `bob` sends each row's `agent_ids`, and the app ranks them by
[bob's rules](https://bobs-org.github.io/agents/#find-task). A child such as `sase-281.1`
follows its parent. A bare number (`281`) or a project (`sase`) is an ordinary match.
The title is searched without its agent link, because the ID has its own field.

While an ID matches, the row shows that ID after the live robot in place of `@machine` — or
after a plain robot when the row has no live robot, such as closed or logged-only history —
and the title gives way to it. The detail strip starts with the ID as well. What a row
inserts never changes.

These rules stay as they were:

- In Block ID Link and the scoped Go To, a block ID typed in full stays on top.
- In [Complete](relationship-pickers.md#complete-picker), Today leads unless you name an agent.
- `⌘X` still decides between open and closed tasks. A search never mixes the two.

The [Move card](task-pickers.md#move-card), the Pull-In card, and the scoped `@route^` Go To
follow the same rules. The Move and Pull-In cards otherwise read the filter as one phrase.
Once a word in it names one of a task's agents, each word may match its own field. With a
`bob` that sends no `agent_ids`, the words of the agent link stay searchable in the title.

## Agent marks {#agent-marks}

At rest, open task rows in every task picker, the scoped `@route^` Go To browse, Pull-In
`((` task rows, and the Similar Tasks band (`bob capture-related`) show `bob`'s Obsidian
[agent mark](https://bobs-org.github.io/task-link-marks/#capture-panel) right after the
title — a robot with its state pip and `@machine`, or `@machine` alone on an armed `#agent`
task — keeping row heights at 34 pt in pickers and 22 pt in the Similar Tasks band.
Hovering a mark shows `bob`'s status tooltip, VoiceOver speaks it after the title, and
timed Working → Checking transitions advance on the single visible-panel timer without
spawning `bob`. Titles truncate before the mark; when space is still short, a robot mark
drops `@machine` and keeps the robot, while an armed task keeps `@machine`. When a filter
matches an agent ID, the highlighted ID replaces `@machine` after the live robot (or follows
a plain robot with no live run) so the row never draws two robots. When `bob` sends `marks`
without `agent_ids`, the mark's label is indexed once per snapshot below title matches
without supplying IDs; whenever `agent_ids` is present it supersedes that fallback.
