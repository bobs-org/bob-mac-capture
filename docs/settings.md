---
title: "Mac Capture settings"
description: "Settings controls for Bob, snippets, hotkeys, Refs, agenda, snoozed tasks, similar tasks, spelling, tips, stash, templates, launch, notifications, diagnostics."
---

The Settings window is a 620 pt form that scrolls. Section order matches `SettingsView`: Bob, Snippets, SASE, Agents, Hotkey, Appearance, References, Agenda, Snoozed Tasks, Similar Tasks, Spelling, Typing Tips, Go To Notes, Canceled Draft Stash, Saved Templates, Launch, Notifications, Diagnostics. The app owns these controls. Capture grammar, template capacity, and vault mutation stay in `bob` ([thin client decision](https://bobs-org.github.io/develop/decisions/#mac-capture-is-a-thin-client)). Values persist in `UserDefaults` under `org.bobs.bob-mac-capture` unless noted as transient.

Settings opens as a non-activating panel, like Capture and Refs. Opening it from the menu-bar item, the issue row, or Bob Refs brings it to the front on the current Space with keyboard focus, so Control-D works at once, even while another app stays frontmost. It never shows a Dock icon. Command-W closes it.

The window opens no taller than the screen and resizes vertically between 420 pt and unbounded; the trackpad, scroll wheel, and scroller all scroll. Control-D pages down and Control-U pages up by half the window's height, from any field. A slim pinned footer reads `⌃D Down  ⌃U Up`. Panel keys are in [Keyboard](keyboard.md).

Install identity and executable search are in [Install](install.md). Permission grants are in [Permissions](permissions.md). Panel keys are in [Keyboard](keyboard.md). Refs behavior is in [Bob Refs](refs.md).

## Bob

| Control | Default | Notes |
| --- | --- | --- |
| Executable override | empty | Absolute path to a `bob` executable. Relative paths are refused. The app never uses a login shell to find `bob`. |
| Vault path | empty | Passed to `bob` as the vault root when set. |
| Resolved path | `Not resolved` | Read-only. Recheck Bob from the menu-bar item refreshes it. |
| Bob CLI | `Not resolved` | Read-only, monospaced, selectable. Same store as the capture panel's title bar, without the old `bob ` prefix: a stamped version, `Checking…`, `Unknown`, or `Not resolved`. Recheck Bob refreshes it. |
| Bob Mac Capture | the running app's stamp | Read-only, monospaced, selectable. Fixed for this process. Shows `<short>+unstamped` without a stamp, or `Unknown` without a usable plist. |
| Copy Versions | — | Copies `bob-cli …`, `bob-mac-capture …`, and `bob: ~…` when bob is resolved. Home shortens to `~`. The button reads Copied briefly. Never includes the vault path or the environment. |

Candidate locations when the override is empty are in [Install](install.md#requirements).

## Snippets

| Control | Default | Notes |
| --- | --- | --- |
| Snipstop executable override | empty | Absolute path to a `snipstop` executable. Relative paths are refused. Blank uses the first candidate (`~/.cargo/bin/snipstop`, `~/bin/snipstop`, `/opt/homebrew/bin/snipstop`, `/usr/local/bin/snipstop`). |
| Resolved path | `Not resolved` | Read-only. Recheck Snippets, Recheck Bob, and override changes refresh it. |
| Catalog status | `Loading Snipstop catalog…` | Read-only, metadata only: count and a short revision (`12 snippets · a1b2c3d4`), `Built-in fallback · -- → —` when `snipstop` or `snippets.yml` is absent, or a bounded stale reason. Never trigger names or bodies. |
| Recheck Snippets | — | Reloads the catalog in the background. |
| Last publish | `No snippet saved since launch` | What happened to the last [saved snippet](new-snippets.md#publishing), with the same button as its receipt: Commit all edits, Push all, or Retry. Kept until the app quits. |

The capture catalog loads in the background. The first
[SASE recipe](sase-recipes.md) also loads `snipstop export --scope sase`.
Both snapshots share refreshes and retain the last successful export.
Catalog errors stay out of the draft. See [snippet keys](keyboard.md#snippet-picker-keys)
and [expansion rules](capture-panel.md#snippets).

## SASE

| Control | Default | Notes |
| --- | --- | --- |
| SASE recipe assist | On | Starts a local language server a few seconds after launch, or with the first recipe if that comes sooner. Turn it off to keep only Bob’s recipe tint. |
| sase executable override | Empty | Enter an absolute executable path. Blank checks `~/.local/bin/sase`, `~/.cargo/bin/sase`, `/opt/homebrew/bin/sase`, then `/usr/local/bin/sase`. |
| Language server | Not running | Shows startup, readiness with the server version when available, crash retries, or the reason the server is unavailable. |
| Restart server | — | Clears the retry limit and cached project lookups. With no recipe open, the next recipe starts the server. |

[Recipe highlighting](capture-panel.md#sase-recipe-highlighting) requires Bob grammar
52 or later. Capture can still submit drafts when the server is unavailable.

For new tasks, Capture tries Bob’s route as the project. For an existing task
such as `@work+preview`, it uses the route from Bob’s dry run. If the server
rejects a route, Capture uses the default context for that route until restart.
A recipe on a resolved task also gets one background `sase bob preview` lookup
per target and recipe revision. A different project updates the document.
If the lookup fails, the current context stays in place.

## Agents

| Control | Default | Notes |
| --- | --- | --- |
| Machine capacity in the menu bar | on | Shows [each machine's free agent room](diagnostics.md#machine-capacity) beside the menu-bar "b" and keeps it current while you can see the menu bar. Off brings back the square icon and stops the once-a-minute check. The rows in the status menu and the [total in the capture panel's title](diagnostics.md#the-fleets-total) stay. Opening the menu or the panel refreshes both, and a reading that is three minutes old stops counting. |
| Machine capacity status | empty | Transient. When Bob last checked and how many machines it lists, or why it could not. |

The machines come from [`agents.machines`](https://bobs-org.github.io/agents/#capacity) in Bob's config.

## Hotkey

| Control | Default | Notes |
| --- | --- | --- |
| Use production Control-Shift-Command-I | on | Off selects the development/rollback binding Control-Shift-Command-R. Turn it off only when restoring the retired Hammerspoon capture workflow. |
| Active binding | Control-Shift-Command-I | Read-only display of the live capture chord. |
| **Also open Capture with Command-\\** | on | Global. Re-registers immediately when toggled. Off unregisters only that chord. Press it again while Capture is focused to open today's Pomodoro. Press Control-Shift-F right after it to open Go To; Control-F also works when no draft is retained. |

One Carbon handler (`HotKeyRegistry`, signature `'BOBC'`) owns capture (id 1), Refs (id 2), the Highlights-frontmost open key (id 3), Tabs key (id 4), Copy key (id 5), code key (id 6), link key (id 7), capture alias (id 8), Refs alias (id 9), and task key (id 10). Each registration is independent: a failed one leaves the others intact. A conflict reports `Hotkey conflict` (or `Refs hotkey conflict: …`, `Capture alias hotkey conflict: …`, or `Refs alias hotkey conflict: …`) in Diagnostics and Recent Activity; takeover conflicts name the chord and action, and toast once per launch. Recovery is in [Resolve a Mac Capture hotkey conflict](https://bobs-org.github.io/guides/resolve-mac-capture-hotkey-conflict/).

## Appearance

| Control | Default | Notes |
| --- | --- | --- |
| Hold Option to peek | on | Applies live. Holding Option alone fades the Capture panel so you can read the page behind it ([keys](keyboard.md#peeking-behind-the-panel-hold-option)). |

## References

| Control | Default | Notes |
| --- | --- | --- |
| Open Bob Refs with Control-Shift-Command-O | on | Global Refs toggle. Off unregisters that chord. |
| **Also open Bob Refs with Command-/** | on | Global. Re-registers immediately when toggled. Off unregisters only that chord. Editors' Command-/ (Toggle Comment) stops working in other apps while it is on. |
| Preview highlights per page | 5 | Range 1–20 (`RefsNotesPage.sizeRange`). Control-D at the bottom of the inspector preview shows this many more. Also `defaults write org.bobs.bob-mac-capture refsInspectorNotesPageSize -int 5`. |
| In Highlights, open Bob Refs with | Command-O | `Off`, `Command-O`, or `Control-O`. Registers only while Highlights or the override app is frontmost. Highlights' File › Open… keeps its own dialog. |
| In Highlights, show open tabs with | Command-T | `Command-T`, `Shift-Command-O`, `Command-E`, or `Off`. Registers only for Highlights or the override app. Command-T steps aside while Bob Refs is visible so its in-panel Tabs toggle works. |
| Copy key in Highlights | Command-Y | `Command-Y` or `Off`. Registers only for Highlights or the override app, and only while Bob Refs is hidden, so the panel's own Command-Y can open the Copy card. |
| Copy code key in Highlights | Command-B | `Command-B` or `Off`. Registers only for Highlights or the override app and yields while Bob Refs is visible. |
| Copy link key in Highlights | Command-L | `Command-L` or `Off`. Registers only for Highlights or the override app and yields while Bob Refs is visible. |
| Reading task key in Highlights | Control-Return | `Control-Return` or `Off`. Registers only while Highlights or the override app is frontmost and no Bob panel is visible; opens the focused PDF's reading task in Obsidian. |
| Highlights app | resolved name, version, and path, or `Not found` | Choose… is limited to `.app`. Use Default clears the override path. |
| Tell me when Bob updates an open PDF | on | Off suppresses notifications only; footer clauses stay. Caption: "Bob asks Highlights to save your unsaved highlights first; Highlights then reloads the PDF in place." |
| Scan after ⌘S in Highlights | on | Observes Command-S passively and scans the saved library PDF after it settles (`bob ref scan -n -w -p`). Shows "Needs Accessibility" when needed; Settings never prompts. |
| Link hints in Highlights (f / F) | on | Enables bare `f` and `Shift-F` PDF link hints while reading in Highlights (`refsHighlightsLinkHintsEnabled`). Shows "Needs Accessibility" when Accessibility is missing; Chrome Automation is requested only on the first `Shift-F`. |
| Highlights tabs | `Allowed` / `Not allowed` | Live Accessibility grant for reading Highlights tabs. Never prompts from Settings. Ad-hoc builds caption: "Grants reset when an ad-hoc build is reinstalled." |
| Reset Open History… | — | Confirmed. Clears recently-opened rows and frecency. Disabled when no reset handler is installed. |

Toggling these controls re-registers the Refs bindings immediately. Opening, Tabs, inspector paging, and open-PDF update notices are in [Bob Refs](refs.md) and [Bob Refs inspector](refs-inspector.md).

## Agenda

| Control | Default | Notes |
| --- | --- | --- |
| Show today's Pomodoros when the draft is empty | on | Off hides the idle agenda and its sync-conflict row. The menu-bar badge stays. |
| Agenda status and walk attention status | empty | Transient. Never persisted. Shows the agenda's last refresh or failure, and the walks scan's last refresh, failure, or Bob-upgrade hint. |
| Sync conflict status | empty | Transient. When Bob last checked for [sync conflicts](diagnostics.md#sync-conflict-badge) and what it found, or why it could not. |

Agenda facts come from `bob capture-pomodoros --tasks`. Layout and folding are in [Idle agenda](idle-agenda.md).
The `s`, `w`, `a`, and `b` walk marks come from the independent `bob walks` request; this section also shows its last refresh, failure, or Bob-upgrade status. The `t` mark arrives with the agenda.

## Snoozed Tasks

| Control | Default | Notes |
| --- | --- | --- |
| Announce wakes | on | Off discards pending notices and clears the beacon and records, but keeps a healthy claim so auto never falls back to a desktop banner. The wake scheduler runs independently. Applies live; re-enabling never replays IDs consumed while disabled. |
| Chime | on | One soft system chime exactly once on actual presentation. Applies live. |
| Hold while away | on | Hold while the screen is locked, displays are asleep, the session is inactive, or idle for at least 180 seconds. Ordinary app deactivation is not away. Applies live. |
| Hold during meetings | on | Hold during running meetings, including overlapping meetings, until no qualifying meeting is running. Applies live. |
| Wake notice status | transient | Metadata-only: claim, capability, last receipt, channel, hold reason, last verification, queue counts, restored count, and failure. Never task text. |

Defaults are Announce on, Chime on, Hold while away on, and Hold during meetings on. Away means locked, displays asleep, session inactive, or idle at least 180 seconds. When a hold clears, the app waits 1.5 seconds, re-reads `bob`, and checks presence again; a new hold invalidates that timer. A meeting hold ends only when no qualifying meeting is running, using the actual `startsAt <= now < endsAt` span, not travel buffers. Receipts must be schema 1, today, the configured vault, a valid timestamp, and at most four hours old; the beacon clears 60 minutes after delivery, on panel open, on Open/+15m, and on day rollover. If the capture panel is already visible at delivery, the beacon and record count as acknowledged while the notice still follows Announce wakes. Channel precedence is `mac_capture` only for app surfaces; `desktop` and `off` never produce the HUD. Old `bob` without `wake_notice_version: 1` stays on desktop fallback with no claim.

An active wake appears as a non-activating, screen-capture-excluded HUD near the top center of the screen. It names the task or batch, shows Bob's wake time and Today link budget, and offers Open, +15m, and ×. Hover pauses the 12-second countdown. Closing the HUD ends the nudge; its beacon and silent record keep their own clearing rules. See the [wake notice protocol](snooze-wake-notices.md).

## Similar Tasks

| Control | Default | Notes |
| --- | --- | --- |
| Show similar tasks while capturing | on | Shows Bob's similar-task matches after a 350 ms pause. The band stays hidden when `bob` does not support `capture-related`; capture behavior is unchanged. |

Matching and the JSON contract belong to `bob capture-related`; the Mac app owns the settle delay and row presentation. See [Protocol](protocol.md#optional-commands) and [Capture previews](capture-previews.md).

## Spelling

| Control | Default | Notes |
| --- | --- | --- |
| Check spelling while typing | on | Puts red dots under likely typos in the draft and counts them in the status line. Off hides both at once. Needs a `bob` with `capture-lexicon`. |

Nothing is ever corrected for you. See [Spelling marks](spelling.md).

## Typing Tips

| Control | Default | Notes |
| --- | --- | --- |
| Show typing tips | on | A one-line tip when a key without Shift would have typed the same sigil. Off records no intents and shows no tips. |
| Reset typing tips | — | Clears the per-host lesson ledger. |

Behavior, fading, and `defaults read` are in [Typing tips](typing-tips.md).

## Go To Notes

| Control | Default | Notes |
| --- | --- | --- |
| Clear Go To Notes History… | — | Confirmed. Clears the Recent rows in Go To · Notes. |

Recent history is app-local and never written to the vault. See
[Go To Notes](go-to-notes.md#recent-notes).

## Canceled Draft Stash

| Control | Default | Notes |
| --- | --- | --- |
| Capacity | 10 | Range 0–36. 0 turns stashing off and deletes the stash file. |
| Retained | live count | Read-only. |
| Clear Stash... | — | Confirmed. Permanently removes retained canceled drafts. Disabled when the stash is empty. |

Canceled drafts live on disk and survive quit and restart. Quitting or restarting with
a nonempty unsent draft stashes it (a caret Go To (`@route^id`) draft and capacity 0 excepted).
Capacity 0 or Clear Stash... deletes the file. Storage rules are in
[Permissions](permissions.md). Stash keys are in [Keyboard](keyboard.md) and
[Capture panel](capture-panel.md).

## Saved Templates

This section reports `bob capture-templates` state. It does not expose `capture.max_saved_templates` as an in-app control; that key stays in CLI configuration. While the shelf is available it shows the saved count, the capacity, a "Saving is off" caption when `capture.max_saved_templates` is 0, the file path, Reveal in Finder, and confirmed **Clear Templates…** (also removes the quarantine copy). Loading, a list failure, or an older `bob` that lacks `capture-templates` show a caption instead of the count. Clear is disabled when the shelf is empty, unsupported, or a clear is already in flight.

Shelf behavior is in [Saved templates](saved-templates.md).

## Launch

| Control | Default | Notes |
| --- | --- | --- |
| Launch at login | macOS `SMAppService` state | Registers or unregisters `SMAppService.mainApp`. |
| Status | `Enabled`, `Requires approval in System Settings`, `Not registered`, `App bundle not found`, or `Unknown` | Read-only. |

The app cannot grant Login Items approval for itself. Recovery is in [Permissions](permissions.md#launch-at-login).

## Notifications

| Control | Notes |
| --- | --- |
| Authorization | Live status: `Not requested`, `Denied — enable in System Settings`, `Authorized`, `Provisional`, `Ephemeral`, or `Unknown`. |
| Enable Notifications | Shown only while authorization can still be requested. |
| Open System Notification Settings | Opens the system notifications pane. |
| Send Test Notification | Writes `Test notification sent` or `Test notification failed: …`. |

Capture correctness never depends on notifications. Delivery and authorization persistence require the installed signed bundle; Settings › Diagnostics shows the signing state. Notification copy, the install-complete banner, and the open action are in [Notifications](#notification-copy). Open-PDF update notices are in [Bob Refs](refs.md#open-pdfs-in-highlights). Authorization storage is in [Permissions](permissions.md#notifications).

### Notification copy

The app posts success and failure `UNUserNotificationCenter` notifications. Success notifications use Bob's semantic capture text rather than raw draft syntax: a single capture is titled `Task captured` or `Note captured`, names the destination, and includes scheduled-date metadata when Bob returns it. A close is titled `Closed NAME` and its body carries the session and timing line, the tasks and Work Log line, and the next-session line. A start is titled `Started NAME` with the session and queued-task count; a restart is titled `Restarted NAME` with the en-dash session, queued count, and ` · was 0920–0945`, and a swap is titled `Swapped in NAME` with the taken range and the demoted session back to first future. A batch is titled with the item count, summarizes task/note and destination counts, and emits one ordered body line per captured item without substituting an ellipsis for later entries. Close batch lines append ` (closed NAME)` and count under a `Close` kind; start batch lines append ` (started NAME …)`, ` (restarted NAME …)`, or ` (swapped in NAME …)` under a `Start` kind. When Bob reports a global destination, a same-scope batch uses compact wording such as `2 tasks · foo.md` or `2 notes · file.md · under ^a-id`; only items that locally override the global declaration repeat their actual destination. The raw `@@...` declaration is never included in notification text. Besides the capture's own words and destinations, a successful save adds only the machine Bob picked and Bob's reason; failed captures still carry only the bounded error message. The install-complete banner uses fixed copy with no path, identity, version, or capture text.

When [Bob picks the machine](sase-recipes.md#let-bob-pick-the-machine), its color and name come first in the title and Bob's reason comes first in the body:

```text
🟠 apollo · Task captured
sase_bob.md
auto · 40% free
Show the machine Bob picked
```

This is the machine Bob saved, which can differ from the preview. A color Bob does not send, or one this build does not know, shows as ⚪️. In a batch, the title names each picked machine once, and each picked item gives its own machine and reason, as in `1. 🟠 apollo · Task -> dev.md: Fix the parser (auto · 40% free)`. [Copying task text](copy-task-text.md) keeps the machine and reason above the copied text. A machine you typed yourself adds nothing.

Capture notifications register a foreground action named for the note count and store Bob's open-plan payload. Clicking the notification or pressing its open action sends one `bob-open-notes` URL. Older delivered notifications still route from their `targetPath` or `targetPaths` values. If Bob reports no usable destination, the notification remains informative and omits the open action. Control-Return posts the same capture-success notification as Return, then opens the notes in Obsidian. If the open fails, a second notification, "Captured, but Obsidian didn't open", carries the error, with any machine Bob picked first in its title and Bob's reason above the error.

Snoozed-task wake records are silent: stable ID `snooze-woken-<wake_id>`, thread `snooze`, `.passive`, no sound, and category `org.bobs.bob-mac-capture.snooze-wake` with a foreground Open action. The title is the shared headline (`Ready now · TITLE` or `N snoozed tasks are ready`); the body names up to three titles, the remaining count, and `woke HH:mm · in DEST · TODAY M/D` provenance. Default click and Open share one task-navigation path through a validated vault-relative route, never a shell URL, and both acknowledge the batch through the shared lifecycle. Foreground presentation is list-only for these records; every other category keeps banner, sound, and list. Authorization is queried without prompting: denied or not-determined skips the record while the HUD still works. Withdrawal removes delivered and pending IDs on panel open, Open, +15m success, 60-minute expiry, day rollover, disable, or a change of vault or Bob executable; a late add cannot resurrect a withdrawn ID, and launch reconciliation leaves unrelated notifications alone.

When `just install` restarts a copy that was already running, the replacement process posts one native completion notification after it finishes launching:

- title: `Install complete`
- body: `Bob Mac Capture restarted successfully.`
- sound: the default notification sound
- action: `Capture`

Clicking the banner or choosing `Capture` opens the capture panel; dismissing it does nothing. The banner is confirmation that the replacement process itself reached a usable launch point, not that the install helper merely asked LaunchServices to open the bundle. It is requested only for that one-shot install-triggered restart, and only when macOS already allows notifications for the signed bundle. An install never prompts for notification permission. Denied or not-yet-requested authorization is silent and non-fatal: the replacement still launches. A stopped install does not launch the app and does not notify. `menu-bar icon → Restart Bob Mac Capture` is a manual relaunch, not an install completion, and does not show this banner.

## Diagnostics

| Row | Notes |
| --- | --- |
| Status | Selectable current `diagnosticStatus` string (starts as `Starting`). |
| Signing | Live `signingDiagnostic` (`Not checked` until inspected). |
| Agenda · Keep mark | Cache refresh time and Bob's checked time, or loading, hidden reason, setup, upgrade, or refresh error. |
| Recent activity | Disclosure of the last 20 timestamped status strings (`HH:mm:ss`), metadata only. |

Signposts, timeouts, Copy Diagnostic, menu-bar icon states, and `refs-rank` are in [Diagnostics](diagnostics.md).
