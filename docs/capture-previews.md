---
title: "Mac Capture previews"
description: "Preview cards, Pomodoro blocks, transfers, dependencies, completions, successor offers, and Record Cards."
---

Cards render Bob's ordered `bob capture --dry-run [--no-clip] --format json` response.

Transfer cards: [Task transfers](capture-transfers.md).

[![Task completion card](images/task-completion.png#only-light)](images/task-completion.png)
[![Task completion card](images/task-completion-dark.png#only-dark)](images/task-completion-dark.png)

## Start overrides

A `=` override restart or swap previews on the same start card with an orange
  warning banner as the first row, reworded titles, status, badges, footer
  action, and notifications, built only from Bob's additive
  `pomodoro_start.override` object (`action` restart/swap, leftover `"start"`
  as a plain start, `ledger` kept/fresh, `previous` including `overdue`,
  `demoted`, `close_first`). An older Bob that omits the object, or an unknown
  override action, decodes as a plain `=` start; the app never computes ledger
  ranges itself. The footer's primary Return tints orange whenever the
  on-screen preview contains an override. An override commits only after its
  warning was on screen: every real submit passes hidden `--refuse-override`
  unless that preview belongs to this exact draft, analysis generation, and
  bob client and shows the override. A `pomodoro_override_refused` answer
  keeps the draft, re-previews, and asks for Return again; a flag rejection
  retries without it per the [protocol gate](protocol.md#timeouts-and-guards).

## Email task closes

With `mail_close`, the first row is a banner and Return tints orange in
  warning. Guarded submits keep the draft on the card; `Y` resubmits. Older Bob
  omits it.

## Calendar-aware start previews

Bob supplies buffered MEET runs, far-run warnings, event-conflict fit
drafts, and a start-card `pomodoro_starts_during_event` orange banner.
Both cards show `pomodoro_clock_mixed` in orange and VoiceOver.

## Templates

  Template fields decode tolerantly; older Bob refuses `%t` drafts.

Templates: [Saved templates](saved-templates.md).

## Live preview

Live preview calls `bob capture --dry-run [--no-clip] --format json -- <draft>`,
  omitting `--no-clip` only when the accepted `capture-parse` reported a clip
  `directive` span on a compatible grammar; a bare `%`, escaped or literal
  `%c`, a stale span, or an incompatible grammar keeps `--no-clip`
  (counter behavior in [panel](capture-panel.md#live-preview-and-clipboard-semantics)). Template previews show a `Template · N rows` capsule beside the
  capture count. When Bob reports the `template_row` need, the panel keeps the
  preview calm and shows Bob's `template_missing_rows` message. Non-info
  template diagnostics underline the matching typed text.

Showing the panel refreshes previews. With a clip-directive parse, pasteboard
  changes trigger debounced previews. Polling stops on hide, focus loss, draft
  removal, or lapsed evidence. Past previews refresh every five minutes.
  Refreshes never write; failures show refusals.

Submit passes Bob's `clip_sha256` from the preview of the same draft and
  executable as hidden `--expect-clip-sha256`, so the capture files exactly the
  clipboard you previewed. A preview without `clip_sha256` (no clipboard read,
  or an older Bob) submits without it. If the clipboard changed since the
  preview, Bob refuses `clip_changed` and writes nothing: the panel stays open
  with the draft intact, refreshes the preview, and shows a quiet notice,
  "Clipboard changed since the preview — review and capture again", until
  the draft changes or the next submit.

## Clip card

Each `%c` item renders its own Clip card beneath its preview card, built only
  from that item's `clip` and `clips[]` objects: a kind header, Bob's exact
  child lines, the snippet destination, one summary row per attachment, and
  entry dividers for `%c<N>` history. When Bob reports `clips[]`, the header
  names where the clip lands with Bob's `target` label verbatim
  (`Clipboard · 1 image → under “Fix issue”`); the Mac never derives a
  destination. Several `%c` lines on one item share one grouped card
  (`Clipboard · 2 places`) listing each target with its count
  (`1 line → under “detail”`). Thumbnails and video posters dedupe by Bob's
  saved path, so a file several sites share shows once. When the item's
  `preview_rows` stack is on screen with `clip` rows, or a task, Pomodoro, or
  section block row names the item in its `clip` provenance, the card keeps
  the header, destinations, snippet destination, media, and history dividers
  but drops the text list the rows already show. An older Bob without
  `clips[]` keeps today's headers and lines. The header counts files, then
  images, then videos (`1 image · 1 video`) from Bob's `kind`. Readable images get a thumbnail;
  `kind: "video"` rows get a cancellable cached poster with a play glyph and
  duration badge. Summaries append `size_bytes` in Bob's one-decimal binary
  units when present (`vid/x.mp4 · video · 242.8 KiB`). A history
  card names the manager Bob read and appends each entry's age and app
  (`command` for a history command, verbatim otherwise); without
  `clip.history` it keeps the header and dividers. A missing or unreadable
  image or video source keeps its summary row. Unknown structured capture
  warnings (for example `attachment_large`) render Bob's `message`. A `clip`
  Bob did not read (`status: "not_read"`) shows a quiet placeholder. Clip
  lines never enter a task block; dedup matches them through the item's
  verbatim `previewBlockLines` (Bob's `preview_rows` when present, else the
  stitched stack).

A coded Bob refusal (a preview or submit failure carrying Bob's `code`) shows
  once, in the preview pane, with Copy Diagnostic and no Retry; codeless
  transport and I/O failures keep the red block with Retry.

## Record Card

A record draft occupies the picker-card slot. Header: Bob's emoji, title,
path, note count (`+N notes` on an `@dir/stem` update). Rows keep labels
and Bob's state: set choices show Bob's display, else capsules. Value
lists accept candidates and keep the selected row visible. Unset optionals hide
under More, which expands automatically while one of those fields is active,
so an empty `key:: ` shows its value list. More stays open while that field is
active; moving the caret away folds it again unless you explicitly expanded it.
An update card shows Bob's current values and each changed
field as `before → after` with the same VoiceOver text. Existing-record
`record_target` rows use the generic completion list with status plus up
to two field values (for example `Ninja Sushi — Liked · Sushi · Clark`).

Editor assists replace the card: completion lists, pickers, reopen chips,
and Add block ID, relation-label, or Pomodoro-name prompts. In titles and
note bullets, `[[` completes notes/headings/blocks; `((` opens the Task
Wikilink picker, including Add block ID for ID-less tasks. Accepting or
dismissing restores the unsaved card; canceling a picker leaves its reopen
chip until dismissed. Lists stay mounted during refresh. Record field
values retain their menus.

Type emoji replaces the `@` and never enters the draft. Footer red is
refusals and diagnostics.

A committed record uses Bob's per-item `record_note` summary, not the
cleared editor: headline `emoji new label  destination` (for example
`🍽️ new restaurant  Restaurants · body` for album-backed records, else the
path as before), the album destination caption with the path kept in the
accessibility label, ordered nonempty property
displays (`with` prefixes `companions`), and note count (`no notes`,
`1 note`, `N notes`). Defaults carry a `default` badge; values without a
display fall back to canonical form; absent optionals stay out. Exact
Markdown comes from the matching `note_files` entry (paired by
path/action, each consumed once), including YAML, indentation, Unicode,
blanks, and the trailing newline. An update preview shows only properties
whose before display differs from the after (`before → after`), omits an
empty sheet, and renders changed `note_files[].lines` with `+` /
`~` / `−` gutters, skipping blank spacer rows
(or **No changes**). Without `lines`, today's body stays.
**View Markdown** still shows the exact bytes. While the
Record Card is open, a live matching update adds a display-only
**Changes** section (up to three non-blank lines, then `+N more`; VoiceOver
`Changes, N lines`) between the rows and the footer; loading, stale, or
empty diffs stay hidden. An incomplete record refuses inline with Bob's
message, missing/invalid field details, and a selectable copyable draft
that is never applied; mixed captures keep the other items. A bare album
route (`Blaze @eat`) refuses as a teaching footer with Bob's text and a
one-key `@eat/` rewrite button: no red callout, no Retry, and no
preview-pane duplicate. The rewrite offer lives only while the parse
still describes the draft. JSON names
and older-Bob fallbacks are in [Protocol](protocol.md#compatibility).

## Notebook notes

Notebook results use Bob's per-item `notebook` metadata for the title,
breadcrumb, section, and block ID. Note rows show their body and authored
children without task status or task controls; creating a section adds a
**New section** badge. Notebook creation pairs the `action: "create"`
`note_files` entry with its item by path and action, then shows Bob's
summary and seed notes. **View Markdown** reveals and copies the exact bytes
Bob plans to write. Mixed captures keep item order, and success copy and
notifications use the same notebook headline.

Consecutive `notebook_note` items for the same route group under `📓 N notes → Title`.
Each row keeps `› Section` or `· top`, its block ID, body, children, and any
**New section** badge. Sub-notes, creation, ordinary items, missing metadata, or a
route change end the group.

## Drawer captures

A sub-bullet filed in a task drawer (`Text @foo+bar#notes`) shows
`Sub-bullet under ^bar › Requirements` above the task card, keeping Bob's
case. `created` adds a dashed **new drawer** capsule. A `#type` on the same
item retypes the task, so Bob's `Type` row renders beneath the header.
A header Bob annotates as a drawer shows the outline `tray` plus the
verbatim title, semibold, with no `**`; `empty` mutes both and removed
keeps the strike and dim. VoiceOver names drawer, title, change, and
`empty`; copy keeps the title. Unknown markers render the same; badge
rows keep theirs. Legacy ALL-CAPS keeps its spelling everywhere.

## Batch drafts and authored children

The additive `sub_bullets` field on `capture` output is the exact rendered
  authored child lines (omitted without authored bullets). `capture-parse`
  keeps them as normalized bodies with aligned `sub_bullet_depths` (1-based,
  may exceed 2; missing or invalid decode as `1`), and also decodes the
  additive `items` array and `global_destination` object. Template parsing
  adds `template.directive`, range/field/row data, and per-row items;
  template rows never open pickers, a row-incomplete need keeps the dry run
  idle, and capture responses add a template summary with per-capture row
  numbers.

## Capture results

`bob capture --format json` keeps the legacy top-level first result for a single
  capture or compatibility fallback, and may add an ordered `captures` array for a batch.
  The app normalizes both shapes to one collection before updating preview, status,
  VoiceOver announcements, and notification content; it forwards the batch-level
  `open_notes` array unchanged for Control-Return. It keeps the additive
  top-level `global_destination` summary alongside that collection and never
  splits a draft across mutating `bob` subprocesses. With
  exactly one `task_toggle`, the footer action follows Bob's behavior metadata
  (**Set Next**, **Set Open**, **Ensure Next**); with one `pomodoro_link`, it
  becomes **Start** for a session start and **Link** otherwise. A single close
  (whole-item `x`, link `=x`, new-task `=x`) becomes **Close**; a single
  whole-item `=`/`=<X>` start becomes **Start**, a `=` restart of the running
  session **Restart**, and a `=name` swap **Swap**; a single whole-item
  `!note:block-id` completion becomes **Complete**; past stacks become **Record**.
  Batches keep **Capture**, since Return submits more.
  Ensure Next preview, VoiceOver, and notifications report status and
  relocation separately, never the two-way "adds link" or "removed later
  links" rows. Committed
  notification titles summarize the actual result (combined, status-only,
  move-only, or already-Next no-op). Open Note/Open Notes includes the daily
  note only when `pomodoro_link_action` is `moved`. Pomodoro-link captures
  notify as `Started NAME`, `Linked to NAME`, `Moved to NAME`, or
  `Already in NAME`; batch lines use the link transition text under a `Link`
  kind, with the daily note in Open Note on insert, move, or session start.
  A Pomodoro close notifies as `Closed NAME` with session-and-timing,
  tasks-and-Work-Log (completed count when nonzero), and next-session
  lines; link and new-task closes reuse that title and body, batch lines
  append ` (closed NAME)` under a `Close` kind, and the day file is always
  in Open Note. A project note that links tasks previews a link section
  ("Links 2 tasks into ADMIN (new)", one row per task with text and `^id`),
  notifies "Linked 2 tasks into ADMIN", and includes the daily note in
  Open Note(s) on nonempty `task_links`. Past stacks notify
  `Recorded past Pomodoro`.

## Preview stack

Preview shows every block Bob will write, in Bob's own order, from the additive
  `preview_rows` projection of the exact staged bytes (`{text, depth, role}`),
  or the stitched `task_line`, children, `clip.lines`, and `schedule_log.lines`
  stack on older Bob. Clip rows carry the Clip-card tint with a clipboard glyph
  opening each run; `log` rows read secondary; `managed` drawer headers render
  as headers. VoiceOver says "clipboard:" before clip rows. Task-toggle items instead show the route/block destination, the
  status transition, the daily-note destination, and the `+` or `−` Pomodoro-link line
  Bob planned. Pomodoro-link items show the route/block destination, the status
  transition (`[ ] → [*]`, `[*] already Next`, `[/] stays In Progress`), the daily-note
  destination, and the ledger outcome Bob planned (`Linked under BUGS`,
  `Moved Task Link BUGS → FOCUS (created FOCUS)`, or
  `Task Link already in BUGS; no ledger change.`), plus the optional task-type line
  Bob reported (`type → FIX · sase_blog suggests WRITE`,
  `type cleared · …`, or `type FIX · this task` for `kept`; dry runs read
  `would set/clear/keep type`, plus any `type_relocation` ledger line and
  the atomic-start session row. New-task,
  relationship-only, and task-toggle previews show the same Type pill and
  relocation lines whenever `task_theme` is present, joining VoiceOver and
  notifications (`type FIX` on set/kept); type-placed links add the
  `Linked under CHORE · default type` label. Every
  item with a `pomodoro_link_destination` shows a destination row above it
  (`→ GOALS · next up`, `→ running GOALS 0945–1015`,
  `→ new Pomodoro BOB`, with a `timer` symbol), and a batch that changed
  today's Pomodoros section shows one plan-budget meter row above the items
  (a `TODAY 8/10` badge on the [plan contract](https://bobs-org.github.io/plan/)
  color scale, orange link-cap captions). The daily plan caps Task
  Links only; an older Bob's type-meter fields are ignored.

### Close card

A Pomodoro close shows its own card whenever `pomodoro_close` is present: a
  `stop.circle.fill` header with `Close NAME` and the monospaced session range
  (shortened half in the Pomodoro-session colour), the day-file destination
  plus a timing chip (orange early, green on time, secondary over; a sized
  close replaces it with one `Nx · as of HH:MM` chip) — a `link` via row for
  link closes or a `plus.circle` row for new-task closes, up to six task rows
  with per-role glyphs, transitions, strikethrough, locators, and Work Log
  previews (each row shows `typed_work_log` first, then details, then
  `work_log` capped at two) — then a notes row, a next-session footer, and an
  empty state when there are no task rows. When the continuation was placed
  last, the footer reads `Next: MEET · new · placed last · carries 1 link`.
  Numbered rows use a fixed-width badge (filled when listed, monospaced digits
  past 50, orange/green/secondary, unlisted dimmed); unnumbered rows keep a
  spacer. Completed rows keep the green glyph with struck text. One caption row teaches the syntax before selection and shows
  the outcome after; numbered rows never hide under `+N more`. A sized close
  reads its session line from `size.from.time_range` with recorded minutes,
  keeps the duration visible at compact widths, and announces the close from
  `minutes`, `blocks`, and `delta_minutes` — never recomputed; the chip reads
  `closed_at`. Spelling, tokens, and lists are in
  [Closing at a size](https://bobs-org.github.io/capture/#closing-at-a-size)
  and [Protocol](protocol.md#capability-requirements).
  The accessibility label includes the typed entries with their details after
  each entry. The footer's primary action becomes **Close**, status reads
  `Would close …` / `Closed …` with started, completed (only when nonzero),
  and Work Log counts, and a failed dry run clears the card. The error callout
  shows Bob's message unchanged. While a list dangles on `,`/`!`/`~`, the card
  previews the trimmed draft dimmed with a `Type a task number after ,` row
  and **Close** disabled; while a Work Log bullet dangles (`x` plus `- 1`),
  it previews the rest dimmed with a `Type the Work Log entry for task 1` row
  and the same disablement. Inside a close-log entry summary, completion
  offers a `USED BEFORE` band with up to 8 Work phrases after 2 non-space
  characters (query is the text up to the cursor; the exact summary is
  dropped; `[[` never completes; see
  [Log Recall](https://bobs-org.github.io/log-recall/)): Down / Control-N and
  Up / Control-P move without committing, Return accepts only a selected row
  (otherwise the draft captures as typed), Tab takes the selected or top row,
  and accepting replaces only the summary. A
  dangling start list on `~`/`,` dims the start card the same way with
  **Start** disabled instead.

### Start card

A whole-item `=`/`=<X>` start instead shows its own card
  whenever `kind` is `pomodoro_start`: a `play.circle.fill` header with the
  `Start NAME` title and the monospaced session range, the day-file destination,
  then one caption row — the teaching hint before a drop is typed, the drop
  summary after (`Dropped 2, 4`, plus ` · nothing left queued` when nothing stays
  queued), or the pending notice while a list dangles — followed by the queued-task
  rows merged with dropped rows in lineup order. A restart or swap puts an
  orange warning banner first (`Overrides the running CAPTURE`, session range,
  detail line, monospaced `x =` chip) and tints the footer's primary Return
  orange. A `=` restart keeps the start pink, uses
  `arrow.clockwise.circle.fill`, titles `Restart NAME` / `Restarted NAME`,
  reads `Would restart CAPTURE 0920-0945 → 0935-1000 (15m) at line 5`, and
  adds a dim `was 0920–0945` caption. A `=name` swap uses
  `arrow.left.arrow.right.circle.fill`, titles `Swap in NAME` /
  `Swapped in NAME`, reads `Would swap in BUGS 0920-0945 (takes over CAPTURE)
  at line 5` for a kept ledger (or the fresh range otherwise), adds a
  `Takes over` capsule when the ledger is kept, and an `arrow.uturn.down`
  demoted row. Numbered rows use the close card's number badge, status
  glyphs, and a truncating `note ^id` locator; dropped rows render struck
  and dimmed. Numbered rows never hide under `+N more`; unnumbered rows
  match today's card. A created session shows a pink **New** capsule on a
  dry run (**Created** once committed; notification `Started NAME` with
  `0905–0930 (25m) · New session`). With no drop typed and a non-empty
  lineup, a bare `=`/`=<X>` start teaches
  `Type ~2 to drop task 2 · #name to start a specific Pomodoro`
  (`Type ~1 to drop it · …` for one row), with `~N` in the drop tint and
  `#name` in the name tint; a named start teaches only the drop half. An
  empty lineup keeps `Type #name to start a specific Pomodoro`; named
  starts with an empty lineup show no hint. Dropped rows read
  "Task 2, …, drops from today" and queued rows "Task 1, …, queued" for
  VoiceOver. Override banners and commit guards are in
  [Start overrides](#start-overrides). The footer becomes **Start**
  (**Restart** / **Swap**); status reads `Would start …` / `Started …`
  with session and line (` · drops 2` / ` · dropped 2` once a drop is
  typed), `Would restart …` with the before → after range, or
  `Would swap in …` with the takeover or fresh range. Notifications read
  `Started NAME` with session and queued count, `Restarted NAME` with the
  en-dash session and ` · was 0920–0945`, or `Swapped in NAME` with the
  taken range and demoted session. One item stays compact; a batch renders an ordered stack with item count,
  destination/kind metadata, dividers, and exact `previewBlockLines` or toggle
  transition rows. When Bob reports a global route, preview and the destination
  detail show one compact line (`All items → foo.md`) and mark item-level deviations as
  local overrides instead of repeating the shared route on every item. The outer auxiliary
  region owns scrolling. The last good card stays until the current answer
  lands (dim + glyph after grace).

### Merge card

`kind: pomodoro_merge` shows an `arrow.triangle.merge` header, the destination,
  and absorbed rows (theme pill, lines moved, duplicates dropped, source line).
  Implied source (`source_role` `current` or `next_up`) adds a pink **Current**
  capsule after the before name; each `role: next` row adds **Next** after its
  pill. Implied picks add a caption under the destination: `Same as =*plan#fix`
  in the merge-span tint (monospaced), then ` · Type #name to absorb a specific
  Pomodoro` (`#name` in the name tint). Missing `explicit` leaves only the
  `#name` line; `=*#fix` keeps **Current** and `Same as`.

### Merge-in band

**⤵ Merging in N tasks** lists titles, locations, status, and note counts
(**title only** for zero); **Show all N** expands longer lists with warnings
visible and Pull-In unselected.

Pending names the new task above its prompt with its transitions and note
counts for VoiceOver. Refusals offer **Use >**, **Move before <**, or
**Add spaces**, blocking Return until rewrite or edit.

Single-item **Capture & merge N tasks** (singular), bulk **Capture**; both
arrows fold notes under expandable titles. Below grammar 15:
**Update bob to merge tasks with <**.

### Past card

One `Record past work` card renders per past stack: total minutes, a timeline
  (`09:00 ── BUILD 10m ── 09:10`, midnight as `0000`),
  per-member ranges with close task rows, and amber `(calendar)`
  trim rows for MEET rows.

### Pomodoro and task blocks

Every reported `pomodoro_blocks` entry renders once below the item stack as a full
  block view:
  a status caption (`Running · line 27` with a `play.circle.fill` glyph, `Completed`
  with `checkmark.circle.fill`, `Queued` with `circle.dashed`) plus a pink **New**
  capsule on a dry run (**Created** once committed), then a card with a status rail,
  a diff gutter (`+` green added, `•` accent changed with old text on hover,
  `−` red removed), indent guides per depth, and Bob's verbatim lines —
  editor-tinted with no truncation. A surviving successor link carries a
  trailing `lock.open.fill` badge (`Unblocked successor` on hover and to
  VoiceOver). Rows carrying Bob's `clip: {item, site}` provenance wear the
  Clip-card band, and the first row of each site's run shows the clipboard
  glyph in the gutter, exactly like preview-stack clip rows; VoiceOver says
  "clipboard:" before them. Covered items omit the duplicated stack; blocks dim to 0.6 while
  a close-list selection dangles. An older Bob that omits
  `pomodoro_blocks` previews exactly as before.
  Every reported `task_blocks` parent renders once below the item stack as a full
  task card, before the Pomodoro blocks: a picker-status caption
  (`In Progress · sase.md · line 1` with the `@+` chooser glyph and color) plus
  a pink **New** capsule on a dry run (**Created** once committed), then the
  shared diff card with task tinting and no truncation. Covered sub-bullet
  items switch to a compact `↳ Sub-bullet under ^id` header (with ` › SECTION`
  when Bob reports one) and drop the stack and trailing note line; uncovered
  items render as before. Blocks above 24 rows fold quiet runs of 4+ unchanged
  rows into `⋯ N unchanged lines` rows that expand on click (with a
  **Show all lines** action); smaller blocks never fold. A single sub-bullet
  names its parent in the status and summary (`Preview → sase.md › ^id`);
  without `task_blocks`, an older Bob previews as before. Transfer roles add **Merge
  target**, **Merged**, or **Moved** capsules; moved captions name the source. Tombstones
  fold removed runs, and `section_blocks` render a section target before tombstones.

Bob-annotated requirements replace the checkbox with one teal diamond (hollow pending,
filled met, faded moot/excluded, slashed dropped, carried arrow); indentation shows
depth, met text is muted, dropped text struck. Diff gutters, washes, removed-line
treatment, and source bytes stay intact; without `req`, checkboxes render normally.

## Deterministic scheduling

The preview path assigns a fixed `BOB_PRIORITY_ROLL_SEED` per draft lifecycle
  (reset on capture or discard), deriving item-specific
  rolls for batch drafts.

## Completing tasks with `!`

A capture item that is exactly `!note:block-id` completes that existing open task
without closing a Pomodoro, with the ledger effects of `x!N`, `bob task
reconcile`, and Ctrl+Enter. Bulk works one `!` item per blank-line-separated
block; any failure rolls the whole batch back.

The completion preview card shows the struck task (`[*] → [x]` with Bob's clean
task text struck and dimmed), one row per closed embedded subtask, one row per
descendant left open, the ledger effect named per entry (`Strikes/Struck its Task
Link in CAPTURE`, with ` (completed)` for completed entries,
`Moves/Moved its Task Link SASE → CAPTURE, struck`,
`Task Link already in PLAN; drops/dropped the SASE copy`,
`removes/removed empty SASE`), and one row per unblocked dependent — with
`list.bullet.indent`, `timer`, and `lock.open.fill`/`lock.fill` fact rows under
a green `checkmark.circle.fill` seal (`Already done — nothing to change` in gray
for the idempotent no-op). A dependent Bob linked into the predecessor's slot
renders with the Next tint, a trailing destination capsule (`→ FIX`,
`→ new BOB · next up`), an `added ^id` caption when Bob minted its block ID,
and an `inbox` capsule when it lives in an inbox file; a recovered dependent
renders secondary with a reason caption (`Ready · not planned today`); a
dependent that stays blocked renders muted with `lock.fill` and a
`stays Blocked · …` caption. An older Bob without `text`, `struck_in`, or
`dropped` keeps the count-based ledger wording and the local task-line text.
The footer action is **Complete** and every fact joins VoiceOver.
Notifications read `Completed: <task>` (`Completed N tasks` for an
all-completion batch) with `sase.md · unblocked <name>` bodies, plus one extra
line when anything was linked (`🔓 Next in FIX: <task>`,
`🔓 3 linked → FIX: …`) or the breaker fired. Open Note(s)
includes the daily note whenever the ledger changed or any successor was linked.
An older Bob without `task_complete` keeps the standard card.

## Saving links to your reading queue

A capture item that is exactly one bare link (alone, one per line in a pasted
URL list, or mixed with ordinary tasks in a blank-line-separated batch) queues
that link for the reading queue instead of becoming an inbox task. Bob
classifies the URL, checks the library without touching the network, and
reports `not_found`, `in_library`, `in_intake`, `clipping`, `duplicate`,
`legacy`, or `unknown`; real runs stage a durable ref job that a background
worker clips, while dry runs preview without staging.

The reference preview card shows the display URL (or the library path when the
link is already known), Bob's own detail line for the link state, an
`Article`/`PDF`/`arXiv` chip (or the reading-state chip
in the library), and — on queued items — the inbox fallback hint naming where
the task goes if clipping fails. The footer action is **Queue** for a queued
single link and **Done** for an already-known one; batches keep **Capture**.
The editor underlines the whole link in the link color via the `ref_url` span.
Notifications read `Queued for reading: <link>` (or `Already in your library:
<title>`), and Control-Return opens the note or intake PDF only for
`in_library` and `in_intake`, using Bob's landing data; a queued link opens
nothing. Command-Return is the editor alias. Queueing can be turned off per draft with
`bob capture -R/--no-ref`. The queued job is filed by `bob` in the
background; the app never touches the network.

## Successor offers

On `!` completion, `x` close, and project captures, Return opens Bob's grouped
successor offers in Bob's order and wording. Relation headings name the next task;
project offers show the new project and its `^prj` task.

Rows start unselected (Leave, Pull in, Done, Cancel); buttons show
`Pull In {a}`, `Close {n}`, or both, outcomes `✓ Done` or `⊘ Cancel`, and the
strip shows Bob's consequence or refusal. Cancel reasons offer
`USED BEFORE` and `LINK` bands; see
[Keyboard](keyboard.md#successor-choices), [Log Recall](https://bobs-org.github.io/log-recall/),
and [Wikilink completion](wikilink-completion.md). Unavailable bands hide. `@route`
previews up to five offers with tag, lane, destination, and fold; Shift-Return
returns without writing; status changes route. Space toggles;
Tab toggles and advances; Shift-Tab moves back.
`nothing_to_pull_in` shows `Nothing ready in ‹route›`. Without a chooser,
muted lines explain status. Relation picks notify once; diffs link, successors unlock,
and project picks count as Task Links.

Control-J toggles one jump successor (`Jump` capsule, footer chip, `↗ S` suffix).
The pin survives marks, verdicts, filters, and refusal reopens, firing on commit.
While pinned, Control-Return acts like Return. Bob's landing overrides open notes,
falling back to them if lost.

Pending requirements precede offers, grouped by owner and indented by Bob's depth.
Rows, header, and filter use teal diamonds. Default **Met with task** stays hollow
until closing. Staged Drop slashes the diamond and strikes text; Own task and Pull in
show arrows. Met leaves descendants open; Drop/Carry folds them. Requirements never
tick independently. See [Keyboard](keyboard.md#successor-choices) for keys and
[Protocol](protocol.md#successor-verdict-and-jump-submission) for refresh and receipts.

## Project-note moves

Move bullets (`- ^id`, `- :id`) show a `↪ Moves N tasks from cash.md` band
above Links and Offers: status, title, `^id`, Bob's detail, and repair counts.
VoiceOver reads those details. Ghost titles never enter the draft; `:` lane
changes add `becomes Next`. Edits hide ghosts until preview catches up.

`- ^^` adds Bob's `choose from cash.md's N open tasks on ↩` ghost and
`↪ Asks about…` band. Return opens the [Move card](task-pickers.md#move-card)
before writing. The ghost requires the matching draft and exact `^^` range.
A move-less hint teaches `- ^` and `- ^^`.
Offers show `moved from cash.md`. Notices read `Created cash_goog_exit`:
`moved N tasks from cash · K linked under ADMIN` when links were added.

## Inbox routing

When a matching preview reports a capture changing an inbox task's status,
the preview adds an `Inbox · … · ↩ choose where it goes` row. Return opens
the route card before writing — after the successor choice when both are
needed. The card shows each changed task with Bob's available areas and
open projects: destination path, parent, project status, Blocked mark.
Filter locally, then Return moves the task, Shift-Return keeps it in its
inbox. Control-Return moves it and opens the capture notes. With multiple
tasks, answer one at a time; the previous destination stays highlighted
when available. Escape goes back one task — from the first, to the earlier
successor card when present, else the unchanged draft. If Bob refuses a
move, the card reopens on that task with Bob's reason. If the task changed
since the preview, the card closes and Return asks Bob for a fresh choice.
The success notice names the destination used, or that the task stayed in
its inbox.

## Relationship rows

Preview shows one `⛓ depends on · Buy shoes · foo.md ^bar · Ready → In Progress` or
`🧱 blocks · Do cleanup tasks · job.md ^cleanup · Next → Blocked` row per
relationship, in `dependency_updates[]` order. Already-present rows say
`already depends on` or `already blocks`; project-resident counts remain on the
block row. Absorbed plain links render one
`🪢 Replaced the link to "Plain peer"` row each under the ⛓ / 🧱
row, in `absorbed_plain_links[]` order. Managed Depends-On/Blocks
Markdown is omitted from task cards while these rows are present.
A `task_dependency` item uses an owner header (text,
note, block ID, status) ahead of the related task cards, omitting
its repeated line when covered. Success notifications name
the owner and relationship over the route label. Consumed links carry
Bob's session name, time, state, action, and removal flag; deleted sessions
and removed lines render red. A dependency-only action is never labeled
"Create task". Bob supplies the `&` and `*` editor spans; Swift never
scans either sigil. Older Bob payloads keep their legacy preview copy.

## Relation rows (`~` / `~~`)

Preview shows one `🪢 links to "Design a retry policy" · see   sase.md ^retry-design`
or `🪢 "Ship the sase blog" now links here · next step   sase_blog.md ^prj` row per
edge, in `relation_updates[]` order. Relabeled rows say
`🪢 relabeled "Retry design" · next`; already-linked rows say
`🪢 already linked "Retry design"`. A plain `~` / `~~` over a
dependency-tied pair says `🪢 Already tied by a dependency "Owner"` instead
and counts as no link. An archived
target appends the muted `· archived: LINKED FROM shows live only` suffix;
the courtesy mirror is skipped. Managed `**LINKS:**` / `**LINKED FROM:**` Markdown is omitted from task
cards while relation rows are present. Relation rows never render red, consumption, or status arrows. A `||` dry run that would hide a visible label renders
`hides_existing_relation_label` as an amber row; commit appends
`· hid "label" from relation suggestions` to the notification.
Cancel-label drafts add one ⊘ row per `relation_cancels[]` under the 🪢
row from Bob's dry-run message. Skip `relation_cancelled_source` when
that row is present (⊘ tint when the warning is the only cue).
`cancels_source` spans use the cancelled tint. Cancels make submit
`Capture & cancel 1 task`. Complete-label drafts add one ✓ row per
`relation_completes[]` from Bob's dry-run message, then the transition,
ledger, and unblocked rows `!` would print. Skip
`relation_completed_source` when those rows are present (✓ tint when the
warning is the only cue). `completes_source` spans use the complete
tint, distinct from `!`. Completes make submit
`Capture & complete 1 task` (`Capture & close N tasks` when mixed). A
moving close adds a **moves dependents** capsule
(`arrow.turn.down.right`). Preview uses Bob's `dependents.message` unless
it already suffixes the ⊘/✓ row, then `moved[]` (close tint), `stayed[]`
(muted), amber if `target_verdict` is not `accepts`, and
`· move {k} dependent(s)` on submit when anything moved. A complete-label
commit with offers opens the
in-panel successor choice like `!`. `offers_source` candidates and spans
show a `link` / **offers** cue with the source undimmed. The card renders
Bob's message with released-source caveats amber and inverse hints
muted; Swift never derives the outcome.
Success notifications count relations separately: a `~` reads
`🪢 owner now links to "target"`, a `~~` reads
`🪢 "source" now links here`, and batches read
`owner · depends on D · links R`. New relation IDs render as
`🪢 New relation ID · path ^id (source|target)` captions. Bob supplies
the `~` editor spans; Swift never scans the sigil. With `~` but no
`relation_grammar`, the panel shows the calm `This bob predates ~ links;
~ text would be captured literally · update bob` warning: the first ⌘↩
only shows it, the second ⌘↩ submits.

## Similar tasks

When a capture draft will create a new task, the preview card may grow a
**Similar tasks** band at its foot — after every other capture consequence,
never displacing them. Rows come from `bob capture-related` after typing
settles; the app only schedules the call and paints what Bob returned. A
project-note title uses the same band.

The band takes zero pixels unless a match clears Bob's bar: no header,
placeholder, "No duplicates" line, percentages, scores, or spinners. Held
rows stay put while you type and swap only when the settled result changed,
with a 120 ms cross-fade (instant with Reduce Motion) and no height
animation.

A single-item card shows a hairline, a `SIMILAR TASKS` header (or
`SIMILAR RECORDS` when every row is a record) with an optional `+N` capsule
and a trailing `⌘1–2` hint, then at most two rows. Each row is one line: a
`⌘N` keycap, the status glyph, the title with matched words semibold and
tail-truncated, an optional project `folder`, reading `book`, or record
`doc.text` glyph, at most one capsule, then `route · Status` (records show
`dir · Status · field · field`). The locator truncates first, then the
title; capsules never wrap.
Capsules are **Same title** and **Possible duplicate** (warning tint),
**Done 8d ago** / **Canceled 8d ago** (secondary on quaternary), or
**Related** / **Prerequisite** / **Blocked by this** after you act.
Closed titles are secondary.

A bulk draft puts at most one row on each task-creating card, with a leading
`⧉` mark and no header; numbering continues down the stack. If the band would
make the auxiliary region scroll, every band folds to one line before anything
else moves.

Each row is one VoiceOver element, labelled
`<title>, <capsule>, <route>, <status or closed text>`; typing never
announces, and focus never moves to the band. Hover shows the full title
and note path. Setting **Show similar
tasks while capturing** (on by default) hides the band and stops the related
lane.

`⌘1`–`⌘5` focuses that row and opens its action strip; the same key
unfocuses it. In a folded band, `⌘1` shows that row and its strip until
unfocused. The strip lists only the actions Bob offered, always in the order
`~ + & * / ⌫`, with the default preselected. The footer swaps to key hints while a row is focused, naming the default.

| Action | Keys | Draft edit |
| --- | --- | --- |
| Relate | `~` | Appends Bob's `relation_to` at the item anchor |
| Add as note | `+` | Replaces the item's route with Bob's `parent`, or appends it when there is no route |
| Add to it | `+` | Rewrites the record create item into Bob's `@dir/stem` update spelling |
| Needs it | `&` | Appends Bob's `dependency` at the item anchor |
| Blocks it | `*` | Appends Bob's `blocked_task` at the item anchor |
| Open | `/` | Opens the task in Obsidian, keeping the draft |
| Discard mine | `⌫` | Deletes the item's range |

Record rows offer only Add to it, Open, and Discard mine. Defaults come
from Bob: `similar` rows default to Relate, closed rows default to Open,
`possible_duplicate` rows default to Add as note (or Add to it on records),
and `same_title` rows default to Discard mine (or Add as note when the item
has authored children). Every splice is undoable through the native text
view, then runs live preview again; `⌘Z` restores a discarded item.
Focusing a held row after more typing fires the related lane at once and
applies the chosen action against the fresh anchors. When the task is gone,
the band announces "Similar tasks changed" (or "Similar records changed")
and unfocuses. Open keeps the draft and hides the panel. Return is never
intercepted: with no row focused it captures as today.

Each focused row exposes one VoiceOver custom action per offered strip
action; the strip is labelled with the row, the default, and the available
actions. Rows that still need a block ID open the Add block ID prompt
prefilled with Bob's first suggestion (Tab cycles them). Submitting writes
the ID now, before Return, and splices the matching replacement; Escape
cancels with no write and keeps band focus. Open and Discard mine need no ID.

`↓` on the last visible row of an item reveals that item's next hidden
match, up to Bob's limit. Unfocusing the band collapses the reveal back to
the capped rows.
