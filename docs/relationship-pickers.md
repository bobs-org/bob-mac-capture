---
title: "Mac Capture relationship pickers"
description: "Dependency, Blocks, Complete, and Relation pickers in Bob Mac Capture."
---

Relationship pickers consume `bob`'s additive contract and never parse quoted note components themselves: `bob` sends the decoded query, the owner, exact paths, groups, hidden and already-added flags, disabled reasons, and the backend-formatted replacement, which is empty for ID-less and guarded rows. The shared card lifecycle is in [Pickers](pickers.md); rendered rows are in [Capture previews](capture-previews.md).

## Dependency Picker

Typing `&` at the start of an item or after whitespace opens the Dependency
Picker (`task_dependency` context), the same card with scope `&` and caption
Depends On. It consumes Bob's additive contract and never parses quoted note
components itself: Bob sends the decoded `query`, the lexical `owner`
(`new_task` / `existing_task`), the exact `note_path` (extension included, case
and Unicode preserved), the display `locator`, the `group`, `hidden`,
`already_dependency`, `plain_link`, and `disabled_reason` per row, plus a Bob-authored
`replacement` (`&note:id`, quoted when the locator needs it) that is empty for
ID-less and guarded rows. A row tied by a plain link of the pair shows
**Linked · & replaces the link** and its summary reads **Replaces the plain
link · …** ahead of the existing copy; accepting it absorbs the plain link in
the same capture.

