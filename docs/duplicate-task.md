---
title: "Duplicate a task in Mac Capture"
description: "Copy a saved task into the capture draft with Command-D: what is copied, the keys, refusals, and the bob contract."
---

Press Command-D in the capture panel, pick a task, and press Return. Its text, notes and
requirements land in your draft as a new task to edit. Nothing is saved until you
capture. **Edit → Duplicate Task…** does the same.

## Pick a task

The card is [Go To · Tasks](task-pickers.md#go-to-picker) with a `⌘D` **Duplicate**
capsule: the same rows, order and filter, with or without an ID. Command-X shows closed
tasks (**Duplicate · Closed**). It opens from the editor, a completion list, a focused
similar row, or an empty draft. During a capture the key announces "Wait for the capture
to finish".

The copy goes below the item your caret is in, or below the end of your selection, which
is not replaced. On an empty line between items it goes right there. The caret lands at
the end of the copied title, ready for a home. One `⌘Z` takes the whole copy back out and
restores your selection.

IDs, dates, links to other tasks, logs and subtasks stay behind; see
[`bob capture-draft`](https://bobs-org.github.io/capture/#bob-capture-draft). When
something you might miss was left out or moved, the footer says so until your next edit,
as in `Left out 1 subtask`. [Similar tasks](capture-previews.md#similar-tasks) leaves the
original out while its copy is in the draft. Undo brings it back. It also stays out after
[Control-G Return](capture-panel.md#capture-one-item-from-a-bulk-draft) sends another item.

## Keys {#keys}

Keys that are not listed work as in the [Go To Picker](keyboard.md#go-to-picker).

| Key | Action |
| --- | --- |
| Command-D | Open Duplicate over the draft. In Go To Tasks or Notes, turn the card into Duplicate and keep the filter; from Tasks also the row and Open or Closed. In Duplicate and every other picker, consume |
| Return / Tab / click | Insert one copy and close the card; ignore repeats |
| Any other Return chord, or any without a selected row | Consume; never capture the draft |
| Control-F / Control-Shift-F | Back to Go To · Tasks with the filter, the row, and Open or Closed |
| Command-X | Toggle Open ⇄ Closed tasks; ignore repeats |
| Escape / Ctrl-[ while Bob copies (also `q` outside the filter) | Stop the copy and keep the card; other keys are consumed |

An input method that is composing keeps Command-D.

## When a copy is refused

The card stays open, the draft stays as it was, and the strip says why until you pick
another row or change the filter.

- **That task changed. Pick it again.** The list reloads, the filter stays, and nothing is
  selected.
- **Update bob to duplicate tasks.** This `bob` is too old for the command.
- Any other reason comes from `bob`, for example an unfinished `@@` home in the draft.

## Contract with bob {#contract}

Return runs one `capture-draft --format json --note NOTE --task-ref REF --at LINE -- DRAFT`
on its own `task-duplicate` lane, with a 3-second limit. `NOTE` and `REF` come from the
`task_goto` row. `LINE` is the one-based line at the end of the selection; LF, CRLF and a
lone CR each end a line.

- Exit 0 returns `ok: true`, the copy as `text`, the task's current `line`, `notices`, and
  `insert` (`after_line`, `text`, `caret_line`). The app inserts `insert.text` at the end
  of `after_line` and replaces nothing. It refuses a reply unless `insert.text` is `text`
  with only line breaks around it and `caret_line` holds the copied title, and a draft that
  is no longer the exact text it sent.
- Exit 1 returns `ok: false`, `code` and `message`, shown as they are. `task_changed` also
  reloads the task list.
- An unknown command or option is remembered per executable.

While a copy is in the draft, each settled `capture-related` call names its original with
`--exclude NOTE:LINE:DIGEST`, using the `line` that Bob returned.
