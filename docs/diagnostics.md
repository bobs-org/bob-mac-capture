---
title: "Mac Capture diagnostics"
description: "Menu-bar icon states, Settings diagnostics, signposts, timeouts, Copy Diagnostic, and refs-rank for Bob Mac Capture."
---

Diagnostics are metadata only: status strings, event names, and bounded error messages, never captured text or note bodies. Storage rules are in [Permissions](permissions.md). The Settings rows that display this material are in [Settings](settings.md#diagnostics). Glyph rendering tests are in [Build](https://bobs-org.github.io/develop/mac-capture/build/).

## Menu-bar icon

The only always-visible surface is a purpose-designed monochrome mark: a geometric lowercase "b" (a vertical stem plus a circular bowl, one stroke weight) with a solid bullet centered in the bowl. The bullet is the captured thought — every capture becomes a bullet in the vault. AppKit tints the template image for light and dark menu bars, Liquid Glass wallpapers, and the highlighted (menu-open) state, with no bundled assets. The amber wake beacon is a separate color accessory, so it does not change the base glyph's template tint.

- **Ready**: the bullet-b. Tooltip and accessibility label are `Bob Mac Capture`.
- **bob unresolved**: the bullet becomes a "!". The tooltip reads
  `Bob Mac Capture — bob is not resolved. Check Settings.`, and the menu gains a
  `bob Not Resolved — Open Settings…` row above the healthy items.
- **Wake beacon**: a small amber alarm badge with the unacknowledged delivered-task count in the top-right corner. A separate color accessory keeps the base glyph template-tinted while preserving the badge's amber. The tooltip reads `Bob Mac Capture — N snoozed tasks ready` (or `1 snoozed task ready`), and the accessibility label names the count; the unresolved suffix is kept when both states coexist. Clearing follows the shared acknowledgement lifecycle: panel open, Open, +15m success, 60 minutes after delivery, day rollover, disable, or a change of vault or Bob executable. No stale capture-landed pulse restores a cleared count.
- **Sync conflicts**: a red badge in the bottom-right corner; see [Sync conflict badge](#sync-conflict-badge).
- **Machines**: one colored count in its own badge for each machine to the right of the "b"; see [Machine capacity](#machine-capacity). The amber and red badges stay on the "b". With the [setting](settings.md#agents) off, no machines, or an older bob, the icon is the square "b" alone.
- **Capture landed**: after every successful submit, the bullet briefly swells and
  settles (420 ms). The pulse is skipped when Reduce Motion is on. Pulse frames read the live presentation, so a beacon cleared mid-pulse stays cleared, and the pulse coexists with the unresolved marker and the beacon.

## Sync conflict badge

The red badge counts the changes that vault sync set aside, up to `9+`. It shows `!`
while sync is stopped, also with nothing to answer, and `?` when Bob cannot tell. It
turns hollow while the last check failed, so the count may be old. It sits below the
amber wake beacon, and both can show at once. The tooltip and accessibility label
carry the exact count, as in `Bob Mac Capture — 3 changes set aside by sync`.

While the badge shows, the status menu starts with **Review Conflicts…**, which opens
Obsidian's Conflict Card, and the terminal command `bob conflicts`. **Open Sync
Runbook…** joins them while sync is stopped. The capture panel shows the same thing as
[one red row](idle-agenda.md#sync-conflicts).

The app asks `bob conflicts -f json` on its own process lane: at launch, when the panel
shows, after a wake or unlock, on Recheck Bob, every 60 seconds, and when the
conflict journal or a note with an open conflict changes. Typing never asks. After a
failure it asks again in 5 seconds, twice at most, and then waits for the next minute.
One timeout changes nothing on screen. A second in a row marks the badge as old, and
so does an error that Bob reports itself. A bob without the command shows no badge, and
Settings › Agenda says `Upgrade bob to see sync conflicts`.

## Machine capacity

The menu-bar icon shows one badge for each machine in Bob's `agents.machines`, in that
order. The number is how many default agents that machine could start now. Its color is
the share of the machine that is free, in the same ten steps as SASE's TUI uses for
`cap 20/32` and its usage windows: blue is almost all free, then teal, green, yellow and
orange, down to red.

| Badge | Meaning |
| --- | --- |
| Colored number | Room for that many default agents |
| Colored `0` | A little is free, but not enough for one whole default agent |
| `0` on solid red | The machine is full or over its limit |
| `!` on solid red | SASE's own count is invalid, so new agents are blocked |
| Gray `–` | No answer. It never means zero |

Each badge has its own background, so the counts read on any wallpaper. The badges are
dark on a dark menu bar and light on a light one. The color does not say which machine
it is: the order does, and the tooltip and the VoiceOver label name every machine:
`athena, 1 free, 22% free, 6.25 of 8 in use, 2 queued`.

The status menu starts with one row for each machine in Bob's `agents.machines`, in that
order, below any warning rows:

```text
● athena   11 free    34%   21 of 32 in use
● apollo    7 free    35%   13 of 20 in use   (auto)
● hypnos    4 free   100%   0 of 4 in use     not automatic
Updated 20 seconds ago
```

The first number is how many default agents that machine could start now. The percentage
is the share of the machine that is free, in the same colored badge as the menu bar's
count. A machine with no usable number has no percentage.

With [capacity pacing](https://bobs-org.github.io/agents/#capacity-pacing) on, a solid
`auto` capsule marks the machine that `%sase:auto` would pick now. Saving a capture picks
again, so the two can differ.

| Beside or under a row | Meaning |
| --- | --- |
| `auto` | The largest share free, among machines with room for a whole agent |
| `auto`, with `all full, shortest line` under it | No machine has room, so the shortest line for its size wins |
| `auto`, with `couldn't check capacity` under it | No usable reading, so this is the fallback. A save can check again |
| `not automatic` | Bob's config keeps this machine out of the pick |
| `last check failed` | The number still counts, but Bob skips the machine until a check succeeds |

With pacing off, or every machine kept out, no row is marked. The app removes the mark by
itself at the deadline Bob sends with it. Bob writes every word except the ages, and
[Capacity](https://bobs-org.github.io/agents/#capacity-states) explains each state. A
hollow dot with `no answer` means that Bob has had no reading for three minutes. Its row
says what was last seen and how long ago. The app makes that switch by itself at Bob's
deadline, so an old number never passes for a current one, even when Bob stops
answering. `Updated … ago` is the age of the oldest number that still counts.

The app asks `bob agents capacity -f json` on its own process lane: at launch, when the
panel shows, after the display wakes or the Mac unlocks, on Recheck Bob, and every 60
seconds while the display is awake and your session is active. Those checks may use
Bob's 20-second cache. Opening the menu adds `-r` for a fresh answer, and the rows change
in place. After a failure the last answer stays until its deadline.

### The fleet's total

The [capture panel's title bar](capture-panel.md) shows how much of the whole fleet is in
use: the machines' used capacity and their limits, each added up. The menu bar shows free
room for each machine, and this gauge shows used capacity for all of them. The badge
fills from the left by the share in use, so `73%` is 73% filled.

| Gauge | Meaning |
| --- | --- |
| `CAP 16/56 29%`, partly filled teal | 10 of 32, 5 of 20, and 1 of 4 are in use |
| `5 queued` `CAP 41/56 73%`, orange | Five agents are waiting to start |
| `CAP 56/56 100%`, solid red | The fleet is full |
| `CAP 58.24/56 104%`, solid red | The fleet is over its limit. Only the fill stops at 100% |
| `without hypnos` `CAP 30/52 58%` | `hypnos` has no usable count, so it is in neither number |
| `CAP –` in a dashed outline | No machine has a usable count. It never means zero |
| No gauge | Bob lists no machines, lacks the command, or has not answered yet |

The gauge has the menu bar's ten steps of color, from blue when almost all of the fleet
is free to red when almost none is. The filled part is bright and the rest is a tint of
the same color. A machine counts while its reading is current and its load is valid, so
a blocked machine does not count. A missing machine takes the place of the queue in the
note, and VoiceOver says both. Two or more missing machines, or one with a long name,
are counted instead of named: `without 2 machines`. The gauge adds no check of its own.
It uses the answers described above, and each reading leaves the total at its own
deadline.

### Without machines

With no machines, or with a bob that lacks the command, there are no badges, no rows, and
no `CAP` in the title bar. Settings › Agents then says why, and it also has the
[switch that removes the badges and stops the timer](settings.md#agents).

## Settings diagnostics and Recent Activity

Settings › Snoozed Tasks shows Wake notice status (claim, capability, last receipt, channel, hold reason, verification, queue counts, restored count, failure — metadata only, never task text). Settings › Diagnostics shows the current app status string (selectable; starts as `Starting`), the signing diagnostic (`Not checked` until inspected), and a Recent Activity disclosure of the last 20 timestamped entries (`HH:mm:ss  message`). Each app-status change appends one entry; the list is in-memory only and never contains captured text.

A hotkey registration failure reports `Hotkey conflict` with the Carbon status, `Refs hotkey conflict: …`, `Capture alias hotkey conflict: …`, or `Refs alias hotkey conflict: …`. Highlights takeover conflicts name the chord and action and show a toast once per launch. Recovery is in [Resolve a Mac Capture hotkey conflict](https://bobs-org.github.io/guides/resolve-mac-capture-hotkey-conflict/). Target/route completion problems report `Target cache stale` with the scan error; recovery is in [Fix Mac Capture when bob is not resolved](https://bobs-org.github.io/guides/fix-mac-capture-bob-resolution/).

## Timeouts

Every `bob` invocation is bounded by a 20-second timeout (`BobProcessClient.defaultTimeout`) that terminates and reaps a wedged process instead of leaving the panel waiting indefinitely; a fired timeout surfaces as an actionable `BobClientError.timedOut` that names the timed-out command and never the captured text. Quit cancels every outstanding invocation via `cancelActiveProcess()`. A Bob Refs scan uses its own `refs-scan` lane with a 300 s timeout and never cancels another lane's work. Required commands and guard retries are in [Protocol](protocol.md).

## Completion snapshots

The panel keeps Bob-authored empty-query pools for `+`, `:`, and Go To Tasks (`--goto tasks`), plus the empty `#` and `=` catalogs, in memory only. Entries are keyed by Bob executable, vault, completion context, and local day, with an 8 MiB estimated resident-size limit. The app refreshes on launch, when the panel is shown after the five-second freshness window, after a successful submit, and after relevant vault events. Every relevant event bumps an invalidation epoch even when the store is empty; a reply certifies clean only when its epoch is still current, so a stale in-flight refresh never clears a newer dirty mark. A hidden panel marks the pools dirty and refreshes them when shown; a visible burst coalesces into one follow-up. A partial or failed refresh stays dirty without retrying. Structural lane cost: no new hidden-event work, at most one coalesced visible follow-up, unchanged normal warm-open request count.

Opening Go To (Control-Shift-F, or Control-F in an empty draft) waits for no parse or rewrite. It paints the warm pool and starts at most one open-pool process per scope and card in its own latest-wins `completion-goto` lane, plus one background Notes refresh in `completion-background`; Closed and Archive use the same Go To lane. Filtering and switching back spawn nothing. [Duplicate](duplicate-task.md) shares the pool, the lane and the snapshot, so turning one card into the other spawns nothing either; its Return starts exactly one `capture-draft` on the `task-duplicate` lane, with a 3-second timeout.

## Copy Diagnostic

Capture errors keep the complete draft on screen. **Copy Diagnostic** next to the error copies the exact `bob` error message to the pasteboard (`BobClientError.description` redacts the trailing draft argument).

In Bob Refs, Copy Diagnostic on the load-failed card copies the refresh failure's bounded message; an open-error banner copies its own diagnostic first. Problem scans raise a banner: a warning with Copy Diagnostic for per-PDF failures (the footer can say `+N more · Copy Diagnostic lists them all`), an error with Scan Again and Copy Diagnostic for hard failures.

## Signposts

The app emits `os_signpost` intervals/events (subsystem `org.bobs.bob-mac-capture`,
category `capture`) around hotkey receipt, panel ordering, editor focus, parse,
completion, preview, submit, clip expansion (`clip-expand`, Bob's whole `%c*` reply),
the settled `capture-related` lane, block-ID focus claims, plain-text paste
(`paste-plain-text`), notification scheduling, install-restart notification
requests (`install-restart-notification-requested`), the idle agenda
(intervals `agenda-refresh`, `agenda-measure`, `agenda-plan`; events
`agenda-unchanged`, `agenda-published`, `agenda-hold-released`), Bob Refs
(intervals `refs-pull`, `refs-refresh`, `refs-scan`, `refs-panel-show`,
`refs-panel-prepare`, `refs-panel-order`, `refs-library-publish`; event
`refs-today-skipped`), and the Ctrl+Tab panel switch
(interval `panel-switch`; event `panel-switch-key`), visible in
Instruments' Points of Interest / os_signpost templates. Snippet work adds
intervals `snippet-tab` (warm Tab lookup, expansion, and stop navigation),
`snippet-paint` (post-expansion selection and `⇥ 1/N` pill),
`snippet-picker-open` (Ctrl-G, S / **Edit → Insert Snippet…** through the
initial ranked rows), `snippet-catalog-refresh` (background
`snipstop export`), and four for the [New snippet card](new-snippets.md):
`snippet-card-open` (key to card), `snippet-card-check` (one `snipstop` check),
`snippet-card-save` (Return until the snippet is usable), and `snippet-publish`
(commit and push). None carry trigger names, snippet bodies, or captured text.
Settings › Snippets shows the same metadata-only catalog status as Recheck
Snippets (count and short revision, fallback, or a bounded stale reason).

[Recipe assist](settings.md#sase) records `sase-lsp-start` for each server startup
attempt, `sase-lsp-tokens` for a full semantic token request, `sase-lsp-paint`
for applying token colors and diagnostic underlines, and `sase-lsp-completion`
for a completion request. These intervals carry no recipe text, project names,
or diagnostics. The first paint can precede the server reply. Use `--sase` to
compare them with `keystroke-to-paint`.

[Spelling marks](spelling.md) record `spelling-words` for each
`bob capture-lexicon` run, `spelling-check` for one slice of new words on the main
thread, and `spelling-paint` for drawing the dots. None carry a word.

Capture show and hide add
intervals `capture-prepare` and `capture-dismiss`; the template shelf refresh
adds intervals `templates-refresh` and `task-templates-refresh`; the related
lane adds interval
`capture-related` and metadata-only events `capture-related-unsupported`,
`capture-related-failed`, `capture-related-publish` (settled response changed
the visible rows), and `capture-related-empty` (settled response had no
matches); a unique-prefix type expansion adds the metadata-only event
`capture-type-expansion` with the typed-key-to-apply `latency`; the keystroke
lanes add intervals `completion-refetch` (fallback token-start pool fetch when
the analysis complete was not already at token start), `apply-parse-ui` (main-thread parse application), `picker-index`
(off-main picker row-index construction and filtered presentation, including
the first presentation), `completion-prepare` (off-main place/task-type menu
grouping and initial selection), and `post-submit-first-parse` (the first parse
after a capture commits, wrapping that run's `parse`), plus metadata-only
events `completion-context` (the context bob reported and the lane that ran it:
`origin=analysis` or `origin=refetch`), `keystroke` (one scheduled analysis,
tagged by generation), `keystroke-painted` (its first paint, tagged by
generation with `kind=parse`, `picker`, or `preview`), and `preview-settled`
(the applied dry-run for that generation, tagged by generation); the snooze wake lifecycle adds metadata-only events
`snooze-receipt-read`, `snooze-hold`, `snooze-return`, `snooze-verify`,
`snooze-present`, `snooze-record`, `snooze-action`, and `snooze-withdraw` around receipt
read, hold/return, verification, presentation, the Notification Center record post,
action, and withdrawal, plus metadata-only intervals `snooze-hud-build`,
`snooze-hud-layout`, `snooze-hud-order`, `snooze-hud-chime`, `snooze-hud-announce`,
and `snooze-hud-save` around the HUD show stages and the beacon save. Every snooze event carries public metadata: wake ID, hold or
drop reason, task count, and channel, never task titles. Record posts use
`snooze-record` so one presentation is one `snooze-present`. These, and the bounded
Recent Activity list in Settings, are metadata-only by construction — see
[Permissions](permissions.md#privacy).

Inspect them with:

```bash
log show --signpost --predicate 'subsystem == "org.bobs.bob-mac-capture"'
```

`Scripts/capture-perf-report` turns that output into count, p50, p95, and max
per span, as a table and as JSON. It pairs interval begin/end rows by signpost ID, splits
`completion`/`completion-refetch` by their `completion-context` tag, and joins
each generation's `keystroke` event to its first `keystroke-painted` event
(`keystroke-to-paint`, broken out by paint kind) and its `preview-settled`
event:

```bash
Scripts/capture-perf-report --last 4h
Scripts/capture-perf-report --last 1h --format json --sase apply-parse-ui preview-settled snippet-tab snippet-paint
Scripts/capture-perf-report --last 24h --format json 'keystroke-to-paint' 'preview-settled'
Scripts/capture-perf-report --last 1h --format json snippet-tab snippet-paint snippet-picker-open snippet-catalog-refresh keystroke-to-paint
Scripts/capture-perf-report --last 4h snippet-card-open snippet-card-check snippet-card-save snippet-publish
# Crunch a capture pasted from the Mac without invoking `log`:
/usr/bin/log show --last 24h --signpost --info \
  --predicate 'subsystem == "org.bobs.bob-mac-capture"' > /tmp/capture.log
Scripts/capture-perf-report --input /tmp/capture.log
```

Settings › Snoozed Tasks includes a `Records:` line for the Notification Center
authorization status (`Not requested`, `Denied — enable in System Settings`,
`Authorized`, …). Snooze posts never call `requestAuthorization`; Enable in Settings
is the only prompt.

## Acceptance probe

The in-app probe is compiled into every Mac Capture build and stays off for the
production identity `org.bobs.bob-mac-capture`. It enables only when the running
bundle ID starts with `org.bobs.bob-mac-capture.accept` and that domain has
`snoozeAcceptanceProbe = true`. The accept-noauth scratch identity matches the same
prefix. The probe never parses or writes the vault.

The isolated harness `Scripts/snooze-accept.sh` is the only supported client:

- `up` seeds `snoozeAcceptanceProbe` on the accept domain.
- `probe <command> [args…]` atomically writes
  `$XDG_STATE_HOME/bob-mac-capture-accept/probe/request.json`, posts Darwin
  `org.bobs.bob-mac-capture.accept.probe`, and prints `response-<seq>.json`.
- Commands: `snapshot [png]`, `press <open|snooze15|dismiss|body|row:N>`,
  `hover <enter|exit>`,
  `set <snoozeWakeAnnounce|snoozeWakeChime|snoozeWakeHoldWhileAway|snoozeWakeHoldDuringMeetings|bobDirectory|bobExecutableOverride> <value>`,
  `override <reduce-motion|reduce-transparency> <on|off|system>`,
  `open-sink <on|off>` (on by default in probe mode), `panel <show|hide>`.
- `rebuild --sha`, `adopt`, `idle`, `evidence --since`,
  `shim passthrough|oldbob|off`, `variant noauth|accept`, and `lockwatch` drive the
  unattended accept checks.

`adopt` refreshes the harness's production PID and copied notifier claim after a
production restart. It succeeds only when exactly one production process is live, the
production notifier names that PID, the production defaults domain has no `bobDirectory`,
and `~/bob` contains no Markdown file with `(test, no action needed)`. It prints
`{"status":"adopt","from":OLD,"to":NEW}`, the JSON string `"unchanged"`, or an
`{"ok":false,"reason":...}` result with exit status 1. It reads production state and
writes only the harness's PID and claim files.

`lockwatch` emits timestamped JSON lines with local ISO 8601 offsets and a final
`exit` line. It waits for a screen lock to remain present for 10 seconds, then runs
`adopt` and `guard` before each scratch wake. While held, it records probe snapshots
every 60 seconds, increasing to every 5 seconds once the live wake reaches 3 hours
55 minutes (the four-hour receipt-age limit). It trusts only successful snapshots with
a parsed coordinator queue. When the live wake leaves that queue or the local date rolls
over, it records the snapshot, adopts and guards again, then wakes a replacement and
confirms that exactly one live wake is queued. After unlock it probes every 0.5 seconds
for up to 30 seconds; after the 1.5-second settle, a pass requires the live HUD, matching
wake ID, presenting coordinator, announcement, chime, and delivered record. The pass
line includes lock and unlock timestamps, elapsed unlock time, the passing snapshot, and
PNG path. On timeout it records the last snapshot and returns to `waiting-lock`.

Open in probe mode records the Obsidian URL instead of launching it. Press finds the
live HUD control by `accessibilityIdentifier` and calls `accessibilityPerformPress()`,
falling back to the controller handler only if that fails, and reports which path ran.

## refs-rank

`swift run refs-rank` ranks a `bob ref list` snapshot with the same ranker the panel uses. Ranking rules, NEW, and the Newest timeline are in [Bob Refs](refs.md#tuning). The binary is never bundled: `Scripts/bundle.sh` copies only the `BobMacCapture` product.

```bash
swift run refs-rank [--plan plan.json] [--opens open-log.json]
[--new-marks refs-new-marks.json] [--scope chats]
[--now 2026-10-08T09:00:00] [--tz America/New_York]
[--newest | --daily] [query...] < ref-list.json
```

`--now` accepts a full ISO 8601 time with an offset or a local date-time without one, interpreted in `--tz` (default: the current time zone). Browse mode prints the sections; search mode prints `rank  tier  score (m P W L F R)  state  kind  title` with padded columns (rank 4, tier 9, state 8, kind 7), each followed by its why-here line. `--newest` prints the Newest timeline as `## TITLE (count)  detail`, then `added_at  state  kind  title` rows. `--daily` prints today's PDFs by section and needs `--plan` with a reply that has `daily_refs`. `--new-marks` loads Mac-local NEW marks.

```bash
bob ref list -R all -A -f json -g | swift run refs-rank --newest

bob plan -f json > plan.json
bob ref list -R all -A -f json | swift run refs-rank --daily --plan plan.json
```
