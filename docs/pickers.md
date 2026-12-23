---
title: "Mac Capture pickers"
description: "Every Bob Mac Capture picker and the shared card lifecycle: browse, insert, and capture from the keyboard."
---

Pickers browse what `bob` returns and insert exactly its replacement range. One large elevated card serves every context: a filter bar with a scope token, the task count, a scrollable list with pinned headers, a detail strip with the insert outcome, and key-hint chips. Empty states explain what a task needs to appear. Filtering is local (spaces are AND terms); the snapshot, ordering, replacements, and intents are all `bob`'s. `/`, `((`, `~`, and `~~` start Open and share one [Open ⇄ Closed scope](https://bobs-org.github.io/capture/#task-picker-scope) (Command-X, amber archivebox); `&`, `*`, `:`, `^`, `!`, and `+` stay open-only; `//` keeps Archive ⇄ Notes.

- [Task pickers](task-pickers.md): Task Link (`:`), Go To Tasks (`/`), Parent Task (`@file+` and vault `+`), Active Task (`^`), Move (`- ^` / `- :` in a project-note item), and Block ID (`@route:` / `@route^`), plus Name Pomodoro and named-start lists.
- [Go To Notes](go-to-notes.md): browse and open Bob's read-only note catalog with `//`.
- [Relationship pickers](relationship-pickers.md): Dependency (`&`), Blocks (`*`), Complete (`!`), and Relations (`~` / `~~`), with the draft's own tasks first under **In this capture**.
- [Wikilink completion](wikilink-completion.md): Obsidian note, heading, block, and alias completion, plus the Task Wikilink picker (`((`) that links any task in the vault or in this capture and names a block ID when the task has none.
- File under: a Return-opened card for a queued reference that still needs a named parent. It lists area and project rows (never inboxes), filters locally without editing the draft, splices ` @<route>` at Bob's `insert_at`, and then captures. Escape dismisses; the next Return reopens it. Keys are in [Keyboard](keyboard.md#file-under).

Cards that only pick a destination or an ID never capture on their own: Return inserts and returns to the editor, Shift-Return variants stay in the draft where documented, and Command-Return / Control-Return capture with the inserted result. In a `~` / `~~` relation picker, Control-Return inserts the token and opens the relation card instead of capturing and opening; Return then Control-Return in the editor still captures and opens. ID-less rows open the Add block ID prompt, which names the task through `bob capture-task-id` and splices the returned canonical ID; Name Pomodoro rows name through `bob capture-pomodoro-name`. Cancel and every failure keep the draft unchanged. Rendered results are in [Capture previews](capture-previews.md).
