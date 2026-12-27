---
title: "Homes for agent tasks"
description: "How Mac Capture asks for the home and the name an #agent task needs, and shows where today's note will link it."
---

# Homes for agent tasks

An agent can only take a task that sits in an area or a project and has a block ID.
When a draft with `%o:agent` lacks one of them, the preview says so and Return asks:

```text
Fix the nightly sync %o:agent
  🤖 Needs a home and a name · ↩ choose

┌ 🤖 Give this task a home   Fix the nightly sync ───────┐
│  Home    sase▌                                         │
│        ❯ sase_bob              project · dev › sase    │
│          sase                  project · dev           │
│  Name    ^fix-nightly-sync              ⇥ next idea    │
│  🍅 links under FIX · plan 11 → 12 of 13               │
└────────────────────────────────────────────────────────┘
```

Bob owns the rules, the names, and the words. See
[A home and a name for an agent](https://bobs-org.github.io/capture/#agent-homes).

## The card {#card}

- **Home** lists areas and projects, never an inbox. The home that your last agent task
  went to is selected. The app keeps it apart from the last
  [File under](pickers.md) parent.
- **Name** starts with Bob's best idea for that home, and Tab shows the next one. A name
  you type stays when you change the home. A name that is taken shows the task that has
  it, and Return waits for another.
- **The last line** says where today's note will link the task, and what that does to
  the plan. While Bob looks at a new home, the old name and line stay, dimmed.
- **Return** writes both into the draft and captures. Escape leaves the draft as it was.

When only one part is missing, only that part can be edited. When only the name is
missing, a second Return is enough.

Several tasks are asked about one at a time, in draft order. Bob writes them together
at the end.

In a template, Bob offers no place for the answer. The same goes for a draft that macOS
would hand to Bob with other bytes than it holds (it decomposes `é`). Return then shows
Bob's message on what to type, and the draft stays.

## Keys {#keys}

| Key | What happens |
| --- | --- |
| Up / Down, Control-P / Control-N | Previous or next home. When only the name is missing: previous or next name |
| Tab / Shift-Tab | Next or previous name from Bob |
| `^` in Home | Goes to the name; `sase^fix` fills both |
| `@` in Name | Goes back to the home |
| Return | Writes the answer into the draft and captures |
| Control-Return | The same, then opens the note |
| Control-Shift-Return | The same, and copies the task text |
| Esc, Control-[, or `q` outside the fields | Goes back to the draft |

Return waits for a name that is still loading, unless you change something first.

## Tasks in an inbox {#inbox}

A task that already sits in an inbox gets the
[inbox card](capture-previews.md#inbox-routing), without **Keep in inbox**. Shift-Return
only says why.

## Link lines {#links}

When capturing also links the task in today's note, the preview says so in Bob's words:

- `🍅 links under FIX` names the Pomodoro. Tasks with the same line share it
  (`· 3 tasks`).
- `🍅 links in when the agent starts` is dimmed. The task gets its link later, and
  nothing is wrong.

The success notice ends with the same line, now in the past: `🍅 linked under FIX`. See
[Today links](https://bobs-org.github.io/agents/#today) for when each line applies.

## Protocol {#protocol}

| Bob reply | What the app does |
| --- | --- |
| `agent_handoff.needs[]` on a dry run | Shows `text`; Return opens the card on the first one with a usable `splice` |
| `agent_handoff.day_links[]` | Shows `text`; `blocked` and `deferred` are dimmed |
| `agent_home_required` | Opens the card, or shows Bob's message when no `splice` is usable |
| `required` on an `inbox_route` candidate | Leaves out **Keep in inbox** |

- Accepting writes `before`, the answer (`HOME^BLOCK-ID`, or the missing part), and
  `after` over the `splice` range, then previews the new draft. The next task is asked
  about from that preview.
- The names come from `capture-complete` with `HOME^` in the draft, and the last line
  from a dry run with the whole answer in it.
- The card runs one `bob` at a time, never the same request twice, and nothing until
  Return opens it.

An older Bob omits `agent_handoff`, and the app captures without asking.
