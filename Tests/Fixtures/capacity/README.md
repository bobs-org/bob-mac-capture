# Machine capacity fixtures

What `bob agents capacity -r -f json` (schema 1) printed at 2026-12-28T20:40:06Z for
made-up gateways, unchanged. `BOB_AGENTS_CURL` stood in for the gateways and `BOB_NOW`
set the clock.

- `three.json`: `athena` has room and a queue, `apollo` has less than one unit free, and
  `mac` is idle.
- `states.json`: `blocked` has an invalid count, `over` is over its limit, `old` answers
  404, and `gone` last answered ten minutes earlier.

When the contract changes in bob-cli, print them again rather than editing them. Never
add a real gateway address or login.
