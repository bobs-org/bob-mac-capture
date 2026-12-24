---
title: "Mac Capture task transfers"
description: "Move and merge preview cards, status, notifications, and VoiceOver."
---

## Task transfers (`>`)

A move or merge renders one card per transfer item in draft order. The card follows the
draft: source tasks, a `↓ into` connector, the destination, Bob-authored consequence
sentences, link-repair summary, TODAY badge when Bob returned `plan_budget`, and any
merge hand-off offers. Move uses the route accent and merge uses purple throughout the
card and editor arrow. Source rows show Bob's task title, status transition, locator, and
block-ID change or copied-note count (`title only`, `1 note copied`, `N notes copied`);
the destination shows its status, locator, and created drawer or section.

A record, a notebook, or a prose note holds no tasks, so it has no status to show. Its
own emoji stands where a task shows its checkbox, and a note without one shows the glyph
its kind has in the pickers. The place inside it follows in a capsule, such as `› Ideas`
or `› ^cloning`. A reading (a `#ref` task) is linked instead of merged: the card says
**Link**, the connector reads `↓ in`, and the source row says `stays Ready` in place of a
status change. For all of these Bob writes the headline, button, status line,
notification, and VoiceOver text in `transfer_copy`, and the app shows it as sent.

A batch-level TODAY meter stays above ordinary item cards,
while a single transfer hosts the badge inside its card. Transfer cards stand in for the
generic item header and item-level Pull-In summary. Inbox-route candidates remain above
the card.

After the item cards, landing cards show Bob's exact write previews in Bob's
first-touch order. A merge target wears a purple **Merge target** capsule; each
merged source wears a muted **Merged** capsule and keeps its original notes: the
card shows the cancelled headline and the added `LINKS` line, and the source row
shows the copied-note count (`title only`, `1 note copied`, `N notes copied`).
Moved tasks wear an accent **Moved** capsule and identify their origin
(`from inbox.md:5`); their removed source lines fold into
`⤵ N lines moved to the target`, and **Show all lines** or the row expands the
removed bytes. That removed-run fold stays only for move cards and for older Bob
responses. A merge
into a section shows that section first as `§ Heading · note.md · line N`, with
the heading emphasized and a pink **New**/**Created** capsule when Bob created
it. The top of a notebook and a single note bullet get the same card without the `§`. A
linked reading changes nothing in its own note, so it has no source card and its target
card comes first. These landing cards render before the batch's Pomodoro block cards.

The footer status line names the action and resolved destination (`Would merge 2 tasks
into “T” · bob.md › Future Work`, `Would move 2 tasks into db.md › Tasks`). Return keeps
the **Merge** or **Move** action. Once committed, notifications use `Merged …` or
`Moved …`; each body has one styled source line, Bob's consequence sentences, and the
link-repair line. VoiceOver reads the whole card as one element. If the parsed transfer
verb changes while editing, the panel announces the new verb and Bob-resolved target.
An all-unchanged merge is muted and says `Already merged into “T”` and `Nothing to
write`; a repeated link says `Already linked in …`. Older Bob responses keep working:
message rows render as styled fallback text, consequence rows are omitted when their
additive fields are missing, and a response without `transfer_copy` gets the app's own
composed text.

While a transfer destination is unfinished, the preview stays neutral and runs Bob's
read-only dry run. When Bob returns `transfer_pending`, the card shows resolved source
tasks, any source-resolution message, and Bob's destination forms with the active form
highlighted. Older Bob versions keep the preview idle and put Bob's diagnostic in
the muted status line. A complete transfer that Bob refuses shows a `Can't move` or
`Can't merge` card with Bob's message and the muted refusal code; submit-time failures
keep the usual error callout. A note that cannot take a task, such as a bare album or a
reference note, always reads `Can't merge`.

## Choosing a destination

After `>`, each row of the destination menu ends with what choosing it does, in Bob's
words: `↪ move`, `⤵ becomes a note`, `🔗 link`, or `pick a record ›`.

- An album row inserts `@album/` and opens that album's records. Choosing a record
  finishes the address. It opens no field entry, because the record already exists.
- The record and section menus follow what you type. They close once the text already
  names a row, or names a new section, so Return captures in one press.
- The route menu opens on the bare `@` and closes when you type a letter.
- When a section name is a near miss, the status line shows Bob's hint as he wrote it.
