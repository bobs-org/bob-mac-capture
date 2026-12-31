# AGENTS.md — bob-mac-capture

The `docs/` tree is mounted into Bob's site; documentation changes require `just docs-check`.

Never land Swift you have not compiled, and never write a plan that tells an agent
to skip compiling.

Run `just portable-check` on Linux, even when you work from the Mac. If `swift` is
missing, run it on a tailnet host that has Swift (athena).

On Linux, `portable-check` cannot type-check `Sources/BobMacCapture*` or
`Tests/BobMacCapture*`. GitHub compiles those through `Scripts/macos-ci-check`. If its
`Build` step fails, read the compile errors in the run's log.

**Do not build on Bryan's MacBook** (`hypnos`, also called `mac`), even if an older plan
says to. That covers `swift`, `just`, and `Scripts/` builds, over SSH or in a monitor too.
Never use Bryan's checkout or `just install` to verify a change.
`Scripts/refuse-agent-build` stops the usual commands with exit 2. Set
`BOB_MAC_BUILD_BYPASS='<why>'` only for a build Bryan explicitly asked for there.

Until CI passes `Build`, report the macOS targets as unverified. A passed `Build` does not
waive the rest of CI: `Scripts/macos-ci-check` must still pass before landing, and
`Scripts/macos-ci-check --landed` after pushing. Never close a phase while its macOS Build
is unverified.

## After you push

Before landing Swift changes, run `Scripts/macos-ci-check` from this repository. After
every push, run `Scripts/macos-ci-check --landed`. Run both through `/sase_monitor`.

`--landed` ends at once if a recent run already passed with exactly the same files.
Otherwise it follows the pushed commit's own master run. Only that verified match can end
the wait early: always run `--landed`, even after a clean rebase.

`.swift-format` pins the house style (4-space indentation, 100-column lines). Format
only the lines you change; never re-indent whole files.

CI runs everything that needs a Mac in one `macos` job, and the script tests in `scripts`
on Linux. One red step does not stop unrelated ones, so read every red step. A red
**Build** or **Lint Swift formatting** step skips the bundle, launch, and install checks.
A red **Build** also skips the tests.

`Test (1/2)` and `Test (2/2)` each have their own 20-minute watchdog. A test step that
dies there is a hang. The sampled xctest stack in that step's log, or in the
`test-hang-samples-1` or `test-hang-samples-2` artifact, names the stuck test. Async
tests must never await an untimed continuation or gate.
