---
title: "SASE recipes"
description: "Write, preview, and edit task-owned SASE recipes in Bob Mac Capture."
---

Capture can edit the task-owned SASE block that Bob reports for a resolved
`@route+id` target. Bob remains responsible for capture grammar and task changes;
Capture provides highlighting, language-server assist, previews, and editing keys.
See [Capture panel](capture-panel.md#sase-recipe-highlighting),
[previews](capture-previews.md), [keyboard](keyboard.md), and
[Settings](settings.md#sase).

## Draft a recipe

With Bob grammar 52 or later, add a one-line recipe at the end of a task item:

```text
@work+preview %sase: #plan
```

For a multi-line recipe, put a child `sase` fence under the item:

```text
@work+preview
```sase
+demo
#plan
```
```

The recipe payload receives a quiet tint immediately. When SASE recipe assist is
enabled and `sase` is available, Capture starts one resident local `sase lsp`
process on the first recipe. It adds semantic colors, completion, and advisory
diagnostics. Diagnostics do not prevent submission. A plain draft starts no LSP
process.

## Edit an existing block

For a resolved `@route+id` target, the settled preview shows the existing block
and its state. A present block can be loaded into the draft with **Shift-Command-E**;
Tab also loads it when the caret is on an empty `%sase:` tail. The inserted recipe
is represented as a single-line tail or child fence as appropriate, while header
tags such as `%o:agent` remain on the header. Command-E continues to open Event notes.

Shift-Return in a nonempty `%sase:` tail promotes it to a child fence, splitting
the payload at the caret. In a fence, Shift-Return inserts a newline. The preview
shows exact Zone 3 before/after rows for edits, including removed rows when
`%sase!` clears a block. An invalid existing block is shown with diagnostics and
cannot be preloaded.

## Project context and snippets

Capture initially binds each LSP document to Bob's inferred route. For a resolved
existing task, a background `sase bob preview` lookup can backfill the task's
project; it runs once per target and recipe revision, outside the typing lane.
When no project can be resolved, the language server's default context applies.
`#{project}` snippets require a project-bound document.

SASE-scoped Snipstop snippets are available only inside grammar-52 payloads.
Single-line tails accept single-line entries; fenced recipes accept multiline
entries with their structural prefix preserved. A completion menu keeps Tab, and
an active snippet session advances before direct snippet expansion.

## Requirements

The SASE tint requires Bob grammar 52. Language-server features also require the
SASE recipe assist setting and a usable `sase` executable; without it, Capture
keeps the tint and ordinary editing behavior. See [Protocol](protocol.md) for the
Bob fields Capture consumes and [Diagnostics](diagnostics.md) for signposts.
