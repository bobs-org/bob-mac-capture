---
title: "Mac Capture task tags"
description: "How Bob Mac Capture paints `%o:<tag>`, lists Bob's TAGS menu, and expands a tag after one typed key."
---

Bob Mac Capture presents the `%o:<tag>` directive; Bob owns it. Bob parses the tag,
lists the catalog, decides which rows are disabled, and proves when one typed key names
exactly one tag. The app paints, lists, and applies what Bob sends. See
[Tags](https://bobs-org.github.io/capture/#tags) for the grammar and
[Tag expansion](https://bobs-org.github.io/capture/#tag-expansion) for Bob's rules.

## Editor paint

- The `%o:` sigil (`task_tag_sigil` span) uses the directive teal at reduced strength,
  so it recedes behind the name.
- The name (`task_tag` span) uses Bob's `hue` in the current appearance, with the same
  light and dark values as Pomodoro homes. A tag without a hue, such as `off` or
  `hide`, uses muted secondary ink.
- A caret on the sigil or the name asks Bob for the TAGS menu again.

## Tag a task and add notes

`@work+preview %o:agent` tags that existing task. From Bob grammar 59, notes for
the task can share the draft:

```text
@work+preview %o:agent
- See the epic bead for context.
- Think hard about the best way to do this.
```

The tag goes on the task and both notes go under it, in one capture. The TAGS menu
and one-letter expansion work on the header with the notes already below it. A
[recipe](sase-recipes.md#save-or-replace-a-recipe) can join them. With an older Bob,
capture the tag and the notes as two items.

## Hand a task to an agent

An agent needs a task with a home and a name. When a new task with `%o:agent` lacks
one, Return [asks for it](agent-homes.md). With a Bob that does not check this, the task
is captured as typed.

## The TAGS menu

- The `%` CAPTURE AS menu lists Bob's Tag row (`%o`). Accepting it types `%o:` and opens
  the TAGS menu at the caret.
- Bare `%o` and `%o:` open the menu with nothing selected: Return captures as typed, Tab
  takes the first row, and Down selects it. Bare `%o` also shows Bob's
  `incomplete_task_tag` note, and each row writes the whole `%o:<name>`.
- Each compact row shows the hue-tinted `#name`, Bob's summary on a second line, and
  `personal` for a tag from `capture.tags`. Bob's `accelerator` is underlined where it
  starts: `a` in `#agent`, `of` in `#off`, `h` in `#hide`.
  Typed text is bold where it matches.
- Disabled rows are greyed and show Bob's reason; an agent-signed capture, for example,
  cannot add `#agent`. Tab, Return, and click on a disabled row consume the key without
  editing.
- The header reads TAGS and adds a count once the catalog outgrows six rows. The footer
  shows the selected row's description or disabled reason, else the shared key hint.
- The menu reserves at most six 38 pt rows. Longer catalogs scroll inside that viewport
  between the pinned header and footer, so the footer stays visible at 20 or 100 tags.
- A typed `%o;` follows Bob's `;` → `:` rewrite and opens the menu. A tag Bob does not
  know shows Bob's `tag_not_configured` diagnostic and its rewrite, with no menu.
- Typing lowercase `o` immediately after `%` asks Bob for the colon: `Review %o`
  becomes `Review %o:` with the caret after the colon, TAGS open, no selection,
  and no trailing space. Typing `h` next gives `Review %o:hide` with no extra key,
  tag choice, or submission on the `o` itself. The backslash alias still supplies
  the `%`, so `Review \oh` reaches `Review %o:hide` the same way.

## Expansion

When Bob's menu reply carries `auto_apply`, one live typed key expands the tag through
the same machinery as type and route-scope expansion.

| Typed | Expands to | Backspace peels to |
| --- | --- | --- |
| `%o:a` | `%o:agent▌` | `%o:` |
| `%o:of` | `%o:off▌` | `%o:o` |
| `%o:h` | `%o:hide▌` | `%o:` |

- The expansion is one undo step and opens no menu. The exception is `%o:agent` when Bob
  knows two or more machines: an indented `%sase:` recipe line (inline ` %sase:` below
  grammar 66) follows as a second step and opens the
  [MACHINE menu](sase-recipes.md#choose-a-machine), or gets
  [`auto`](sase-recipes.md#let-bob-pick-the-machine) as a third step. Backspace on the untouched expansion
  peels to Bob's `peel` and reopens the menu; ⌘Z restores the typed key and never
  re-expands it.
- Typing the rest of the name, `_` included, is absorbed case-insensitively: `%o:a` then
  `gent` stays `%o:agent`. A tag adds no trailing Space, so the next Space types
  normally.
- Tab is consumed while the expansion is untouched. Return within about 350 ms acts as
  Tab, and a Return held while Bob's reply is in flight lands the expansion instead of
  capturing the typed key. After that, Return captures.
- Paste, IME, undo, and rewrites never expand. An exact name (`%o:agent`), a shared
  prefix (`%o:o`), and disabled rows keep the menu. `%o:p` and `%o:agent_p` no longer
  name a catalog tag, so they stay typed and never expand.

## Retired request tags

Bob refuses `%o:agent_plan` and `%o:agent_research` (and the matching `#` tags) with
`retired_agent_tag`. The status line shows Bob's teaching copy — write
`%o:agent %sase: #plan` or `%o:agent %sase: #research_swarm` — and offers no rewrite,
so the draft stays as typed. The recipe belongs last because `%sase:` consumes the rest
of the line. Capture then previews that replacement the same way as any other grammar-52
recipe. The app never maps the old names itself.

## Auto-inserted colon

- The inserted colon is one undo step. Backspace or one ⌘Z on the untouched
  `Review %o:` restores `Review %o` without reinserting the colon. Backspace after
  an expanded tag still peels to `Review %o:`.
- Exactly one immediately following `:` or `;` at the untouched auto-inserted
  colon is absorbed, including a replayed key. Any other key, edit, selection
  change, client change, or dismissal clears the arm. Punctuation after a pasted
  or menu-inserted prefix is never swallowed.
- A fast tag letter or Return cannot race the edit: the bounded type-ahead queue
  holds input until Bob's rewrite reply lands, preserving edits in order and
  dropping unsafe queued submits. Timeouts, cancellations, and failures keep the
  literal draft and never flash the bare-token fix or launch two parses.

## Mixed versions

The TAGS menu, tag paint, and tag expansion need `grammar` 50 or later on Bob's reply. A
`task_tag` completion reply from an older grammar keeps the generic completion list and
never expands, and an `off_clock` span from a Bob before grammar 50 paints as neutral
text. An older Bob that leaves `Review %o` unchanged keeps the ordinary bare menu and
manual input. Grammar 53 is the current catalog: four built-ins (`agent`, `off`, `on`,
`hide`) and the two teaching errors. A grammar-50 Bob that still lists `#agent_plan`
still paints and expands that reply; the app does not hide those rows. Upgrade `bob`
for `%o:<tag>` and the retired-tag teaching.
