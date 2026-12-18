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
when exactly one whole-item completion has `task_complete.action ==
"completed"` and `past_record.supported == true` / `eligible == true`. Other
capture items are allowed, but a second completed task is not. Took follows
Move and precedes Pull-In, successor, requirement, and inbox-route choices.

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
preview request, and seed. The final capture sends the opaque `-T` answer once
(only with current same-executable proof) and orders each guarded
`pomodoro_past` window with Took at its normalized item position. `-T 0` records
no Pomodoro and adds no window. Raw `answer` edits require Bob's explicit
dry-run validation before continuing. Refusals (`pomodoro_past_windows_changed`,
`took_not_applicable`, `took_ambiguous`, `took_needs_close`, or incomplete
guards) keep the draft and refresh the preview without retrying the write.
The completion card shows Bob's per-item `took` receipt; the panel never
manufactures a Pomodoro.
