---
title: "Question answers"
description: "How Mac Capture finishes a question: Return adds what the draft is missing, shows an answer you did not type, then files it."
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
    ```

3. Write the answer. More bullets become details. The preview now shows the record that
   will be filed.
4. Press Return again to capture.

You can also type the [bullets](https://bobs-org.github.io/questions/#drafts) yourself.

## The root

Bob files the answer under the task's
[root](https://bobs-org.github.io/questions/#root), and the record preview names it. You
type nothing for it unless Bob cannot use that root, for example when the task sits in an
inbox. The preview then says **needs a root** and gives Bob's reason, and Return adds
`- root:: ` and lists the roots. To file under another root, write that bullet yourself.

## An answer you did not type {#read-first}

An agent may have answered the question already. Then `!` and its ID are enough, because
nothing is missing. The record preview shows the answer, so you can read it before you
accept it:

- **The preview is on screen:** Return files the answer.
- **You press Return before the preview arrives:** nothing is filed. The preview appears,
  and the status says **Read the answer, then press Return**. The next Return files it.
- **The preview failed:** Return asks Bob for it once more, and files nothing yet. If the
  record appears, the next Return files it. If that preview fails too, nothing is
  captured, the draft stays, and the panel says why. Press Return to try again. This
  covers every task you finish by ID, because only Bob knows which ones are questions.
- **You hold Return down:** it never counts as that next Return.

An answer you wrote in the draft takes one Return, however early you press it, and even
when the first preview failed.

| Situation | What Return does |
| --- | --- |
| Something is missing | Adds it, whether you press Return, Control-Return, or Control-Shift-Return |
| A field is there but blank | Moves the caret to it |
| You are still holding the first Return | Nothing, so a draft is never filed unread |
| Nothing is missing | Captures, once an answer you did not type [has been on screen](#read-first) |
| The preview failed | Asks Bob for it once more, then does what this table says. If that fails too, [nothing is captured](#read-first) |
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
| `question_filed` on a dry run | Shows the record from `form`. Unless `form.answer.source` is `input`, a Return pressed before this reply does not submit. If the dry run failed, Return asks for it once more, and a draft with `!note:id` is submitted only after one succeeds |
| `form.missing[]` has `root` | Shows `form.root_problem` |
| `answer: {text}` on a `task_blocks` line | Draws the A and then `text` |

Bob defines the [report and the edit](https://bobs-org.github.io/questions/#question-close).
`draft_edit` counts UTF-8 bytes. An edit that would split a character is not applied.

An older Bob sends none of these. Return submits as before, and the answer row shows
as written. A Bob that still files by topic keeps working: the banner does not name the
topic, and Return adds the bullets Bob sends.
