---
title: "Question answers"
description: "How Mac Capture finishes a question: Return adds what the draft is missing, then files the answer."
---

# Question answers

A [question](https://bobs-org.github.io/questions/) finishes only after its answer is
filed. Mac Capture lets you do both from one draft. Bob decides what is missing and
writes the bullets; the app applies them and shows the result.

## Finish a question

1. Type `!` and the question's ID, as for any task. The preview says what is missing,
   and the footer reads **Fill In**.
2. Press Return. Bob's bullets are added, and the caret is on the first one to write:

    ```text
    !dev:port
    - answer:: |
    - topic:: gateway
    ```

3. Write the answer. More bullets become details. The preview now shows the record that
   will be filed.
4. Press Return again to capture.

You can also type the [bullets](https://bobs-org.github.io/questions/#drafts) yourself.
`- topic:: ` lists the album's topics.

| Situation | What Return does |
| --- | --- |
| Something is missing | Adds it, whether you press Return, Control-Return, or Control-Shift-Return |
| A field is there but blank | Moves the caret to it |
| You are still holding the first Return | Nothing, so a draft is never filed unread |
| Nothing is missing | Captures |
| Two questions in one draft | Captures; Bob refuses, and the panel keeps the draft and shows why |

One Undo takes the bullets out again and puts the caret or selection back.

## In the task block

The preview shows the letter A on a task's answer row, in place of its bullet and emoji.
A removed answer is struck and dimmed, like every other removed row.

## Protocol {#protocol}

| Bob reply | What the app does |
| --- | --- |
| `question_close` on a dry run | Shows what is missing. Return applies `draft_edit`, but only to the exact draft Bob read |
| `question_answer_required` | Return came before the preview. Applies the refusal's `draft_edit` if the draft has not changed |
| Either one without a usable `draft_edit` | Return submits; Bob's error is shown |
| `question_filed` on a dry run | Shows the record from `form` |
| `answer: {text}` on a `task_blocks` line | Draws the A and then `text` |

Bob defines the [report and the edit](https://bobs-org.github.io/questions/#question-close).
`draft_edit` counts UTF-8 bytes. An edit that would split a character is not applied.

An older Bob sends none of these. Return submits as before, and the answer row shows
as written.
