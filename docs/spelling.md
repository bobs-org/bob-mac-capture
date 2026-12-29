---
title: "Mac Capture spelling marks"
description: "Red dots under likely typos in a capture draft, the Command-semicolon strip, and right-click fixes."
---

Likely typos in the draft get red dots, and an idle status line counts them:
`2 possible typos · ⌘; to fix`. Nothing is corrected for you. Return captures with or
without marks, and there is no sound, badge, or warning.

[Settings › Spelling](settings.md#spelling) turns the marks off. `⌘;` works either way.

## Fix a typo

`⌘;` opens one row under the draft for the nearest typo:

```text
abuot → [about ↩]  abbot 2  abut 3                     Learn 0   1 of 2
```

It takes typos at or before the caret first, nearest first, then the ones after it. The
word at the caret counts, even without dots. The word being fixed gets a red wash, and
[Spelling keys](keyboard.md#spelling-keys) lists what each key does.

- Return uses the selected fix, closes the row, and leaves the caret where it was in the
  text. It never goes on to the next typo, so the next Return captures. Holding a key does
  nothing more.
- One `⌘Z` takes a fix back and restores the caret.
- If the draft changed meanwhile, nothing is replaced.
- A narrow panel shows fewer fixes, and always the selected one.
- With `No suggestions`, you can only learn the word.
- Hiding the panel, clearing the draft, or capturing closes the row. Cards, prompts, and
  pickers keep their own keys, so `⌘;` works in the main draft only.

If `bob` is still reading the draft, the row opens when it is done, unless you press
another key first. The status line says `No typos found` when nothing is wrong, and
`Spelling is not ready yet` when the vault's words have not arrived or `bob` is too old.

### Learn a word

`0` adds the word to the macOS dictionary, which all your Mac apps share. The row then
offers `Undo 0`. Any other key closes the row and does what it always does, so there
Return captures.

### Right-click a marked word

Right-clicking or Control-clicking a red-dotted word offers the same fixes and **Learn
Spelling** at the top of the macOS menu, without duplicating entries macOS already shows.
Choosing a fix checks that the draft has not changed, puts the caret back where it was in
the text, and takes one `⌘Z` to undo. Unmarked words keep the unchanged macOS menu.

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

## Words other apps learn

Answers are remembered per word and language. Each time the panel opens, the unknown words
are checked again, so a word that you learned in another app loses its dots.

## Accessibility

VoiceOver reads the hint when it reaches the status line. Changes are not announced, and
marks are never read out. The row's word, fixes, and selection are read as they change.
Increase Contrast strengthens the wash and outlines the selected fix.
