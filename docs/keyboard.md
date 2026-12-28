---
title: "Mac Capture keyboard"
description: "Every Bob Mac Capture key binding: editor, completion, prompts, snippets, stash, shelf, and today's Pomodoro."
---

Successor cards: [Capture previews](capture-previews.md); stash: [Capture panel](capture-panel.md); templates: [Saved templates](saved-templates.md). Chord conflicts: [Resolve a Mac Capture hotkey conflict](https://bobs-org.github.io/guides/resolve-mac-capture-hotkey-conflict/).

## Switching panels

Ctrl-Tab and Ctrl-Shift-Tab switch panels.

[Event note](event-notes.md). [Meeting notes](meeting-notes.md).

## Peeking behind the panel (hold Option)

Hold Option alone for 0.3 s to see through Capture. Release Option to fade back.
Any key, click, other modifier, submit, hide, or focus loss restores Capture immediately.

Peek never swallows a key or clicks through. Each one needs a fresh press of Option alone,
outside IME composition. Reduce Motion skips the fades. Disable Peek in
[Settings › Appearance](settings.md#appearance).

## Settings window

| Key | Action |
| --- | --- |
| Ctrl-D | Scroll Settings down by half its height |
| Ctrl-U | Scroll Settings up by half its height |

Works from any field; IME passes through; edges consume silently; Reduce Motion jumps; trackpad and wheel scroll too.

## Bob Refs shortcuts

These keys act in [Bob Refs](refs.md) and its [inspector](refs-inspector.md). Control-Shift-Command-O and `Command-/` toggle it ([Opening Bob Refs](refs.md#opening-bob-refs)). (in Highlights) keys register only while Highlights or its override app is frontmost.

| Key | Action |
| --- | --- |
| Command-S (in Highlights) | Scan the saved library PDF after it settles when the setting is on; the key reaches Highlights unchanged |
| Option-N | Mark the selected Ready or Next reference Seen, or New again; the row stays put until the next re-rank; other rows beep |
| Command-T | Toggle the Tabs filter, keeping the query and scopes |
| Command-T (in Highlights) | While Bob Refs is hidden, open Bob Refs in Tabs from fresh defaults with the focused PDF selected; configurable to Shift-Command-O, Command-E, or Off |
| Command-Y | Open the Copy card for the selected row |
| Command-Y (in Highlights) | While Bob Refs is hidden, open the Copy card on the focused PDF, replaying keys typed first; configurable to Off |
| Command-B | Open the Copy card for the selected row with the code picker pressed |
| Command-L | Open the Copy card for the selected row with the link picker pressed |
| Command-B / Command-L (in Highlights) | Open the code or link picker on the focused PDF; yields while Bob Refs is visible |
| Control-Return (in Highlights) | While no Bob panel is visible, open the focused PDF's reading task in Obsidian at the task line; falls back to Tabs |
| `f` (in Highlights) | With PDF reading focused and no Bob panel visible, hint all openable visible links (`http`/`https`, app schemes, internal `GoTo`, local `GoToR`) |
| Shift-F (in Highlights) | With PDF reading focused and no Bob panel visible, hint visible `http`/`https` web links for Google Chrome |
| Shift-Command-M | Open Change Parent when this Bob reports `ref-reparent` |
| Command-Z | Bob's move-back while the offer is live; native undo in cards |
| Command-1…6 | All through Meetings |
| Command-P | Filter to one project or area ([Scope filter card](refs.md#scope-filter-card)) |
| Control-Return | Open the reading task's file in Obsidian (at the task line) |
| Shift-Return | Open the source URL (Watch on YouTube for videos) |
| Ctrl-X | Close the selected tab in Highlights (Tabs only) |
| Ctrl-D | Scroll the preview down by half its height |
| Ctrl-U | Scroll the preview up by half its height |
| Ctrl-C | Reset the query, filters, selection, revealed pages, and scroll positions |
| Escape / Ctrl-[ | Close cards and banners, then the panel while keeping its view |
| Shift-Command-T | Reopen the most recently closed Highlights tab |
| Ctrl-Tab / Ctrl-Shift-Tab | Switch to Capture, keeping the remembered view |

## Copy card keys

| Key | Action |
| --- | --- |
| C | Open the code picker when the reference has saved Markdown and recorded blocks (Markdown or web page) |
| L | Open the link picker when the reference has saved Markdown and recorded links (Markdown or web page); Option-U copies the Markdown link |
| M | Copy the saved Markdown source; Option-M copies its `~` path |
| V | On videos, type `1:23` or a timed link; Return copies the moment; Esc cancels |
| 1–9 | Copy the visible note or the picker row matching the keycap currently shown; the hint names that live range |
| Shift-1–9 / Shift-Return | In a link picker, open that visible / selected web link in the default browser |
| Return | Copy the selected row, or open the C, H, or L picker when that row is selected |
| Option-Return | Copy the fenced form of the selected code block, or the Markdown form of the selected link |
| A | In a highlight picker copy all highlights; in a link picker copy every distinct URL (Option-A as a Markdown list) |
| Up / Down | Move the selection (and the code or link preview well) |
| Escape / Ctrl-[ | Return to the card from a picker, then to the inspector |

Command-B Return and Command-L Return copy the current page's code block and
link. Without saved Markdown, Command-L Shift-Return opens the page's web link,
and Command-L copies its Markdown link, as Command-Y L does.

### When a Highlights key can't reach

- Without Accessibility, Bob Refs shows its Tabs permission card.
- With no open PDF, the copy card or task banner says
  `Highlights has no open document`; an unmatched PDF names its filename. A
  collision says `Two references match “…” — pick one, then ⌘B` or `⌘L` on copy
  keys, `⌃↩` on the task key.
- A slow read says `Highlights didn't answer — try ⌘B again`, `⌘L again`, or
  `⌃↩ again`; a failed read says `Couldn't read Highlights — ⌘R retries`.
- While catalogs load, the copy card says `Loading code… esc cancels` or
  `Loading links… esc cancels`; load failures show the Copy card's red reason.
- A task-less reference names its title; when another app owns a chord, a toast
  names it — change the key in Settings › References.

### Link hints keys

| Key in overlay | Action |
| --- | --- |
| `S A D F J K L E W C M P G H` | Narrow or dispatch a badge (`Q` excluded); unique match dispatches |
| Tab | Flip live `f` ↔ `Shift-F`, resetting typed prefix |
| Backspace | Peel last typed prefix letter |
| Return | Dispatch when one badge remains (including lone `[S]`) |
| Escape / `q` / Ctrl-[ | Dismiss without opening |

Other `Command`/`Control`/`Option` chords (`⌘Q`, `⌘H`, `⌘F`) dismiss and are consumed; clicks and scrolls dismiss and pass through to Highlights.

## Editor and completion keys

| Key | In the editor | While completion is visible | While Add block ID is open | While Name Pomodoro is open |
| --- | --- | --- | --- | --- |
| Return | After a type expansion, consume while its lead is untouched (any pace, even held) or ~350 ms after a lead-free one. Else capture/close or [fill in](question-answers.md); caret Go To re-resolves and opens | Accept the selection; with no selection or a finished [recipe row](sase-recipes.md#complete-text-and-expand-snippets), capture as typed | Add the ID and select the task | Name the Pomodoro and select it |
| Control-Return | Same type-expansion rule as Return. Else capture/open notes; caret Go To re-resolves and opens | Accept, then capture and open if no picker or prompt follows; no row, capture and open as typed. Relation picker: open the card | Same as Return; keep an open intent from a picker | Same as Return; keep an open intent from a picker |
| Command-Return | Same as Control-Return | Same as Control-Return | Consume the key; do not capture | Consume the key; do not capture |
| Control-Shift-Return | Capture and copy task text; a type expansion still consumes its lead/grace | Accept a selected row, then capture and copy | Consume | Consume |
| Command-Shift-Return | Consume | Consume | Consume | Consume |
| Shift-Return / Option-Return | Newline; after a lone parsed `@file` or `@file#section` header needing a bullet, start `\n- `; after a Bob-reported drawer title, nest a note after `**`; in [recipes](sase-recipes.md), promote nonempty tails to fences or add a newline inside fences | Same edit | Add the ID and select the task | Name the Pomodoro and select it |
| Ctrl-J | Insert an indented `- ` row; split a populated bullet before its body; use a plain newline on blank lines and in Bob-parsed templates; after a Bob-reported drawer title, nest a note after `**`; at the end of a close line, move one inline Work Log entry onto its own `- ` row | Same edit, closing completion | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-O | Insert a blank physical line immediately above the current line and move the caret onto it | Same edit, and close completion | Native text-field behavior | Native text-field behavior |
| Ctrl-U | Delete to the current physical line's start; there, delete the previous line instead, stopping on the first line | Same deletion, closing completion | Native text-field behavior | Native text-field behavior |
| Ctrl-G, U | Toggle the current physical line to uppercase (lowercase when already all uppercase). A multi-line selection uses one direction; Command-Z restores the line | Same toggle, closing completion | Native text-field behavior | Native text-field behavior |
| Ctrl-G, S | Open the Insert Snippet card at the caret or selection without submitting | Same, closing completion | Consume; finish or cancel the prompt first | Consume; finish or cancel the prompt first |
| Ctrl-A | Move to physical-line start; there, move to the previous line. From the first, wrap to the last | Same move; completion stays open and reanchors | Native text-field behavior | Native text-field behavior |
| Ctrl-E | Move to physical-line end; there, move to the next line. From the last, wrap to the first | Same move; completion stays open and reanchors | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-J | Move down one line, keeping column where possible; clamp at short-line end. Stop at the last | Same move; completion stays open and reanchors | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-K | Move up one line, keeping column where possible; clamp at short-line end. Stop at the first | Same move; completion stays open and reanchors | Native text-field behavior | Native text-field behavior |
| Ctrl-L | Move by WORD (vim `W`): a nonblank run or empty line; from the last WORD, move to draft end | Same move; completion stays open and reanchors | Native text-field behavior | Native text-field behavior |
| Ctrl-H | Move by WORD (vim `B`): a nonblank run or empty line; from the first WORD, move to draft start | Same move; completion stays open | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-L | Move by word (vim `w`): keyword, emoji, or punctuation run; from the last word, move to draft end | Same move; completion stays open | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-H | Move by word (vim `b`): keyword, emoji, or punctuation run; from the first word, move to draft start | Same move; completion stays open | Native text-field behavior | Native text-field behavior |
| Command-V | Insert plain clipboard text; on an empty bullet row receiving a Markdown list, consume the first marker and align the list | Same paste edit, and close completion | Native text-field paste | Native text-field paste |
| @ | Insert `@`; Bob may return route completion when the draft declares a global `@@route` | Insert `@` and refresh Bob's completion for the edited draft | Native text-field behavior | Native text-field behavior |
| Backspace | Lead-bearing expansion: remove the lead, then peel to Bob's `peel` and reopen the menu (`#write Write ` → `#write ` → `#`); ⌘Z undoes one stage; Ctrl-B first deletes the lead a character at a time. Lead-free expansion peels directly. Also remove `,<digit>`, `****`, or untouched leads; delete an unused `- ` row in one action (native Backspace otherwise, including modified Backspace) | Remove an unused `- ` row in one action | Native text-field Backspace | Native text-field Backspace |
| 1–9 | Right after a task number in a close list (`x`, `x*`, `x!` and `*`/`!`/`~` groups, incl. `=x` closes and sized `Nx` closes like `2x1`), insert `,` before the digit (`x1`+`2`→`x1,2`) when the running Pomodoro has under 10 numbered Task Links; else it types normally. A digit right after the `x` in `12x` never inserts a comma | Native text-field behavior | Native text-field behavior | Native text-field behavior |
| + | Insert `+` | While route completion is visible, right after the completed route: accept it, keep `+`, open task completion. Record notes: `record_ref` | Native text-field behavior | Native text-field behavior |
| , | Insert `,`; where Parent Task completion applies, Bob maps it to `+` (or ` +` after a complete target run); glued to a complete `@route:id` / `@route^id`, switches it to `@route+id`. Record-note comma restore requires Bob's `record_ref`; empty-list Space/Escape restores comma | Empty `+` filter: use Bob's alias; selected row with `continuation`: accept and continue | Native text-field behavior | Native text-field behavior |
| . | After `@route`, `.` → `^` opens Block ID; glued to a complete `@route:id` / `@route^id`, it toggles the separator; glued to `@route+id`, it switches to `@route^id`. Sealed `- .` opens Move. At an empty item start, `.` → `@` (`.eat/` → `@eat/`; Space → `. `; Escape/Ctrl+[ → `.`). After body text + space/tab, `.` → `@` for route completion, or `&` first once routed. At a first-level Work Log bullet start under `x`/`x=`, `- .` → `- *`, or `x .` → `x *`. Glued in an `x=` past token, `.` → `~` (`x=build1.` → `x=build1~`). Undo restores `.` | The same rewrite and picker behavior | Native text-field behavior | Native text-field behavior |
| .. | Fast `..`/`;;` (350 ms) types one literal `.`/`;`. Space/Escape/Ctrl+[ restores on an empty route list/picker; item-start `..` types `.bashrc` | The same escape and restore behavior | Native text-field behavior | Native text-field behavior |
| ; | After `@route`, `;` → `:` opens Block ID; lone `;` opens Task Link; sealed `- ;` opens Move. After text/marker + space/tab, `;` → `*` where Bob opens Blocks unless `:` applies. Undo restores `;` | The same rewrite and picker behavior | Native text-field behavior | Native text-field behavior |
| * | At a Bob-admitted bullet start, `- *` → `- **|**`, one undo (absorb a queued `*`); after `%c`, [expands the clip](clips.md#expand-a-clip-while-you-type); at a drawer-title end, overtype closing `**`; else literal | The same rewrite behavior | Native text-field behavior | Native text-field behavior |
| - | Literal after a space; in past `x=` segments, `-`/`.` map to `~` | The same past-segment rewrite | Native text-field behavior | Native text-field behavior |
| x / s | In close slots, `x`/`s` become `!`/`*` (sized too: `2xx`→`2x!`, `12xs`→`12x*`); `Plan 2xx`, `x made 2xx`, and `2Xx` stay literal prose. Time goes before `x`, numbers after it; see [Closing at a size](https://bobs-org.github.io/capture/#closing-at-a-size) | Same | Native text-field behavior | Native text-field behavior |
| = | After space/tab, `=` → `~` opens Links To; after bare `~`/`~~` or a relation token, flips direction. Fast `==` (350 ms) types one `=` | In a relation picker, flips Links To ↔ Linked From; fast `==` undoes into the filter | Native text-field behavior | Native text-field behavior |
| \\ or / | `/` → `#` and `\` → `%` wherever Bob opens that menu, including an empty item start. For records, first-level `- #` or `- /` opens H2; `#hide` hides nested bullets. `/` stays literal after album routes, in `=/`, wikilinks, or Pomodoro names; `#` opens sections. | Same rewrite. Item-start type menu restores `/` (Space, Escape, Ctrl+[) | Native text-field behavior | Native text-field behavior |
| Tab | Type expansion: consume on an untouched lead, re-insert a removed one, or consume. Else, after modal surfaces, expand a prose-safe snippet or advance its field; then indent continuation bullets two spaces (max two deeper) or traverse focus. Bare `--` / `--3` stay ASCII. In recipes, advance fields, preload empty tails, then try snippets | Accept the selected Bob or SASE row, defaulting to the first | In link mode cycle suggestions; in the `@route+` prompt consume the key | Consume the key; do not expand, indent, or capture |
| Ctrl-Space | Open the [recipe](sase-recipes.md#complete-text-and-expand-snippets) menu | Refresh SASE; ignore Bob's list | Native text-field behavior | Native text-field behavior |
| Shift-Tab | When a snippet field is active, retreat and consume at field 1 without outdenting. Else outdent the current continuation bullet by two spaces from any even depth ≥ 2 | Same outdent, then close completion | In link mode cycle suggestions backward; in the `@route+` prompt consume the key | Consume the key; do not outdent or capture |
| Ctrl-F | Move the caret forward. With no characters in the draft, open Go To · Tasks | Move the caret | Native text-field behavior | Native text-field behavior |
| Ctrl-Shift-F | Open [Go To · Tasks](#go-to-picker) over any draft, also from a focused similar row. During a capture, announce `Wait for the capture to finish` | Same, closing completion | Native text-field behavior | Native text-field behavior |
| Down / Ctrl-N | (normal focus traversal) | Select the next completion; with no selected row, select the first | Consume the key; do not move completion selection | Consume the key; do not move completion selection |
| Up / Ctrl-P | (normal focus traversal) | Select the previous completion; with no selected row, select the last | Consume the key; do not move completion selection | Consume the key; do not move completion selection |
| Ctrl-D | (no editor binding) | Hide or show the selected type in a `task_type` menu, or the selected history row in a `pomodoro_name`/`pomodoro_start_name` menu, via `bob themes hide`/`unhide`. Typed rows never write; the ghost row stays until the draft changes | Native text-field behavior | Native text-field behavior |
| Escape / Ctrl-[ | Close the panel, retaining a nonempty draft without confirmation | Restore `.` on an empty route list, or `\` on an empty type menu, and keep the panel open; remove [machine leads](sase-recipes.md#choose-a-machine); otherwise close completion | Cancel back to the task list | Cancel back to the Pomodoro list |
| Ctrl-Tab / Ctrl-Shift-Tab | Switch to Bob Refs, retaining the draft and caret | Same switch, closing completion | Same switch; the prompt closes and the draft is retained | Same as Add block ID |
| Control-S | Open the canceled-draft stash picker | Open the canceled-draft stash picker | Consume the key; finish or cancel the prompt first | Consume the key; finish or cancel the prompt first |
| Control-T | Open the [template shelf](saved-templates.md) | Open the shelf and close completion | Consume the key; finish or cancel the prompt first | Consume the key; finish or cancel the prompt first |
| Command-\ | Open today's daily note in Obsidian with the caret on the running Pomodoro, hide the panel, and retain a nonempty draft. See [Going to a task from any app](#going-to-a-task-from-any-app) | Same, and close completion | Consume the key; finish or cancel the prompt first | Consume the key; finish or cancel the prompt first |
| Shift-Command-E | Preload a saved recipe from a bare target or empty `%sase:` tail. Command-E opens Event notes | Same preload, closing completion | Same | Same |
| Shift-Command-C | Open [sync conflicts](idle-agenda.md#sync-conflicts) in Obsidian; keep the draft | Same | Unconsumed | Unconsumed |
| \ | Native typing; Bob applies the eligible backslash aliases described above | Same as in the editor | Native text-field behavior | Native text-field behavior |
| Command-J | Join the focus calendar event in the default browser when the draft is empty and the band shows a join link; with a nonempty draft the key is unconsumed | Unconsumed (completion stays open) | Native text-field behavior | Native text-field behavior |
| Command-M | Open [Meeting notes](meeting-notes.md) | Unconsumed | Native text-field behavior | Native text-field behavior |
| Command-S | Save the current `%t` draft | Save the current `%t` draft | Consume the key; finish or cancel the prompt first | Consume the key; finish or cancel the prompt first |
| Control-C | Stash a nonempty draft, then clear and close. A caret Go To (`@route^id`) draft is discarded instead of stashed, and nothing is retained when stashing is off (capacity 0) | Same as in the editor | Same as in the editor | Same as in the editor |
| Command-1…5 | Focus that similar-tasks row and open its strip; pressing the same key again unfocuses it | Close completion, then focus that row | Consume the key; finish or cancel the prompt first | Consume the key; finish or cancel the prompt first |

### Record cards

Tab accepts a visible field/value or requests the first missing field. At create routes the existing-record list stays visible: Tab behaves as above; Return/click accepts the selected record; Shift-Tab requests the previous field (stopping at the first). Click asks Bob for a field; Edit applies Bob's exact text undoably. Return accepts a selected suggestion, waits for readiness, or focuses the first missing field (`Needs <field>`). Unselected `record_ref` Return submits; Tab still accepts. Escape closes suggestions, then the card.

Slot editor assists keep their keys. Tab/Return accept ordinary completion (`[[`) without capturing. Tab opens a picker reopen chip; Escape dismisses it before the card. `((` uses Task Wikilink, including Add block ID for ID-less tasks; Shift-Tab and existing-record Tab stay unchanged.

### Notebook note rows

In a notebook `@route+` picker, rows select note bullets, not tasks; Return, Tab, and click behave as usual; an ID-less note opens Add block ID (keeping Tab / Shift-Tab cycling). Notebook notes have no status controls.

First-level `#` opens Bob's section menu (Return accepts replacement and continuation; Escape closes; `/` rewrites to `#`).

## Capture picker keys

Return accepts, Escape cancels, Backspace in an empty filter removes the
trigger. Command-X toggles Open/Closed in Go To Tasks, `((`, `~`, and `~~`.
Selected text still cuts. In `((` and relationship pickers, `^` keeps only
this capture's tasks. See [Pickers](pickers.md),
[Relationship pickers](relationship-pickers.md), [Go To Notes](go-to-notes.md).

### Go To Picker

| Key | Action |
| --- | --- |
| Control-F / Control-Shift-F | Switch Tasks ⇄ Notes, keeping the filter; ignore repeats |
| Return / Tab / click / Command-Return / Control-Return | Open the row in Obsidian, hide the panel, keep the draft |
| Any submit key without a selected row; Control-Shift-, Shift-, or Option-Return | Consume; never capture the draft |
| Escape / Ctrl-[ | Clear the filter, then close and restore the caret or selection |
| Backspace on an empty filter | Close, like the second Escape |
| Command-X | Toggle Open ⇄ Closed tasks, or Notes ⇄ Archive; ignore repeats |
| `/` or `\` | Type into the filter |
| Control-C | Stash a nonempty draft, then clear and close |

With older Bob the card asks for an update.

Control-Shift-Return copies task text in capture pickers; Go To consumes
it ([copy behavior](copy-task-text.md)).

### Move choices

Control-Shift-Return confirms/copies from Move, Mail Close, Successor, and Inbox routing ([Copy task text](copy-task-text.md)); Command-Shift-Return is consumed everywhere without copying.

A first-level `- ^^` in a sealed project-note draft opens Move on Return before writes, successor choices, or inbox routing.

| Key | Action |
| --- | --- |
| `^` / `:` | Set Move / Move & link and advance |
| Space | Toggle Leave ↔ Move (linked returns to Leave) |
| Up/Down, Control-P/Control-N | Move highlight without selecting |
| Command-A | Toggle all visible Leave rows |
| Other typing / Backspace | Filter in parent order (off-filter marks stay) |
| Return | Apply marks (hint if none) |
| Shift-Return | Create without moving |
| Control-Return | Apply marks, capture, and open notes |
| Escape | Return to unchanged draft, keeping marks |

Space types into a nonempty filter; `^` and `:` always set state. Named projects needing a link block Return/Shift-Return until a `:` pick is made or the name is cleared. Escape from a following successor card restores Move with its marks ([Move](task-pickers.md#move-card), [Took](took.md)).

## Mail Close card

Guarded closes keep the draft on the card.

| Key | Action |
| --- | --- |
| `Y` | Confirm |
| Command-Return | Open `gmail_url` |
| Return | Hint and stay |
| Escape / `q` / Control-[ | Keep the draft |

## Successor choices

Space marks, Tab marks and advances, Shift-Tab goes back. Command-A preserves
verdicts, Control-X stages Done, Control-Shift-X focuses Cancel reason.
Return confirms, Esc restores, Shift-Return keeps verdicts, double Esc discards.
Control-J pins a jump target. Return lands there after writes (`pull_in.jump`).

In Cancel reason, Control-N/P and Up/Down walk `USED BEFORE`. In
[LINK](wikilink-completion.md#pull-in-reason-link-band), Command-X toggles
Open/Closed per `((` token. Selections, `[[` and NAME keep native Cut.

Requirements: Control-X=Met; Control-Shift-X=Drop (optional reason);
Control-Shift-T=Carry; Space=Carry-and-pull; Tab repeats/advances. Return
defaults Met; Shift-Return keeps Carry without pulling.

## Inbox routing

Up/Down or Control-N/Control-P moves the destination highlight. Return moves
the current task, Control-Return moves it and opens capture notes,
Shift-Return keeps it, unless an [agent](agent-homes.md#inbox) takes it.
Escape steps back: one task, then the successor card or draft. Control-T and
Command-\ stay consumed. See [Capture previews](capture-previews.md).

## File under

Return opens this card for a queued reference without a parent, and for
[agent tasks](agent-homes.md#keys).
The filter never edits the draft. Return files the current URL and captures;
Shift-Return files every remaining URL; Control-Return files and opens;
Control-Shift-Return files and copies. Up/Down or Control-N/P move the
highlight. Escape, `q` outside the filter, and Ctrl+[ dismiss; Return reopens.

## Similar tasks keys

While a similar-tasks row is focused, the strip owns its keys; any other
key unfocuses first, then passes through unchanged (including `⌘Z` and `⌘↩`).
The footer names the default so Return stays meaningful.

| Key while a row is focused | Action |
| --- | --- |
| `⌘1`…`⌘5` | Focus that row; the same key again unfocuses it |
| Left / Right | Choose the previous or next action in the strip |
| Up / Down | Move between rows (`↓` on the last visible row reveals the next hidden match) |
| Return | Apply the chosen action |
| `~` `+` `&` `*` `/` | Apply that action directly |
| `⌫` | Discard mine, when Bob offers it |
| Escape / Ctrl-[ | Unfocus and return to typing |

## Relation card keys

Search text stays separate from the highlighted label. Filtering is local.

| Key | Action |
| --- | --- |
| Ctrl-N / Down | Select the next visible label; from the last label, return to the field |
| Ctrl-P / Up | Select the previous visible label; from the first label, return to the field |
| Tab | Insert the selected label, or the first visible match when none is selected |
| Shift-Tab | Consume the key |
| Return | Insert the selected label; otherwise insert the authored label Bob validated. With an empty field, insert a plain link and drop the pipe |
| Ctrl-D | Hide what Return would insert (the row stays as a ghost; Ctrl-D on the ghost undoes). With no selection, toggle one-off. Key auto-repeat is ignored |
| `\|` | Turn one-off on; the pipe never enters the field |
| Backspace on an empty field | Turn one-off off |
| Ctrl-H | Show or hide the Hidden section; the query and selection are kept |
| Ctrl-R | Rename the selected label (or the typed label when it names an existing one) everywhere |
| `~` / `=` | Flip direction in choose mode, re-asking Bob and keeping query and selection; repeat is consumed |
| Fast `==` | Undo a `=` flip into `=` (350 ms) |
| Click a row | Accept it; the eye icon on a hovered or selected row hides or unhides it |
| Click ◌ N hidden | Toggle the Hidden section |
| Escape / Ctrl-[ | Leave rename first; else restore the picker and its draft after Control-Return (flipped if the card flipped), or keep the token from `\|` |

With one-off on, Return inserts the `||` form and capturing hides the label
everywhere. A visible label warns in amber; a hidden one notes it stays hidden.
Ghost rows read `hidden everywhere · ⌃D undo` or `visible again · ⌃D undo`.
Accepting a hidden label inserts `|` with a `(stays hidden)` footer. An older Bob shows no Hidden pill, and `||` is never
downgraded to `|`.

Ctrl-R opens rename with the old name prefilled and a live dry run (`N links in M notes · mirrors · 1 commit`). Return renames everywhere in one commit; Escape keeps query and selection. Merging asks twice (`↩ again to merge`). Renaming selects the new label and updates the draft's relations. Older Bob shows `Update bob to rename relation labels`.

Return on a new label asks
[what it means](relationship-pickers.md#what-a-label-means): Return saves,
Tab takes Bob's suggestion, Ctrl-D links once, Escape goes back.

## Focus

Every capture action, including the footer buttons and Open chip, works without a
pointer. Opening a prompt focuses its field; a keystroke with no focused holder
reclaims it.

## Canceled-draft stash keys

| Key while stash is open | Behavior |
| --- | --- |
| 1...9, 0, A...C, -, E...Z | Restore that row immediately |
| Shift-D | Delete all retained canceled drafts |
| Return | Restore the selected row |
| Down / Ctrl-N | Select the next row, wrapping at the end |
| Up / Ctrl-P | Select the previous row, wrapping at the top |
| Escape / Ctrl-[ | Close only the stash picker |
| Control-S | Close the stash picker |
| Control-T | Switch to the template shelf |
| Command-\ | Consume the key; finish or cancel the stash first |

The 36-entry limit gives each row its own key and keeps `D` for Delete All.

## Saved-template shelf keys

| Key while the shelf is open | Behavior |
| --- | --- |
| A named template's letter | Use [that template](saved-templates.md#named-templates) |
| `1–9 0 A–C - E–Z` | Use that recent template |
| Return | Use the selected template |
| Down / Ctrl-N, Up / Ctrl-P | Move the selection, wrapping at either end |
| Backspace twice | Arm, then delete the selected recent template |
| Control-S | Close the shelf and open the stash |
| Control-T | Close the shelf |
| Command-\ | Consume the key; finish or cancel the shelf first |
| Escape / Ctrl-[ | Disarm deletion, or close the shelf |

In the editor, Control-T replaces AppKit's transpose-characters shortcut. Pickers,
prompts, and successor choices consume it.

## Snippet picker keys

Ctrl-G, S and **Edit → Insert Snippet…** open a searchable card: exact trigger,
then prefix, then body or description. Return, Tab, or click inserts at the saved caret.
Down / Ctrl-N / Ctrl-J and Up / Ctrl-P / Ctrl-K move the row. Command-N, or Return when
nothing matches, opens the [New snippet card](new-snippets.md#keys). Escape / Ctrl-[ close
the picker and keep an active session. Control-C stashes. Control-S, Control-T, Command-\,
and Shift-Tab do nothing.

## Opening today's Pomodoro (Command-\)

From another app, `Command-\` opens or focuses Capture; inside Capture it opens today's Pomodoro. With **Also open Capture with Command-\\** off, `Command-\` acts only inside the panel (Control-backslash is unbound). Each press runs fresh `bob capture-pomodoros --format json --all` on the pomodoros lane (never the idle-agenda cache or daily note):

1. Missing/empty/relative `day_file`: status `bob sent no daily-note path — update bob` (panel stays open).
2. Entry with `is_current`: its line and valid `ref`.
3. Else first `open` entry.
4. Else last `completed` entry.
5. Else line 1, no `ref`.

Dispatches `obsidian://bob-goto-task` (`path`, `line`, optional `ref`), hiding the panel on success and retaining a nonempty draft. Failures report `Couldn't open Obsidian` (panel stays), `Couldn't read today's Pomodoros`, `Wait for the capture to finish`, or `Bob is not resolved`. Second presses in flight or late results after hide are ignored; overlays, pickers, and prompts consume `Command-\`.

## Going to a task from any app (Command-\ then Control-Shift-F) {#going-to-a-task-from-any-app}

`Command-\` then `Control-Shift-F` searches tasks from any app over any retained draft. `Control-F` works when none is retained, and switches to notes in the card. Double-tapping `/` or `\` types one literal key (`\\#fix` → `\#fix`).

## Editing the draft

On lines with text, Ctrl-J starts a `- ` row at the line's even ASCII-space indent.
With no selection on an empty or whitespace-only line, it inserts a plain newline. In
a populated `- ` row, a caret at or before the first body character turns the prefix
into a line terminator; later carets start a new row. Marker-only lines become blank
separators. At a close-line end, a fresh parse may move one inline Work Log entry
onto its own bullet (`x=build3 2 athena agent` → `x=build3` / `- 2 athena agent` /
`- `); a stale parse inserts as usual.

The editor turns off macOS autocorrect, text replacements, and smart dashes but keeps
smart quotes. Tab expands a prose-safe snippet (`wait--` → `wait—`; `demo`); bare
`--` / `--3` stay ASCII (`pomodoro_shift`). Press Return for a one-unit-earlier pomodoro
shift. After expansion, Tab/Shift-Tab walk numbered fields (Shift-Tab consumes at
field 1 without outdenting); otherwise they indent or outdent continuation bullets
by two spaces, at most two deeper than the previous row; odd indentation, tabs, and
other rows stay unchanged. One Command-Z undoes a snippet insertion. A `⇥ 1/N`
capsule shows while numbered fields remain. Escape keeps the session. Ctrl-G arms a
leader; its footer reads `⌃G · U toggle line case · S insert snippet · T new snippet ·
esc cancel`. U toggles physical-line case (lowercase if already uppercase), ignoring
capture syntax (`x1` becomes `X1`). S and T open their cards. Escape, Ctrl-[, or
Ctrl-G cancels; other keys beep. Holding Control-G stays armed; click or hide drops
it.

Ctrl-Shift-J/K move one physical line down/up, preserving column; after a clamp,
the next press restores it on the first long-enough line. They stop at the last/first
line; Ctrl-A/E loop. Exact Ctrl-K remains AppKit's delete-to-end-of-paragraph binding.

Word motions stop on empty lines, not whitespace-only ones. A selection first collapses to
its end (forward) or start (backward); text, undo history, and IME composition stay
untouched. In the editor, Ctrl-H moves instead of deleting; Backspace and Ctrl-U still
delete. Prompts and pickers keep Ctrl-H for the relation card's Hidden-section toggle.

Command-V pastes plain text only, avoiding slow synchronous WebKit HTML/RTF imports. At
an empty `- `, `* `, or `+ ` row, a clipboard Markdown list with a body keeps that row's
marker, consumes the clipboard's first marker, and aligns later lines to the row's
even-space indent. Other clipboard shapes, positions, and unsupported indentation paste
normally.

```text
Plan rollout
-
```

Pasting `- Confirm owner\n- Attach checklist` yields:

```text
Plan rollout
- Confirm owner
- Attach checklist
```
