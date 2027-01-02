---
title: "SASE recipes"
description: "Save a recipe on a task, edit it in Capture, and check the changes before requesting dispatch."
---

A task can keep one reusable SASE recipe. Saving a recipe on a task without
`#agent` leaves it as a draft. You can edit the recipe now and request dispatch
later. These examples require Bob grammar 52 or later. See
[Bob’s SASE recipes](https://bobs-org.github.io/capture/#sase-recipes) for the
capture syntax and restrictions.

## Save or replace a recipe

On an eligible task line, typing the final lowercase `a` in `%sa` starts an
indented **recipe line** directly beneath it (`  %sase: `, two spaces deeper
than the first line) and leaves the caret after the space. Typing `%sa` alone on
a line beneath the task indents that line in place, and typing `- %sa` turns the
bullet into a recipe line. The shortcut always starts an empty recipe, so you
can continue with `#plan` or another recipe token immediately, leaving any notes
below alone. If one space already follows the caret, Capture reuses it. (With a
Bob older than grammar 66, `%sa` expands inline on the first line as before.)

You can also keep typing the full word. Typing `se: ` finishes the same marker
with one space, and `se!` turns it into `%sase!` while keeping the recipe line’s
indentation. Any other text stays in the recipe, so `%sasearch` becomes
`%sase: search`.

Backspace or **⌘Z** on the untouched expansion restores exactly what you typed
(`%sa` or `- %sa`) and any space that was there. The shortcut does not request
dispatch; use `%o:agent` on the task’s first line when the same item should arm
a later request. When Bob knows two or more machines, `%sa` stops at `%sase:`
and opens the [MACHINE menu](#choose-a-machine) instead. With capacity pacing on,
it [fills in `auto`](#let-bob-pick-the-machine).

The CAPTURE AS menu also offers **%sase: · SASE recipe** on eligible task
lines. Its help says “Save a recipe on this task”. Picking that row starts the
indented recipe line beneath the task. With two or more machines it stops at the
colon and opens the MACHINE menu, even when typing `%sa` would fill in `auto`:
picking the row means you want to choose. Otherwise it leaves one space behind the
caret. The row does not change the `%s` or `%s3` schedule entries.

To create a task with a one-line recipe, write the recipe on its own indented
line beneath the task (an inline `%sase:` at the end of the first line stays
valid and means the exact same thing). Check the preview before submitting.

```text
@work^preview Fix preview
  %sase: #plan
```

To set or replace the recipe on an existing open task, use its `@route+id`
target. A recipe line or inline `%sase:` replaces the entire recipe without
moving the task. To request dispatch in the same edit, put `%o:agent` on the
task’s own line (before any inline `%sase:`). Everything after `%sase:` belongs
to the recipe.

```text
@work+preview %o:agent
  %sase: +demo #plan
```

From Bob grammar 59, notes for the task can share the edit. Bob writes the
recipe and tag first, then files each note under the task. A recipe line can sit
above, between, or below the notes, requirements, and drawers:

```text
@work+preview %o:agent
  %sase: #plan
- See the epic bead for context.
- Think hard about the best way to do this.
```

A bulleted child `- %sase: …` is refused; Capture offers Bob’s **Make recipe
line** button in the footer to turn the bullet into an indented recipe line in
one undo step.

The preview shows the task with everything applied. If Bob refuses any part, it
writes nothing.

The shortcut form is the same edit with an initially empty payload:

```text
@work+preview %o:agent %sa▌
```

expands to:

```text
@work+preview %o:agent
  %sase: ▌
```

The caret stays in the editor. Type the recipe next; no acceptance key or
focus change is needed. Pasting `%sa`, restoring a draft, or moving the caret
onto it does not trigger the expansion.

For several lines, press **Shift-Return** in a nonempty recipe. Capture splits
the text at the caret and moves it into a child fence. Inside the fence,
Shift-Return adds a newline without a bullet. Keep `%o:agent` on the header
if you want to arm the task.

````text
@work+preview %o:agent
```sase
+demo
#plan
```
````

## Choose a machine

From Bob grammar 54, a recipe can name the machine that runs it, as in
`%sase:apollo #plan`. Bob supplies the machine names, colors, letters, and
default; Capture shows what Bob reports. With fewer than two machines there is
no menu, and everything on this page works as before.

Typing `%sase:` opens the MACHINE menu with Bob’s default selected.

| Key | Result |
| --- | --- |
| An underlined letter, such as `p` | Picks that machine: `%sase:apollo ` |
| Return | Writes the selected name and a space. The next Return submits |
| Space, or a recipe sigil such as `#` | Takes the default without naming it: `%sase: ` |
| Escape | Closes the menu |

Typing the final `a` in `%o:a` finishes `%o:agent`, then adds an indented
`  %sase:` line beneath it with the menu open (or inline ` %sase:` with a Bob
older than grammar 66). That addition is its own undo step. Backspace, Escape,
or one **⌘Z** takes it back and leaves `%o:agent`. Finishing the word by typing
`gent` never picks a machine. Pasting, input methods, restored drafts, and
moving the caret never add it.

On an existing task, Capture first waits for the dry run. It adds the `%sase:`
line only when Bob reports that the task has no recipe. If you type `%sase:` on
a task that has a recipe, or before Bob has reported on it, the menu opens with
nothing selected so Return cannot move the recipe by accident. **Tab** edits a
reported recipe, and a letter moves it to that machine. Notes don't change
this. When the note shares the header line, as in `Note @work+preview %o:a`,
Bob adds no `%sase:` lead for you, and Return never picks a machine there.

The machine’s name wears Bob’s color in the draft. The preview adds a line such
as `runs on ● apollo`, or `stays on ● apollo` when you replace a recipe without
naming a machine. Editing a saved recipe keeps its machine. Shift-Return carries
the name onto the fence:

````text
@work+preview
```sase @apollo
+demo
#plan
```
````

## Let Bob pick the machine

From Bob grammar 69, `%sase:auto` lets Bob run the task on the machine with the most
free capacity. Turn this on with `agents.capacity_pacing` in Bob’s configuration;
[Bob’s capacity pacing guide](https://bobs-org.github.io/agents/#capacity-pacing)
explains the rule and how to keep one machine out of it. Capture shows Bob’s choice
and never makes one itself. The status menu
[marks the current pick](diagnostics.md#machine-capacity) with `auto`.

With pacing on, typing `%o:a` or `%sa` writes the word for you:

| Key | After `%o:a` | After `%sa` |
| --- | --- | --- |
| The last `a` | `%o:agent`, then `%sase:auto ▌` beneath it | `%sase:auto ▌` |
| Backspace | `%sase:▌` and the MACHINE menu | `%sase:▌` and the MACHINE menu |
| Backspace again | Removes the recipe line, keeps `%o:agent` | Restores `%sa` |
| **⌘Z** | Takes back the same steps, one at a time | The same |
| Escape | Removes the whole recipe line | Closes the panel and keeps the draft |
| Space | Nothing, because one is already there | Nothing |
| Return | Ignored for about a third of a second, then saves | Saves |

Anything else you type is recipe text, so `#plan` gives `%sase:auto #plan`. Typing
`gent` right after `%o:a` still just finishes the tag: the four letters go once the
word is complete. Typing `se:` after `%sa` takes `auto` back and opens the menu, and
`se!` still gives `%sase!`. Once you take `auto` back, it stays away.

The preview names the machine and adds Bob’s reason:
`runs on ● apollo · auto · 40% free`. Bob picks again when you save and writes the
real name. An agent that has to wait for another task, or whose task is Blocked, can be
different. With Bob's
[`agents.capacity_pacing_waits`](https://bobs-org.github.io/agents/#pacing-waits) on,
the preview says `runs on ○ auto · picked when it can start`, and the saved task says
`auto` until nothing holds it. The
[notification](settings.md#notification-copy) starts with that final choice, such as
`🟠 apollo · Task captured`, and the panel’s status line names it too.

To choose yourself, type `%sase:` in full or press Backspace. The menu lists `auto`
last, with the machine Bob would pick now. It has a gray dot and no letter. A machine
you keep out of pacing says `not automatic`, and you can still choose it.

On an existing task, Capture adds `auto` only after a dry run has shown that the task
has no recipe. Otherwise `%sa` opens the menu with nothing selected, and `auto` is not
added later. With pacing off, or an older Bob, the menu opens as described above.

## Edit the saved text or clear it

1. Type `@work+preview` and let the [preview](capture-previews.md) settle.
   Check the target and its current recipe before editing.
2. When **⇧⌘E Edit sase block** appears, press **Shift-Command-E**. Capture
   loads the recipe as one undoable edit from the bare target — on its own
   indented recipe line from Bob grammar 66 (inline below 66), or as a child
   fence for multiple lines — and places the caret at the end. Preloading onto
   an inline `%sase:` tail at grammar 66 moves the single-line recipe down to
   its own line too. **Tab** at an empty `%sase:` recipe still preloads. Bob
   refuses to submit an empty recipe. **Command-E** still opens
   [Event notes](event-notes.md).
3. Edit the text and review both versions of each changed line. Check added and
   removed lines before submitting. If Bob reports an invalid block, the preview
   shows its diagnostics and offers no preload.

To remove the recipe, submit `@work+preview %sase!` after checking the removed
lines in the preview. **Clearing leaves any request tag in place.**

## Complete text and expand snippets

Inside the recipe, type `%` or the start of a macro name such as `#p`, and a
menu of matching rows opens. It follows your typing and narrows with every
letter. A bare `#` opens nothing until the next letter. Press **Ctrl-Space** to
open the menu yourself, even after a bare `#` or on an empty line. Pasting,
undoing, and moving the caret never open it.

| Key | While the menu is open |
| --- | --- |
| **Down** or **Ctrl-N**, **Up** or **Ctrl-P** | Move through the rows. Help for the selected row stays below the list |
| **Tab**, or a click | Insert the selected row |
| **Return** | Insert the selected row. If you already typed it in full, capture the draft |
| **Escape** or `Ctrl-[` | Close the menu for this word and keep the draft open. **Ctrl-Space** opens it again |
| Space | Close the menu |

Return acts on what you see when you press it. With no menu on screen it
captures the draft, even if rows are on their way. If you accept a row while
the list is catching up with your typing, Capture waits up to a quarter of a
second for the new list. If the row is no longer there, the draft stays as you
typed it and nothing is captured.

**Tab** uses the first available action in this order:

1. Accept a completion.
2. Expand a Snipstop trigger.
3. Go to the next field of the snippet the caret is in.
4. Load a saved recipe at an empty tail.
5. Indent the bullet.

Use **Shift-Tab** for the previous field or **Ctrl-G, S** to browse snippets.
Only recipe text uses the `sase` scope. One-line recipes offer single-line
insertions. Fences also accept multiline text and preserve indentation.

Capture tries Bob’s route as the project. For an existing task, it uses the
dry run’s route and checks `sase bob preview` in the background once per
target and recipe revision. A different project from that lookup updates
completion. A failed lookup keeps the current context. If the server rejects
a route, Capture retries in the default context. A leading `+demo` selects
that project in the recipe. The snippet picker explains when `#{project}`
cannot expand because the server has no project to supply.

## Check recipe assist

[Settings › SASE](settings.md#sase) shows the language server’s status.
With **SASE recipe assist** on, `sase lsp` starts a few seconds after Capture
launches, or with your first recipe if that comes sooner. If you type a trigger
before it is ready, the footer shows “Starting SASE…” and the menu opens once
the server answers. While it starts, or if assist is off or unavailable, Bob’s
tint still marks the recipe and you can keep editing. If startup fails, check
the executable override and use **Restart server**.

From Bob grammar 52, Capture tints recipe text. Assist adds semantic colors
and advisory underlines; unchanged token colors persist through edits and
retries. Project tags use the server’s 18 hues. Disabled, unknown, and
deprecated tokens dim.

A dash-dot underline marks an error in red and anything milder in orange. Move the
caret to it to read the message in the footer.
Language-server diagnostics are advisory. Bob still checks the capture when
you submit it.
