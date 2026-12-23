# AGENTS.md — bob-mac-capture

The `docs/` tree is mounted into Bob's site; documentation changes require `just docs-check`.

Never land Swift you have not compiled, and never write a plan that tells an agent
to skip compiling.

On a host without Xcode, run `just portable-check`. If `swift` is missing, run it
on a tailnet host that has Swift (athena).

`portable-check` cannot type-check `Sources/BobMacCapture*` or
`Tests/BobMacCapture*`. When you change those, compile a scratch copy on the mac
(best effort): rsync without `.build`/`.git`, then `bundle.sh` and
`just typecheck-tests`, then delete the copy. Never use Bryan's
checkout or `just install` there.
The Mac has only Command Line Tools, which ship no XCTest, so `--build-tests` cannot
work there; `typecheck-tests` type-checks every test target against a stub, and CI
still runs the tests.

If the mac is offline, say in the final report that the macOS targets are
unverified. An offline mac skips only the scratch typecheck; it never waives
`Scripts/macos-ci-check` before landing or `Scripts/macos-ci-check --landed` after
pushing. Never close a phase while its macOS Build is unverified.

## After you push

Before landing Swift changes, run `Scripts/macos-ci-check` from this repository. After
every push, run `Scripts/macos-ci-check --landed`. Run both through `/sase_monitor`.

`--landed` ends at once if a recent run already passed with exactly the same files.
Otherwise it follows the pushed commit's own master run. Only that verified match can end
the wait early: always run `--landed`, even after a clean rebase.

`.swift-format` pins the house style (4-space indentation, 100-column lines). Format
only the lines you change; never re-indent whole files.

CI runs everything that needs a Mac in one `macos` job, and the script tests in `scripts`
on Linux. One red step does not stop unrelated ones, so read every red step. A red **Lint
Swift formatting** step skips only the bundle, launch, and install checks after it.

`Test (1/2)` and `Test (2/2)` each have their own 20-minute watchdog. A test step that
dies there is a hang. The sampled xctest stack in that step's log, or in the
`test-hang-samples-1` or `test-hang-samples-2` artifact, names the stuck test. Async
tests must never await an untimed continuation or gate.
