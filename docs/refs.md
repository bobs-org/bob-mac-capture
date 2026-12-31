---
title: "Bob Refs"
description: "Bob Refs library panel: snapshot, Today, scan, sorting, NEW, ranking, cards, opening, and Tabs."
---

Bob Refs is a thin client of `bob`: it filters, ranks, sections, and presents what `bob` returns, never parses frontmatter or note bodies, and never writes the vault itself. Keyboard rows also appear in [Keyboard](keyboard.md). The inspector column is in [Bob Refs inspector](refs-inspector.md). Disk, memory, and Accessibility rules are in [Permissions](permissions.md). Scan, load, and tab-close recovery are in [Recover Bob Refs](https://bobs-org.github.io/guides/recover-bob-refs/).

## Bob Refs

[![Bob Refs browse panel with reading-state sections and the selected reference's inspector](images/refs-browse.png#only-light)](images/refs-browse.png)
[![Bob Refs browse panel with reading-state sections and the selected reference's inspector](images/refs-browse-dark.png#only-dark)](images/refs-browse-dark.png)

Synthetic CI render. Open the image for full-size text.

Bob Refs is a quick-open panel for the reference library: one keystroke shows
every PDF-backed reference note with kind and reading state.
Return opens the original PDF in Highlights and changes nothing in the vault —
opening never mutates reading state, task lanes, or review state.
Bob Refs ⌘S runs `bob ref scan -a -w` and presents its JSON report.
In Highlights, ⌘S scans the saved library PDF instead (see [Scan after saving
in Highlights](#scan-after-saving-in-highlights)). The 15-minute cron runs
without `-a`. An older `bob` that rejects `-a` is retried without it.

### Data

- Snapshot: `bob ref list -R all -A -f json` (schema version 1), plus `-g`
  when some row still lacks an `added` date, or has a git date but no git
  instant yet. Every optional field decodes
  with `decodeIfPresent`, so an older `bob` still works: no `blocked`
  reads as not blocked, a row without `task` joins Today on the note
  path, and unknown fields are ignored. Any other schema version is
  rejected as a refresh failure.
  `added_at` is the most precise instant `bob` knows on the row's `added`
  day (RFC 3339, for example `2026-10-17T09:12:44-04:00`) and is `null`
  when `bob` knows only the day; older or malformed values decode as nil
  without failing the row.
  Each row's `task` object (`path`, `block_id`, `link`, `mark`,
  `archived`; `block_id` `ref` on frozen v1 trackers) names the
  reference's single ordinary reading task: where it lives is the
  reference's parent, and a `done/` path reads as archived.
  `agent`/`agent_url` are optional attribution (lossy: a bad URL
  drops the URL, never the row); older `bob` omits both.
  `parent_chain` drives the [scope filter](#scope-filter-card); with it
  on no row, ⌘P shows "Scope filter needs a newer bob".
- Today: `bob plan -f json` (schema version 2 or 3). Today entries join on
  `(task.path, task.block_id)`, so two references whose tasks share one
  parent note no longer both light up when only one is linked; rows
  without a task fall back to the note-path join.
- [Daily](#daily): `daily_refs` in the same reply, joined on the note path in
  `bob`'s order. A missing field means an older `bob`; `[]` means no PDFs.
- Scan: `bob ref scan -a -w -f json` (schema version 1) names every created
  and updated note, the intake moves, held PDFs, and per-PDF failures or a
  coded hard failure. Additive fields (`generated_at`, `summary.held`,
  `held[]`, `notes[].marker_write`, `scope`) decode as empty on an older
  `bob`; other versions are rejected as failures. After a mutating scan,
  `bob` rewrites `<state>/bob-cli/ref/last-scan.json` (`XDG_STATE_HOME`,
  else `~/.local/state`) and posts the Darwin notification
  `org.bobs.bob.ref.scan-finished`. No-work and prelock failures leave
  the receipt alone; recovery-only keeps output distinct. Bob Refs
  observes the ping, reading the receipt off-main-thread (4 MB cap),
  ignoring duplicates. Launch never reads a receipt.
- The snapshot (with git-added dates and instants) and the last Today
  value persist
  in `refs-snapshot.json` under `~/Library/Application Support/`
  `org.bobs.bob-mac-capture/`, so a cold launch paints immediately.
  `git_added_at` maps each git-dated note path to its birth commit's
  RFC 3339 instant; older caches decode it as empty and the `-g` pass
  refills it once. Open history
  (note paths and timestamps only) lives in `refs-open-log.json`
  beside it; NEW marks (`new`/`seen` plus the instant) in
  `refs-new-marks.json`. All three files are mode 0600
  in a 0700 directory.
- `RefsCore` (the `Sources/RefsCore` target, Foundation plus CaptureCore
  only) owns the decoding, the `RefItem`/`RefKind`/`RefState`/`RefScope`
  model, the ranking, captions, and inspector extraction, the
  `BobRefsFetcher` over `BobProcessClient`, and the stores.

### Updates

Bob Refs remembers its query, kind scope, scope filter, Newest, Tabs, or Daily
view, selected reference, revealed highlight pages, and list and
preview positions in memory for the app's lifetime. Every ordinary show restores that view using fresh
library or Tabs data, except when a reference was added since the panel was
last shown and its `added` day is within the 3-day NEW window (renames and
moves of older notes do not count): that show resets to the fresh-launch
defaults and selects the new reference (the newest batch, then the first
listed id in that batch). An arrival that lands in the first 10 seconds of
an untouched ordinary show — typically the show's own pull — also resets
and selects it. A Ctrl+Tab switch never resets for an arrival: the new
reference joins the listing without moving the selection. The Highlights Tabs
key (Command-T) opens from fresh defaults with Tabs on and the focused PDF
selected. Nothing done in that session is remembered: the next ordinary show,
including Ctrl+Tab back, returns to the view from before it. It still defers
a new-reference reset to the next ordinary show.
Selecting the reference first cancels the reset; quitting or restarting
starts fresh.

Visible inspectors rehydrate after a library refresh, keeping selection,
scroll, and revealed page over the old content until the new load completes.

`RefsLibrary` owns the refresh service: the snapshot, the `-g`
backfill on its own lane, Today, a one-shot Spotlight sweep for
last-used dates and page counts, and missing-PDF checks. It paints from
cache at launch and watches the vault root (root `*.md` notes) plus
`<vault>/ref`, `<vault>/lib`, and `<vault>/done`
(0.5 s debounce). Dot-path-only batches (`.git/`, `.obsidian/`, `.trash/`) no
longer trigger a refresh; any visible path, including a `lib/` PDF, still
does. Today refreshes every 10 minutes, after sleep, after
every capture, and in the background on panel open unless a panel-open
Today refresh ran in the previous five seconds; a stale
snapshot is re-read on every panel open. The `-g` lane runs only while
some row lacks an `added` date (or a git-dated row lacks its
instant) and only after the snapshot
publishes, so the first paint never waits; it merges
git-sourced dates into dateless rows, and a `-g` failure keeps the
published list, only logged. One refresh per lane runs at a time;
a trigger during a refresh schedules exactly one follow-up. A failed
refresh keeps the last good list and records `.failed`, which the
footer reads as "Update failed · ⌘R to retry". Only Highlights and
default-app opens append to the open log. `RefsPanelModel` holds the
query, scope, frozen listing, and id-based selection: late library data
refreshes row content
in place; arrivals that land while the panel is open join the visible
list on their own when the Tabs filter is off, no rename, Today-link,
Change Parent, scope filter, or copy card is open or in flight, there is
no pending open, the scope filter admits them, and the
selected id is nil or still available (otherwise they join at the next
re-rank, with a "1 new reference" / "N new references" VoiceOver
announcement when they join; ⌘R re-ranks from the new data once the
refresh completes, keeping the selection when it still exists), an
open error re-shows the panel with the query, selection,
and pending open intact, and Return on a vanished row shows "No longer
in your library" instead of opening whatever slid into its index. A `refs-pull`
lane runs `bob vault-sync -q` on every Refs panel show (throttled to one
pull per 5 s) and before every ⌘R refresh (single-flight, unthrottled);
a trigger that arrives while a pull is running joins that pull, no pull
runs during a scan, rename, or Change Parent write, and a pull failure
is only logged — it never touches `refreshState`, banners, or the footer. The pull itself never
refreshes; the existing vault watcher sees the fast-forward and runs the
normal snapshot refresh. An ⌘S scan runs on `refs-scan` (300 s timeout)
without cancelling other lanes. Watcher changes defer one refresh until
it completes; a save during a scan, rename, or Change Parent write queues
one follow-up. After
`bob` exits, each completion refreshes the snapshot and Today, even on
failure, before publishing the scan notice, so moved intake files appear
before re-ranking.

### Scan after saving in Highlights

With **Scan after ⌘S in Highlights** enabled, Bob Mac Capture passively
observes plain Command-S while Highlights (or the override app) is frontmost;
the key still reaches Highlights unchanged. keyDown arms; FSEvents PDF paths
win, else one AX read after settle. `lib/` is `-n -w -p`; `xlib/` is `-n -w`
full; unknown or outside skips. The trigger waits 1 s for quiet library
events, falls back at 2.5 s, and caps at 10 s.

`bob ref scan -n -w -f json -p` (150 s), no `-a`: `editor_active` holds
flush when you leave Highlights; a scoped receipt stays quiet.
With `highlights.coordinate_pdf_writes: true`, bob's coordinated `.forMerging`
write saves first, applies the marker to fresh bytes, and reloads the same tab.
With coordination off, Highlights may show “changed by another application”;
choose **Save Anyway** to keep annotations.
Scan and open-PDF receipt rules stay.

### Sorting

An empty query shows browse sections in order — Just scanned (this scan's
created references, in `bob`'s order, uncapped, while the scan mark is at
most 15 minutes old), NEW (Ready/Next rows that are marked new, or unmarked
unopened arrivals within 3 local days, newest first by new-since,
uncapped), Now (references whose reading task has a Task Link under today's open
Pomodoros, in ledger order),
Reading, Next (blocked rows last), Ready by added desc (blocked rows
last), Recently opened (read/dropped/unknown opened within 14 days,
capped at 5), then the Library by last activity. A marked row's new-since is
the mark instant; an arrived row uses `addedAt` when known, else the
start of its `added` day. Day counts use the
panel calendar, so NEW, Recently opened, recency, and Library
activity never shift by a day in US evenings. Each item appears in the
first section that admits it; over-cap rows fall through; empty sections
are omitted; the final tie-break everywhere is the note path. A typed
query collapses the sections into one ranked list with tiers that never
cross: T0 exact (title/stem equality or a pasted arXiv id, DOI, or URL),
T1 title/stem word prefix (any length; a 2-character prefix counts),
T2 fuzzy (`q >= 0.55`; two characters need a contiguous non-word
substring, one character needs a word prefix), T3 author/area/kind/outline
heading. Within a tier, `score = m + P + W + L + F + R`: mean token
quality, prefix bonus 0.15, whole-word bonus 0.10, lane prior (Now
0.20, reading 0.15, next 0.12, ready 0.08, blocked −0.02, dropped −0.20,
read/unknown 0), frecency weight 0.25 (half-life
`frecencyHalfLifeDays`), and added-date recency weight 0.10; ties break
on shorter title, newer added, then path.

**Newest** (`RefsListOrder.newest`) sorts every scoped item (same T0–T3 search when queried) by `added` day desc, `added_at` desc (timed before untimed), then path; undated rows trail by path. Groups use the panel calendar:

| Group               | Rule                                  | Header          | Trailing detail |
| ------------------- | ------------------------------------- | --------------- | --------------- |
| Today               | day ≥ today (future dates clamp here) | `TODAY`         | `Oct 18`        |
| Yesterday           | 1 day ago                             | `YESTERDAY`     | `Oct 17`        |
| Weekday             | 2–6 days ago                          | `THURSDAY`      | `Oct 16`        |
| Month               | older, same year as today             | `OCTOBER`       | —               |
| Month, earlier year | older, earlier year                   | `DECEMBER 2025` | —               |
| Undated             | no `added`                            | `UNDATED`       | —               |

Each `RefsSectionKind.added(RefsAddedGroup)` carries a stable id (`day-2026-10-16`, `month-2026-09`, `undated`), title/detail, and VoiceOver label (`"Added today, October 18"`). Captions use `added 9:41 AM` in day groups (omitted if untimed), `added Oct 7` in month groups, omitted if undated, with `≈` on git dates (`added ≈ 3:12 PM`). Why-here shows exact capture dates (`Added Oct 16 at 9:41 AM`, `Added ≈ Sep 27 at 3:12 PM · from vault history`, `Undated · bob has no added date for this note`); section jumps step between date groups.

### Daily

Command-D shows only the PDFs today's daily note links. Query and scopes stay; Newest, Tabs, and Daily replace each other.

| Header          | Rows, in ledger order                 | Pill                    |
| --------------- | ------------------------------------- | ----------------------- |
| `NOW`           | Links under an open Pomodoro          | Pink, its name or `NOW` |
| `LATER TODAY`   | Tasks snoozed until later today       | Grey moon and wake time |
| `EARLIER TODAY` | Links under closed ones, latest first | Grey, its name          |

A PDF qualifies through its own reading task or book chapter, or through a linked task's relation or dependency (caption `for “Task title”`). Its first place wins, and the inspector says why.

- If `bob` is too old, the previous view returns with "Daily needs a newer bob".
- Changes join live, but wait for open cards, writes, and pending opens. Arrivals and scans never move Daily.
- If the selected PDF leaves, nothing is selected.
- The day ends at midnight in `bob`'s time zone.
- A failed read keeps today's rows or offers ⌘R.

### NEW

A Ready/Next row (blocked included) is NEW while an ⌥N `new` mark holds (no newer open-log event or Spotlight last-used date) or while unmarked, within 3 local `added` days, and unopened/unannotated. A `seen` mark hides NEW. Exits: opening the PDF, ⌥N, leaving Ready/Next, aging past 3 days (unmarked), or Link to Today from Bob Refs (links in Obsidian/Capture stay NEW). NEW never runs `bob` or changes vault/review state; ⌥N stores the minimal mark so toggling again restores arrival aging.

### Tuning

`swift run refs-rank` runs the live ranker over a saved `bob ref list` reply. Flags and output are in [Diagnostics](diagnostics.md#refs-rank).

### The panel

`RefsPanelController` owns a borderless non-activating glass panel (`RefsPanel`: `min(1440, visible width − 96)` × `min(1000, visible height − 72)`, centered — 1344 × 798 pt on 1440 × 870 pt; Copy card covers the list below 760 pt) inside `NSGlassEffectView` (radius 20; opaque under Reduce Transparency). It prewarms at launch, recomputes its frame per show without resizing during filtering, fades in over 0.12 s (0.98→1.0 scale; fade only under Reduce Motion), hides at once on dismiss or resigning key, and never calls `NSApp.activate` so Highlights stays frontmost.

Layout: 52 pt search bar (magnifier, 20 pt field, Newest/Tabs/Daily and scope tokens, "`N open · M`" / "`k of M`", spinner), optional banner, content well (list `min(round(width × 0.52), 560)` + inspector above 760 pt on `.regularMaterial`, radius 12, hairline stroke; inspector switches between wide ≥ 568 pt at 24 pt padding / 720 pt max column and compact 18 pt padding), and 30 pt footer ("⌘S Scan" plus status: "Scanning library…", "Update failed · ⌘R to retry", scan outcomes `"Added N references"` / `"No new references"` / `"Scan failed · ⌘S to retry"`, open-PDF clauses `"1 PDF refreshed in Highlights"` / `"1 PDF waiting while you read"`, `"Updating…"`, `"Updated …"`).

Rows are 44 pt, two-line: New dot (when NEW), kind tile, rich title (semibold when NEW; accent matches, code spans styled) with caption (stem/secondary matches in accent; already-shown author omitted), pink Now pill (Pomodoro name or `NOW`), annotation/narration marks, and state glyph. Pinned 26 pt headers (`NEW`, `NOW`, `READING`, …; Newest: `TODAY`, `YESTERDAY`, …) keep the selected row visible below them; NEW leads with its dot and trails `"⌥N Mark Seen"` / `"⌥N Mark New"`, Newest headers append counts, and filter tokens have `xmark` close buttons. VoiceOver reads one element per row (`"Title, Paper, Ready, added today, 22 pages, Now in BLOG Pomodoro, new"`) with `.isSelected`.

The inspector fills immediately (hero, chips, title, byline, Added/Finished/Pages/Opened/Notes/Reading task/Narration facts grid omitting absent fields, why-here line, vault PDF path; see [Bob Refs inspector](refs-inspector.md); missing PDFs warn `"↵ opens the note instead"`). Empty/error states: 8 skeleton rows; Retry (`⌘R`) + Copy Diagnostic card; `"No references match"` (`"Not in your library yet? ⌘S scans for new references"` / `"Scanning for new references…"`); dimmed unavailable rows. A scan finishing while visible re-ranks with Just scanned first; while hidden it posts `"Added N references"` or the failure. Problem scans raise banners: Copy Diagnostic warning (per-PDF), Scan Again + Copy Diagnostic error (hard), or Scan Again warning (Highlights busy).

| Key | Bob Refs panel |
| --- | -------------- |
| Return, Tab, double-click | Open in Highlights (the note when the PDF is missing) |
| Command-Return | Open the note in Obsidian |
| Control-Return | Open the reading task's file in Obsidian, landing on the task line; rows without a reading task beep |
| Option-Return | Reveal the PDF in Finder |
| Shift-Return | Open the source URL in the default browser (Watch on YouTube for videos) |
| Up/Down, Ctrl-P/Ctrl-N, Ctrl-K/Ctrl-J | Move (wraps) |
| Page Up/Page Down | Page the results list by one less than fits |
| Ctrl-X | Close the selected tab in Highlights (Tabs only); elsewhere passes through to search |
| Ctrl-D | Scroll the preview down by half its height; while the `+N more` row is on screen, Ctrl-D shows the next page of highlights at once; search keeps focus |
| Ctrl-U | Scroll the preview up by half its height; search keeps focus |
| Ctrl-C | Reset query, scope, filters, selection, revealed pages, and list and preview positions to fresh-launch defaults |
| Shift-Command-T | Reopen the most recently closed Highlights tab |
| Command-Up/Command-Down, Home/End | First, last |
| Option-Up/Option-Down | First row of the previous/next section (browse, Newest, and Daily) |
| Command-0 | Toggle [Newest](#sorting): by date added, newest first |
| Command-D | Toggle [Daily](#daily) |
| Command-1 … Command-6 | Scope All, Chats, Papers, Articles, Docs, Meetings |
| Command-P | Filter to one project or area ([Scope filter card](#scope-filter-card)) |
| Command-R | Refresh library, Today, and git dates now; re-rank |
| Command-S | Scan for new references now (`bob ref scan -a -w` in the background); a second ⌘S while one runs does nothing |
| Command-K | Actions menu for the selected row |
| Command-Y | Open the Copy card for the selected row |
| Command-B / Command-L | Open the Copy card for the selected row with its code / link picker pressed |
| Command-N | Open the Link to Today card for the selected reference |
| Option-N | Mark the selected Ready or Next row Seen, or [New](#new) again; other rows beep |
| Command-Shift-R | Open the Rename card for the selected row |
| Backspace on an empty query | Remove the Tabs, Newest, or Daily, scope filter, then kind scope token |
| Esc, Ctrl-[ | Open card, then banner, then close while keeping the view |
| Shift-Tab | Consumed (no-op) |

While IME-composing, Return, Command-D, Command-P, Command-Y, Command-B, Command-L, Ctrl-D, Ctrl-U, Ctrl-C, Ctrl-X, and Shift-Command-T pass to the text system. Ctrl-C always resets; Ctrl-D/Ctrl-U consume even at edges or when the preview is empty (in Tabs, Ctrl-D always scrolls; at `+N more` or preview bottom, Ctrl-D / clicking loads the next page of highlights). Printable keys filter search; result counts announce 600 ms after typing stops.

### Open PDFs in Highlights

A writing scan reports updates to PDFs open in Highlights (`editor_saved_first`
or matching filename). The read-only tab reader runs only when a coordinated
write did not save-first and Accessibility is trusted.

| Event | Bob Refs visible | Bob Refs hidden |
| --- | --- | --- |
| Open PDF refreshed | Footer clause `1 PDF refreshed in Highlights` | Notification "Updated in Highlights" |
| `coordination_timeout` hold | Warning banner "Highlights needs you" with **Scan Again** | Notification "Highlights needs you", at most once per PDF until it stops being held |
| `editor_active` / `marker_changed` hold, or a refresh of a PDF that is not open | Footer clause `1 PDF waiting while you read` (holds only) | Nothing |
| `dirty_targets` hold | Footer: `PDF held for local changes · retrying next scan` | Nothing |

Open-PDF notifications are passive, silent, and grouped
(`threadIdentifier` `org.bobs.bob-mac-capture.refs-pdf-updates`) on the
existing `refs-scan` category ("Show in Bob Refs"). One refresh is titled
`Updated in Highlights`, with the display title as subtitle and a body
such as `Ready → Next · your unsaved highlights were saved first` (the
saved-first clause drops when Highlights did not save first; with no
status change the body is `Page-1 note updated`). Several refreshes are
titled `Updated 2 PDFs in Highlights` with the titles joined by ` · `.
A busy hold is titled `Highlights needs you`, with the display title as
subtitle and body `Highlights didn't answer — a dialog may be open. Bob will update this PDF once it's free.`
Clicking one opens Bob Refs and selects that reference when it is in
the catalog. Settings › References "Tell me when Bob updates an open
PDF" (on by default) suppresses notifications only; footer clauses stay.

### Copy card

Command-Y opens an in-panel Copy card for the selected reference or focused
Highlights PDF (see [Opening Bob Refs](#opening-bob-refs)). Fixed keys copy
`I` marker ID, `T` title, `W` wiki link, `U` source URL, `G` agent page,
`E` agent name, `X` arXiv ID, `D` DOI,
`N` note path, `O` Obsidian link, `P` PDF path, `F` PDF file, `R` reading-task,
and `S` research reference. On video references, `V` opens a moment entry:
type `1:23` (`1:02:03`, seconds, `1h2m3s`) or a timestamped YouTube link,
then Return copies `[1:23](watch?v=…&t=83s)`; Escape, Ctrl-[, or Q cancels.
`C` opens a code picker with a preview
(`Loading code…` while fetching); `M` copies saved Markdown (Option-M its `~`
path). `L` opens the link picker on Markdown or web-page references;
elsewhere it copies the Markdown link (Option-U always does).
A `p. N in Highlights` chip marks the focused tab; hidden C/L/M keys
explain why. Command-B/L Return copies the page's code block
and link in one chord; Command-L Shift-Return also opens its link in the default
browser (see [Keyboard](keyboard.md)).

`1`–`9` copy visible commented highlights with page and block-link provenance.
`A` copies all commented highlights, standalone notes, and Bob's notes under
`### <Title>` with section descriptions as blockquotes, then
`### Other highlights` and `### Notes`. Empty or uncommented-only sections
are omitted; older unsectioned responses keep the previous A payload. `H`
opens a picker for every highlight and standalone note (digits copy its window,
arrows scroll, `A` copies all; section titles repeat across windows).
Return copies the selected marker ID when available, otherwise its
wiki link.

Code, link, and highlight pickers put the count first (`13 CODE BLOCKS`,
`8 LINKS`, `9 HIGHLIGHTS`); code and link add ` · ● 2 ON THIS PAGE` when
known. A scope line names the selection and visible range
(`Block 7 of 13 · showing 6–8`). Off-screen lists show a rail with a
selected notch and on-page ticks; hints name the live
range (`1–3 pick`).

The link picker opens at the current Highlights page's first link when available.
Rows show label, site, path, and page; `●` marks current-page links. Option
previews Markdown instead of the URL. Return and Option-Return copy those forms;
visible digits copy rows, `A` copies distinct URLs (Option-A a Markdown list),
and Escape returns. Shift-digit, Shift-Return, or Shift-click opens hosted
`http`/`https` links; unsupported links explain why and stay copyable. Opening
hides Refs without a HUD or pasteboard change; failures restore an error banner.
`L` explains when links or saved Markdown are unavailable; typing during load
queues like `C`.

Home-folder paths copy with `~` (`~/bob/lib/…`); only the
Obsidian link and the PDF and narration file copies stay absolute.

Hold Option to preview alternates: `W` a titled wiki link, `P` the absolute PDF
path, `N` the full `~` note path, `F` the narration file, and `1`–`9` the
highlight quote. Rows without alternates keep their payload. Option-click and
Option-Return copy the preview. Queued copies remember Option; Return retries
the same payload after a failed write.

Each row previews the exact value it copies. A shared marker ID shows its
`shared ×N` count; press `N` to copy this note's path. If the installed Bob
does not report `marker_id`, `I` explains that a newer Bob is needed and the
other rows still work. A successful copy hides Refs and shows a glass HUD.
Over a Capture draft, Capture returns with that draft. A
failed write leaves the card open so Return can retry.

### Rename card

Command-Shift-R or Rename… in the ⌘K menu opens a card for the selected
reference. Edit the filename stem; the `.pdf` suffix stays fixed. Return
runs `bob ref rename` for the selected note, and Escape closes the card.
Ordinary typing and editing shortcuts stay in the filename field. Bob's
refusal message and hint appear inline; the draft stays editable. The card explains that the note and inbound links move
with the PDF while the reading task keeps its identity. Close the PDF in
Highlights first. Hiding the panel does not cancel a rename already in
progress; completion while hidden posts a notification.

### Change Parent card

Command-Shift-M or Change Parent… in the ⌘K menu opens the destination
picker for the selected reference, between Rename and Link to Today, when
this Bob reports `ref-reparent`. Destinations rank from the shared
capture-targets cache: the current parent's children, then siblings,
last-used, then cache order. The filter narrows them locally. Each pick
previews Bob's dry run: from → to, task move or frontmatter-only change,
repair or no-op, stayed follow-ups, warnings, or refusal with hint. Return
moves offline. A successful move offers ⌘Z move back while Bob returned a
reverse command; a failed move-back stays visible until ⌘Z retries it.
q closes it when the filter is unfocused. Hiding does not cancel an
in-progress apply or move-back.

### Link to Today card

Command-N or Link to Today… in the ⌘K menu opens the selected reference's
Pomodoro picker. Bob supplies the open Pomodoros, the default, each preview,
and the additive `theme_suggestion` (`suggested` rows carry `suggestion_label`);
the card preselects the suggested row, shows its reason in the row meta, offers
a synthetic `New X Pomodoro` row first when `create` is true, and sends a
suggested non-default row's entry on Return. Typing filters rows, Shift-Return
creates the exact name, and clicking a row links it. The card never writes a
`[theme::]` field. The card stays open across references. The selected row gains
its Now pill immediately, then the refresh replaces it. A successful link marks
that row seen, so it leaves NEW next ranking. A glass toast confirms the lane
and ledger change; when hidden, Bob Refs posts a system notification instead.
VoiceOver announces visible successes. Escape closes the card; an in-progress
link finishes if the panel hides.

### Scope filter card

Command-P or Filter by Project or Area… (⌘K) opens "Filter by project or
area": the list keeps references whose `parent` or `parent_chain` names
the route, so `sase` covers `sase_ref`. Rows run projects, areas,
then other parents with badge, crumb, and counts; closed projects dim and
book projects are omitted. "All references" is pinned first and
preselected until you type. Return or a click applies a row as a
search-bar token; on "All references" it clears the filter and never
opens a PDF. Return on the active route or unfiltered All just closes;
with no match it does nothing; a route emptied since opening keeps the
card open with a note.

The filter lives in memory, combines with the kind scope, query, and
Tabs, and clears with its ✕, Backspace, Ctrl-C, or a fresh-defaults
show, never on a refresh. A refresh drops rows that left the scope; a
selected row that left clears the selection with a banner. An emptied
scope shows "No references in sase — ⌘P or ⌫ clears".

### Opening Bob Refs

- Control-Shift-Command-O toggles Refs; Settings can turn it off.
- Command-/ also toggles Refs, on by default (Settings › References) and independent of the Control-Shift-Command-O toggle.
- While Highlights is frontmost, Command-O opens Bob Refs instead of
  Highlights' Open… dialog. Settings can switch the takeover to
  Control-O or turn it Off. The takeover registers only while
  Highlights or its Settings override app is frontmost, so the chords
  work everywhere else and Highlights' File › Open… keeps its dialog.
  The panel never activates, so Highlights stays frontmost and the same
  key closes it again.
- While Highlights is frontmost and Bob Refs is hidden, Command-T opens
  Tabs from fresh defaults with the focused PDF selected. It registers only
  for Highlights or its override, yields to visible Refs where it toggles
  Tabs, and can be changed to Shift-Command-O, Command-E, or Off.
- While Highlights is frontmost and Bob Refs is hidden, Command-Y opens
  the Copy card on the focused PDF, with Command-B and Command-L starting
  in its code and link pickers; Settings › References can turn each chord
  Off. They yield to the panel while it is visible. Command-C stays
  Highlights' Copy, and keys typed before the PDF is known replay on the
  card; see [Keyboard](keyboard.md).
- While Highlights is frontmost and no Bob panel is visible, Control-Return
  opens the focused PDF's reading task in Obsidian at the task line, as
  Command-T then Control-Return would. Failures land on Tabs with a reason,
  and Settings › References can turn it Off. It yields to visible Bob Refs
  and Capture, so Capture's own Control-Return keeps working over Highlights.
- Clicking a scan notification opens the default view with Just scanned
  at the top and its first row selected. Clicking an open-PDF update
  notification opens Bob Refs and selects that reference when it is in
  the catalog.
- The menu-bar item offers Bob Refs… below Capture, with the same
  shortcut shown.
- Only one Bob panel is ever visible: opening Refs while Capture is
  open retains the capture draft first (`BobPanelCoordinator`), and
  opening Capture hides Refs. Ctrl+Tab switches between the panels
  through the same coordinator.
- Every successful capture refreshes Today and marks the snapshot
  stale, so the next open re-reads it. Recheck Bob re-points the Refs
  fetcher, restarts its watcher, and refreshes the snapshot alongside
  the capture ones.
- Settings › References holds the Highlights app override, Reset Open
  History…, preview page size, and open-PDF notices; see
  [Settings](settings.md#references).
- Diagnostics: a failed global or takeover registration reports
  "Refs hotkey conflict: …"; free the shortcut and use Recheck Bob.
  Toggling the References settings re-registers immediately.

### Tabs

Tabs lists every document open in Highlights. A matched tab uses its
reference note row. A collision or a file outside the library stays in
the list as a dim row with its filename and a clear match status.

Inside Bob Refs, Command-T toggles Tabs; the filter combines with kind
scopes and the scope filter, which hides collision and unmatched tabs, and
keeps the current query. The current tab comes first; the rest
follow most-recently-active order, tab-bar order breaking ties, unmatched
tabs last. Every Tabs preselection selects the focused PDF. The
Control-Return task key lands here on failure, with its reason in a
warning banner.

A Tabs show keeps the selected row while that tab is still open and
preselects the focused PDF.

Return, Tab, or double-click switches to the existing tab, keeping its
page, changing no reading state, and adding no open-log entry. On a
collision or unmatched row, Command-Return and Control-Return warn instead
of opening. Control-X closes the selected tab, including collision
and unmatched rows: the row folds out, the next row is selected, and the
panel stays up for repeated closes.
Hovered and selected Tabs rows also show a Close Tab button (⌃X).
A background tab closes by briefly switching Highlights to it, closing it,
and switching back.
Closing the last open document also quits Highlights, and the panel
hides. Shift-Command-T reopens the most recently closed tab (up to 20,
kept in memory for the app's lifetime). A matched row reopens its library
PDF; a collision or unmatched row reopens only when its full path was
known.

If Highlights already closed the tab, the row stays gone with no error.
If a save sheet appears instead of closing, Bob Refs hides so
the sheet is in front. Any other failure restores the row, selected,
with "Couldn't close “title” in Highlights."

Tabs refreshes on panel show, Command-T, or Command-R;
it does not poll in the background. The panel explains when Accessibility
permission is needed, Highlights is not running, no documents are open,
or a read fails.

Accessibility reads Highlights' window and tab attributes, selects a
tab through its button, and presses a window's close button.
Names stay in memory. Highlights exposes the
visible tab's full path; background tabs match by filename only. Tabs in
other Spaces and full-screen windows are untested.

### Link hints in Highlights

With **Settings › References › Link hints in Highlights (f / F)** (`refsHighlightsLinkHintsEnabled`, default on) and Accessibility trusted, a tail-append `CGEventTap` listens only while Highlights (or its override) is frontmost and no Bob panel or hint overlay is visible; repeats, non-`f` keys, and `Command`/`Control`/`Option`/`Fn` chords pass immediately with zero AX work (`Caps Lock` ignored). A fail-closed two-layer AX guard requires a local `.pdf` `AXDocument`, a PDF `AXScrollArea`, no `AXSheet`/`AXPopover`, and a non-settable `kAXFocusedUIElementAttribute` in Highlights outside `AXTextField`, `AXSearchField`, `AXTextArea`, `AXComboBox`, `AXWebArea`, `AXPopover`, and `AXSheet` (up to 8 ancestors), keeping Search, Notes, and sheets safe.

- **Mode filtering:** `f` hints `http`/`https`, `obsidian://`, `mailto:`, `tel:`, `highlights://`, internal `GoTo`, and existing local `GoToR` PDFs; `Shift-F` hints `http`/`https` only. Relative paths, `javascript:`, `file:`, credentials, control characters, and unresolved `GoTo`s are excluded; if `Shift-F` finds 0 web links with `N` internal/app links visible, a toast reads `No web links visible · press f for N internal links`.
- **Coalescing & keycaps:** Annotations project from `0°`/`90°`/`180°`/`270°` `cropBox` space onto `AXPage` frames, clip to the viewport (`≥ 6 × 5 pt`), sort in reading order, and coalesce line-wrapped segments (`verticalGap` `-2...14 pt`, `next.minX < prev.midX`) into one badge retaining all target washes. Up to 196 targets get prefix-free codes from `S A D F J K L E W C M P G H` (`Q` excluded, mirrors `Escape`/`Ctrl-[`). High-contrast dark keycaps use obsidian espresso (`#1C1917`/`#E5A93C`) for external/app links, pine teal (`#0C2E2A`/`#38B2AC`) for `GoTo`, and navy (`#0F2650`/`#60A5FA`) for `Shift-F`, with `1 pt` leader ticks on nudges `> 5 pt` and an `NSGlassEffectView` bottom mode capsule (top-flipped if obscured; opaque under Reduce Transparency). Single links still paint `[S]` with a destination preview (`S` or `Return` confirms).
- **Overlay & coexistence:** A borderless `.nonactivatingPanel` (`becomesKeyOnlyIfNeeded = false`, `ignoresMouseEvents = true`) gives `firstResponder` to `HighlightsHintKeyView` (`AXGroup`, `"Highlights link hints"`) without `NSApp.activate`, yielding Hammerspoon `g`/`G`. `Tab` flips `f ↔ F` live, `Backspace` peels prefix, `Escape`/`q`/`Ctrl-[` dismisses, and clicks, scrolls, focus loss, or other modifier chords (`⌘Q`/`⌘H`/`⌘F`) dismiss immediately while consuming modifier chords.
- **Cache & staleness guard:** `PDFDocument` loads read-only in a 16-entry LRU keyed by `(canonicalPath, fileSize, mtime)`. Dispatch re-checks `AXDocument`, `AXScrollArea`, and `AXPage`; `> 2 pt` drift or document change aborts with `"Page moved · press f again"`.
- **Transports & toasts:** `f` opens URLs via `NSWorkspace`, local `GoToR` in Highlights, and cross-page `GoTo` via a non-activating `hammerspoon://bob-highlights-page?path=…&page=…&y=…` handoff when Hammerspoon is running (preserving `⌃O`/`⌃I` history). The optional `y` parameter is a normalized `[0, 1]` top-to-bottom fraction on the target page (omitted when absent or non-finite); anchored cross-page handoffs require both Bob Mac Capture and the Hammerspoon receiver to be updated. Same-page anchors, and all jumps when Hammerspoon is absent, bypass Hammerspoon history and use the vertical `AXScrollBar` direct route computed from the live `AXSharedDocumentContainer`, viewport height, and target `AXPage` frame (falling back proportionally over `totalPages` when AX geometry is unavailable within budget). `Shift-F` runs `/usr/bin/osascript` (URL passed strictly via `argv`) on Chrome's first `normal` window, restoring `active tab index` (`OK:<id>`, though Chrome 159+ still activates on scripted `URL` set), or opens via non-activating `NSWorkspace` (`"Opened in Chrome"`) when cold; `-1743` shows `"Allow Chrome control in System Settings › Privacy & Security › Automation"`. Bottom-center `RefsGlassToastController` capsules confirm background opens (coalescing opens within 15 s into `Opened in background · N` with `host + path` and sanitized link text), honoring Reduce Motion and Reduce Transparency.