The header names the owner and direction: **⛓ Exercise depends on…** with
`body.md ^excercise · In Progress` beneath, or **⛓ “Buy Groceries!” depends
on…** for a new-task owner (empty new-task text is **New task depends on…**).
An older Bob that omits owner text falls back to `@body+excercise`. For an
ownerless leading `&`, the title stays Choose a prerequisite and the subtitle
is "Then type the task, or + for an existing one" — choosing first stays
allowed. No word appears twice in the header. With an empty filter rows group
in Bob's order: [In this capture](#in-this-capture) when the draft has other
tasks, **This note** (`in_this_note`), then In Progress, Next, and one section
per note (`note_path`); `#hide` rows render subdued and sort last within their
section. A non-empty filter replaces the groups with one ranked
flat list. It searches the title, the [agent](pickers.md#find-by-agent), the note, the
block ID, and the section, as the relation and Complete filters do. Already-added rows show Already added and accepting one changes
nothing; guarded rows carry Bob's explanation and neither insert nor open the
ID flow. The Dependency picker stays open-only: it never offers the closed
scope and never merges history on a zero-match miss. Only an older Bob without
`--open-first` still lists closed tasks here, in a last **Closed history**
section where selecting never blocks.

When `capture-parse` reports `dependency_target` with no open picker (a
complete `&foo:bar` and no owner yet), the app skips the doomed live dry run
and shows a calm secondary hint instead of a red preview error: **⛓ What
depends on “Buy shoes”? Type a new task, or + for an existing one.** Names
come from `&`/`*` rows the user accepted; a token typed by hand falls back to
`foo:bar`. The other shapes are **🧱 What blocks “Do cleanup tasks”? Type a
new task, or + for an existing one** and **Type the task between “Buy shoes”
and “Do cleanup tasks”, or + for an existing one**.

Return (or Tab) replaces only Bob's range with the replacement and returns to
the editor; at a terminal token one separating space is left for typing another
`&`. Command-Return inserts then captures only when the dependent is complete;
Control-Return also opens the reported notes when the dependent is complete;
with no dependent yet it keeps the draft open ("Add task text or @note+id,
then capture"). Shift-Return has no start-session behavior on this source.
Escape restores the draft/caret and shows the Choose dependency chip; Backspace
on an empty filter removes the `&` token. Auto-opening follows the
[Relation Picker](#relation-picker) rule: only an edit that writes `&` (or the
`.` alias) opens it.

After body text plus space/tab, `.` aliases `@` where Bob opens route
completion unless the item is already routed; once routed, `.` aliases `&`
first and falls back to `@` only where `&` cannot open
(`Buy milk @foo:bar .` → `Buy milk @foo:bar &`; `Buy milk .` stays `@`).
An item-start `.` gives `@` and opens route completion. Fast `..` (350 ms)
types one `.`; Space/Escape/Ctrl+[ restores it on the empty list.

Rows without an ID show `locator:` plus a dim suggestion; accepting one opens
the Add block ID prompt ("Add ID and use task — edits that note now") in
dependency mode, calling `bob capture-task-id --note-path` with the exact path
(passing `--allow-closed` for any Done/Cancelled row, which never
reopens it) and splicing Bob's `dependency_replacement` verbatim. Escape
returns to the picker with the filter intact; assignment failure inserts
nothing. The prompt buttons read Add ID & Use / Add ID & Capture.

Dependency Picker keys: Return/Tab Insert, Command-Return Insert & Capture,
Control-Return Insert, Capture & Open when the dependent is complete.

## In this capture

In a draft with several tasks, the `&`, `*`, `~`, `~~`, and `((` pickers open
with **In this capture**, above **This note**. It lists the draft's other tasks: the
previous task first, then earlier tasks nearest first, then later ones. A badge
reads `↑ above` or `↓ below`, and the locator reads `2 · bob`: the item number
and its note.

| Type | Result |
| --- | --- |
| `&` then Return, or `.` then Return | `&-`, the previous task. Once the item has a route, `.` types `&` |
| `^` in the filter | Only this capture's tasks; `^des` narrows them |
| `-` in the filter | The previous task first, ahead of hyphenated names |

A task that has an ID inserts `&^id`. A task without one needs two edits, so the
footer shows Bob's summary before Return: `↩ Inserts &^design and names item 1
^design`. Return writes both lines, and one Command-Z reverts both. If the draft
changed after Bob answered, the picker closes and edits nothing.

A row that cannot be used stays visible with Bob's reason, such as `would create
a dependency cycle`. In a relation picker these rows belong to the open scope;
Closed lists vault history only.

In the editor, the `-` or `^id` after the sigil sits on a soft capsule in the
sigil's color. Rest the caret on `&^id` to underline the `^id` it names, or on
that `^id` to underline every reference to it. Preview rows add a
[this capture pill](capture-previews.md#relationship-rows).

The `((` picker inserts a plain `[[note#^id]]` link instead of a sigil, so it has
no `-` form. See
[Tasks in this capture](wikilink-completion.md#tasks-in-this-capture).

These rows need `bob` grammar 53, and a newer `bob` for `((`. With an older `bob`, or in a draft with
accented letters such as `é`, the pickers list vault tasks only: macOS changes
those letters' bytes on the way to `bob`, so its edits would miss their place.

## Blocks Picker

Typing `*` in Bob's valid blocked-task position opens the shared dependency
picker in the Blocks direction (`blocked_task` context): scope `*`, caption
Blocks, and the header **🧱 Exercise blocks…** with the owner location line,
**🧱 “Buy Groceries!” blocks…** for a new-task owner, or **Choose a task to
block** when there is no owner yet. Bob supplies the query, owner, candidates,
`already_blocked`, `plain_link`, disabled reasons, and backend-formatted `*note:id`
replacements. The action line reads
`↩ inserts *job:cleanup · space adds another *`; rows already on the owner's
Depends-On line say **Already blocked**. A row tied by a plain link of the
pair shows **Linked · \* replaces the link** with the same **Replaces the
plain link · …** summary prefix as the Dependency picker. Disabled
explanations appear verbatim from Bob.

After text/marker plus space/tab, `;` aliases `*` only where Bob opens Blocks
and no earlier `:` alias applies (`Buy milk ;` → `Buy milk *`). Fast `;;`
(350 ms) types one `;`; Space/Escape restores it on the empty picker. Like
`&`, the Blocks picker stays open-only: it never offers the closed scope and
never merges history on a zero-match miss. Auto-opening follows the
[Relation Picker](#relation-picker) rule: only an edit that writes `*` (or the
`;` alias) opens it.

The partial `X *` need shows **Pick a task to block — press Tab to browse**.
Return or Tab inserts Bob's replacement, Command-Return inserts then captures
when the owner is complete, Control-Return also opens the reported notes, and Backspace on an empty filter removes the `*`
token. A line-initial `*` stays a Markdown bullet placeholder. ID-less rows use
`capture-task-id --note-path` and splice `blocked_task_replacement`; older Bob
shows **This Bob is too old for blocked-task picks. Update Bob first.**

Blocks Picker keys: Return/Tab Insert, Command-Return Insert & Capture,
Control-Return Insert, Capture & Open when the owner is complete.

## Relation Picker

Typing `~` in Bob's valid relation position opens the Links To picker
(`relation_to` context): scope `~`, caption Links To, and the header
**🪢 “Owner” links to…** (or **🪢 Choose a task to link to…** when there is
no owner yet). The subtitle is **any task · ~ or = flips direction**.
Typing `~` anywhere in the filter live-flips Links To ↔ Linked From in place:
to Linked From (`relation_from`) it shows scope `~~`, caption Linked From,
and the header **🪢 Choose a task that will link to “Owner”**. The filter
keeps its text and the typed `~` never enters it; repeats are ignored.
Typing `=` anywhere in the filter flips exactly like `~`, keeping the filter.
Flipping direction never suppresses auto-open. Backspace on an empty `~~`
filter flips back by removing one `~`; Backspace on empty-filter `~` removes
the token.

The picker auto-opens only when an edit writes the `~` / `~~` sigil (or an
alias opens or flips it), so bursts and pastes count unless the token is
already an exact open candidate. Backspace, Delete, and typing inside an
existing link never open it; leaving the caret at or before the sigil shows
nothing, and other non-opening edits and caret moves show the reopen chip.

Every fresh `~` / `~~` picker opens on open tasks. Command-X toggles to the
closed scope (newest close first) and back; it fires only with a collapsed
caret, so a highlighted filter selection still cuts, and repeats are ignored.
The toggle keeps the filter and the caret and selects the first row; a `~` / `=`
direction flip, the relation-label card, and the Add block ID prompt keep the
scope, and a reopen chip keeps its session's scope while a new token starts
open. When no open task matches, the picker
[counts closed matches](task-pickers.md#finding-a-closed-task) in the background.
Choose **⌘X Show Closed · 2 matches** to see them without leaving the filter.
In Links To, a Closed miss offers **⌘X Show Open**.
Linked From Closed offers editable closed tasks in living notes only, matching
`bob`'s `~~ -C` pool. Its miss reads `No editable closed tasks match “q”`, then
`Archived tasks are read-only — ~ flips to Links To`; closed rows wear
`Done Dec 14` / `Cancelled Nov 30` capsules, or quiet `Archived` on `done/` rows. An older
`bob` without `-C` support keeps the open rows with **Update bob to show
closed tasks**. Every Bob picker follows the same
[Task picker scope](https://bobs-org.github.io/capture/#task-picker-scope).

Typing `=` after a space or tab aliases `~` only where Bob opens Links To.
While that alias-opened picker still has an empty filter, Space restores `= `
and Escape restores `=`; other keys enter the filter normally. Undo after a
restore returns to the post-key `~` draft. A `-` after a space stays literal;
the separate past-segment forms `x=2-` and `x=build1.` still become `x=2~`
and `x=build1~`.

A fast second `=` (350 ms key-to-key) anywhere `=` acted as `~` undoes that
gesture and types one literal `=`: on an alias-opened Links To it gives `D =`
with the picker dismissed; after a `~=` / `~~=` flip it restores `~=` / `~~=`;
after a token flip it restores the trigger byte (Bob reports `~foo:bar=` as
an invalid relation, as expected); in the picker it restores the direction
and inserts `=` into the filter; in the label card it undoes the flip and
types `=` into the label field. While the opener record is live the action
line reads `↩ link · ⌃↩ link with a relation · == types = · ~ flips`. If the
second key lands before Bob answers the first, the app re-asks Bob about the
first draft: `==` collapses to one `=` and `=~` becomes `~~` (the reliable
Linked From spelling at any speed); any other answer leaves the typed text.
A slow second `=` flips again. `===` gives `==`. `~` never inserts text.

Typing `=` right after bare `~` or `~~` flips direction before the picker
appears: `Fix it ~=` opens Linked From, while `Fix it ~~=` opens Links To
(`Fix it ~`). At the end of a complete relation token, a glued `~` or `=` flips
the token in place without opening a picker. After `|label`, `~` flips and `=`
stays label text. Bob's current parse spans gate which editor keys are sent for
these rewrites.

Bob supplies `already_linked`, `existing_label`, `dependency_tie`
(`prerequisite` when the owner waits on the row, `dependent` when the row
waits on the owner), the deprecated `also_prerequisite` alias, disabled
reasons, and backend-formatted `~note:id` / `~~note:id` replacements.
Already-linked rows show **Already linked · follow-up of** when Bob sends
an existing label; the label keeps precedence over a tie, which the summary
then names (`· tied as a prerequisite` / `· tied as a dependent`). A row tied
as a prerequisite shows **Prerequisite · ~ needs a label**, a row tied as a
dependent shows **Waits on this · ~ needs a label**, and either summary reads
**Already tied by a dependency · a plain ~ adds nothing; add a `|label` to
relate them**. Archived rows (locator `done/` or `/archive`) show
**Archived**. Disabled explanations appear
verbatim from Bob (`its LINKS line is malformed`, `read-only note`, `archived
tasks can't get an id`).

The action line reads `↩ link · ⌃↩ link with a relation · ~ or = flips direction`
(while an `=` opener record is live, `↩ link · ⌃↩ link with a relation · == types = · ~ flips`).
Control-Return inserts the token and opens the relation card. Typing `|` after a
relation token also opens the card; Bob removes any spaces or tabs before the
pipe through the rewrite lane, and Undo restores the typed ` |`. The card keeps
its query field separate from the highlighted label and filters the catalog
fetched when it opens. In choose mode, `~` or `=` flips Links To ↔ Linked From:
the card edits the token, keeps the query and selection, and re-asks Bob so
Return never commits the other direction. A fast second `=` (350 ms) undoes
that flip and types one `=` into the label. Rename mode keeps `~` and `=` as
text. Ctrl-N/P and Down/Up move the highlight, wrapping through the field. Tab
inserts the selected label, or the top match when nothing is selected. Return
inserts the selected label, or uses Bob's fresh typed-label replacement; with
an empty field it removes the pipe and leaves the bare relation token.
Shift-Tab is consumed. Escape from a Control-Return card restores the picker's
draft and rebuilds the picker, in the new direction after a flip. Escape from
the `|` flow keeps the (possibly flipped) token and restores the caret.
Command-Return
inserts then captures when the owner is complete;
Control-Return also opens the reported notes. The `~` / `~~` sigil uses a mint
knot accent, distinct from the grey Pomodoro-drop `~`. Relation labels render
muted italic; the `|` separator is muted. When Bob's `relations.cancel_labels`
lists a row, the card shows a `circle.slash` `cancels` capsule. Selecting or
typing that label dims the live-sentence source as `⊘ {S} — {label} → {T}`
and puts Bob's `relation_cancel.message` in the slot the `||` warning uses
(⊘ tint when the verdict is `cancels`, muted for `Already Cancelled · link
only` / `Stays Done · link only`). Inverse labels show Bob's muted `hint`.
Refused cancel rows stay dimmed with the `cancels` capsule; hovering shows
Bob's full `disabled_reason`. Highlighting or typing one puts Bob's
`relation_cancel.message` in the slot, muted. The footer drops `↩`, while
the label can still be hidden; its badge keeps the link count. Return shows
Bob's refusal reason as the error. VoiceOver names the source as
`Cancels Sell stocks!`. When Bob's `relations.complete_labels` lists a row,
the card shows a `checkmark.circle` `completes` capsule instead. Selecting or
typing that label dims the live-sentence source as `✓ {S} — {label} → {T}`
and puts Bob's `relation_complete.message` in the slot (✓ tint when the
verdict is `completes`, muted for `Already Done · link only` /
`Stays Cancelled · link only`). Inverse labels show Bob's muted `hint`, and
refused complete rows behave exactly like refused cancel rows. VoiceOver
names the source as `Completes Ship retry policy`. When both close effects
report a slot, the complete slot shows. Older Bob omits the fields and the
card stays as it is.

The grey **✓ completes later** badge means the source stays open when you
add the link. Select or type the label to see which task would finish it.
Bob also tells you if that task has been replaced or is already closed.
The source keeps its normal brightness.

The partial `X ~` need shows **Pick a task to link — press Tab to browse**.
A `|label` field shows **Type a relation label, or pick a suggestion**.
Owner-mode `+` copy uses `picker.relationship.relations[]`
(**🪢 Which task links to “Target”?**).

ID-less rows use `capture-task-id --note-path` and splice
`relation_to_replacement` / `relation_from_replacement`; older Bob shows
**This Bob is too old for ~ links. Update Bob first.** Done/Cancelled
rows pass `--allow-closed` so the ID lands without reopening them. The prompt
buttons read Add ID & Use / Add ID & Capture.

Relation Picker keys: Return/Tab Link, Control-Return Link with a relation
(opens the relation card), tilde or equals Flip direction, Command-X toggle
the closed scope (collapsed caret only), Command-Return Insert & Capture.
Return then Control-Return in the editor still captures and opens.

Relation card keys: Ctrl-N/Down next, Ctrl-P/Up previous, Tab accept, Return
accept selected or typed label, `~` or `=` flip direction (re-asks Bob, keeps
query and selection), fast `==` types a literal `=`, Ctrl-D hide what Return
would insert (or toggle one-off), typed `|` one-off on, Ctrl-H Hidden section,
Ctrl-R rename the label everywhere with a live dry-run preview and merge
confirm, Escape back (leaving rename mode first; Control-Return cards restore
the picker, including after a flip). The card
opens in one-off mode on a `||` token. Hidden labels live in the Hidden section
and stay insertable; a hide or unhide keeps its row as a ghost with ⌃D undo
until the query changes, and a failed write restores the row with Bob's message.
After a rename the card selects the new label and rewrites matching relations
in the open draft.
Return on a new label opens the [naming question](#what-a-label-means).
See [Keyboard](keyboard.md#relation-card-keys)
for the complete key table.

### What a label means

Each row's second line says what its label means, in one sentence saved in
Bob's vocabulary: `duplicate of` reads *The same work written down twice; the
other task is the one to keep.* **No description yet** marks a label in use that
has none. A row that cannot be picked shows its reason there, and one just
hidden shows its undo. Five rows fit, and the list gives up height before a
short panel clips the card. Hover a row, an `Already linked · label` badge, or a
preview row to read the whole sentence; VoiceOver speaks it last. Rename mode
says what happens to the sentence.

Return on a new label asks **What does it mean when one task “builds on”
another?** Write one short sentence, then:

| Key | Action |
| --- | --- |
| Return | Save the sentence and link. An empty field says what to do |
| Tab | Use the label under **Did you mean “follow-up of”?** instead |
| Ctrl-D | Link with the label once: the `\|\|` form, hidden and never described |
| Escape / Ctrl-[ | Back to the label list with the query kept |
| `~` / `=` / `\|` | Type the character |
| Shift-Tab, Up, Down, Ctrl-R | Nothing |

Holding a key down never answers the question.

The counter turns amber past 100 characters. Past 140, Return waits for a
shorter sentence. If Bob refuses the sentence, its reason shows and the text
stays. When the offered label says the same thing from the other task, Tab
turns the link around and returns to the list, so the flipped sentence is on
screen before Return inserts it. Labels already in use, and one-off labels, are
never asked about.

A new label typed straight into a draft gets the same question. The preview says
**“builds on” is a new label with no description** with a **Describe it…**
button, and capturing asks first. Saving refreshes the preview and leaves the
draft alone. After Escape, capturing again sends the draft as it is, and Bob
decides whether to take it.

Bob decides when to ask (`needs_description`) and what to suggest
(`did_you_mean`). The app saves with `bob relations describe`, and a save
finishes even if the panel closes. An older Bob sends no meanings: rows stay one
line and nothing is asked. A Bob that cannot save sentences gets **Update bob to
describe relation labels**.

## Complete Picker

Typing `!` at the start of an item opens the Complete picker
(`task_complete` context), the same card with scope `!` and caption
Complete. When `capture-parse` reports `task_complete` in `needs`, the app
skips the doomed live dry run and shows "Pick a task to complete — press Tab
to browse".

Bob lists every open task (Ready, Blocked, Next, In Progress) vault-wide,
today first. With an empty filter rows group in Bob's order: one section per
today Pomodoro (the running entry with the pink NOW pill, completed entries
recent-first with 🍅, their time range, and a Done capsule, queued entries
with UP NEXT), then "In today's note", In Progress, Next, and one section
per note (`note_path` with a `doc` icon). While filtering, two ranked
sections appear with their headers: Today then All open tasks. A task whose
[agent you name](pickers.md#find-by-agent) goes above both, under **Agent
match**, and is not repeated below. Rows show the
status glyph (Blocked is `pause.circle`), text, and locator (note in accent,
`:` , ID in indigo), a `🍅 N` capsule when the task was in two or more
Pomodoros today, and a schedule capsule when present. Disabled rows stay
visible with their reason badge and no insertion; recurring rows sort last.
The detail strip renders Bob's action line for the selected row
(`Inserts !sase:fix-flaky — completes it [*] → [x]`, with a Blocked variant
and the disabled reason).

Return (or Tab) inserts Bob's `!note:block-id`; Shift-Return inserts, appends
a blank line plus `!`, and the fresh picker opens with the just-picked task
marked "Already in this draft" for bulk completions; Command-Return inserts,
then captures; Control-Return inserts, captures, and opens Bob's reported notes.
With an empty filter, Bob's continuation keys `!` and `[`
close the picker and type the key, so `!!` falls back to prose and `![`
hands off to embed completion. Escape and Backspace behave as in `:`.

ID-less rows open the Add block ID prompt via `capture-task-id --note-path`
and splice Bob's `complete_replacement` verbatim; Swift never builds the
token. The prompt previews `!<locator>:<id>` from Bob's candidate locator,
never the file name. The buttons read Add ID & Insert and Add ID & Complete.

Complete Picker keys: Return/Tab Insert, Command-Return Insert & Capture,
Control-Return Insert, Capture & Open.

Preview rows, notifications, and the successor choice card are in [Capture previews](capture-previews.md).
