---
title: "Mac Capture architecture"
description: "Source layout, process and cache boundaries, and failure rules behind the Mac capture panel."
---

How the panel is built. Externally observable behavior stays in the [reference](https://bobs-org.github.io/reference/mac-capture/); this page names the boundaries that keep it there.

## Layout

`CaptureCore` imports only Foundation and runs `bob` directly through `Process` with argv arrays and an explicit GUI-safe environment. The app target owns the `NSPanel`, the SwiftUI panel, the editor palette (`CaptureEditorPalette`), the grammar gate (`BlockIDRules`: `bob` is the only authority for the grammar), the agenda store, and the card views. Render fixtures for close, adjust, link-move, created-start, Pomodoro-block, and task-block designs render to PNG when `BOB_MAC_CAPTURE_RENDER_DIR` is set.

## Lanes

Subprocess work stays off the hotkey path, which uses a pre-warmed non-activating `NSPanel`. Settings is an app-owned non-activating panel too, not the SwiftUI Settings scene, because status-menu activation requests are declined on macOS 26. Each cancelling lane is latest-wins: an idle lane sends immediately, an in-flight request finishes (and applies only if its generation still matches the draft), and only the newest waiter runs next. SIGTERM is for explicit cancel (hide, discard, submit), the 8 s superseded bound, and task cancellation — never merely because a newer draft arrived. A granted turn is released even if cancellation is observed before subprocess startup. Keystroke `capture-complete` uses the `completion` lane; `//` note prefetch and pull-in `--links-only` use `completion-background` so they never kill each other. Analysis sends on the leading edge (zero trailing debounce); a sigil-alias rewrite hands off at debounce 0. `scheduleAnalysis` never spinner-blanks a last-good preview: the card stays in an updating state until the current draft's answer lands, the dim/glyph cue waits ~120 ms so a fast swap never flashes, and footer actions read the current draft's freshness gates rather than the held card. One shared lane serves the agenda (`capture-pomodoros --tasks`); the app-owned `SnoozeWakeScheduler` calls `snooze wake -q -f json` on a dedicated non-cancelling lane, independent of panel visibility, draft contents, and the Agenda setting. The wake-notice coordinator (`SnoozeNoticeCoordinator`) owns the queue, hold, settle delay, bounded revalidation retry, day purge, and stale-callback suppression behind injected receipt, clock, presence, process, defaults, and presentation/record callbacks; the status-item beacon (`StatusItemController`/`StatusItemGlyph`), silent Notification Center records (`NotificationService`), and Settings toggles consume its shared acknowledgement lifecycle without duplicating it. Bob's advertised RFC 3339 target arms the timer for five seconds after its instant. The scheduler coalesces concurrent triggers into one pending follow-up, refreshes the agenda after every settled attempt (including non-writing outcomes and failures), and never cancels an already-started writer when a timer is retimed or the client is reconfigured. Only writing outcomes settle the schedule: `deferred`/`skipped`/unknown replies keep the due target and its 60-second retry, an unchanged `snoozed` block never overwrites a settled outcome, and day rollover drops the old day's facts and in-flight authority. A confirmed old-Bob command rejection disables this lane for the current client session; Bob remains the sole writer and enforces its host pin. Typing `@@` after an absorbable marker and typing `^` / `:` after a complete ID reuse the rewrite lane. Similar-task lookup has its own cancellable lane: it calls `capture-related --format json -- DRAFT` once after 350 ms without edits. The fire-time gate requires a visible panel with no modal owner (no picker, ID prompt, Pomodoro-name prompt, relation-label prompt, pull-in choice, inbox-route choice, stash picker, or template shelf); a retained-draft show fires the lane immediately instead of waiting the settle. The band state keeps existing rows while a new response is pending. One refresh flies at a time with at most one follow-up; a rewrite applies only when the visible draft still matches the submitted draft, and every show, submit, wake, unlock, day change, and clock change revalidates.

### SASE recipe assist

`SaseLspStore` keeps one resident `sase lsp` process. It starts five seconds
after launch, or with the first grammar-52 recipe if that comes sooner. If no
`sase` is installed, the launch timer stays quiet and only a recipe reports it.
A plain draft requests no tokens.
Each item has a virtual document containing only Bob’s payload lines joined
with newlines. `SasePayload` maps UTF-8 spans to UTF-16 editor positions and
restores structural prefixes on insertion. Tokens paint over the recipe tint
in a separate pass. They never enter Bob’s span list.

From grammar 54, Bob reports each recipe marker’s bounds, and `SasePayload`
uses them to find the tail or fence. Only older Bobs fall back to matching
`%sase: `. `SaseMachineSlot` tells the panel whether the caret is in the
machine name, where Bob completes, or in the recipe, where `sase lsp` does.
Machine names, colors and defaults always come from Bob’s reply.

`CaptureCore` holds the completion contract Capture shares with the Obsidian
plugin. `SaseCompletionRules` decides when to ask, what Return and Tab do, and
when a waiting accept may land. `SaseCompletionReply` keeps the text a reply
answered: its rows can narrow inside the same token, but only a row from the
current reply can edit the draft. `SaseCompletion.edit` turns all of a row’s
edits into one splice or refuses the row. Both repositories test the same
`sase-completion-contract.json`.

`SaseCompletionMachine` runs those rules for one draft, without timers,
requests or views. The panel tells it what the user did, and `SaseLspStore`
carries its requests and replies. `SaseCompletionKeystrokes` explains each
text change by the key that made it. An edit that no key explains, such as a
paste, undo or Bob’s own rewrite, never opens the menu. The view reads its rows
from the machine, so a held row can stay on screen while only a row from the
current reply can edit the draft.

On a key inside a recipe, Bob’s parse starts before SwiftUI draws the key.
`SaseCompletionPrefetch` syncs the document and asks for rows right behind that
parse, off the main thread. The store uses the result only if it would have
sent the same request itself. Bob still parses one draft at a time, and the
spans always arrive before a request goes out.

Document sync, token requests and completion run independently of Bob’s
keystroke lanes. A newer document version or completion ends the completion
in flight, so a slow list never delays typing. Text changes use full sync. Stale results cannot repaint
a newer generation. Clearing or submitting closes the documents. A saved
block shown in the preview uses a separate document only when the server is
ready.

New tasks use the parsed route. Existing targets use the settled dry run’s
`inferred_route`. An invalid virtual project reopens without a project label.
A separate `sase bob preview` lookup caches the dispatch project by target
and block revision and rebinds the document if it differs. See
[Settings](https://bobs-org.github.io/reference/mac-capture/settings/#sase)
and [signposts](https://bobs-org.github.io/reference/mac-capture/diagnostics/#signposts).

## Observation

`CaptureEditorState` owns the draft text, selection, parse diagnostics, latest parse, and parsed template. `CapturePanelModel` remains the action facade and forwards those values without republishing them or forwarding the child's `objectWillChange`. The editor, record-route overlays, and parse-dependent footer/record copy observe `CaptureEditorState` directly. The move-ghost overlay observes both editor and preview owners because its draft text comes from one and its freshness comes from the other; the panel shell keeps only real visibility, focus, and geometry inputs.

`plainDraft` is the exact cached character string. Every text-changing write (`setPlainDraft`, SwiftUI `TextEditor` assignments, native rewrites, undo/redo, and test assignments) stores it before an action can read the new draft. Highlight-only transforms and selection changes keep that cache and never reconstruct `AttributedString.characters`.

`CapturePreviewPresentationState` owns the live preview state, held card and delayed dim cue, output draft and results, destination/open plan, pending-close copy, and preview refusal cards. `CapturePanelModel` forwards these values for actions and tests without forwarding the child's `objectWillChange`; freshness and submit authorization remain in the coordinator and always check the current draft and analysis generation. The preview pane, footer/open-hint views, and record card observe the preview owner directly. The panel shell receives only a deduplicated preview-visible projection for auxiliary-region layout. Similar-task and Gmail-peek display data keep their existing model ownership and remain preview inputs.

`CaptureCompletionState` owns the inline completion response and selected index, the File-under flag, the picker snapshot, last-good filtered presentation, authorized filter, delayed updating cue, reopen chip, pinned alias-tip row, and cached place/task-type menu facts. `CapturePanelModel` forwards these values without republishing them; picker lifecycle, analysis generation, and accept authorization stay in the coordinator. Held picker rows stay mounted while a replacement index or large filter is pending: filter text is live, the dim/glyph cue waits ~120 ms so a fast swap never flashes, and only the authorized filter can accept, click, or move selection. The completion list, picker card, filter bar, row views, detail strip, chip, picker footer hints, and record fallback observe the completion owner directly. The panel shell observes only deduplicated visibility projections (`completionShellVisible`, `pickerShellVisible`, `pickerChipShellVisible`, `gapNoteShellVisible`) and layout inputs (menu context, row count, alias-tip presence, picker budget, directive header count, place-menu geometry, record-preview change-line count) for auxiliary-region branching and sizing; selection, filter-text, presentation refreshes, and Gap Note draft/recall keystrokes never rebroadcast through the coordinator. Focus requests, panel lifecycle, and geometry stay in the coordinator.

`CaptureGapNotePresentationState` owns the post-write Gap Note session. `GapNoteSession` remains the portable state machine and Bob writer. The card observes this owner; the coordinator retains present/dismiss, receipt teardown, focus, and the deduplicated shell-visibility projection.

Large picker preparation and pure inline completion shaping run through the `CapturePresentationWorker` actor. It accepts immutable `Sendable` snapshots, builds source indexes and the first filtered presentation off the main actor, and prepares place/task-type menus and initial selection. There is one active CPU job plus at most one replaceable pending job per lane (`picker` and `completion`); replacing a pending request resumes its waiter with no result. Applying a result requires the captured revision, analysis generation, exact draft and caret, Bob executable identity, and the picker session/source/range/filter/scope fields to still match. Lifecycle and draft changes invalidate older pending work by revision, so a delayed cancellation cannot remove a newer request. Small picker filters (up to 80 candidates) stay synchronous for same-turn typing; larger filters use the same worker and hold last-good rows. The `picker-index` signpost covers index creation and filtered presentation; `completion-prepare` covers off-main menu grouping and initial selection.

A typed key does not wait for SwiftUI to draw it. When no debounce, rewrite, or completion gate holds the draft, `scheduleAnalysis` starts an `AnalysisLead` off the main thread: Bob's parse, then the picker need, then the live dry run in a `CapturePreviewLead`. Only an edit starts one, because a key also reports its caret; a second report of the same text takes over the lead under way, so one draft costs one parse and one dry run. Nothing a lead learns reaches the screen by itself. The analysis loop applies the parse on the main actor behind its usual checks, and takes the early dry run only where it would have sent that same request: same bytes, seed, and client. If the answer is already there, both land in one redraw. A clipboard read never starts early; it waits for the accepted parse. A newer edit cancels the early dry run but lets its parse finish, and clearing or closing the draft ends both. Bob's lanes still run one request with only the newest one waiting.

`CapturePanelModel` paints Bob's TODO marks only from a parse of the current analysis, client, and exact UTF-8 bytes. A paint that a range selection or an input method holds back stays owed until such a parse is on hand, so a retired one can neither show nor use up the repaint.

## Caches

The agenda snapshot publishes nothing when byte-identical and is never shown when its date is not today. A related-command rejection is cached per Bob executable identity, so an older Bob hides the band without retrying on later drafts. Route completion strips the `@@` sigil like the server; the link picker filters `bob`'s snapshot locally. Capture targets cache at launch and on panel open and invalidate on filtered vault events (never `.git/`, attachments, or dot-path-only batches). Templates check out in app memory; the last-used filing parent and, apart from it, the last agent-task home persist after a successful submit, and the last inbox-route destination persists per vault directory.

## Failure boundaries

A malformed `capture-parse` span set is ignored instead of partially applied after UTF-8 range validation. Unknown span kinds, contexts, and groups degrade to neutral text, generic rows, and `note` groups. Additive fields decode with `decodeIfPresent`; a mismatched `schema_version` still rejects. Every `bob` call is bounded by `BobProcessClient.defaultTimeout` with reap and `cancelActiveProcess()` on quit. Guard flags (`--refuse-override`, `--require-pull-in-choice`) retry once without the flag on unexpected-argument rejection and remember the answer per executable.

Reference: [panel](https://bobs-org.github.io/reference/mac-capture/capture-panel/), [pickers](https://bobs-org.github.io/reference/mac-capture/pickers/), [previews](https://bobs-org.github.io/reference/mac-capture/capture-previews/), [protocol](https://bobs-org.github.io/reference/mac-capture/protocol/). Contributor recipes: [Build](build.md), [CI](ci.md).
