# Machine capacity fixtures

## Bob's answers

What `bob agents capacity -r -f json` (schema 1) printed at 2026-12-28T20:40:06Z for
made-up gateways, unchanged. `BOB_AGENTS_CURL` stood in for the gateways and `BOB_NOW`
set the clock.

- `three.json`: `athena` has room and a queue, `apollo` has less than one unit free, and
  `mac` is idle.
- `states.json`: `blocked` has an invalid count, `over` is over its limit, `old` answers
  404, and `gone` last answered ten minutes earlier.

When the contract changes in bob-cli, print them again rather than editing them. Never
add a real gateway address or login.

## SASE's colors

`sase-colors.json` has the text and background color, dark and light, that SASE's TUI
gives each load. `MachineCapacityInkTests` compares the app's copy of the palette with
it. Print it again with the installed SASE after its palette or its rule changes:

```bash
python3 Scripts/generate-capacity-color-fixture.py
```

A test that fails afterwards means that `MachineCapacityInk` must follow SASE.
