---
title: "Gap Notes"
description: "The optional post-write Gap Note card in Bob Mac Capture."
---

Bob owns Gap Note offers, day spans, and writes. Mac Capture only presents the
offer returned by a successful `bob capture` and sends the text back to Bob.
The shared note format and gap-join rules are in the
[Gap Notes contract](https://bobs-org.github.io/gap-notes/).

## After a capture

The additive top-level `gap_note` object may include an `offer` with its day,
pin, interval, neighbouring Pomodoro beads, and display copy. When an offer has
not been dismissed during the app session, Capture keeps its panel open and
shows the card after the capture write lands. It renders Bob's interval, kicker,
prompt, and neighbour context without recalculating gap geometry.

The card loads USED BEFORE phrases from `bob logs list -l gap -f json`. Choosing
a phrase fills the text field; it does not save until Return. Saving runs
`bob gaps note -D DAY -a PIN -f json -- TEXT`. Bob re-resolves the pin at write
time. A refusal appears inline with the draft preserved. A successful save
shows Bob's receipt and then hides the panel.

Escape or Ctrl+[ backs out of USED BEFORE selection first, then skips the card.
Blank Return, `q` outside the text field, and panel focus loss skip without
writing. `q` types in the field. Command-F or **Record instead** replaces the
card with a capture draft beginning `x=~HHMM `; Capture does not submit that
draft automatically. After [Ctrl-G, Return](capture-panel.md#capture-one-item-from-a-bulk-draft) with
captures left, skipping and saving go back to them instead of hiding the panel, and
**Record instead** adds `x=~HHMM ` below them as a new last item. An older Bob that
omits `gap_note` keeps the existing submit-and-hide behavior.
