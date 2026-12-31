---
title: "Mac Capture build"
description: "Toolchain selection, portable checks, bundle and test recipes, and glyph render fixtures for Bob Mac Capture."
---

Contributor recipes for building Bob Mac Capture. Install, signing identity, updates, and uninstall stay in [Install](https://bobs-org.github.io/reference/mac-capture/install/). Architecture boundaries are in [Architecture](architecture.md). CI gates are in [CI](ci.md).

## Recipes

```bash
just format-lint
just build
just test
just bundle
```

On Linux, only CaptureCore, RefsCore, and refs-rank build. There, `just portable-check` uses the `swift` on `PATH` to lint every Swift file and to build and test those targets. It cannot type-check the `BobMacCapture*` targets.

One portable test also talks to an installed `sase lsp`. It is skipped unless you ask for it:

```bash
CAPTURE_TEST_SASE_LSP=1 swift test --filter testRealSaseWhenEnabled
```

`SASE_BIN` picks another executable. `CAPTURE_TEST_SASE_FIXED=1` also expects macro rows after a directive value and no automatic rows in recipe prose. `CAPTURE_TEST_SASE_DEMO=1` adds the case that needs a registered `demo` project.

`just typecheck-tests` type-checks all test targets on a Mac with only Command Line Tools.

`just bundle` creates `.build/bundle/Bob Mac Capture.app` and signs it with the ad-hoc identity `-`, which is the right default for development builds. `just install` instead resolves its identity: an explicit `--identity` or `CODESIGN_IDENTITY` wins (including `-`), otherwise it signs with the stable "Bob Mac Capture Local" identity when the login keychain holds it, and falls back to ad-hoc with a loud warning:

```bash
just install ~/Applications
just install ~/Applications "Apple Development: Name (TEAMID)"
```

`just install` is the complete update for the selected target: it restarts that installed copy if it was already running, and leaves it stopped otherwise. See [Install](https://bobs-org.github.io/reference/mac-capture/install/#updating-reinstalling-and-rollback).

Ad-hoc signatures are useful for local development, but notification permissions, Accessibility grants, and launch-at-login trust are tied to the installed signed bundle. Reinstalling with a new or expired certificate can require reauthorizing those system permissions.

`just signing-check` runs the identity check without building. `just signing-identity` creates the stable local signing identity from a GUI Terminal.

### Agent builds on a Mac

SASE agents do not build on the MacBook, because Swift builds slow it down. `Scripts/refuse-agent-build` stops them with exit 2 before anything compiles or changes. It covers `just build`, `just test`, `just bundle`, `just typecheck-tests`, `just portable-check`, `just install`, and the `up`, `rebuild`, and `variant` commands of `Scripts/snooze-accept.sh`. Formatting, `--version`, and `just signing-check` still work. Agents check their changes on GitHub with [`Scripts/macos-ci-check`](ci.md#precommit-macos-check) instead.

The guard acts only on macOS, when `SASE_AGENT`, `SASE_AGENT_NAME`, `SASE_MONITOR_ID`, or `LC_SASE_AGENT` is set. Ordinary shells and GitHub's runners pass. For a build Bryan asked an agent to run on the Mac, give the reason:

```bash
BOB_MAC_BUILD_BYPASS='Bryan asked for a local bundle' just bundle
```

## Build identity

`Scripts/build-version` prints the display identity for this checkout and always
exits 0. `just bundle` and `just install` run it before compiling, then write the
result into the *copied* `Info.plist` with `PlistBuddy` before `codesign`. The
source `Resources/Info.plist` stays `0.1.0` / `1`.

| Plist key | What it holds |
| --- | --- |
| `CFBundleShortVersionString` | `0.1.0` (Apple marketing version; digits and periods only) |
| `BobDisplayVersion` | Display string, for example `0.1.0+926.gca8f86c` |
| `BobGitCommit` | Full SHA when git can name this checkout |
| `CFBundleVersion` | Total commit count when it is knowable; otherwise left at `1` |

A clean checkout of a commit past any `v*` tag uses tag distance in
`BobDisplayVersion`. This repository has no tags yet, so the count is the total
number of commits. A nested copy without `.git` stamps `0.1.0+unstamped` and
still bundles. The SHA in the display string is seven hex characters.

## Toolchain selection

macOS 26 with Command Line Tools for Xcode 26+ or Xcode 26+. SwiftPM from the selected Apple toolchain. `justfile`, `Scripts/bundle.sh`, and CI all route Swift invocations through `Scripts/xcode-swift.sh`, which resolves `swift` via `xcrun` from `DEVELOPER_DIR` or `xcode-select --print-path` rather than trusting a bare `swift` on `PATH`. This accepts either `/Library/Developer/CommandLineTools` or a full Xcode developer directory when the selected tools provide a macOS 26+ SDK and Apple Swift executable. It also keeps a Swift.org / Swiftly installation, or any other shadowing `swift`, from compiling ordinary targets while `swift test` later fails at `import XCTest`. Compare what's actually selected:

```bash
command -v swift; swift --version           # whatever is first on PATH
./Scripts/xcode-swift.sh --version           # what build/test/bundle actually use
```

If the two differ, `./Scripts/xcode-swift.sh --version` fails, or `import XCTest` fails to compile, update or select matching Apple developer tools rather than migrating tests off XCTest:

```bash
sudo xcode-select --switch /Library/Developer/CommandLineTools
# or:
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
# or, scoped to one shell:
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
# or:
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

A `swift test` failure with `no such module 'XCTest'` is this toolchain mismatch.

## Menu-bar glyph fixtures

The menu-bar mark is drawn in code (`Sources/BobMacCapture/StatusItemGlyph.swift`) as a template image. User-visible states are in [Diagnostics](https://bobs-org.github.io/reference/mac-capture/diagnostics/#menu-bar-icon). To eyeball the real AppKit rendering:

```bash
BOB_MAC_CAPTURE_RENDER_DIR=… ./Scripts/xcode-swift.sh test --filter StatusItemGlyphDesignTests
```

Inspect the PNGs it writes: each state at 1x, 2x, and 3x on light, dark, and accent backgrounds, 8x enlargements, and a pulse filmstrip. The `status-item-machines-*` sheets show the machine cells in every state, with and without both badges, at 1x and 2x on light, dark, highlighted, and blue menu bars; check that each count reads on its badge at 1x. `--filter ConflictBadgeTests` writes the red conflict badge, alone and beside the amber one, and the idle band in each state. CI uploads the directory as the `render-fixtures` artifact; see [CI](ci.md).
