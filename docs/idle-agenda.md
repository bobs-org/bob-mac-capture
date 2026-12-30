---
title: "Mac Capture idle agenda"
description: "Today's Pomodoro agenda in an empty Bob Mac Capture draft: caching, folds, and keys."
---

## Idle agenda

[![Idle agenda showing today's labeled headline, the running FIX Pomodoro, linked tasks, and upcoming sessions](images/capture-agenda.png#only-light)](images/capture-agenda.png)
[![Idle agenda showing today's labeled headline, the running FIX Pomodoro, linked tasks, and upcoming sessions](images/capture-agenda-dark.png#only-dark)](images/capture-agenda-dark.png)

Synthetic CI render. Open the image for full-size text.

With an empty draft, the panel shows today's Pomodoro agenda below the editor, in
the same thin-material pane as the live preview. It lists the running Pomodoro (Now)
and every future one (Next, then Later), each with its linked tasks at the most
detail that fits below the fixed eye line without scrolling. Unnamed entries show
the derived `homes.label` from `bob capture-pomodoros --tasks` (secondary style)
instead of "Untitled Pomodoro"; named entries keep their authored name and, when
bob supplies a chip, a muted home chip with an area-hue dot. The one-row fold and
the Later strip use the same names. An older bob that omits `homes` is unchanged. Icon links in
those task titles and details display as just their icon, including Keep's `💡` and Calendar's
`📅`, `📹`, and `📍` badges. Text-labeled Markdown links keep their full source text. The `x` and `=`
numbers match the ones `bob` will use: the current entry shows its `x` numbers and
every other open entry shows its `=` lineup number. When Bob reports a future start
on the current entry, its time reads "starts in 10m"; `off_clock: true` adds a dashed
off-clock pill to the Now header. The title line keeps its Worked summary,
with the minutes in a bold, rounded green figure, and adds a dashed
`◌ 1h off-clock` chip when Bob reports off-clock minutes in
`completed_summary.off_clock`.

Requirement children carry one teal mark from Bob's optional `req` annotation. Hollow
means pending, filled means met, faded means moot or excluded, slashed means dropped,
and an arrow means carried. The mark replaces the leading checkbox text; indentation
shows depth, and VoiceOver names the state and exact level. Met text is muted without
a strike; dropped text is muted and struck. Without the annotation, lines render as
before, including ordinary checkbox text.

## TODOs

An unfinished [TODO](https://bobs-org.github.io/task-todos/) in a task looks as it
does in Obsidian: `TODO:` or `TODO(bryan):` is bold navy on gold, and the text after
it is warm italic. Task titles, notes, requirements, checklist rows, and recipe lines
carry the marks, and so do the titles under **Later today**.

A gold pill such as `TODO 2` follows the task's title and counts its whole block, so it
still shows when the task folds to one line. On an open task tagged `#agent` it reads
`⚠ TODO 2` with an orange ring. A TODO in a closed task is faded and has no pill.
VoiceOver adds `2 TODOs`, or `#agent task with 2 TODOs`.

Bob finds every TODO, so the agenda marks exactly what Obsidian marks: `TODO` without
its colon stays plain, and so does a note under a Pomodoro, which belongs to no task.
An older bob draws plain text. The [draft](agent-todos.md#draft) and its
[live preview](agent-todos.md#preview) look the same.

## Task marks

Resolved task rows (full, folded one-line, duplicate, and **Later today** rows) and
visible subtask lines show Obsidian's task marks right after their title, in draw
order: the active agent's robot and `@machine`, the TODO pill, the two planning marks
(`🔓` unblocked today and `🔑 N` frees `N` others), and the dashed `off` chip for
off-clock tasks. Bob computes the row's own marks in `capture-pomodoros --tasks`
(`marks`); the app only draws what Bob sends and skips any mark it cannot draw. An
older bob without `marks` keeps today's layout and legacy TODO pill.

The two [planning marks](https://bobs-org.github.io/task-link-marks/#mark-planning)
need every task in the vault, so they arrive on the independent `bob walks` report as
[`link_marks`](https://bobs-org.github.io/walks/#link-marks) without delaying the
agenda. The app paints the agenda immediately with its own marks, then merges
same-day `link_marks` into matching plain and deferred (`#`) Task Link rows — repeated
links included — by day, ledger line, vault-relative note path, and block ID, sorted
by Bob's `order`. Embeds (`![[…]]`), closed or unresolved rows, subtask lines, and
**Later today** rows never receive planning marks. A moved row whose line no longer
matches, wrong-day data, or a missing or malformed `link_marks` list leaves the
agenda's own marks and the rest of the walks report intact. Planning-mark refreshes
preserve manually expanded fold units, and a failed `bob walks` refresh keeps the last
good same-day planning marks alongside the walk marks.

The robot uses a fixed box with a corner pip so state changes never shift the row:

- **Needs you:** accent robot with a `?` pip in a 14% accent capsule.
- **Failed:** red robot with an `✕` pip.
- **Ready for review:** green robot with a `✓` pip (amber `✓` when evidence is missing
  or a task change was missed).
- **Held, claimed, or queued:** quiet robot with a hollow ring pip.
- **Running:** quiet robot with a solid dot pip.
- **Checking:** quiet robot with a dashed ring pip when the last sighting is over 25
  minutes old, unreadable, or far ahead.
- **Armed for dispatch (`#agent` with no active run):** `@machine` alone, with no
  robot. An unconfigured machine renders in amber with a dotted underline.

Titles wrap or truncate before marks give way. When space is still short, a robot mark
drops its `@machine` text and keeps the robot; an armed task keeps `@machine` because
it is all there is. Marks never add height, never animate, and are never selected or
copied. Hovering any mark shows Bob's label, and VoiceOver speaks each mark's label on
the row.

While the panel is visible, one local timer waits for the earliest future `then.at`
transition Bob supplied so a Running robot turns into Checking on time without asking
Bob again. The timer cancels on hide and rechecks on show, wake, clock change, and
snapshot replacement. A snapshot update that changes only task marks preserves any
manually expanded fold units instead of collapsing them.

## Sync conflicts

One red row sits above the agenda while [vault sync](https://bobs-org.github.io/conflicts/)
has set aside a change that needs your answer. It names a single change and its note, as in
`Lost in sync: Order seed trays · garden`; several read `3 changes set aside by sync`.
The agenda folds to make room, so the editor stays where it is.

Click the row or press Shift-Command-C to answer in Obsidian. The panel hides and
keeps your draft. The key also works while you type, when the row is hidden. With
nothing to answer, it says when Bob last checked. The row never changes a note: only a
key pressed in Obsidian's Conflict Card does. Without the
[Bob Conflicts](https://bobs-org.github.io/reference/plugins/bob-conflicts/) plugin, run
`bob conflicts` in a terminal, as the row says.

When sync has stopped, the row says so even with nothing to answer, and **Runbook**
opens the steps that finish the merge.

A row with a dashed outline is the last list Bob gave, marked `last checked 09:32`,
because later checks failed. An open conflict never disappears because a check failed.
If Bob cannot say whether anything is open, the row reads `Sync conflicts not checked`.
Hover for the reason.

Turning off Settings › Agenda hides the row. The
[menu-bar badge](diagnostics.md#sync-conflict-badge) stays.

## Walk attention

The title row's trailing edge can show bare monospaced `s`, `t`, `w`, `a`, and `b`
marks with small hue dots for review, Today, lane, agent, and bank attention, always
in that order. Bob decides whether each mark appears: the family must be available and
need attention for today. The dots use the same default tier hues as the Obsidian
walker selector.
The `s` mark appears whenever today's available review walk has a row `]s` can land on,
including ROTTEN upkeep and the POST closeout. Its dot uses the first due tier's hue:
PRE, REF, and POST are cyan, GMAIL and NEW are red, REVIEW is blue, and ROTTEN is
orange. REVIEW is the group of due tasks whose agent waits on you, and REF is the group
of due reading tasks. The mark shows Bob's walk
count (falling back to the commitment count from older Bob versions); `b` shows its
waiting-row count. `w` shows how many lane tasks sit over their caps: Bob's
`counts.excess`, the fewest task changes that silence `w`. For example, WIP 11/10 and
NEXT 22/20 show `w 3`. Older Bob versions without that count show a bare `w`. Calm or
unavailable families leave no placeholder. Marks can appear with any idle title row;
`s`, `w`, `a`, and `b` can show while today's agenda is loading.

The `t` mark appears when the TODAY badge is red, in the same red as `w`. Its count
is Bob's `counts.excess`: how many counted links to take off today's plan to reach
the limit. TODAY 12/10 shows `t 2`; at 10/10 the badge is magenta and the mark is
gone. Hover help and VoiceOver say `Today: 12/10 links · 2 over limit`. `t` counts
planned links rather than walk stops, so Obsidian's `]t` can have nowhere to land
while the badge is red. See [walk attention](https://bobs-org.github.io/walks/#t-today)
for the shared rule.

`t` arrives inside the agenda itself, as `today_walk` beside `plan_budget` in
`bob capture-pomodoros --tasks`, so the mark and the badge always change together.
The app shows it only when its links and cap equal the saved budget's and that
badge is red. It needs no walks report: a loading, stale, or failed walks request
leaves it alone, and a report that carries a `t` of its own is ignored. A stale
same-day agenda keeps the mark and badge as a pair. Older Bob versions without
`today_walk` show no `t`.

The `a` mark counts the open tasks whose agent is waiting on you. The dot takes the
most urgent group's hue: the system accent when an agent needs you, red when one
failed, and green when all of them are ready to review. Hover help and VoiceOver say
which, as in `Agents: 1 needs you · 1 failed · 3 to review`. Running, queued, and held
agents show no mark. The count is Bob's `counts.tasks`, the number of stops Obsidian's
`]a` makes; the mark itself opens nothing and answers no agent. See
[walk attention](https://bobs-org.github.io/walks/#a-agents) for the shared rule.

`a` arrives as `agent_walk` in the `bob walks` report, beside the `walks` array that
carries `s`, `w`, and `b`. The app shows it only with a tier it knows, a label, and a
positive count, and ignores an `a` inside the array. Older Bob versions without
`agent_walk` show the other marks and no `a`. A change to an agent note refreshes the
marks like any other vault change, so the count can briefly trail Obsidian's.

`s`, `w`, `a`, and `b` all come from the `bob walks` report. That request has its own
Bob process lane, so it does not delay the agenda.
The app prefetches it after the agenda request, reuses fresh cached marks on show,
and refreshes on show when dirty, never fetched, or at least 60 seconds old. Relevant
vault changes use the agenda's filter and a trailing delay of 2 seconds while the
panel is visible; while hidden they only mark the marks dirty and the next show
refreshes. Submit, wake, unlock, day or clock
change, and Recheck Bob refresh immediately. A failed refresh keeps the last good
same-day marks; Settings reports the error. Older Bob versions without `walks` show
no `s`, `w`, `a`, or `b` marks and report "Upgrade bob for walk marks" in Settings.

## Keep mark

When Bob's `gkeep status -f json` report says `keep.indicator.show`, the idle
title row shows a gold lightbulb and the number of Google Keep notes waiting for
`bob gkeep pull`. It appears in the same cases as the Obsidian footer's Keep
segment because both render Bob's `keep.indicator`; the Mac does not recalculate
the count or visibility rule. Fresh counts use an outline bulb and gold-tinted
capsule with dark gold text, matching the footer's light yellow pill; stale
counts use a quiet outlined bulb and dashed capsule, and an expired sign-in
uses a slashed bulb without a count. Hidden and unsupported reports leave no mark.
The capsule surface and border are Obsidian yellow at the footer's
translucencies, kept separate from the dark gold count ink so the count holds
4.5:1 contrast.

Hover help shows Bob's explanatory lines, the checked time for fresh counts, and
the pull command where it applies. The mark is read-only: use Obsidian or the
terminal to pull notes or renew sign-in. It can appear beside the walk marks and
while the agenda is loading, but stays hidden while typing or when Settings ›
Agenda is off. The combined title row speaks Bob's indicator label after the walk
labels.

Keep status has an independent `gkeep-status` process lane. Launch and Recheck
Bob read the cached status; a visible panel show asks Bob for a refresh when the
store is dirty, has not read yet, or is at least 10 seconds old (10 minutes
while Keep is unconfigured). While visible, the store follows Bob's
`next_check_at`; hiding cancels its timer. Wake, unlock, and clock changes mark
the cache dirty, and a day change drops the old mark. The store validates each
successful read on the current app day (`readDay`): a new read today honors
Bob's `indicator.show` even when the observation (`checked_at`) is yesterday or
absent, and `checked_at` only feeds the fresh `Checked HH:MM` help line. A failed
refresh keeps the last good same-day mark and reports the error in Settings; a
failure never revives yesterday's cache. Older Bob versions without
`keep.indicator` show no mark and report "Upgrade bob for the Keep mark".

## Gmail mark

The title row ends with the envelope pills from Obsidian's status bar. A red sealed
envelope counts the email tasks that are new or have a reply. An orange opened
envelope with a dashed border counts the ones that are due again. A pill with
nothing to count is absent and leaves no gap, so on most days you see one pill or
none. They sit after the Keep mark, red first.

Hover help is Obsidian's tooltip: the count in words, up to three tasks such as
`↩ Ada · 9d — job`, then `+N more`. VoiceOver reads only the count in words, after
the Keep label. The pills are read-only: use Obsidian to go to a task.

Bob supplies the counts and every word as `gmail_tasks` in the `bob walks` report;
the Mac computes nothing. See
[Gmail tasks](https://bobs-org.github.io/walks/#gmail-tasks) for the report and the
[Gmail task indicator](https://bobs-org.github.io/mail-link-marks/#gmail-task-indicator)
for what counts. The red count is often larger than the `s` mark's email tasks,
because it also includes replies on tasks the review skips, such as Blocked ones.

The pills arrive and refresh with the [walk marks](#walk-attention), so an edited
mail note updates them like any other vault change. They can show while the agenda is
loading, and hide while typing or when Settings › Agenda is off. A failed request
keeps the last good same-day pills. A report that says its scan failed hides them, as
does yesterday's report. Older Bob versions without `gmail_tasks` show the other
marks and no envelope.

The capsule is the Keep mark's, with red and orange from the work badges and darker
inks that hold 4.5:1 contrast.

Directly under `Today` sits the Gap Time day ribbon when bob supplies a
supported same-day `day_span` block with a span. Red marks counted Gap Time,
and green marks Worked time. Its hero line leads with Bob's settled total
(`Gaps 1h 35m`) in a matching bold, rounded red figure, followed by tracked
coverage and the number of noted gaps. Partial quality replaces coverage
with the orange diamond. While a gap is open, the right side keeps the neutral
`┄ 23m open` fallback and Bob's `display.open_hint`; the live gap never turns
orange or red. When Bob supplies `day_span.start_now`, that right side shows
the bare-start cost and projected total in red, such as `= now +27m → 2h 02m`.
Channel gap labels are red too. Zero or missing minute values stay uncolored.
The app selects the first step whose
`through` minute covers the live wall minute; Bob remains the source of the
start and Gap Time values. The full row's `ViewThatFits` ladder drops the fill
hint, then `now`; the compact row omits the hint. Help includes Bob's tooltip
and the accessibility value includes Bob's spoken step. A missing, malformed,
refused, or expired step keeps the older-Bob open-gap fallback.
Settled totals always come from Bob's `display`; the open gap extends beyond
the settled span and never joins settled minutes or coverage. Live minutes
and the live edge advance one whole minute at a time from Bob's offset-aware
`as_of`; a backward clock never retracts below the snapshot, and yesterday's
row hides on rollover. Missing span, `not_started`, `none`, missing/null
`day_span`, and unsupported block versions draw no row. Unknown states
decode neutrally without a live state.

The full form uses a recessed channel: session fills make gaps visible as
unfilled stretches, and a fine seam separates touching sessions. Worked
sessions use Bob's theme hue, off-clock sessions have a low-opacity fill and
dashed inset outline, and a running session uses the Now color. Bob-labelled
gaps carry duration labels inside the channel only when the measured label
fits. Hollow 5-point rings mark the slices Bob assigns to gap notes; a ring
moves to the leading side of a colliding label when it fits, otherwise the
label takes priority. The open tail is accent-tinted and dashed through the
live edge, with a now marker and an hour axis beneath it. Edge labels align
inward, and the shared timeline layout hides hour labels that would overlap
an edge label or a neighbor. The compact form summarizes the same settled
totals on one line.

The ribbon shows even with no open groups, stays fixed after title and before
headline, never joins group folds, and tries its compact form before the
existing group/Calendar/Later-today fold ladder. It ticks each minute only
for a present, same-day, valid live running/open-gap ribbon, without rereading
the vault or requesting Bob. Warnings surface through help and
accessibility; the row is one accessibility element labelled exactly with
Bob's `display.summary`, with advancing live minutes in its value. An older
bob without `day_span` draws no ribbon; Gap Time records absence of sessions,
not idleness, and hints and rings are read-only, with no clicks or copy
actions.

Below the ribbon sits today's Daily Headline when bob supplies one: a
small-caps `HEADLINE` label leads the headline — the same word as the daily
note's `**Headline:**` slot — followed by bob's `headline` display text from
`capture-pomodoros --tasks`, verbatim and semibold. The text wraps under
itself, never under the label, to at most two lines with tail truncation;
hovering shows the full text. It shows whether or not Pomodoros exist, stays
on a stale-but-same-day snapshot, and never shows yesterday's headline
("Loading today…" until the refresh lands). An older bob that omits
`headline` draws no headline row.

Below the headline sits the single saved `TODAY N/C` badge; its cap comes from
bob's plan config. An older `bob` that omits `plan_budget` simply omits this row.
With snoozed rows waiting, the row adds a separate `alarm N` chip that counts
all asleep, due, and blocked rows; the `TODAY N/C` wording, cap, coloring, and
close-list index never change. A snoozed-only payload without a budget still
shows its band below; no cap is invented.
A typed capture preview still shows the proposed budget for that draft.
Plan-config edits appear on the next ordinary agenda refresh, including the next
panel show.

- Later today band. After the Later strip (or after the other content when
  there is no strip), the band shows today's snoozed tasks from Bob's additive
  `snoozed` block; an older `bob` without it shows no band, and yesterday's
  payload stays hidden under the existing date guard. The header is a dim
  `Later today`; rows are compact, such as `alarm 19:00 Fix the sink · in 3h 28m`,
  with tabular times. Asleep rows wear subdued indigo with a live countdown,
  due rows wear amber `due · waking`, and blocked rows wear muted
  `waits on prerequisites`. Nullable or invalid times and unknown states stay
  neutral. Text and VoiceOver carry the state without relying on color. The band
  shows even with no Pomodoros, no budget, and no Calendar band. Fresh wakes add
  a trailing amber `alarm woke 15:32` to the matching agenda task headline when
  its `woke_at` is same-day and under sixty minutes old; at sixty minutes the
  accent leaves, and future, malformed, or prior-day provenance never gets one.
  The accent survives the task's one-line fold and never invents task rows in a
  group-only strip.

- Freshness and caching. `bob` owns every fact via
  `bob capture-pomodoros --format json --tasks`; the app caches the last good
  snapshot in memory and revalidates it on launch (prefetch after prewarm), on
  filtered vault events (visible `.md` notes, the Tasks-plugin filter, and the
  `.bob/themes/` journal — never `.git/`, attachments, or other settings churn),
  on every panel show
  (stale-while-revalidate, replacing the old per-show spawn), after each successful
  submit, after the app's own theme hide/unhide write, on wake, unlock, day change,
  and clock change, and fresh after Recheck Bob
  or a `bob` executable or directory change. Named entries wear one theme pill per
  component from bob's entry `themes` refs (the one-row fold wears swatches);
  home dots are unchanged, and an older bob without entry `themes` renders the
  plain name. One refresh flies at a time with at most
  one follow-up; byte-identical output publishes nothing. A snapshot whose date is
  not today is never shown ("Loading today…" until the refresh lands); a failed
  refresh keeps the last good agenda and marks the title row "Couldn't refresh". An
  older `bob` without `--tasks` hides the agenda and serves the running count
  for `x`/link close lists, but leaves `x=` unassisted, until Recheck Bob or an
  executable change.
- Snooze wake. An app-owned scheduler runs `bob snooze wake -q -f json` five seconds
  after Bob's advertised instant even while the panel is hidden or Agenda is off. It
  uses a separate non-cancelling process lane, refreshes agenda facts after each settled
  attempt (including deferred, skipped, and failed ones), and lets Bob enforce
  writer-host pinning. Only `woke` and `nothing_due` retire or retime the schedule:
  `deferred`/`skipped` replies carry a prospective `next_wake_at` that proves no write,
  so the due target keeps its reserved 60-second retry until fresh agenda facts retire
  or retime it. Re-applied snapshots with an unchanged `snoozed` block (timer and
  lifecycle callbacks, byte-identical refreshes) never overwrite a settled outcome. Day
  rollover drops the old day's facts and invalidates in-flight result authority. If an
  older `bob` rejects the wake command, the scheduler disables itself for that client
  session; the agenda still works, and Recheck Bob or replacing the executable retries
  the capability.
- Calendar band. Between the Now groups and the Next/Later ones (right under the
  title rows when nothing runs), the band summarizes today's calendar from bob's
  additive `events` block; an older `bob` without it shows no band. The header names
  the focus event ("Standup at 13:00 · in 38m") with the remaining count, total
  minutes, and sync stamp ("4 left · 2h 30m · ↻ 08:02", with the weekday when the
  stamp is from another day). Event rows show the time, a home-hue dot (hollow and
  dashed for off-clock events, with a dashed "off-clock" capsule), the title
  (italic and dimmed for Maybe/free rows), a quiet buffer capsule ("−30m +15m",
  tinted with the event hue while its buffer is in progress) when the event
  reserves one, a join button when the event carries one,
  and a trailing countdown; the focus row also wears the `=meet`-style fit draft.
Each row with a calendar URL also carries an Event note action that opens
[Event notes](event-notes.md) for that event. Started and ended rows with an
event token and missing filed state also carry a focusable **Notes** action
that opens [Meeting notes](meeting-notes.md) for that event, including x/DONE;
filed, future, cancelled, unknown-state, absent-state, and ID-less rows offer
none, and a filed receipt refreshes the band so the row loses its Notes action.
  VoiceOver adds the buffer facts ("30-minute buffer before and 15-minute buffer
  after, holds 11:30 to 13:15"). A quiet gap row ("38m free · =7 fits") precedes
  the focus, and a collision ("BOB runs 10m into Standup", or "BOB runs 5m into
  Lunch's −30m buffer" when the overlap sits wholly inside one buffered side)
  paints amber. The band folds `full → compact` (header
  and focus row behind a `+N` chip) `→ oneRow` (header plus "then 1:1 13:30 · +2")
  after the Later groups fold; ended rows stay hidden behind a "+M earlier" chip
  until expanded. When no timed event is upcoming, any all-day row remains above the
  quiet "Calendar clear for the rest of the day" row. Command-J joins the focus event
  from an empty draft.
  The band's countdowns tick every minute. While the agenda is visible, one extra
  agenda refresh fires at the earliest Calendar boundary or Bob's advertised
  `snoozed.next_wake_at`; the latter is parsed with its RFC 3339 offset and lets the
  band paint `due · waking` before the independent wake at target plus five seconds.
  A decorative day
  rail runs from the current hour through at least three hours and extends through the
  last remaining event or running session, extending through buffered ends. It
  shows hour ticks, filled event capsules, dashed off-clock capsules, dotted
  Maybe/free capsules, thinner buffer wings fused to each buffered capsule (in the
  event hue, dashed when off-clock, outlined in the hue while the buffer is in
  progress), the pink running-session
  sublane, a now hairline, and the first gap (over buffered spans, so it agrees
  with bob's gap) when it has room; VoiceOver gets these
  facts from the event rows instead. MEET group items linked to an Event Task show a
  time chip (with the buffer label appended) instead of the bold span.
- Folding. Detail fades with distance: Later today folds `full → summary` first,
  before every group and Calendar fold. Its summary is one row — an alarm icon beside
  text such as `2 later · next 19:00` — and never disappears while rows remain; with
  only blocked rows it reports `2 later · blocked` without a fabricated next wake.
  Its chip expands the band in place. Then the farthest Pomodoros lose their logs
  first, collapse to one line per task, one row per Pomodoro, and finally into a
  Later name strip. Every fold leaves a chip (`⚒ 3`, `🗓 2`, `🥀 1`, `+5 lines`,
  `4 tasks`) that expands that unit in place; expansions reset on hide and on
  snapshot change, and pinned units may overflow with a scroll and an `N more` cue.
- Transitions. No animation on show — cached content is in the first frame. The first
  keystroke dims the agenda to 35% (100 ms, instant under Reduce Motion) and holds it
  until the preview settles, another owner takes the region, 250 ms elapse, or the
  draft returns to blank; the region then swaps with one height change. In-place
  agenda updates cross-fade (120 ms, off under Reduce Motion); height is never
  animated. Clearing to empty repaints the cached plan instantly and revalidates in
  the background; an in-flight Preview, leftover preview card, error, or pending-list
  notice is retired with the draft so none of them can keep the agenda hidden. The Now
  countdown (`12m left`, `ending now`, `overdue 8m`) ticks at
  minute granularity while the panel is visible. Snooze countdowns and fresh-wake
  accents tick the same way even with no running Pomodoro, so a visible minute
  repaint keeps `in 3h 28m` and `alarm woke 15:32` current without rereading vault
  files.
- Setting and diagnostics. Settings › Agenda toggles "Show today's Pomodoros when the
  draft is empty" (on by default); while off, the store keeps refreshing for the
  close-list bounds but nothing is measured, planned, or shown. The same section
  reports "Last refreshed 14:32", "Couldn't refresh: …", or the old-`bob` upgrade
  hint.
- Accessibility. Each Pomodoro group is one container ("Running Pomodoro FIX, 14:10
  to 14:35, 2 tasks"); the countdown is the header's value, not its label. Task rows
  read "Task 1, In Progress, …" and chips announce what they expand. Return in an
  empty editor never acts on an agenda row, and keyboard focus never leaves the
  editor.
- Signposts. Intervals `agenda-refresh`, `agenda-measure`, `agenda-plan`,
  `refs-panel-show`, `refs-panel-prepare`, `refs-panel-order`, `refs-pull`,
  `refs-refresh`, and `refs-scan`, plus events
  `agenda-unchanged`, `agenda-published`, and `agenda-hold-released` — metadata only
  ([Diagnostics](diagnostics.md#signposts)).

The store behind the agenda runs on the shared Pomodoros lane; see [Architecture](https://bobs-org.github.io/develop/mac-capture/architecture/). Signposts and Recent Activity are in [Diagnostics](diagnostics.md).
