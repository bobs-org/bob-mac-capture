---
title: "Took"
description: "Took preview, keyboard choices, guarded submission, compatibility, and receipt behavior in Mac Capture."
---

# Took

Took records the duration of an eligible task completion as a Pomodoro. Bob
supplies the offer and default; Swift does not infer eligibility or calculate
choices.

## Offer and step order

The panel opens Took from the settled preview for the current Bob executable
when `normalizedCaptures` contains **exactly one whole-item `task_complete`
item** (counting every top-level `task_complete` item regardless of `action`,
including `already_done` and duplicate identities), whose `action ==
"completed"` and whose own `past_record.supported == true` and
`eligible == true`. Top-level `past_record` never leaks across items in a
multi-item batch, and nested relation closes are ignored. Other unrelated
capture items are allowed, while multiple closes or `completed` paired with
`already_done` suppress Took and submit without `-T`. Took follows Move and
precedes Pull-In, successor, requirement, and inbox-route choices.

While the dry-run preview awaits a Took choice, provisional fallback Pomodoro
retirement blocks (`removed` placeholders and `changed` blocks) belonging
solely to that Took close stay omitted from both preview cards and VoiceOver
summaries. Independent batch items and independent Pomodoro changes remain
visible. If another batch item also affects a Pomodoro block cumulatively
(for example `linked` + `changed` or shared change/removal risk), that block
renders a `Pending Took` placeholder deferring its final ledger lines until
Took resolves. Committed receipts (`dry_run: false`) always show Bob's full
Pomodoro blocks.

## Keyboard

| Key | Action |
| --- | --- |
| Return | Accept Bob's highlighted duration; a trim or annotated gap needs a second deliberate confirmation |
| `1`–`9` | Select and accept a clean option; repeat the same digit for a trim or annotated gap |
| `~`, Tab / Shift-Tab, Up / Down | Cycle Bob's available time slots |
| `h` / `l`, Left / Right | Change the highlighted duration without accepting |
| `0` | Continue without recording a Pomodoro |
| `=` | Edit the raw `answer`; Return asks Bob to validate it (`q` types into the field) |
| Escape / `q` / Control-[ | Leave raw editing, then return to the unchanged draft (or prior Move card) |

Canceling Took leaves the task open. Back from a later choice restores the
accepted selection while its preview is current. Older Bob omits `past_record`,
never opens Took, and never receives `-T`.

## Guarded submission and receipt

The answer stays bound to the draft, Bob process, vault, analysis generation,
preview request, and seed. Immediately before spawning `Process` (after
acquiring the serial lane turn), `BobProcessClient` rechecks the live Bob
executable identity for every `-T` launch (`-T 0`, recorded choices, and raw
`--dry-run` validation), refusing stale launches before spawning without `-T`
fallback and returning to preview review with the draft intact. The final
capture sends the opaque `-T` answer once (only with current same-executable
proof) and orders each guarded `pomodoro_past` window with Took at its
normalized item position. `-T 0` records no Pomodoro and adds no window. Raw
`answer` edits require Bob's explicit dry-run validation before continuing.
Refusals (`pomodoro_past_windows_changed`, `took_not_applicable`,
`took_ambiguous`, `took_needs_close`, or incomplete guards) keep the draft
and refresh the preview without retrying the write. The completion card shows
Bob's per-item `took` receipt; the panel never manufactures a Pomodoro.
