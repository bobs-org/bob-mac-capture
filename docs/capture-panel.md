---
title: "Mac Capture panel"
description: "Panel lifecycle, editor, snippets, layout, submission, live preview, and clipboard semantics for Bob Mac Capture."
---

The panel owns presentation, process orchestration, and hotkeys; `bob` owns grammar, completion, previews, and vault mutation ([thin client decision](https://bobs-org.github.io/develop/decisions/#mac-capture-is-a-thin-client)). Related references: [Pickers](pickers.md), [Task pickers](task-pickers.md), [Relationship pickers](relationship-pickers.md), [Capture previews](capture-previews.md), [Keyboard](keyboard.md), [Protocol](protocol.md), and [Architecture](https://bobs-org.github.io/develop/mac-capture/architecture/).

## Panel

- Bundle identifier: `org.bobs.bob-mac-capture`.
- App type: `LSUIElement` resident menu-bar app.
- The menu-bar icon's menu offers Capture, Settings, Recheck Bob, Restart Bob Mac
  Capture, and Quit Bob Mac Capture, plus a conditional
  `bob Not Resolved — Open Settings…` row while `bob` is unresolved. Restart and
  Quit stash a nonempty unsent draft (a Task Go-To (`/`) draft and capacity 0
  excepted); restore it with Control-S after relaunch. There is no confirmation
  dialog. Restart refuses to quit when the process is not launched from an
  installed `.app` bundle or that bundle is gone. See
  [Install](install.md#updating-reinstalling-and-rollback).
- Production hotkey (the default): Control-Shift-Command-I.
- Development/rollback hotkey: Control-Shift-Command-R, selectable in Settings.
- `Command-\` also opens Capture. It is on by default (Settings › Hotkey), independent of the production/development choice. Pressing it again while Capture is focused opens today's Pomodoro ([Keyboard](keyboard.md)).
- The hotkey path uses a pre-warmed non-activating `NSPanel`; subprocess work stays
  off that path. A show (hotkey or Ctrl+Tab) skips re-spawning `capture-targets` when
  the last targets refresh started less than 5 s ago; vault watchers, Recheck Bob,
  launch, and failure recovery always refresh. The idle agenda still revalidates on
  every show.
- A fresh popup has a one-line editor and persistent footer. An empty draft shows
  today's [Idle agenda](idle-agenda.md) below the editor, or no placeholder when
  disabled or empty. The first frame uses a compact fallback until SwiftUI reports
  editor, auxiliary, and footer metrics; height then tracks that content. Each show
  anchors the top at AppKit's center() for the compact panel, cached per screen, so
  the input stays at one eye line. The agenda pane and auxiliary height share a
  viewport from the measured plan: cached plans paint synchronously with no
  zero-height frame. Typed previews grow downward under the existing clamp and
  slide-up rule. Measured heights include the titlebar safe-area inset. The editor
  ceiling is the visible frame minus margins, chrome, and a reserved auxiliary
  minimum. The window ceiling is the visible frame minus 24 pt. Resize is instant.
  Height is content-owned; width is user-resizable and reflows the editor.
  Completion, destination, preview, and error details live in the auxiliary overflow.
  When the budget binds, the editor and that region scroll; the footer stays visible.
  Open menus pin the region at its top. New errors scroll only without a menu.
  The canceled-draft stash picker shows a fixed **Shift-D Delete All** action and
  up to five draft rows; longer stashes scroll, and a tight screen keeps that action
  before row height.
- **Title.** Bullet-b glyph plus `CLI <bob>` and `APP <mac>` versions,
  centered on the traffic lights, identity-cached. Launch prefetches; show
  re-reads on change or failure; Recheck Bob resets. Clean builds name the
  commit, tagged ones the bare number. `.dirty`, `+unstamped`, `unknown`,
  `not found` warn orange (`!` if bob is missing). First reads show `…`;
  updates tint accent for one show.

Agenda requirements use the preview's teal diamond: hollow pending, filled met,
faded moot/excluded, slashed dropped, or carried arrow. Bob's annotations control
`[c]` replacement; older responses keep them. VoiceOver names state and level
([Idle agenda](idle-agenda.md)).

Canceling or completing the prompt restores editor focus. The editor starts at
one line, grows to its screen budget, then scrolls.

The Go To `/` ⇄ `//` scope swap never unmounts the picker card: continuation
and peel keep the old rows while the new draft analyzes, then replace them in
place with height unchanged. See [Go To Notes](go-to-notes.md).

## Editor

- ⌘Z/⇧⌘Z undo/redo text only. Parse, caret, picker, and route repaints add no steps;
  unchanged-character edits are dropped. A snippet insertion is one undo step.
- Capture validates UTF-8 byte ranges from `bob capture-parse --format json` and
  ignores malformed span sets. `CaptureEditorPalette` colors all markers and
  wikilink parts (delimiter, target, heading, block, alias). `wikilink_task_delimiter`
  gives `((` and `))` the Obsidian delimiter color. Bob’s `themes` tint name ranges.
  In `task_type`, `#` and quotes use tertiary ink and names use normal ink over
  tint. Unconfigured names get a dashed orange underline unless the caret is
  inside. At either line edge, including a child `- #f`, typing `#` plus a letter
  opens the type menu on the first analysis. A trailing `#` opens it for an
  incomplete marker.
  Close-list spans `pomodoro_close_in_progress` and `pomodoro_close_complete` are
  orange and green like the selected rows; `task_complete_sigil`,
  `task_complete_note`, and `task_complete_block_id` reuse complete-green, route,
  and block-ID colors; `pomodoro_close_drop` is
  muted gray. The Work Log index span `pomodoro_close_log_index` is cyan like the
  typed close-card line, not a completion kind.
  The editor also auto-inserts `,` between close task numbers: typing `1`–`9`
  right after a task number in a close list inserts the separator itself
  (`x1` + `2` → `x1,2`). Typing `2` right after the `x` in `12x` never inserts
  a comma. `x` and link close
  lists use the running Pomodoro's numbered Task Link count; `x=` lists use
  the largest lineup among today's open entries. Sized closes render on the
  [close card](capture-previews.md#close-card) with one session-tinted
  `Nx · as of HH:MM` chip; see
  [Closing at a size](https://bobs-org.github.io/capture/#closing-at-a-size). Backspace immediately after
  an auto-inserted `,<digit>` removes both characters together (`x1,2` →
  `x1`); a manually typed or pasted comma stays native. The in-memory agenda store runs
  `bob capture-pomodoros --format json --tasks` on one shared lane: a
  prefetch at launch, filtered vault events (visible `.md` notes and the
  Tasks filter, never `.git/` or attachments), every panel show as
  stale-while-revalidate, after each successful submit, on wake, unlock,
  day change, and clock change, and fresh after Recheck Bob or a bob
  executable or directory change. One refresh is in flight at a time with
  at most one follow-up, byte-identical output publishes nothing, and a
  snapshot whose date is not today is never shown. An older bob without
  `--tasks` hides the agenda and serves the count from plain
  `capture-pomodoros` until Recheck Bob or an executable change. The
  running count and `x=` bound follow the store: both clear when the snapshot is
  not today's or the latest refresh failed. Each assist runs only when its lineup
  has fewer than 10 numbered Task Links; an older bob without
  `max_task_link_count` disables only the `x=` assist. The bound is conservative:
  a lineup of 10 or more disables `x=` assistance even when the actual target has
  fewer.
  Replacing or clearing the Bob client invalidates
  in-flight counts and assist parses so a stale count never re-arms the
  assist. The decision uses bob's `capture-parse` close-list spans and item modes,
  so the app never parses close syntax.
  `global_route` reuses the destination color. `directive` spans use teal; each
  `template_placeholder` and `template_field` uses the same slot hue, selected by
  `field % 6` from orange, teal, pink, green, purple, and brown. Template diagnostics
  underline their typed ranges in red; ordinary drafts keep their existing highlighting.
- Bob marks sealed project-note spans with `project_note` (`create` or `offer`).
  One manila chip covers route, separator, ID, seal and placeholders (16% brown,
  26% with Increase Contrast). The route stays blue and a following `#name`
  keeps its pill. In `@route^id@`, name, separator and seal are brown. In
  `@route:id@`, `:` and `@` turn Pull-In green. Unknown values keep only the wash.
  Older Bob omits the wash and paints a brown seal. Sealing either form skips
  pickers, completion and `capture-rewrite`.
- Depth-bearing `[ ]` markers keep their literal bytes under a teal wash (16%,
  28% with Increase Contrast). The preceding `- ` and trailing space stay plain.
  Type `- [` then Space to expand a requirement, or `*` after a Bob-recognized
  bullet to get `- **|**`. Backspace removes either marker as a unit.
- Bob-reported drawer titles paint semibold in the section color; their `**`
  delimiters use tertiary ink, returning to full ink at the caret. Bytes and offsets
  never change; stale spans leave ordinary text.

See [Idle agenda](idle-agenda.md) for the agenda UI.

### SASE recipe highlighting

From Bob grammar 52, [SASE recipe assist](settings.md#sase) colors `%sase:`
tails and fenced recipes. Each item sends only its recipe to one local `sase lsp`
process. Plain drafts start no server and request no tokens. Submitting or
clearing closes the documents.

See the [SASE recipes guide](sase-recipes.md) for drafting and editing workflows.

Bob’s tint shows during startup. Unchanged tokens keep their colors through
edits and retries. Project tags use the server’s 18 hues. Disabled, unknown,
and deprecated tokens dim. Move the caret to a dotted underline to read the
diagnostic in the footer. Diagnostics never block submission.

Shift-Command-E preloads the settled block as one edit (`%sase: <text>`, or a child
fence for multi-line recipes, keeping `%o:agent` on the header). Tab on an empty
`%sase:` tail preloads the same way.
Shift-Return in a non-empty tail promotes it into a child fence split at the caret;
in a fence payload the same key inserts a plain newline.

## Snippets

Capture snippets load at launch from `snipstop export --profile capture`. It watches
the config parent and refreshes on Recheck, override change, or dirty re-show.
Missing config/binary gives silent `--` → `—`; errors retain last-good. Status exposes
count and revision metadata.

Lexical guards and Bob parse spans veto non-neutral overlap; `--`/`--3` stay ASCII.
Nested triggers work inside fields to depth 8. `⇥ k/N` marks numbered fields
(VoiceOver: `Field k of N`). Escape/Ctrl-[ keep sessions; Discard, Control-C, submit,
and stash/template restore clear them.

Ctrl-G, S and **Edit → Insert Snippet…** open a 5-row searchable card in the
auxiliary slot. Return or Tab inserts at the saved caret without submitting.
Keys: [Keyboard](keyboard.md#snippet-picker-keys). Settings:
[Settings](settings.md#snippets).

Grammar-52 SASE payloads lazily use a separate snapshot. Tails allow single-line
snippets; fences allow multiline snippets with prefix and tabstops shifted. `#{project}`
needs an LSP-bound project. Tab yields to SASE completion. The picker uses this scope
and explains unavailable project snippets.

## Inline completion

- A missing or lower `grammar` on `capture-parse` disables Capture and shows
  "Update bob to use drawers and % directives" without changing the draft.
  Grammar 3 or later captures. Recheck Bob or a new executable identity drops the
  previous evidence until a matching parse lands. A parse that has not yet arrived
  keeps Capture disabled without that message.
- Bob may send `initial_selection: "none"` on any completion context. The
  menu then opens with no highlighted row. Return captures the draft as
  typed; Tab takes the first row; Down / Ctrl-N select the first row
  without inserting; Escape closes the menu. A disabled row consumes Tab,
  Return, and click without editing. The footer shows Bob's selected-row
  summary, or `⇥ take the first · type a letter · ⏎ capture as typed`
  when nothing is selected. File under highlights its first eligible
  non-inbox row (`first_run`).
- A bare `%` opens the CAPTURE AS menu from Bob's `directive` need: token,
  name, summary, and detail in Bob's wording. Additive `group` / `kind`
  fields split Item and Task section headers and tint each row by the span
  it inserts (`fresh` blue, `schedule` green, `priority` orange, `directive`
  teal). Older bob omits those fields and keeps a flat teal list. A `%z`
  Stage 2 menu uses the `snooze` context with schedule tint. The menu grows to
  every row Bob returns and scrolls only when the screen cannot fit it. Other
  menus keep the five-row viewport. A bare `#` opens the Task type menu the same way,
  with nothing selected until a key highlights a row, and `@route+id#` opens the
  [place menus](#drawer-menu) unselected too. Bob supplies notebook section titles,
  captions, groups, empty hints, result labels, and footer copy through the additive
  `place_menu` object. First-level notebook section bullets use the
  `notebook_section_bullet` completion context; ordinary bullets under a note remain
  plain note content.
- Type leads: Bob previews leads (`Fix…`); accept a row (`#f` → `#fix Fix ▌`).
  With a space/tab suffix (`#f stranded`), insertion is `#fix Fix stranded`.
  Control/Command-Return skips it; `\` opens the menu.
  See [Typing tasks with `#<type>`](https://bobs-org.github.io/capture/#typing-tasks-with-type).
- One live key expands unique prefixes with `auto_apply` (`#b` → `#build ▌`,
  `=b` → `=build▌`, `x=2b` → `x=2build▌`); a `task_type` row's `lead` lands
  as a second undo edit (`#w` → `#write Write ▌`). Backspace/⌘Z remove lead,
  then marker; after Ctrl-B, Backspace deletes it per character. Tab and
  Return variants are consumed while the lead is untouched; lead-free
  expansion keeps the ~350 ms Return grace. Paste, IME, undo, rewrites never
  expand; `=`/`x=` absorb letters, `#` or a lead one Space. Rows underline
  Bob's prefix or a single-letter accelerator's first match.
- [Route scopes](https://bobs-org.github.io/capture/#route-scope-expansion)
  and [task tags](task-tags.md) expand likewise, with no lead. `@1z` →
  `@sase_blog_zettel/▌` and `@3s` → `@sase_blog_contents#▌` open Bob's record or
  section menu, which owns Tab and Return after the grace; `@4mon` →
  `@sase_monitor▌` absorbs `itor`. Scoped rows lead with the stem, underlining
  Bob's `accelerator`.
- Inside a grammar-52 sase payload, `sase lsp` completion opens on trigger
  characters, continued typing, and Ctrl-Space. Rows reuse the Capture list,
  ranked by `sortText`/`filterText`, with resolved docs in the footer. Tab and
  Return apply `textEdit` (structural re-indent, snippet tabstops, then a
  server `command` when present). Multi-line items drop on `%sase:` tails.
  Bob's `capture-complete` stays inert in the payload.
- Inline completion calls
  `bob capture-complete --all-tasks --cursor BYTE --format json -- <draft>`; accepted
  ordinary candidates apply the server-provided byte replacement range and
  `cursor_after` exactly, restoring a collapsed caret at that offset. Route completion
  also covers the route side of `@route^block-id` and `@@route` anywhere in the draft.
  Notebook rows show Bob's `title`, `summary`, `owner`, and `breadcrumb`;
  record rows its emoji, label, count, title, breadcrumb, and dimmed
  `summary`. The route stays the insertion identity. Item-start `@eat/`
  opens records from typed or accepted routes, with the caret after `/`. A bare album route refuses with
  `album_holds_no_tasks` and offers the one-key `@stem/` rewrite as a footer
  button. [Route scopes](https://bobs-org.github.io/capture/#route-scopes)
  bypass the warm cache; Bob's rows or empty state show under its kind
  header (`Albums`), `description`, and digit `legend`. Home rows (`@4`–`@7`)
  trade the filename for `breadcrumb`, `summary`, and `root` pill; empty
  ones hint `broader` (`Try @6`). In a notebook
  `@route+` picker, `item_kind: "note"` rows use a book icon and note count, omit
  task status, and keep Bob's ID-less Add block ID flow. The reference File under
  card accepts only area and project targets and never offers inboxes.
  A leading `@` and its fragment stay completion-active before the draft
  is routable, so an empty editor completes the marker-only `@route+block-id`
  toggle. Cached route completion strips `@@` as
  Bob does. The ID side of `@route:` and `@route^` opens the Block ID
  Picker, never the inline list (see [Task pickers](task-pickers.md)).
  While route completion is visible, typing `+` directly after the route text accepts
  the selected route and keeps the `+`: an exact typed route (case-insensitive) is kept
  as typed, otherwise the selected candidate's route is spliced in, and the task picker
  opens.
  Typing `,` after a partial route also accepts the selected route, keeps the
  comma, and asks Bob to rewrite it as the Parent Task `+` selector. An exact
  typed route leaves comma to Bob. A complete target run gets ` +` and opens
  Parent Task; other commas stay literal. Record-note comma restore requires
  Bob's `record_ref`; native Undo restores comma in one step. First-level
  `- #`/`- /` opens sections; `#hide` hides nested bullets.
  Typing a bare `@@` after an item-local `@route` or `@route+block-id` marker calls
  `bob capture-rewrite --cursor BYTE --format json -- <draft>` at once on its own
  lane. Bob's text and cursor apply only while the visible draft still matches;
  the app announces Bob's summary and reruns parse/preview. A marker Bob cannot
  absorb (`@route#Section`, `@route^block-id`, `@route:block-id`, a Pomodoro-note
  `#`) leaves the draft untouched with Bob's notice.
  Typing `^` immediately after a complete `@route:id`, `:` after `@route^id`,
  or `+` after `@route:id` or `@route^id` uses that same rewrite lane. After `@route+block-id`,
  typing `:` or `^` switches to the corresponding `@route:id` or `@route^id`
  form. A glued `.` after a complete `@route:id` or `@route^id` toggles between
  those separators, including the sealed project-note forms; after `@route+block-id`
  it switches to `@route^block-id`, like `^`. A glued `,` after a complete `@route:id` or `@route^id`
  switches to `@route+block-id`, like `+`; after `@route+block-id` it keeps
  opening the next parent pick. Bob judges eligibility from the post-key draft and
  caret; a matching reply consumes the key, switches the separator, and leaves the
  caret after the unchanged ID, so keys repeat without moving backward. The new
  key must sit against the ID, and suffixes already inside the marker (`#name`, `+`, `=`), `@@`, `@!`, and other
  marker families type through. A project note is sealed with `@` instead of `+`
  (`@route^block-id@`), so `+` toggles after `@route^block-id` like it does after
  every other separator. After a sealed marker, `:` after `@route^block-id@` and `^`
  after `@route:block-id@` use the same lane to switch between the two project forms
  (an older bob leaves them literal), while the same separator or `+` after a seal
  stays literal and `@` itself is never a rewrite key. Undo after a successful rewrite
  restores the literal post-key draft, including `.` and `,`. An unchanged key (e.g. bare
  `@route:` or whole-item `^`) types literally; its picker opens as usual.
  This needs bob's `switch_block_id_separator`.
  After space or tab, `=` opens Links To; Space restores `= `, Escape restores
  `=`, and Undo restores the prior draft. Spaced `-` stays literal. At a
  first-level Work Log bullet under `x`/`x=`, `.` becomes `*` without holding
  later edits (or `x .` → `x *`), so fast `..` still types one literal. In past `x=` tokens,
  `-`/`.` map to
  `~` (`x=2-`, `x=build1.`). Close-slot `x`/`s` become `!`/`*`; otherwise
  literal. `=XS` starts a Pomodoro. The past-segment `-`, glued `x=` `.`, and
  close-slot `x`/`s` aliases hold later edits and Return until Bob replies,
  then replay them. On timeout, the key stays literal, edits replay, and Return drops with
  “Bob did not answer; press Return again”. Old bob stays literal with update hint.
  After bare `~`/`~~`, `=` flips direction and opens the picker. Glued `~`/`=` flips
  a complete relation token; after a label, only `~` flips (`=` is text).
  After `@route`, `.`/`;` keep their `^`/`:` Block ID aliases; sealed
  first-level `- .`/`- ;` keeps Move, and `- ^.` makes `- ^^`. After body
  text plus space/tab, `.` gives `@` where Bob opens route completion unless
  the item is already routed; once routed, `.` gives `&` first and falls back
  to `@` only where `&` cannot open; `;` falls from `:` to `*` where Bob opens
  Blocks. Bob decides; the app
  applies the edit and requests completion; Undo restores the key. At an empty
  item start, `.` aliases `@`. `/` aliases `#` wherever Bob opens
  its menu, except after album routes (`@eat/`) and in `=/`, `[[folder/`,
  sections, or Pomodoro names. `\` aliases `#` at an empty item start and `%` at
  the directive menu (`Buy milk \` → `Buy milk %`); before title text,
  on continuations, or after another `\`, it stays literal. Same-key
  double-tap or Undo restores the key. Type menu restores `\`; route list
  restores `.`. Before Bob replies,
  it re-asks the first key; it holds a second only when that rewrite is `#` or `%`.
  A fast `==` (350 ms) restores literal `=` in the
  editor, picker, or label card; other keys, caret moves, paste, Undo, or
  dismissal clear that arm, and a slow second press flips twice. After spaced
  `.` → `@`/`&` and `;` → `*` aliases, fast `..`/`;;` (350 ms) restores one
  literal key; Space/Escape/Ctrl+[ restores on an empty route list or picker. Caret
  moves, navigation, modifiers, and other keys clear either arm.
  Thus `...` after body text takes four presses (as `===` gives `==`); item-start
  `.` gives `@`, `..` types `.bashrc`.
  Typing `|` after a `~note:id` or `~~note:id` uses that rewrite lane too.
  Bob glues the pipe to the token when spaces or tabs separate them, then the
  completion response opens the relation card. Undo restores the literal
  post-key draft. This needs bob's `attach_relation_label`; older bob keeps
  the space before `|`.
  The relation card keeps the query field separate from the highlighted label.
  It fetches the label catalog once when it opens, filters locally, and accepts
  the selected row with Tab without another Bob request; Ctrl-N/P and Down/Up
  move the selection while leaving the query unchanged.

## Drafts

What you can type in the editor. The canonical token contract is [Capture syntax](https://bobs-org.github.io/reference/capture-syntax/); the app colors the span kinds `bob` reports, asks `bob` for completion at the real caret, and never parses punctuation itself.

A draft is one or more capture items separated by one or more blank or whitespace-only
physical lines, with an optional route-only `@@route` declaration anywhere in the
draft. It routes otherwise-unmarked items to `route.md`; it does not choose a task
parent. Local item markers such as `@route+block-id` still select a parent for that
item. A line
containing only `@@...` declarations is metadata rather than a capture item. Any local
item marker still wins for that item, and if the same item also declares a global
destination, Bob reports a shadow warning instead of guessing. Unsupported `@@` forms
are Bob diagnostics rather than literal task text. Typing a bare `@@` inside an item
that already has an absorbable `@route` or `@route+block-id` marker moves that reference
onto the `@@`; non-absorbable markers such as `@route#Section`, `@route^block-id`,
`@route:block-id`, and bare `#` produce an explanatory notice without changing the
draft. Within each item, the first nonblank line is the parent, followed by zero or more
authored `-`/`*`/`+` bullets. Column-zero bullets become first-level authored children;
each extra two ASCII spaces nests one level deeper.
A marker (`@route`,
`@route+block-id` alone to ensure Next and relocate an existing Task Link,
`@route+block-id #type` (a separate token) alone to ensure Next and retype to `#type`,
`@route+block-id!` alone for the explicit two-way task-toggle item,
`@route+block-id` with body text for an
existing-task sub-bullet, `@route+block-id#drawer` to file under one of that task's
drawers (its bold child bullets) once body text exists, creating the drawer when it is
missing, `@route^block-id` for an ordinary task with an authored block
ID, `@route^block-id #type` to type the new task, `@route^block-id@#pomodoro` for a project note (with ` :id` / ` ^id` tokens
on its task bullets), `@route:block-id@#pomodoro` for a project note whose
open tasks you then pick from to link,
`%s<N>`, `%p<N>`, `%`, …) at the end of any valid line configures that item even
when it appears on a child line. The app never parses that punctuation itself:
highlighting and completion follow bob-cli's semantic spans. Both families complete
their route side; only the `+` family's right-hand side offers existing tasks, `#` after
a resolved `@route+block-id` offers drawers once the item has body text (the
[Drawer menu](#drawer-menu)), and the `^` family's authored ID opens the New ID picker.
A project note's ` :id` bullet becomes a Next task linked into the Pomodoro and its
` ^id` bullet a named task. The retired `@route::block-id`, `@route^block-id+`,
and `@route:block-id+` spellings are parse diagnostics, not supported forms.

```text
Prepare the launch review
- Confirm the rollout owner
  - Send the owner the final date
- Attach the final checklist @work %p1
  - Verify the links

Write release note @notes#Ideas
```

```text
@@foo
First task

Second task @bar
```

```text
First task
- Child detail @@foo

Second task @bar
```

Bob's routed marker syntax works directly in the editor. `@route^block-id` captures an
ordinary `[ ]` task with a trailing `^block-id` and no Pomodoro task link, while
`@route:block-id` keeps the Pomodoro-linked next-task behavior. When that existing
task is Blocked only by its own open prerequisites, Bob drops those links;
the preview shows a `dropped dependency on …` chip (`dropped N dependencies`
for several). A refused drop — the task's project is blocked, the
target is a `^prj`, its Depends-On line needs repair, or several `[scheduled::]`
fields still block it — keeps the task unlinked and the preview shows Bob's
not-linked sentence with the promoted prerequisites. `@route:block-id#name`
targets a named open Pomodoro by slug, and `@route:block-id=<X>` or
`@route:block-id#name=<X>` atomically starts that session (empty is 25 minutes). The `=<X>` suffix highlights as its own
`pomodoro_start` span, never offers completion inside the suffix, and keeps
`#name` completion ranges ending before `=`. Preview renders Bob's resolved session — selected Pomodoro,
5-minute-rounded start/end, duration, and created-entry state; an already-running session surfaces as a preview error. A whole-item `+[N]`/`-[N]` draft adjusts the current Pomodoro instead
of capturing a task: each unit is 5 minutes, the
count defaults to 1 (a bare `+` is one unit), subtraction clamps at zero and
reports requested versus applied minutes, and the item must contain only the
signed count. The `+N` token highlights as its own `pomodoro_adjust` span and
never offers route or task completion. Preview renders Bob's resolved
before-to-after timing, signed minute effect, and target line; a missing or ambiguous target surfaces Bob's error as a preview failure. A whole-item
`++[N]`/`--[N]` draft shifts the whole running session instead of capturing a
task: each unit is 5 minutes, the count defaults
to 1 (a bare `--` is one unit earlier), the duration is unchanged, and the item
must contain only the operator. The `++N` token highlights as its own
`pomodoro_shift` span and never offers route or task completion. Preview renders
Bob's resolved before-to-after timing, minute effect with later/earlier, and
target line with a double-chevron row; the footer
says **Shift** and the notification summarizes the returned shift. A whole-item `=`/`=<X>`
starts the next future Pomodoro instead of capturing a task: empty is 25
minutes and `<X>` mirrors the `se<X>` snippet, the item must contain only the
operator, and the `=` token highlights as its own `pomodoro_start` span and
never offers route or task completion. Preview renders Bob's resolved session,
day-file destination, and queued Task Links, including in mixed drafts. When a
bare `=` would run into the next open event, Bob fits it before that event
instead: a teal banner (`FIX fits before Swings!`, `20m, not 25m ·
Swings! 09:30–09:45`) with a `Full 25m` chip for the escape hatch (`=fix5`),
a teal fitted duration, and `· fits before …` on the status line and
notification. Restart and swap cards match; a counted `=5` keeps the orange
run-past banner. The
same `=` token
overrides the running Pomodoro when one is open: `=` / `=<X>` restarts it now
with fresh `se<X>` timing, and `=name` swaps that Pomodoro in (taking over
the running ledger unless timed) while the old session returns to
first future. Preview renders an orange override banner plus Bob's resolved
before → after range and demoted row. An override commits only after
its warning was on screen. Claimed `==` is a retired teaching error. Type `x`, a blank
line, then `=` to close the running session and start the next one in a single
draft. A whole-item `x` closes
the running Pomodoro; `@route:block-id=x` links an existing task first (with the
same prerequisite-drop behavior; a refused drop keeps today's history link), and
`<text> @route:block-id=x` creates a task inside that session before closing it.
Appending task numbers chooses each Task Link's outcome (`x2`, `x!2`, `x1!2`); a
note-free `x0` resets the session to first future while a note-bearing `x0` defers
all (single-quote tokens containing `!`, `*`, or `~` in zsh). The same suffix
works on link forms. Work Log bullets log while closing: type `x`, then `⌃J`
for a `- ` bullet and the entry text, numbered or positional, before the
unchanged close writes it to that task's Work Log; `⌃J` then `Tab`
nests a `  - …` detail under the entry, `⌃J` then `⇧Tab` starts the next entry,
and `⌫` on a bare `- ` row deletes it. Bullets are numbered all or none, and
a leading number is always a task number, so `- 1 fixed 3 bugs` needs no escape.
Numbered entries
get a cyan index chip matching the card's entry line, while positional
entries get none. Text on the `x` line itself still takes an inline entry
(`x wired the lexer` logs to task 1; `x *` logs to all). A trailing `~<K>` drop list on a whole-item start (`=~2`, `=3~2,4`,
`=bugs~2`) starts the next session without those numbered queued Task Links,
using the numbers the start card shows. The
dedicated close preview shows Bob's session timing, task transitions, Work Log entries
with their details, next session, and — when dependents unblocked — an
**Unblocked** section mirroring the `!` card rows. Missing or ambiguous running
sessions surface Bob's error in the preview. [Dangling lists](capture-previews.md#close-card)
preview dimmed with **Close** (or **Start**) disabled until the missing input
is typed. A marker-only `@route+block-id` ensures that existing task is Next and
relocates its Task Link with the same prerequisite-drop behavior, `@route+block-id #type`
retypes to `#type` and ensures Next, `@route+block-id!` is the explicit
link-presence toggle following Bob's `toggle_direction` contract, and
`@route+block-id` with body text nests beneath the task. `@route+block-id#drawer` files the bullet in the drawer
Bob matches by exact title (creating it when missing) once body text is present; a
free-standing `#` at an item edge opens the task-type menu instead, with refused names
shown dimmed and Return a no-op. Named Pomodoros are reached with the whole-item
`^route:id#name` link instead. The app labels Ensure Next
versus Set Next/Open from Bob's `toggle_behavior`, never parsing `#` or `!`. The `@route+` parent-task picker (and the vault-wide `+` picker) plus Add block ID prompt are how a task
without a block ID becomes selectable. The app does not duplicate those grammar rules; it
colors the span kinds Bob reports, asks Bob for completion at the real caret, and
submits the original draft text.

## Place menus {#drawer-menu}

Bob-authored `place_menu` chrome selects the title, destination caption, group headers,
create-row prefix, empty-state hint, result count wording, and footer hint. The app keeps
Bob's candidate order, detail, refusal, consequence, replacement, and cursor offset. A
newer `place_menu` kind or group remains visible as a string instead of hiding its rows.
When an older Bob omits `place_menu`, the drawer menu keeps its legacy presentation.

### Notebook sections

A glued notebook `@route#` keeps Bob's `section` context plus `place_menu`
chrome. A first-level `@route` bullet opens `notebook_section_bullet`:

```text
@dev_nvim
- #Setup
```

Bob's `notebook` / `draft` / `new` groups, continuation (`\n  - `),
`cursor_after`, `detail`, `refused`, and `consequence` are painted as
returned. The first enabled existing row, or a lone clean create row, is
selected; `initial_selection: "none"` leaves a near-miss or refused row
unselected. A nonempty `empty_hint` keeps an empty menu visible until
Escape. A new notebook `section` span (`section_action: "create"`) gets a
dotted purple underline; existing sections do not.

### Task drawers

A glued `#` after a resolved `@route+block-id` with body text names a
**drawer**: a direct child bullet whose whole title is bold
(`- **Release Notes**`), with notes nested beneath. `Text @foo+bar#`
opens Bob's `drawer` completion with **nothing selected**, as with `%` and bare `#`:

```text
╭─ DRAWER · ^bar Upgrade Postgres (foo) ─────────────────────╮
│ ON THIS TASK                                                │
│   Notes                                           3 notes   │
│   Future Work                                     1 note    │
│ RECENT                                                      │
│   Motivation                  used in 12 notes · 3 days ago │
│   Acceptance                  used in 4 notes · last week   │
├─────────────────────────────────────────────────────────────┤
│ Adds after "2 GB RAM" in Notes                              │
╰─────────────────────────────────────────────────────────────╯
```

- **Groups.** *On this task* lists the task's drawers in document order; *Recent*
  lists drawers used in other notes, creating the chosen one on this task. Headers
  reuse the Pomodoro-name menu style.
- **New drawer.** A name matching no drawer adds one dashed
  `＋ New drawer Perf Budget` row. A refused row (reserved name, near-duplicate)
  is dimmed with Bob's reason, and **Return** on it does nothing.
- **Footer.** The footer shows Bob's one-line consequence for the selected row
  (`Adds after "2 GB RAM" in Notes`) or the key hint.
- **Counts and ages** (`3 notes`, `used in 12 notes · 3 days ago`) are Bob's `detail`
  text. The app counts nothing itself.
- **Keys.** **Return** submits the draft unchanged (Bob refuses an incomplete marker
  in the preview); **Tab**, **↓**, and **Ctrl-N** select the first row; typing preselects
  the best row; **Escape** closes. Accepting splices Bob's `replacement` and `cursor_after`.
- **Highlighting.** The `#name` drawer span uses the section color family.
- **Typing.** At the end of a nonempty title Bob reports as a drawer, Shift-Return,
  Option-Return, or Ctrl-J inserts a nested `- ` note after the closing `**`. A typed `*`
  moves past the closing pair without changing the title. Return keeps its capture meaning.
- **No target.** When the task cannot be resolved, Bob returns a warning and no rows, so
  no menu opens.

The [live preview](capture-previews.md#drawer-captures) shows where the bullet lands and
whether the drawer is new.

## Live Preview and Clipboard Semantics

The live preview calls `bob capture --dry-run [--no-clip] --format json` after
debounced edits. The last good card stays until the current answer lands;
after ~120 ms it dims with a header glyph. A spinner shows only before the
first card, and caret moves never blank it. It omits `--no-clip` only when that
draft's accepted, compatible parse reports `%c`; opening the `%` menu never
reads the clipboard.
Each `%c` item shows Bob's exact clipboard content
(see [Clip card](capture-previews.md#clip-card)). Bob treats `%l` as a
companion-audio request on an eligible URL-only reference, so
`https://arxiv.org/pdf/2609.12039 %l` stays a reference while you type.
**Preview** and **Capture** resolve Bob's clipboard provider.
While key with a compatible clip directive, it watches the pasteboard change
counter at most once per second and refreshes when it changes, reading no
content. A `%s<N>` schedule is rolled once per draft and reused.

### Caret Go To

A whole-draft [`@route^id`](https://bobs-org.github.io/capture/#going-to-a-task-with-at-route-caret)
shows the destination and kind/archive badges without a write preview.
**Go To ↗**, Return, Command-Return, and Control-Return re-resolve before opening.
Success clears the draft without history or stash; failure retains it.
Missing targets show a calm card; click a suggestion or press Command-1–3 to
replace the draft. Duplicates require clicking a hit; Return stays disabled.
Control-C discards. See [Block ID browse](task-pickers.md#block-id-picker)
for `@route^` / `@route.` rows: Return opens; Tab completes.

## Submit

A successful aggregate capture hides the panel; failures keep the full draft and an
actionable error. Control-Return uses one `bob-open-notes` URL to open tabs and land
on each captured line (bob-navigation-hotkeys ≥ 2.44.1); older plugins ignore it.
If older Bob omits `open_notes`, tabs open without landing. A staged jump pin wins over
  this landing: the app opens the one-entry jump URL instead, so Control-Return
  behaves like Return while a pin is staged (see [Successor offers](capture-previews.md#successor-offers)).
  A successful reopen starts clean; a retained draft (Escape or failure) reopens
  as left. Escape and Ctrl+Tab retain a nonempty draft, caret, and snippet session.
  See [Gap Notes](gap-notes.md) for `gap_note.offer` behavior.
  **Discard** permanently clears the draft without stashing, while Control-C
  stashes a semantically nonempty draft first (with the Task Go-To and
  capacity-0 exceptions [below](#canceled-drafts)) and then clears it. A
  graceful quit (Quit, Restart, or the restart `just install` performs)
  stashes the live draft the same way, without clearing anything on screen.

Control-Shift-Return copies Bob's task text; selected completions and picker rows
are accepted first. See [Copy task text](copy-task-text.md) for capability,
clipboard, and failure behavior. Command-Shift-Return is consumed everywhere
and copies nothing.

## Canceled drafts

Canceled drafts persist across Quit, Restart, crash, and logout in
  `~/Library/Application Support/org.bobs.bob-mac-capture/canceled-draft-stash.json`
  (`schemaVersion` 1, newest-first). The directory is mode 0700; the file, 0600. Settings
  stores capacity in `UserDefaults` (default 10, range 0...36). Zero disables the feature
  and deletes the file; reductions drop the oldest overflow. Repeated cancellations stay
  separate. Graceful quit stashes nonempty drafts with Control-C's Task Go-To and capacity-0
  exceptions; force quit or crash loses the draft. Settings shows the retained count and a
  confirmed **Clear Stash...** action that deletes the file.

## Stash

The footer's **Stash** action shows the retained count and matches Control-S. It opens
the canceled-draft picker only when the editor is empty; see [Canceled drafts](#canceled-drafts)
for capacity, persistence, and cancel rules.

While the stash picker is open, it is modal inside the panel's auxiliary region and
uses the same compact material style as completion. Rows are newest first. Restoring a
row installs that exact text in the empty editor with the caret at the UTF-8 end, removes
only that restored entry from the stash, keeps the panel open, and starts normal
parse/live-preview analysis. This is a pop operation: non-restored entries remain in
order. Pressing uppercase `D` with Shift-D or Caps Lock, or clicking
**Shift-D Delete All**, immediately clears every retained canceled draft permanently,
including the on-disk file, closes the picker, leaves the panel open with an empty
editor, and reports only "Canceled draft stash cleared". Lowercase `d` does nothing

## Open chip

The footer shows a **⌃↩ Open** chip just before the primary button whenever the live
preview's open plan is non-empty, and also while this draft still has no preview. A
queued link whose plan is empty hides the chip. The chip is disabled until Capture is
enabled. Clicking it captures and opens Bob's reported notes. Hold Control alone (no other modifier, no
key) for 400 ms to tint the chip and fade in a destinations capsule above the footer's
trailing edge — "Opens in Obsidian", then up to four rows with a note or calendar
glyph, label, and optional `line N`, then `+N more`. The capsule uses the completion
list's material and shadow so the footer never reflows; Reduce Motion crossfades
without the 4 pt rise. VoiceOver reads the destinations from the chip; the capsule is
hidden from accessibility. In a narrow panel the chip is the first footer control

Related: [Protocol](protocol.md) (executable resolution, timeouts, guard flags), [Architecture](https://bobs-org.github.io/develop/mac-capture/architecture/) (lanes, caches), [Fix Mac Capture when bob is not resolved](https://bobs-org.github.io/guides/fix-mac-capture-bob-resolution/), and [Recover a stuck Mac Capture panel](https://bobs-org.github.io/guides/recover-mac-capture/).
