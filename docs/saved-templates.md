---
title: "Mac Capture saved templates"
description: "Save, shelve, and reuse capture drafts with the Bob Mac Capture template shelf."
---

The Control-T shelf reuses saved drafts marked with `%t`. Shelf keys are in [Keyboard](keyboard.md); template preview rows are in [Capture previews](capture-previews.md); the list/save endpoints are in [Protocol](protocol.md).

## Saved templates

Bob Mac Capture's Control-T shelf stores valid `%t` drafts. Put `%t` in the first item,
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

### Clips in templates and stashed drafts

Bob refuses to capture a `%t` draft with a clip in the template or its rows, because the
clip would repeat once per row. That covers `%c`, a saved clip (`%c:<name>`), and `%c*`.
Command-S also refuses to put a template with a saved clip or `%c*` on the shelf.

A stashed draft can contain a saved clip. The stash holds only the clip's name, so the
draft's text always comes back, even after a restart, and the clip works for as long as
Bob keeps it (at least 30 days). If it is gone, the preview shows Bob's remedy; see
[If a saved clip can't be used](clips.md#if-a-saved-clip-cant-be-used).

### Storage and refresh

The shelf stores the template block, never the capture rows. It lives at
`${XDG_STATE_HOME:-~/.local/state}/bob-cli/capture/templates.json` with mode `0600`;
`BOB_CAPTURE_TEMPLATES_FILE` can override the file path. The default capacity is 36,
configured with `capture.max_saved_templates`; setting it to 0 turns off automatic and
Command-S saves while leaving existing templates available. Forced `-r`, `-s`, and
`-t` destinations are not saved. Settings shows the count and file path, can reveal the
file in Finder, and has a confirmed **Clear Templates…** action that also removes the
quarantine copy.

The shelf refreshes on launch, after a capture or mutation, and on Recheck Bob. A panel
show also refreshes, except when the last refresh started less than 5 s ago; those
other reasons always run.

An older bob that does not know `capture-templates` hides the shelf and asks you to
update bob. The app only sends `--template-origin` after a successful template-list
request from that same bob executable. This identity check matters because an older
`bob capture` can swallow an unknown option as capture text instead of rejecting it.
If bob changes after the list request, an edited template is saved as a separate entry
and the original stays safe.

Required bob features are `capture-templates list`, `capture-templates save`, and
`capture --template-origin`. The list endpoint supplies the draft, caret, parse spans,
and identity evidence; the app renders those results without parsing capture grammar.
