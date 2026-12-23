---
title: "Mac Capture new snippets"
description: "Save, edit, and publish a snippet from the capture panel: the New snippet card, its keys and messages, and the receipt."
---

Save a phrase as a [snippet](capture-panel.md#snippets) without leaving your draft. The
New snippet card saves it with `snipstop`, so it works at once, and then commits and pushes
it in the background.

[![New snippet card with the trigger cpan, its text, what it expands to, and where it will be published](images/new-snippet-card.png#only-light)](images/new-snippet-card.png)
[![New snippet card with the trigger cpan, its text, what it expands to, and where it will be published](images/new-snippet-card-dark.png#only-dark)](images/new-snippet-card-dark.png)

## Save a snippet

1. Select the phrase in your draft. Skip this to type the text yourself.
2. Press Ctrl-G, then T, or choose **Edit → New Snippet…**.
3. Type a trigger and check **Text**.
4. Press Return.

The card closes, and your draft and selection are as you left them. Type the trigger and
press Tab to use the snippet.

Selected text is saved so that it expands to exactly what you selected, even with `$`, `\`,
`#[`, or `#{` in it. Text you type in the card is a template: `$1` and `${2:context}` are
fields, and `#[other]` inserts another snippet.

## Keys

The card gets every key while it is open, so nothing reaches the draft.

| Key | Action |
| --- | --- |
| Return | Save; in **Trigger** with no text yet, go to **Text** |
| Shift-Return | Add a line in **Text** |
| Tab / Shift-Tab | Switch between **Trigger** and **Text** |
| Ctrl-S | Switch the scope between Global and SASE |
| Command-E | [Edit the snippet](#edit-a-snippet) that already has this trigger |
| Escape / Ctrl-[ | Close the card without saving; while editing, go back to the new snippet |

The usual text keys work in both fields: arrows, copy, paste, undo, and Ctrl-A or Ctrl-E.
Ctrl-Tab still switches panels. Hiding the panel keeps the card and what you typed.

## Scope

**Global** snippets work in Capture, Obsidian, and the terminal. **SASE** snippets work only
in [SASE recipes](sase-recipes.md). The card starts in SASE when the caret is in a recipe,
or when the selected text has a `#{variable}` or a template tag such as `{{ … }}`.

Most triggers also get a capital form: `cpan` comes with `Cpan`, which starts its text with
a capital letter. The card shows it as `also Cpan`.

## What the card says

The line under the fields shows what the snippet expands to, or what to fix.

| Message | What to do |
| --- | --- |
| `cout` already expands to "…" | Type another trigger, or press Command-E to edit it |
| `Cout` is the capital form of `cout` | The same; Command-E edits `cout` |
| Use letters, digits, and `_` | Remove the other characters |
| `#{project}` works only in SASE recipes | Press Ctrl-S |
| There is no snippet called `other` | Return still saves, but Obsidian keeps its old snippets until `other` exists; check the name in `#[other]` |
| Saves, but Tab works only in recipes and Obsidian | Nothing. Global snippets with several lines do not expand in a draft |
| Saves, but Tab skips one-letter triggers here | Use a longer trigger, or insert it with the [picker](#start-from-the-picker) |
| Update snipstop to save snippets | Install a newer `snipstop`; yours cannot save for the app |

If a save fails, the card stays open with everything you typed, and says why.

## Edit a snippet

Type its trigger, or its capital form, and press Command-E. The card loads the stored text
and locks **Trigger**. Return saves the new text and keeps the snippet's other settings,
such as its description.

If the snippet changed somewhere else after the card loaded it, nothing is saved. Press
Escape to go back and Command-E to load it again.

## Start from the picker

In the [snippet picker](keyboard.md#snippet-picker-keys), type a trigger that does not exist
yet. When nothing matches, the only row is **＋ New snippet "cpan"**. Return opens the card
with that trigger. Command-N opens the card at any time.

After the save, the picker comes back with the new snippet selected. Return inserts it.
Escape in the card also returns to the picker, with your search and row as they were.

## Publishing

Under the fields, the card says where the snippet will go, such as **publishes to
someone/dotfiles**. After the save, a receipt under the draft follows the commit and push. A
success goes away by itself. Anything else stays until you act or close it.

Bob Mac Capture commits only `snippets.yml`, and pushes only when nothing else would go
along. Otherwise the snippet still works on this Mac, and the receipt offers a button:

| Receipt | Button |
| --- | --- |
| `snippets.yml` has other edits | **Commit all edits** commits the whole file, then pushes |
| Other commits are waiting | **Push all 3** pushes them with this one |
| Could not reach GitHub, or Git refused | **Retry** |

You do not have to press **Retry** after working offline. The next save that can reach the
remote pushes the earlier snippets too. When something is already in the way, the card says
**will save, not publish** before you save.

[Settings › Snippets](settings.md#snippets) keeps the last result and its button, even after
you close the receipt.

## Commands

The app never writes `snippets.yml` or runs Git itself. Text travels on standard input.

| Command | Use | Limit |
| --- | --- | --- |
| `snipstop escape --json -` | Turn selected text into a template | 5 s |
| `snipstop add --json --scope SCOPE --dry-run -- TRIGGER -` | Check the card while you type | 5 s |
| `snipstop add --json --scope SCOPE -- TRIGGER -` | Save a new snippet | 15 s |
| `snipstop edit --json --scope SCOPE --expected-digest DIGEST --body - -- TRIGGER` | Save an edit, unless the file changed; `--dry-run` checks it | 15 s |
| `snipstop publish --json --dry-run` | Find out where a save would go | 5 s |
| `snipstop publish --json --expect=TRIGGER` | Commit and push; `--all` for the two buttons that include more | 90 s |

They need a `snipstop` whose export reports `"authoring": 1`. An older one still expands
snippets, and the card asks for an update.
