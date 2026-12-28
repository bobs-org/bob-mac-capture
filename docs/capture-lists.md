---
title: "Mac Capture lists"
description: "Start a list under @file, name a requirement or note with a block ID, and preview the list in Mac Capture."
---

A line that holds only `@file` or `@file#section`, followed by bullets, is a list: Bob files each first-level bullet as its own task (or section note) in that file, exactly as `<bullet> @file` would. Bob owns the grammar and every write ([thin client decision](https://bobs-org.github.io/develop/decisions/#mac-capture-is-a-thin-client)). The app decodes what Bob reports, applies the edits Bob returns, and paints. The task-ID rules are in [Capture syntax](https://bobs-org.github.io/reference/capture-syntax/); this page covers what the panel does with them. Subprocess fields and older-bob behavior are in [Protocol](protocol.md).

## Starting a list

- A lone header with no bullet yet reports the `list_item` need. The panel keeps the preview calm and shows `Add a bullet under the header — Shift-Return starts one` instead of a refusal.
- Shift-Return or Option-Return with the caret at the end of that header inserts `\n- `, so the next keystroke is the first bullet. It acts only on the header line of the item Bob's parse of the current draft reports as needing a `list_item`, and not when a row already sits under the header. Anywhere else the key inserts a plain newline. Ctrl-J already starts an indentation-aware `- ` row.
- A lone header that names a notebook (`@python`) reports the `notebook_note` need instead. The panel keeps the preview calm and shows `Type the note for this notebook`.

## Task IDs on bullets

Type a space and `^` at the end of a task, requirement or note to open the
[Block ID picker](task-pickers.md#block-id-picker). Bob suggests names from that
line's words. For example, type `^` after `Why` in this draft.

```text
@file
- Ship import ^ship
  - [ ] Empty file ^empty
    - Why ^
```

Press Return to accept `why`. The last line becomes `- Why ^why` and the panel
announces `Inserted ^why`. The other IDs stay in place. This also works under
a single task, an existing task and a task in a new project. In a section list
such as `@file#Ideas`, the marker stays literal.

A trailing ` :` in a task list or new project still plans the owning task.
When the task is on another line, the card names it (`ID for ‘Ship import’`).
Accepting puts the ID on the task, replacing its previous ID, and leaves the
caret on the nested line. The panel announces `Inserted :ship-import on ‘Ship import’`
when you choose `ship-import`.

Bob supplies the destination line in `block_id.owner_line` and the edit in
`block_id.splice`. Undo reverses the edit in one step. If an older Bob omits
the splice, the panel uses Bob's replacement range.

A section name with spaces works as `@sase#future-work` or `@sase#"Future Work"` for `## Future Work`: picking a section inserts Bob's replacement verbatim, and an unterminated `@"…` section stays a calm incomplete state.

## Preview

Bob reports each bullet as its own result with an additive `list` object: `kind` (`tasks` or `notes`), `route`, `section`, `header_line`, `position`, and `count`. The preview stacks one list's results under a single capsule, `3 tasks → dev.md` or `2 notes → dev.md · ideas`, without dividers between them. VoiceOver reads it as `List of 3 tasks, filed to dev.md`. A batch with two lists gets two capsules, and a result with no `list` object keeps its divider and shows no capsule.
