---
title: "Go To Notes in Mac Capture"
description: "Browse and open notes from Bob Mac Capture without touching the draft."
---

## Open the Notes picker

Press Control-Shift-F to open Go To · Tasks over the draft, then Control-F for
Go To · Notes. In an empty draft Control-F opens it too; over any other draft
Control-F moves the caret. In the card, each further press of either key switches
scope and keeps the filter text, the card height, and each scope's Closed or
Archive setting. Holding the keys does nothing extra, and an input method that is
composing keeps both chords. `/` and `\` are ordinary filter text. Command-D leaves
for [Duplicate](duplicate-task.md) with the same filter.

The card floats over whatever you were typing. It never edits, sends, or
submits the draft. A `bob` without `capture-complete --goto` shows **Update bob
to search notes**.

## Browse and open a note

The Notes scope (`note_goto`) shows Bob's read-only vault catalog. Its empty
filter groups Today, Inbox, Areas, Projects, Notebooks, and Albums; type a query
to search Bob's title, alias, and path keys. Obsidian Base (`.base`) rows stay
available as View rows and open through the same read-only Obsidian route.

Return, Tab, click, Command-Return, and Control-Return open a note through
`obsidian://bob-open-notes` without line or caret movement. After dispatch
succeeds the panel hides and keeps the draft; a failure keeps the picker open.
Every other Return chord, and any of them without a selected row, is consumed:
no `capture` request is made.

Escape clears a search first, then closes the card and restores the caret or
selection. Backspace on an empty filter closes it too. There is no reopen chip.
Command-X toggles Notes ⇄ Archive. Control-C stashes the draft behind the card,
as in the editor.

The card stays mounted across the switch: the scope capsule morphs, rows
cross-fade in about 120 ms with an ease-out curve (instant under Reduce
Motion), and the panel height never changes. A scope paints its warm in-memory
rows immediately while one `--goto` fetch revalidates them, and replaces them
only on change, keeping the live row. The Notes snapshot fills in the background
when Go To opens, on panel show (stale-while-revalidate), and on debounced
visible-note vault events; it is never persisted or logged. Until rows exist, a
quiet "Loading notes…" placeholder shows — never a spinner. A failed fetch shows
"Couldn't load notes", distinct from an empty search. Scope changes announce
("Go To Notes, 184 notes"), and filter result counts announce as usual.

## Archive notes

Command-X on Notes fetches Bob's archive catalog (`capture-complete --goto notes
--archived-notes`) and retitles the card **Go To · Archive**. The grouped view
maps Bob's `done` group to **Done Archives**; `archive` and `satellite` rows
use archive-box and calendar glyphs. Recent never appears in Archive, and
opening an archived note does not record a Recent event. Toggle back renders
the warm living snapshot immediately when it exists. Archive survives switching
to Tasks and back, and ends when the card closes. Older Bob stays in Notes and
announces **Update bob to show archived notes**.

## Recent notes

The empty Notes view shows up to eight recently opened notes in a Recent
section after Today. Recent is app-local history, never written to the vault,
and a search filters it away until the filter clears. Clear it in Settings
under Go To Notes. Archive opens never contribute to this history.
