---
title: "Mac Capture spelling marks"
description: "Red dots under likely typos in a capture draft: which words are checked, which are left alone, and what a mark never does."
---

Likely typos in the draft get red dots, and an idle status line counts them:
`2 possible typos · ⌘; to fix`. Nothing is corrected for you. Return captures with or
without marks, and there is no sound, badge, or warning.

[Settings › Spelling](settings.md#spelling) turns the marks off.

## Which words are checked

`bob` picks the words, so URLs, code, routes, block IDs, and recipes are never marked.
See [Spelling words](https://bobs-org.github.io/capture/#parse-spelling-words). The macOS spell
checker then judges each word in its current language.

- The word at the caret is left alone until the caret leaves it. Its start and end both
  count as inside.
- A word that is already underlined keeps that line.
- Marks wait while an input method is composing or a range is selected.
- Event notes, filters, and card fields are not checked, and neither is grammar.

## Words your vault uses

A word that macOS does not know is fine when three or more of your notes use it. Some
typos are that common, so such a word is still marked when it has six or more letters and
macOS's first suggestion starts with the same letter and is one edit away. One edit adds,
drops, or changes a letter, or swaps two neighbours.

The app reads these words with `bob capture-lexicon` at launch, once a day, and when `bob`
or the vault folder changes. A failed read keeps the last good list. Before the first list
arrives, and with a `bob` that is too old, there are no marks and no error.

## Words you teach macOS

Answers are remembered per word and language. Each time the panel opens, the unknown words
are checked again, so a word that you learned in another app loses its dots.

## Accessibility

VoiceOver reads the hint when it reaches the status line. Changes are not announced, and
marks are never read out.
