---
title: "Mac Capture saved templates"
description: "Add a named template's tasks, or reuse a recent %t draft, from the Bob Mac Capture template shelf."
---

Control-T opens the template shelf. It has two groups, and hides one that is empty:

- **Templates** are the [named templates](#named-templates) in Bob's config.
- **Recent templates** are [saved drafts](#saved-templates) marked with `%t`.

Shelf keys are in [Keyboard](keyboard.md#saved-template-shelf-keys); template preview rows are in [Capture previews](capture-previews.md); the `bob` commands are in [Protocol](protocol.md).

## Named templates

A named template stands for tasks you create again and again, such as a week
review. Bob's config defines it, with an optional letter; see
[Task templates](https://bobs-org.github.io/task-templates/).

To add its tasks, press Control-T, then its letter, then Return. The letter
fills in the draft with today's dates, and the usual preview shows what it adds.
Return captures it. You can press Return before the draft appears: it is
captured as soon as Bob answers.

Each row shows the template's letter, name and tasks, and what it would add now:

| State | Meaning |
| --- | --- |
| `＋ 2` | Both of its tasks would be added |
| `＋ 1 of 2` | One is missing; the other exists and is left out |
| `✓` | Every task exists |
| `⊘` | Bob can't add it; the row says why |

A row can be out of date, so the letter always asks Bob again. When every task
exists, nothing goes into the editor. The shelf says `Week review · already
added · ⏎ opens it`, and Return opens the last task in Obsidian.

The draft goes in as ordinary text, in one edit that Command-Z takes back. The
editor must be empty first, because the draft's `@@note` would also move the
tasks already typed there. Otherwise the panel asks you to capture or discard
your draft.

Named templates can't be deleted from the panel, and using one doesn't check it
out. Change them in Bob's config.

The list refreshes with the recent templates on launch, after a capture or
mutation, and on Recheck Bob. It also refreshes when the shelf opens. Showing
the panel and typing never refresh it. An older bob without `bob templates`
shows only the recent templates, and the shelf asks you to update bob.

## Saved templates

The shelf's recent templates are valid `%t` drafts. Put `%t` in the first item,
then leave a blank line before the rows that supply field values. Picking a shelf row
inserts Bob's draft at the start of the editor as one undoable edit and checks out that
template in app memory. The original remains on disk. While it is checked out, the
Templates count and shelf omit it. Escape, hiding the panel, and a failed capture keep
the checkout. A successful capture moves the used block to the top; if you edited it,
the new block replaces the checked-out one. Command-S saves the current `%t` draft
without clearing the editor, and the next successful capture settles that checkout.

Discard releases the checkout and returns the original to the shelf. Removing `%t` and
receiving a fresh parse without a template, emptying the editor, or using Command-Z to
undo the insert also releases it. Control-C stashes the full draft without checkout
metadata and reports "Canceled draft stashed · template kept"; restoring that draft
does not check out the template again. Quitting or crashing loses the draft and its
in-memory checkout, while the shelf remains unchanged.

### Deleting a recent template

Press Ctrl-D on a selected recent template to arm deletion: the row turns red with
`Delete?`, the footer shows `⌃D again to delete` and `esc keep`, and the status line
says `Press ⌃D again to delete template N`. Press Ctrl-D a second time to delete that
template by ID, selecting a neighbour or closing the shelf if it was the last entry.
Holding Ctrl-D counts as one press, and repeats have no effect even after the shelf
closes.

Press Escape or Ctrl-[ while armed to cancel with `Template kept` and leave the shelf
open; a second press closes it. Navigating, using a template, switching to the stash,
or pressing another key such as Backspace or `@` also cancels deletion without touching
the draft. If Bob rejects or fails the delete, the app restores the entry and shows
Bob's reason; reopen the shelf with Control-T if deleting the last entry closed it.
Named templates can't be deleted from the panel.

### Clips in templates and stashed drafts

Bob refuses to capture a `%t` draft with a clip in the template or its rows, because the
clip would repeat once per row. That covers `%c`, a saved clip (`%c:<name>`), and `%c*`.
Command-S also refuses to put a template with a saved clip or `%c*` on the shelf.

A stashed draft can contain a saved clip. The stash holds only the clip's name, so the
draft's text always comes back, even after a restart, and the clip works for as long as
Bob keeps it (at least 30 days). If it is gone, the preview shows Bob's remedy; see
[If a saved clip can't be used](clips.md#if-a-saved-clip-cant-be-used).

### Storage and refresh

Bob stores the template block, never the capture rows. It lives at
`${XDG_STATE_HOME:-~/.local/state}/bob-cli/capture/templates.json` with mode `0600`;
`BOB_CAPTURE_TEMPLATES_FILE` can override the file path. The default capacity is 36,
configured with `capture.max_saved_templates`; setting it to 0 turns off automatic and
Command-S saves while leaving existing templates available. Forced `-r`, `-s`, and
`-t` destinations are not saved. Settings shows the count and file path, can reveal the
file in Finder, and has a confirmed **Clear Templates…** action that also removes the
quarantine copy.

Recent templates refresh on launch, after a capture or mutation, and on Recheck Bob. A
panel show also refreshes them, except when the last refresh started less than 5 s ago;
those other reasons always run.

An older bob that does not know `capture-templates` shows no recent templates. Without
named templates either, the shelf stays closed and asks you to update bob. The app only
sends `--template-origin` after a successful template-list request from that same bob
executable. This identity check matters because an older `bob capture` can swallow an
unknown option as capture text instead of rejecting it. If bob changes after the list
request, an edited template is saved as a separate entry and the original stays safe.

## Required bob commands

- **Named templates:** `templates list --format json` and
  `templates show --format json -- ID`, both schema 1. `show` adds the `draft` to
  capture, the number of `missing` tasks, and the last existing task to `open`.
- **Recent templates:** `capture-templates list`, `capture-templates save`,
  `capture-templates delete`, and `capture --template-origin`. The list supplies the
  draft, caret, parse spans, and identity evidence.

The app renders those results without parsing capture grammar.
