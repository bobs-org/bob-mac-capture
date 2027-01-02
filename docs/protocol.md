---
title: "Mac Capture protocol"
description: "Bob Mac Capture subprocess commands, JSON boundaries, capability requirements, and compatibility."
---

Bob owns capture grammar, previews, writes and completion outside
[recipes](sase-recipes.md) ([thin client decision](https://bobs-org.github.io/develop/decisions/#mac-capture-is-a-thin-client)).
Inside recipes, `sase lsp` supplies tokens, completion and advisory diagnostics.

Caret Go To decodes `task_goto`, `goto`, and `block_id.goto`; unknowns stay neutral.

## Capability requirements

- Each `sase_block_payload` line carries `sase_payload_source` (`line_start`,
  `structural_prefix`, `line_ending`, `marker_start`,
  `marker_end`). Needs include `sase_payload` and
  `sase_block_close`. Dry runs supply `inferred_route`, `existing_sase_block`
  and `sase_block_edited` diffs.
- For Go To, `capture-complete --goto tasks|notes` receives an empty
  query and cursor 0, never the draft. The response context, `picker.kind`
  (`task_goto` or `note_goto`), and `picker.scope_token` must match the
  requested scope. Notes add catalog metadata (`vault_root`,
  `listed`, `archived`), which a relative `note_path` needs to open.
  `--closed-tasks` and `--archived-notes` select the other set. A `task_goto` or
  `note_goto` completion for draft text (older Bob) is ignored.
- Bob supports route-only `@@route` global destination declarations
  anywhere in the draft, `capture-rewrite` (including
  `switch_block_id_separator` for `^`, `:`, `+`, a glued `.`, and a glued `,`),
  `capture-complete --all-tasks` with optional `--open-first` and
  `omitted_closed_tasks`,
  `capture-task-id`, `capture-pomodoro-name`, the `task_link` completion context for
  `:` picker queries (with `note_kind`, `block_id_suggestions`, `group`, `scheduled`,
  and `pulls_forward` candidate fields), the `task_goto` completion context for
  `--goto tasks` (`note_path` and absolute `target` candidate fields), the
  `task_parent` completion context for leading and prose-terminal `+` (picker
  descriptor with `action_continuation_aliases`), and that descriptor on scoped
  `@route+` `task` responses,
  `parent_replacement` on `capture-task-id` for vault-wide ID-less picks,
  `drawer` completion for `@route+block-id#`, `pomodoro_name` completion, the
  `task_block_id` completion context, `block_id` object, `creates_pomodoro` action,
  `task_toggle` capture JSON, `dropped_dependencies` rows and `link_guard` object on link captures, the
  `task_toggle_*` parse spans, and task-toggle spellings:
  plain `@route+block-id` for Ensure Next relocation to the implicit
  current/next Pomodoro, `@route+block-id#pomodoro` for named Ensure Next
  relocation or named-future creation, and suffixed `@route+block-id!` for
  the explicit two-way toggle (`toggle_behavior` and
  `task_toggle_explicit_toggle`), the atomic-start `@route:block-id=<X>` and
  `@route:block-id#name=<X>` suffix (`pomodoro_start` parse/capture JSON and
  span), whole-item `+[N]`/`-[N]` duration adjustments
  (`pomodoro_adjust` parse/capture JSON and span), whole-item
  `++[N]`/`--[N]` session shifts (`pomodoro_shift` parse/capture JSON and
  span), whole-item `=`/`=<X>` session starts (`pomodoro_start`
  parse/capture JSON and span, with queued Task Links in the capture
  summary), whole-item `=<X>#name` named starts (the `pomodoro_name`
  span, the `pomodoro_start_name` completion context with a `next_up` marker, the `=#` incomplete state with its
  `interactive_placeholder` span, `x#name` close near-miss diagnostics, and
  `created_pomodoro` summary),
  Pomodoro close `x` and its `pomodoro_close` summary,
  project-note `@route^block-id@#pomodoro` (create) and
  `@route:block-id@#pomodoro` (offer). Retired `@route^block-id+` and
  `@route:block-id+` forms produce diagnostics. The seal span is
  `project_note_marker` or `project_note_offer_marker`; the separator is
  `project_note_separator`. Each marker span carries the `project_note`
  modifier (`create`/`offer`) for its manila chip: absent modifiers paint
  brown without wash; unknown modifiers wash without recoloring.
  Trailing ` :id`/` ^id` tokens use `project_task_block_id` completion intent
  `new`, `project_task_link_marker`/`project_task_block_id` spans, and
  `project_note.task_links`. Offer JSON adds `project_note.form: "offer"` and
  `project_note.successors` with Pull-In keys. Picked rows enter
  `task_links`; count them once as Linked, never again as pulled-in successors.
  Either separator plus seal uses existing `project_note` completion intent;
  new intents would be misread as `link` by older Macs.
  See the compatibility table for lists, bulk templates and notebooks.
  The app applies Bob's splice and groups results by [list](capture-lists.md).
  Task Wikilink picks require `capture-parse` spans
  `wikilink_task_delimiter` / `wikilink_task_query` to request the `wikilink_task`
  completion context (with the additive `link_target` candidate field, Bob-order
  groups, and picker descriptor) and `wikilink_replacement` on `capture-task-id`
  results.
  Go To and Command-\ today-Pomodoro landing and Bob Refs Control-Return
  require bob-plugins **bob-navigation-hotkeys ≥ 2.32.0**.
  Control-Return landing via `obsidian://bob-open-notes` needs
  **≥ 2.44.1**.
  Missing `pomodoro_start`/`pomodoro_close` omits its card; missing summary arrays
  decode empty, booleans false, unknown close roles neutral. A close without
  selectors stays unnumbered. Whole-item
  `x` (including the `x*` and `x!` selection forms) reports `pomodoro_close` mode with a `pomodoro_close` span and a
  `{"raw": "x"}` parse spec (`raw` preserves the exact token, `x*` parks
  all numbered links and `x!` completes them); link items keep `pomodoro_link`/`pomodoro_task`
  mode with a `pomodoro_close` span kind over the suffix. A selection-bearing
  close adds `pomodoro_close_in_progress`, `pomodoro_close_park`,
  `pomodoro_close_complete`, and `pomodoro_close_drop` spans, an
  `in_progress`/`park`/`complete`/`drop` parse spec plus additive
  `park_all`/`complete_all` intent flags,
  and `task_links` plus per-row `index` in the capture summary; a dangling
  `,`/`~` reports mode `incomplete` with a `pomodoro_close_task` need and
  an `interactive_placeholder` span instead of an error. A present-but-empty
  `*`/`!` group selects all numbered links left after explicit assignments
  (`x*1`, `x!1` narrow to task 1); two empty groups need
  a number on one. One entry may sit on the close line
  itself (logging to task 1, or to the first eligible top-level worked link
  with wildcard intent): only an explicit number adds a cyan
  `pomodoro_close_log_index` span, and a
  dangling inline number or bullet reports mode `incomplete` with a
  `pomodoro_close_log_text` need and an `interactive_placeholder` span.
  Further entries use ⌃J bullets with optional `  - …` detail lines, adding
  a `log` parse spec with the typed entries in order, each carrying its
  `details`. Unnumbered bullets log in order
  to the close's worked tasks; a single worked task takes them all.
  Bullets are numbered all or none, and a leading number is always a task
  number. Only numbered entries add cyan `pomodoro_close_log_index` spans;
  `capture-parse` omits `log[].index` for
  entries `bob capture` resolves against the running session, and the
  app decodes a missing index as nil. Entry and detail text keeps wikilink
  spans but is neutral prose.
  An older bob reports `invalid_pomodoro_close` on inline entries; omitted
  `log`, `details`, `typed_work_log`, or `typed_work_log_details` decode
  empty, so the card shows only the capped `work_log` previews. A
  parked (`*<P>`) close records normal In Progress work without carrying
  those links forward; parked rows keep readable, unstruck, undimmed text
  with their transition, a `pause.circle` accent, and VoiceOver
  naming the hold. The summary groups `Continue`, `Parked`, `Complete`,
  `Deferred`, and `Dropped` in that order; `Continue` means
  worked links carried onward and never names a task status. A dropped
  (`~<K>`) close removes those links from today without carrying or
  starting them; the card strikes and dims dropped rows and adds a
  "stays <status>" caption naming the lane each task keeps.
  `x*`/`x!` all-task selection needs an updated Bob; with an older Bob, the
  app shows Bob's preview and submits the untouched draft in one capture
  call, never parsing selection lists or simulating the behavior. The
  app keeps schema-version rejection unchanged. A whole-item `=`/`=<X>`
  start reports the numbered lineup: per-row `index` in the capture
  summary, a `drop` list on the parse spec and capture summary, and removed
  rows in `dropped` with their `index`, pre-image `ledger_line`, and
  `nested_lines` count; a trailing `~<K>` adds a muted-gray
  `pomodoro_start_drop` span, and a dangling `~`/`,` reports mode
  `incomplete` with a `pomodoro_start_task` need and an
  `interactive_placeholder` span instead of an error. A start summary
  missing `drop`, `dropped`, `index`, or `nested_lines` still previews as
  an unnumbered card: no drop, no badges, and no drop hint or summary.
- Toggles report `toggle_direction` and `status_changed`. `link` shows the link
  with `set Next`, `stays Next` or `stays In Progress`. `unlink` shows the removal
  count and `stays <status>`. Actions and notifications follow Bob's behavior
  metadata. Legacy `next`/`open` and missing `toggle_behavior` retain the two-way
  Set Next/Open footer.
- Changes to today's `## Pomodoros` return `plan_budget` with before/after Task
  Link counts. Warnings require growth beyond the cap. Destination `role` is
  `current`, `next_up`, `named` or `created`. Ignore obsolete theme meters,
  `added_themes`, `plan_themes_after`/`plan_themes_cap`, `plan_theme_cap_exceeded`
  warnings and refusals. `added_theme_refs` supplies [theme
  hues](https://bobs-org.github.io/pomodoro-themes/) for created destinations,
  starts, toggles and project notes. `pomodoro_name` and
  `task_toggle_pomodoro_name` spans, agenda entries and Refs Today use `themes`.
  Unknown and exempt names stay neutral. Home dots keep their colors. Missing
  metadata (including `code`) falls back to `→ NAME` without TODAY or tints.
- Trailing `#now` is an error. Before a route it's prose. The `^` picker lists
  In Progress and Next. Ignore legacy `now` flags, render unknown spans
  (`now_tag`) neutrally, contexts generically and groups as `note`.
- Reading queue links use `ref` kind, object and parse mode plus `ref_url`.
  Older Bob files bare links as inbox tasks. Filing uses result `ref.parent`
  (`route`, `label`, `kind`, `source`, `alias`), parse `ref_parent` (`token`,
  `source`), target `is_inbox` and refusal `ref_parent_required` with UTF-8
  `insert_at`. Return opens **File under** on refusal or a legacy single-item
  queued default, excluding library hits and routed drafts. List areas and
  projects, last-used first. Exclude inboxes (`is_inbox`, legacy `kind`) from
  choices and history. Filtering preserves the draft. Return inserts
  ` @<route>` at `insert_at` (legacy end) and submits. Esc dismisses until Return.
- Inbox routing requires `inbox_route` on every capture response,
  `--inbox-route KEY=<relative_path>` (or `KEY=` to keep) and hidden
  `--require-inbox-route-choice`. Otherwise capture proceeds without asking.

## Copy task text

`capture --copy-text` requires same-executable `copy_text.supported` proof; see
[Copy task text](copy-task-text.md).

Grammar 12 adds past-work `x=` recording (`pomodoro_past` mode, spans,
  summaries, windows, trims, warnings), decoded tolerantly with no synthesized
  top-level close.

Grammar 14 segment suffixes precede `!` / `=`: `~` tail, `~N` / `~N+`
segment start/end, `~~` head. Bob returns spans, candidates, resolved segment/pin,
and cuts. Segment-ending `-` rewrites to `~`; stale-window guards refresh previews.

Settings overrides must be absolute; the app resolves `bob` without a login shell
([Install](install.md#requirements)).

## Move-choice submission

`move_choice.supported` gates `--move-in` before `--pull-in`; see [Move-card protocol](task-pickers.md#move-card-protocol).

## Mail-close submission

`mail_close` enables `Y` → `--mail-close`.
Also: [`agent_handoff`](agent-homes.md#protocol), [`agent_todo`](agent-todos.md#protocol), [questions](question-answers.md#protocol).

## Successor verdict and jump submission

`pull_in.close.supported` gates `--complete-offer`/`--cancel-offer`;
`pull_in.jump.supported` gates `--jump-offer`. Pin-only commits send
`--pull-in none`. Bob re-finds `jump.landing` after writes, or returns `null`.
Refusals reopen intact; stale picks refresh once without writing; lost pins clear.
See [Move-card protocol](task-pickers.md#move-card-protocol).

`copy.glyph: "requirement"` or `group: "requirements"` selects requirement marks,
including legacy text glyphs. Row `run` stays an opaque fallback; marks follow
staged verdicts.

Same-executable preview capability `pull_in.reqs.supported` gates
`--req-choice`; legacy Bob receives no flag and staged keys never retry as
ordinary capture. Requirement-only groups open the card; default Met commits.
Show `req_outcomes` once. Bob's [requirement-close contract](https://bobs-org.github.io/task-dependencies/#1225-requirements-on-the-successor-card)
defines flags, refusals, and vectors.

## Timeouts and guards

Most `bob` calls time out in 20 seconds; quit cancels them.

Known guard refusals retry once per executable: `--refuse-override`,
`ref scan -a` / `--attended`, and `-p` retry without the rejected flag
on exit 2.
`--require-pull-in-choice` and `--require-inbox-route-choice` need matching-preview
support and never retry. Other failures never retry; offer keys need a matching
preview or write-free refusal.

`--template-origin` needs that executable's template-list; see [Saved templates](saved-templates.md).

## Required commands

Missing commands hide or disable features.

- `capture-parse --format json` (spans, needs, replacements, ranges, `cursor_after`; records add `record`)
- `capture-complete --all-tasks [--goto SCOPE] [--open-first] [--draft-candidates] [--closed-tasks] [--archived-notes] [--next-missing-field] [--record-field KEY] --cursor BYTE --format json` (candidates; records add `record` and `continuation`)
- `capture-rewrite --cursor BYTE [--expand-clip] --format json` (marker/separator rewrites, [clips](clips.md#expand-a-clip-while-you-type), relation-label attachment, sigil aliases: item-start `.`/`/`/`\` → `@`/`#`/`%`, spaced `.` → `@`/`&`, `;` → `:`/`*`, template start)
- `capture --dry-run [--no-clip] --format json` (live preview; `--no-clip` unless a clip is [live](clips.md)) and `capture --format json` (submit)
- `capture-pomodoros --format json --tasks` (agenda, counts, landing, `max_task_link_count`); plain `capture-pomodoros` reports the bound on older Bob
- `capture-task-id` / `capture-pomodoro-name` (Add block ID / Name Pomodoro prompts)
- `capture-targets` (route list), `capture-templates list` / `save`, `templates list` / `show` ([template shelf](saved-templates.md#required-bob-commands))
- `ref list -R all -A -f json` (Refs snapshot, schema 1; add `-g` while any row lacks an `added` date or git instant)
- `plan -f json` (Refs Today join and Daily rows, schema 2 or 3)
- `ref scan -a -w -f json` (panel) or `-n -w -f json -p` (Highlights save, 150 s)
- `ref show <note-path> -f json` (inspector hydration)
- `ref rename` (Rename card)
- `vault-sync -q` (Refs pull on panel show and before ⌘R)

## Optional commands

- [`capture-split --cursor BYTE --format json`](#splitting-a-draft) (schema 1)
- `capture-related --format json [--exclude NOTE:LINE:DIGEST]... -- DRAFT` (matches and draft anchors, schema 1)
- [`capture-draft --note NOTE --task-ref REF --at LINE`](duplicate-task.md#contract) (schema 1)
- `capture-lexicon --format json` ([Spelling](spelling.md))
- `gcal note` JSON: list/show/preview/save/clear; [Event notes](event-notes.md)
- [Gap Notes](gap-notes.md)
- `snipstop`: [New snippets](new-snippets.md#commands)
- `walks --format json` (s/w/a/b title-row attention, schema 1)
- `gkeep status -f json`
- `conflicts -f json`
- `agents capacity [-r] -f json`
- `bob snooze -f json`; `bob snooze add <route:block-id> +15m -f json`.
- Wake: latest-only file, Darwin event, live claim; `auto` picks Mac or desktop. [Details](snooze-wake-notices.md).
- `bob __catalog --protocol 1` gates `ref reparent` (preview/apply); `undo.argv` feeds ⌘Z.
- `--version`: first line `bob <version>` naming the commit; 5 s lane;
  unreadable output shows `unknown` in the title bar.

### Splitting a draft

`capture-split` reads exact UTF-8 from stdin on its own `split` lane. Parse,
previews and writes also use stdin for drafts macOS would decompose, NULs
or drafts ≥64 KiB. Replies include `grammar`, source `count` and `schema_version: 1`.

- Exit 0 returns `ok: true`. After `context` lead bytes, `item.text` equals
  `input[item.range.start..<item.range.end]`. `item.index` starts at one.
  `rest` contains `text` and one fewer item (`count`). Both cursors address
  their own text. All offsets are zero-based UTF-8 scalar boundaries.
  A singleton preserves input and caret with `rest: null`.
- Exit 1 returns `ok: false`, `code`, `message` and `item` (index and range,
  or null). Exit 2 for an unknown subcommand is cached per executable.

Back replaces only the source range. A changed prefix or failure to reproduce
both drafts byte-for-byte on a second split keeps edits isolated. One stash
slot holds edited text and optional `heldDraft` alongside it.

## Optional fields

Missing fields hide dependent UI.

- `creates_pomodoro`, `pomodoro_start`, `pomodoro_adjust`, `pomodoro_shift`, `pomodoro_close` (plus `log`, `details`, `typed_work_log`, `typed_work_log_details`)
- Clip fields: [Clips](clips.md#fields-from-bob)
- `pomodoro_start.override`, `toggle_behavior`, `toggle_direction` with `status_changed`
- `plan_budget`, `today_walk`, destination `role`, `code`, `added_theme_refs`
- span `themes` (`pomodoro_name`, `task_toggle_pomodoro_name`, `task_type`), agenda entry `themes`, Refs Today row `themes`
- `task_type` completion context, top-level `subject` (`new`/`existing`), candidate `current` / `inherited` / `effect` / `refused` / `lead`
- `task_theme.action` `kept`, `type_relocation` (`outcome`, `from`, `to`)
- `configured` on theme refs and `themes list` rows, `configured_themes`, `hue_source`, and `theme_not_configured` warnings on capture and `capture-pomodoro-name`
- `ref` with `ref.parent`, `ref_parent`, `project_name_aliases`, Change Parent target `parent` (ordering only)
- Refs list fields `blocked`, `task`, `added_at`; snapshot cache key `git_added_at`; copy-card `marker_id`
- Scan report fields `generated_at`, `summary.held`, `held[]`, `notes[].marker_write` (`mode`, `editor_saved_first`, `status.from`/`to`)
- `block_id` object, `picker` descriptor, `parent_replacement`, Parent Task continuation metadata, `pomodoro_start_name` context
- `wikilink_task` `link_target`, `wikilink_replacement`
- `open_notes`, `homes`, `task_links`, successor-offer payloads
- `walks` counts (s=`walk`/`commitments`, w=`excess`, b=`waiting`, a=`agent_walk.counts.tasks`), tiers, labels, reasons
- `keep.indicator` from `gkeep status`
- `inbox_route` (candidates, destinations, `repaired_files`, `renamed_block_ids`, `needs_reconcile`) and `refused` detail on `inbox_route_refused`
- `mail_close`, `agent_todo`, `agent_handoff` on success
- `notebook` summary (`route`, `title`, `breadcrumb`, `section`, `section_action`, `block_id`, `parent_block_id`); target/completion notebook display metadata
- `place_menu` chrome; notebook section candidates (`group`, `detail`, `refused`, `consequence`, `creates`, `cursor_after`); span `notebook` / `section_action` / `title`
- `relation_grammar`, relation-label `relation` metadata and `owner`, `relation_updates`, `linked_from_line_updates`, `minted_relation_block_ids`, `mirror_skipped`, relation-label `count` / `typed`
- dependency/plain-link ties: `dependency_tie` (+ deprecated `also_prerequisite`), `plain_link`, `subsumed_by`, per-item `absorbed_plain_links[]`, `dependency_and_plain_link` refusal
- relation vocabulary: label `key` / `inverse` / `hide_replacement` / `existing` / `hidden`, `hidden_count`, `one_off`, `bob relations list` / `hide` / `unhide`, `relation_label_hides[]`, structured capture warnings, `bob relations rename` preview/write with counts, `label_range` / `hidden` on `relations[]`
- label meanings: `description`, `undescribed`, `needs_description`, `did_you_mean`, `label_description`, `description_note`, `bob relations describe`, `relation_label_undescribed` (bare `label`)
- Past fields: segment/pin, windows/cut, bounds/repair, stale refusal; [Took](took.md)
- Record: `record`, `continuation`, `type`/`emoji`/`count`, field `description`, response `field_description`
- Retired `now` inputs decode as neutral rows

## Compatibility

| Feature or field | Expectation | When absent | Reader action |
| --- | --- | --- | --- |
| `@@route` declaration | Unmarked items route to the declaration; marked items keep overrides | Ordinary draft capture; bare markers report Bob's local error or an empty list | Upgrade `bob` |
| `capture-rewrite`, `switch_block_id_separator`, `attach_relation_label`, `expand_sigil_alias`, `toggle_relation_direction` | Rewrites markers, relations, `.` → `@`/`&`, `/` → `#`, `\` → `%`, `;` → `:`/`*`, Parent Task commas, `x`/`s` outcomes | Older Bob leaves these literal; old apps lack escapes | Upgrade `bob` |
| `project_note` span modifier, `project_note_separator` and `project_note_offer_marker` spans, the `@` seal | Chip behind the sealed marker (brown name/seal; green `:`/`@` on offers) | Older Bob omits the modifier; an older app shows a yellow seal and neutral separator, without wash | Upgrade `bob` for the chip; upgrade the app to paint it |
| `capture-rewrite --expand-clip` (grammar 57) | `%c*` expands | Star stays; update hint | Upgrade `bob` |
| `capture-complete --all-tasks` | Full candidate lists | Empty list or local error | Upgrade `bob` |
| `--open-first` on dependencies, relations, wikilinks | Open only | Mixed results | Upgrade `bob` |
| `--draft-candidates` (grammar 53; newer for `((`) | [In this capture](relationship-pickers.md#in-this-capture) rows | Omitted | Upgrade `bob` |
| Task-row `agent_ids`, `marks` | [Agent search](pickers.md#find-by-agent) and [marks](pickers.md#agent-marks) | Text fallback, no marks | Upgrade `bob` |
| `--closed-tasks` in Go To Tasks, Duplicate, draft `((`, `~`, `~~` | Command-X shows Closed | Open with update hint | Upgrade `bob` |
| [Pull-In](wikilink-completion.md#pull-in-reason-link-band) `--links-only --task-links` | `((` uses `-O`, Command-X requests `-C` | Unscoped, no toggle | Upgrade `bob` |
| `--archived-notes` in Go To Notes | Command-X switches to archived notes (`note_goto.archived`) | Living notes with update hint | Upgrade `bob` |
| `task_link` / `task_parent` / `task_block_id` contexts | Picker rows with replacements and intents | No rows; browse hint | Upgrade `bob` |
| `--goto tasks` / `--goto notes`, `task_goto` / `note_goto` contexts and picker descriptors, and the `note_goto` object (`vault_root`, `listed`, `archived`) | Control-Shift-F opens Go To Tasks over the draft; Control-F switches to Notes | Card says **Update bob to search tasks** (or **notes**), per executable | Upgrade `bob` |
| `capture-draft --task-ref --at` | [Duplicate](duplicate-task.md) | Update hint | Upgrade `bob` |
| `picker` descriptor, `parent_replacement`, Parent Task continuation metadata | Vault-wide `+` picks, ID-less splice, comma alias, and accept-and-continue | Inline list only; comma filters and Shift-Return stays consumed | Upgrade `bob` |
| `pomodoro_name` completion | `#` completion after resolved markers | No rows | Upgrade `bob` |
| `creates_pomodoro` | Explicit Create row | Captures without it | Upgrade `bob` |
| `pomodoro_start` / `pomodoro_adjust` / `pomodoro_shift` | Session, adjust, and shift rows | Omitted rows; malformed suffixes surface `bob`'s diagnostic | Upgrade `bob` |
| `pomodoro_close` with `log` entries | Close card with typed Work Log | Standard card; no close preview | Upgrade `bob` before `x` |
| `pomodoro_close.closed_name`, `next_pomodoro.shed` | Close card names the narrowed session and its shed types | Older Bob omits these details | Upgrade `bob` |
| `gkeep status` | Keep indicator | No Keep mark | Upgrade `bob` |
| `conflicts` | [Conflict badge](diagnostics.md#sync-conflict-badge) | No badge | Upgrade `bob` |
| `agents capacity` | [Machine rows](diagnostics.md#machine-capacity) and [fleet gauge](diagnostics.md#the-fleets-total) | No rows or `CAP`; without `free_percent`, no percentages or `auto` mark | Upgrade `bob` |
| `toggle_behavior` | Ensure Next vs Set Next / Open labels | Two-way labels; status and relocation still exact | Upgrade `bob` for exact labels |
| `plan_budget`, `role` | TODAY badge and link-cap warnings | Destination row only (`-> NAME`) | Upgrade `bob` for the TODAY badge |
| `added_theme_refs`, span/entry/row `themes` | Pill and swatch tints in the editor, agenda, previews, and Refs Today | Plain names; neutral pills only where a budget exists | Upgrade `bob` |
| `configured`, `configured_themes`, `hue_source` `config`/`unconfigured` | Dashed unconfigured pills, Name-it chips from the vocabulary, `theme_not_configured` captions | Today's pills; no unconfigured warning | Upgrade `bob` |
| structured `theme_not_configured` warning | Orange caption with the unconfigured pill in every settled preview and in Name-it | Absent; other warning strings remain | Upgrade `bob` |
| `theme_suggestion` on `capture-complete` (`pomodoro_name`), `suggested` + `suggestion_label` on candidates | Suggested row preselected with `Suggested · <reason>` secondary, `Suggested` header on a suggested create row, reason in accessibility label | First row selected; no reason shown | Upgrade `bob` for suggestions |
| `task_theme` on `capture --format json` items | `type → X · <inherited>` / `type cleared · <inherited>` / `type X · <source>` (`kept`) line in new-task, link, toggle, and relationship previews, VoiceOver summaries, and notifications (`type FIX` on set/kept) | No type line | Upgrade `bob` for type writes |
| `type_relocation` on `capture --format json` items | Ledger line (`BUILD → FIX · running entry renamed`, `moved under FIX`, …) beside the type row | No ledger line | Upgrade `bob` for typed relocation |
| `task_type` completion context, `subject`, candidate `current` / `inherited` / `effect` / `refused` / optional `lead` | Compact type menu with header, consequence footer, Ctrl+D hide/show, refused typed rows as no-ops; `lead` adds a hint, footer, VoiceOver, and typing (`#f` → `#fix Fix ▌`) | No type menu; older responses omit `lead` | Upgrade `bob` for `#` completion and leads |
| `auto_apply` (`index`, `peel`, `overtype`), candidate `accelerator` | One key applies row `index`; a `task_type` lead uses a second undo step. Backspace / ⌘Z peel lead, then marker | No expansion | Upgrade `bob` |
| Grammar 52 | [SASE recipe](sase-recipes.md) tint, hints, editing and previews | No recipe controls | Upgrade `bob` |
| Grammar 54 `sase_machine`, `machine` | [Machines](sase-recipes.md#choose-a-machine) | None | Upgrade `bob` |
| `fill` (`auto_apply.lead`, `capture-rewrite`), `machine_pick` | [`auto`](sase-recipes.md#let-bob-pick-the-machine), notification, status | Menu | Same |
| Grammar 50 `task_tag` context, spans | [Task tags](task-tags.md) | Generic list | Upgrade `bob` |
| Grammar 26 `notebook_section_bullet`, notebook `section` completion, `place_menu` | Notebook menus for glued `@route#` and first-level bullets | Ordinary sections and legacy drawer menu | Upgrade `bob` |
| `capture-parse` grammar ≥ 15 | Capture enabled | Capture disabled, draft retained | Upgrade `bob` |
| `grammar` 12/14, `pomodoro_past`, `--expect-past-windows` | Past cards; stale guard | Omitted | Upgrade `bob` |
| `past_record`, `-T`, `took` | [Took](took.md); pre-launch guard | Omitted; never `-T` | Upgrade `bob` |
| `pomodoro_split` / `pomodoro_merge` spans, modes, and summaries | Split/merge previews show before/after names, created/absorbed entries, and destination | Older Bob omits previews; these tokens do not parse | Upgrade `bob` for split and merge |
| `source_role`, `absorbed[].role`, and `explicit` on `pomodoro_merge` | Implied-pick **Current** / **Next** capsules and the `Same as` caption | Older bob omits them | Upgrade `bob` for implied-merge captions |
| `pomodoro_split_type` / `pomodoro_merge_dest` needs and completion contexts | Bob's candidates drive the type and destination pickers | No picker rows; the incomplete draft stays visible | Upgrade `bob` for split and merge pickers |
| `drawer` completion context, `target`, candidate `group` / `detail` / `entry_count` / `note_count` / `last_seen` / `creates` / `refused` / `consequence` | New drawer in This task/Recent groups; Bob's counts; refused rows dim, no-op on Return; selected-row consequence footer | Older Bob lacks the context (requires grammar 5); without `detail`, hide counts; without `consequence`, keep the key hint | Upgrade `bob` for the full menu |
| `req: {depth, state}` on preview block lines and agenda `items[].lines[]` | One teal requirement mark from Bob's state; indentation carries depth | Missing or malformed objects render ordinarily; unknown states use pending | Upgrade `bob` for requirement marks |
| `drawer` object and preview annotation | Capsule, summaries, and `tray` titles | Older Bob omits them | Upgrade `bob` for drawers |
| Grammar 30 spans, `expand_drawer_marker` | Semibold titles, dim delimiters, true-case writes | Older Bob uses ALL-CAPS | Upgrade `bob` |
| `directive` completion, `initial_selection: none`, additive `group`/`kind`/`continuation`, span `fresh`, `snooze` context | `%` menu with Bob's copy; Item/Task headers and kind tints; `%z` time rows | Older bob: no `%` menu, or a flat teal list | Upgrade `bob` |
| `block_id.owner_line`, `block_id.splice` on `project_task_block_id` | Nested `^` names its row. A list or project `:` names the task. | Older Bob may target the task for both. Missing splice uses `replacement`. | [Nested IDs](capture-lists.md#task-ids-on-bullets) require grammar 65 |
| `list` object on `capture` results and `capture-parse` items | One capsule per list (`3 tasks → dev.md`) with the list's results stacked beneath it | Results stack with dividers and no capsule | Upgrade `bob` for list capsules |
| `list_item` / `notebook_note` needs | A lone header shows a calm hint; for `list_item`, newline starts the first bullet | Older bob: bare newline; notebooks show a refusal | Upgrade `bob` for lists |
| `type` on `pomodoro_link_destination` | ` · <label>` suffix on the ledger and day-file destination rows (`Linked under CHORE · default type`) | Destination rows without the label | Upgrade `bob` |
| `merged` on `pomodoro_link_destination` | Link preview reports the added type and merged destination (`merged FIX into BUGS + FIX`) | No merge row | Upgrade `bob` |
| `theme_suggestion` on `ref today`, `suggested` + `suggestion_label` on rows | Suggested row preselected with reason in `rowMeta`; synthetic `New X Pomodoro` row first when `create`; Return on a suggested non-default row sends its entry | Default row selected; Return sends `.automatic`; no synthetic row | Upgrade `bob` for suggestions |
| `ref` object | Queue preview card, footer action | Ordinary inbox task | Upgrade `bob`; `-R` disables queueing |
| `ref.parent`, aliases, `is_inbox`, `ref_parent_required` | Return-opened File under card; inboxes omitted; Esc dismisses | No auto-open; older Bob queues until the card intercepts a queued-default dry run | Upgrade `bob` for the refusal payload |
| `ref list` schema 1, optional `-g` | Refs snapshot with git instants | Refresh fails on any other schema; `-g` omitted until a row still lacks `added`/`added_at` | Upgrade `bob` for Refs |
| `blocked` on a Refs row | Blocked rows sort last in Next/Ready | Decoded as not blocked | Upgrade `bob` |
| `task` on a Refs row | Today joins on `(path, block_id)`; ⌃↵ opens the reading task | Note-path join; two tasks on one parent can both light up; ⌃↵ beeps | Upgrade `bob` |
| `added_at` | Timed Newest groups and captions | Nil; day-only or undated ranking | Upgrade `bob` |
| `plan -f json` schema 2 or 3 | Today pills from the ledger | Last good Today; footer can say Update failed | Upgrade `bob` |
| `daily_refs`, `day_timezone` on `plan -f json` | ⌘D shows today's PDFs until midnight in that zone | ⌘D keeps the current view: "Daily needs a newer bob"; no zone means the Mac's | Upgrade `bob` for Daily |
| `ref scan -w -f json` schema 1 | Scan report, Just scanned, notifications | Banner or "This bob can't report scans yet" | Upgrade `bob`; retry ⌘S |
| `ref scan -a` / `-p` | Panel `-a` skips editor holds; Highlights `-n -w -p` scans one PDF | Retry without the flag; `-p` becomes `-n -w` | Upgrade `bob` |
| Scan `generated_at`, `summary.held`, `held[]`, `notes[].marker_write` | Open-PDF footer clauses, busy banner, grouped notifications | Decoded empty; scan still lists created notes | Upgrade `bob` for coordinated PDF writes |
| `ref show` | Hydrated inspector notes, tasks, outline | Basic inspector plus dim "Notes unavailable" | Upgrade `bob` |
| `ref rename` | Rename card writes through `bob` | Card stays open with `bob`'s refusal | Upgrade `bob` |
| `ref reparent` | Change Parent card | Hidden on old Bob | Upgrade `bob` |
| `vault-sync -q` | Background Refs pull | Pull failure is logged only; list stays | Upgrade `bob` |
| `marker_id` | Copy-card `I` row | `I` asks for a newer `bob`; other copy rows still work | Upgrade `bob` for marker IDs |
| `open_notes` | Control-Return lands on captured lines | Tabs open without landing | Upgrade `bob`; needs plugin 2.44.1+ |
| `headline`, `snoozed`, `woke_at` / `snoozed_target`, `snooze` | Headline row; Later today band with woken accents; `%z` schedule tint | Neither row nor band; neutral `%z` | Upgrade `bob` |
| `day_span` schema 1 (`version: 1`) | Gap Time ribbon: totals, live edge, minute ticks, warnings | No ribbon | Upgrade `bob` |
| `bob walks` (s/w/b), `agent_walk` (a), `gmail_tasks` (envelopes), `today_walk` (t) | Title-row marks | Marks hidden | Upgrade `bob` |
| `--tasks` on `capture-pomodoros` | Agenda, counts, `=name` names | Agenda hidden; counts from plain output | Upgrade `bob`, then Recheck |
| `pomodoro_start_name` | Start list for `=name` | No rows | Upgrade `bob` |
| Template spans, `%t` | Template rows, shelf, preview capsule | Ordinary drafts keep working; `%t` may be refused before writing | Upgrade `bob` |
| `templates list` / `show`, schema 1 | Named templates | Recent templates only | Upgrade `bob` |
| `override`, guard flags | Orange banner; guarded commit; choice card | Plain start; retry without the flag is remembered | Upgrade `bob` |
| `pomodoro_blocks`, `task_blocks` | Full block views below the stack | Standard item stack | Upgrade `bob` |
| `task_complete.unblocked`, `pomodoro_close.unblocked`, `project_note.successors` | Grouped Pull-In choice card; project offers show a New project context and task preview rows | Single legacy wording | Upgrade `bob` |
| `task_complete.keep_moving`, `pomodoro_close.keep_moving` | ⏭ Keep-moving section with the last-planned caption, ready-task lanes, folded reasons, choice keys, and `forward.end.fill` block-diff badge; notifications name the project | Missing arrays decode empty; existing successor offers keep working | Upgrade `bob` for keep-moving offers |
| `relation_successors`, `relation_held`, `relation_check` on capture items, task completion, Pomodoro close, and nested completions; row `relation` `{label,key,event,after}` and `offer.after` | Relation rows join ordered Pull-In groups; held/check notices are passive; counts and notifications reflect relations. Held: `waits_on`, `waits_for`, `scheduled`, `project`, verbatim `message`; checks: `checked` or `unavailable` | Missing arrays decode empty; absent check state is silent; malformed metadata drops while the row remains | Upgrade `bob` for relation successors |
| `pull_in.copy` `{title,capsule,glyph}`, group `copy` `{title,why,tag,fold,glyph}`, `after`, `label`, `event`, and `folded.already_started` / `waits_for` | Bob supplies chooser title, capsule, reason, tag, fold, glyph, relation target identity, and folded-reason line | Missing copy uses legacy per-group Swift wording/order; missing group metadata or fold counts adds no copy | Upgrade `bob` for Bob-authored Pull-In copy |
| Block-diff `reason: relation`, task-block role `relation_successor` | A `link` badge with “Offered by your relation link” help, and relation-successor task styling | Unknown reasons and roles keep their existing neutral fallback | Upgrade `bob` for relation block cues |
| Inbox routing | Route card before submit | Captures without asking | Upgrade `bob` |
| `mail_close`, `agent_todo`, `agent_handoff` | Card | No card | Upgrade `bob` |
| `sub_bullet_depths`, route-only `global_destination`, `items` | Exact children; batch route declaration and per-item route overrides | Depth 1; per-item targets | Upgrade `bob` for global declarations |
| `homes` | Derived names and home chips | Previous naming | Upgrade `bob` |
| `task_link_count`, `max_task_link_count` | Auto-inserted `,` in `x`/link lists and `x=` lists | Older bob can assist `x`/link lists from the plain count; `x=` stays unassisted | Upgrade `bob` for `x=` assist |
| `relation_to` / `relation_from` completion | `~` / `~~` picker replacements and intents | Browse hint replaces rows and dry-run error | Upgrade `bob` |
| `relation_label` completion and `relation` metadata | Suggestions, counts, typed row, token range, direction, owner | Local token scan without metadata. No card without context. | Upgrade `bob` |
| `relation_label` fields `key`, `inverse`, `hide_replacement`, `existing`, `hidden`, `hidden_count`, `one_off` | Canonical keys, inverse phrases, `||` insertions, typed validation, Hidden pill, one-off mode | Local label folding without inverses, Hidden section, or one-off mode | Upgrade `bob` |
| `bob relations list -f json`, `hide`, `unhide` on `relation-label-pref` | Hidden section, ghost hide/unhide rows with ⌃D undo | No Hidden pill. Ctrl-D and Ctrl-H suggest updating. | Upgrade `bob` |
| `bob relations rename -f json` dry run on the `relation-rename-preview` lane, apply on `relation-label-pref` | Rename mode with live preview, merge confirm, draft fix-up from `label_range`s | Ctrl-R gives the update hint | Upgrade `bob` |
| Label meanings, `bob relations describe`, `relation_label_undescribed` | [Two-line label rows and the naming question](relationship-pickers.md#what-a-label-means) | One-line rows, no question | Upgrade `bob` |
| `relation_label_hides[]`, structured `hides_existing_relation_label` warning | Amber preview row, card warning, `· hid` notification suffix | No hide rows; structured warnings decode as text | Upgrade `bob` |
| `relation_grammar` | `~` parses with relation spans; capability warning stays hidden | Calm `predates ~ links` warning; first ⌘↩ only shows it | Upgrade `bob` for `~` |
| `relation_updates[]`, `linked_from_line_updates[]`, `minted_relation_block_ids[]`, `mirror_skipped[]` | 🪢 preview rows, managed-line suppression, separate notification counts | Legacy preview without relation rows; notifications omit relations | Upgrade `bob` |
| `dependency_tie` / `plain_link`, `subsumed_by`, `absorbed_plain_links[]` | Tie capsules, subsumed rows that count as no link, absorbed rows under ⛓ / 🧱 rows | Untied capsules, no tie or absorbed rows | Upgrade `bob` for ties |
| Candidate/span `cancels_source`, `configured`, `relation_cancel`, `relation_cancels[]`, `cancel_effect`, `relation_cancelled_source` | ⊘ cancels capsule, dimmed source, verdict, cancelled span tint, ⊘ rows, `Capture & cancel N task(s)` | Ordinary labels and preview | Upgrade `bob` |
| Candidate/span `completes_source`, `relation_complete`, `relation_completes[]`, `complete_effect`, `relation_completed_source` | ✓ completes capsule, dimmed source, verdict, complete span tint, ✓ rows, `Capture & complete N task(s)` / `Capture & close N tasks`, successor choice | Ordinary labels and preview without successor offers | Upgrade `bob` |
| Label/span `closes_after`, `relation_close_after.message`, `relation_updates[].close_after_message`, `close_after.message` | Grey **✓ completes later** badge, Bob's picker and link messages, one summary of closed and held tasks per draft | Flag defaults false. Missing messages stay hidden. | Upgrade `bob` |
| `moves_dependents`, `dependents` | **moves dependents** capsule (`arrow.turn.down.right`); Bob's moved/stayed rows; `· move {k} dependent(s)` | Missing flags false; omit extra UI without `dependents` | Upgrade `bob` for moving closes |
| Candidate/span `offers_source`, candidate `holds_agent`, `relation_successor` in `capture-complete` | `link` / **offers** or `hourglass` / **holds agents** capsule, successor-label tint; Bob's `message` verbatim, released `already_parked` / `already_closed` in amber, muted `hint` | Missing flags false; verdicts are optional, never inferred | Upgrade `bob` |
| `gcal note` schema 1 | [Event notes](event-notes.md) | Missing command hides menu; Command-E explains upgrade; missing reasons omit rail labels; schema mismatch refuses | Upgrade `bob` |
| `spelling.words` in `capture-parse`, `capture-lexicon` | Red dots | No marks | Upgrade `bob` |
| `capture-related` | Settled Similar tasks band beneath matching cards | Band hidden; preview and capture continue | Upgrade `bob` |
| `wikilink_task_delimiter` / `wikilink_task_query` parse spans, `wikilink_task` / `wikilink_replacement` | Task Wikilink picker with link inserts | Older Bob emits no spans, so no completion | Upgrade `bob` |
| `project_task_move` need, `project_task_move_marker` / `project_task_move_link_marker` / `project_task_move_block_id` spans, `project_task_move` completion context, `picker` (`kind: project_task_move`), `project_task_move` header, row `consequence` / `scheduled` / `hidden` | Move picker with Bob consequence footer, Shift-Return chaining, Add ID, calm Escape status | Older Bob omits the need, so behaviour is unchanged; without aliases, `.` filters | Upgrade `bob` for move bullets |
| `moved_tasks[]` / `move_summary` / `move_hint` on `project_note`, `moved_from` on offers | Moves band with repair footer, ghost titles, move hint, `moved from` label, `Created` notification | Band, ghosts, hint, and labels stay hidden; legacy copy remains | Upgrade `bob` for move previews |
| `record`, `--next-missing-field` / `--record-field`, `record_ref`/`record_tag`/`record_section`, string `group`/`group_key`, `links[]`/`links_copy` | Drafts, Links copy | Old Bob: literal; pre-`e65a72d` Mac: generic rows | Upgrade Bob and Mac |
| `note_files[]`, per-item `record_note`, refusal `draft` / `missing[]` / `invalid[]` | Record commit summary, exact `note_files` Markdown, and inline refusals; malformed rows degrade to generic preview | Generic preview and result copy | Upgrade `bob` for record result details |
| Notebook `capture-targets` and route fields, `item_kind: "note"`, `destination_kind: "notebook"`, per-item `notebook`, and notebook `note_files[]` | Notebook route and parent rows, safe notebook ID copy, note previews, and exact create Markdown | Missing optional metadata decodes away; ordinary capture remains usable | Upgrade `bob` for notebook-specific display |
| Album route/record fields and `album_holds_no_tasks` | Album route names and destinations; one-key `@stem/` footer fix | Older Bob keeps the path layout; refusals stay plain | Upgrade Bob for album display |
| Explicit unknown block-ID `intent` | Opens the New ID composer without showing task-link candidates | Missing intent keeps the legacy Link behavior | Unrecognized intents stay unsupported |

pre-`e65a72d`: `record_ref` keeps string `group` as a generic list (Tab does not accept); `record_tag` is `Hidden note`; `record_section` is H2/`#hide`.

`capture-related` waits 350 ms; older bob is remembered per executable.

## Meeting notes

`bob ref meet` owns matching, hashing, and writes. The app passes one opaque EVENT argv and `-c` and never parses notes.
Receipts:
[Meeting notes](meeting-notes.md).

Commands: `ref meet -l -f json`; `ref meet [EVENT] -c -d -f json`; `ref meet
EVENT -c -f json --expect-sha256 HEX`. Optional `--parent NOTE`, `--status
next|ready|wip|read`, `--overwrite`. Omit status for Bob's default. File only `would_file` with
`meeting.ref` and `notes.sha256`. Schema 1;
null list `ref`/`block_id`/`root`; `candidates[]`, `parent_candidates[]`,
`existing`.
Exit-2 JSON choices decode; other failures and schema ≠ 1 error. Filed vs
queued stay distinct. Exit 2 `unrecognized subcommand 'meet'` caches
unsupported per executable.
