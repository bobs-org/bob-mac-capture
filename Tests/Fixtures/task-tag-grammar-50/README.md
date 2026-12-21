# Task-tag fixtures (grammar 50)

Frozen older-client evidence from `Scripts/generate-task-tag-fixtures.sh`
against `bob 0.9.1+unstamped` (bob-cli commit `b995d3e1`, grammar 50).

Do not regenerate this directory. Current TAGS menus live in
`Tests/Fixtures/task-tag-*.json` (grammar 53). CaptureCore still decodes
these replies: the Mac has no tag catalog of its own, so a grammar-50 Bob
that lists `#agent_plan` and expands `%o:p` still paints and expands.

- config: empty, so that Bob's built-in catalog applies: `agent` (accelerator
  `a`), `agent_plan`, `agent_research`, `off`, `on`, `hide`
- agent config: `agent.name_env` names a set variable, so the agent rows
  are disabled (`task-tag-complete-agent-signed*.json`)
- catalog configs: `capture.tags` lists the six built-ins plus 14 or 94
  personal `project_NNN` tags (`task-tag-complete-catalog-{20,100}.json`)
- clock: 2026-12-15 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
