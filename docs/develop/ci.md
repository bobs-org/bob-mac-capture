---
title: "Mac Capture CI"
description: "GitHub Actions gates for Bob Mac Capture: sharded tests, format, bundle, launch signpost, and installer restart."
---

CI facts for the Mac app. Local recipes are in [Build](build.md). Launch and install-restart signposts are in [Diagnostics](https://bobs-org.github.io/reference/mac-capture/diagnostics/#signposts).

## Workflow

GitHub Actions runs for pushes to `master`, pushes to `ci/**`, and pull requests. The
`ci/**` trigger exists so `Scripts/macos-ci-check` can run the workflow from a throwaway
branch without opening a pull request. The two jobs start together.

| Job | Runner | Work |
| --- | --- | --- |
| `scripts` | `ubuntu-latest` | Offline Python script tests; they never invoke the live gate |
| `macos` | `macos-26` | One build, both test shards, shard comparison, render fixtures, Swift format lint, bundle, plist and signature, launch, install and reinstall |

Everything that needs a Mac runs in one job, because GitHub is short of Apple silicon
runners and every extra macOS job is another wait for one. The job may take 90 minutes.

One failure in `macos` does not hide an unrelated one:

| Step | Runs when |
| --- | --- |
| `Test (1/2)` | The build passed |
| `Test (2/2)` | The build passed, even if shard 1 failed |
| `Compare shards` and the render fixtures | Both shards passed |
| `Lint Swift formatting` | The toolchain check passed, even if the build or tests failed |
| `Bundle` | The build and the lint passed, even if the tests failed |
| Each step after `Bundle` | The step before it passed |

Nothing new starts after a cancellation, so a cancelled run gives its Mac back.

### Test shards

`Scripts/ci-test-shards` runs the tests and checks the result:

- `.github/test-shard-1.txt` lists the test classes of shard 1. Every other class,
  including a new one, runs in shard 2.
- The shards run one after the other on the same build. They cannot run side by side on
  one Mac, because the watchdog of a hung shard kills every `xctest` process.
- Each shard lists all tests, then runs its own classes through one exact
  `--filter` pattern. SwiftPM passes the selected test IDs to `xctest` as one argument,
  so a shard with more than 700 KB of IDs runs in several batches.
- Each shard has its own 20-minute watchdog for all of its batches. When it fires, it samples
  `xctest`, prints the stack, and uploads it as `test-hang-samples-1` or
  `test-hang-samples-2`. Compiling has its own step and does not count.
- Each shard uploads the IDs it discovered and finished. `Compare shards` fails if the
  two discovery lists differ, a shard is empty, or any test is missing, repeated, or in
  the wrong shard. Tests that XCTest skips count as run and are listed separately.

The shard report reads XCTest results only, so a Swift Testing test fails the job
instead of going uncounted.

`Compare shards` prints each shard's test time. Keep both well below the 20-minute
watchdog by moving classes between the shards in the list. `report.json` in the
`test-shard-1` and `test-shard-2` artifacts has the time of every test.

`swift build --build-tests` compiles every product, including `refs-rank` and
`capture-sase-lsp-bench`, so there is no separate `swift build`.

### Package checks

Checkout uses `fetch-depth: 0` so the bundle stamp can include the commit count. After the
tests, `macos` checks Swift formatting, bundle assembly, `plutil -lint`, signature
verification, the bundle identifier, and the stamped `BobDisplayVersion` / `BobGitCommit`
/ `CFBundleVersion` (a `.dirty` stamp fails the job; do not strip the marker).

The format lint fails only on a file that `swift-format` cannot parse. It prints style
findings as warnings and still passes.

The job also launches the bundled app and requires the `launch-complete` signpost to appear in
the unified log before quitting it, so a broken entry point (no delegate assigned, no
menu bar item, no hotkey) fails CI instead of shipping silently. The installer gate then
installs into a temporary `HOME` while stopped (must not auto-launch), relaunches that
exact bundle through a running reinstall (old PID gone, one new PID, a fresh
`launch-complete` and `install-restart-notification-requested`), and reinstalls once more
while stopped (must stay stopped). An ordinary launch of the installed copy must not emit
the install-restart notification signpost.

## Measured times

### What changed for landings

**The median green precommit run took 65 minutes with one Mac, down from 231
minutes with three.** The queue still mattered. A run on one Mac could still
take hours or end without a runner.

| Push | Three Macs, green / started | Median to green | One Mac, green / started | Median to green |
| --- | --- | --- | --- | --- |
| Precommit | 7 / 17 | 3h51m | 14 / 15 | 1h05m |
| Master | 2 / 4 | 6h08m | 10 / 16 | 1h20m |

These are Apple silicon runs started from 18:25 UTC on December 22 through
12:21 UTC on December 23, 2026. The job names identify the layout, since older
branches still used three Macs. Each run counts once, including all retries.
The medians cover successful runs only. Two master runs were still open at
the cutoff. This excludes the layout trials, the short cancellation probe
and the Intel trial. Runner supply changed during the rollout, so the table
cannot isolate the effect of the workflow change.

Agents sometimes waited less. For the [gate update](https://github.com/bobs-org/bob-mac-capture/actions/runs/51279836411),
one precommit run took 1h54m, including two misses. After master moved twice,
the gate proved the rebase in 4.7 seconds without another push. The
[master run](https://github.com/bobs-org/bob-mac-capture/actions/runs/51303404940)
tested the combined files in 37 minutes. The [Control-F change](https://github.com/bobs-org/bob-mac-capture/actions/runs/51304997820)
also kept its last precommit pass across three intervening commits.

### Now: one macOS job

These numbers come from only three runs, pushed on 2026-12-22 between 18:44 and 21:16
UTC: a green precommit check, a run made to fail on purpose, and a run that never got a
Mac. A miss is a job that GitHub cancelled because it found no runner.

| | Green check | Failure on purpose |
| --- | --- | --- |
| `macos` run time | 32m04s | 25m44s, without the steps after the lint |
| Wait for the Mac it got | 11m45s | 68m47s |
| Misses before that | 2 | none |
| Push to green | 167m42s | |
| `scripts` run time | 1m29s | 1m29s |

A green run now uses 32m04s of macOS time, down from 42m53s with three jobs. The slowest
steps were `Test (2/2)` at 9m37s, `Test (1/2)` at 8m11s, `Bundle` at 6m29s, and `Build`
at 5m44s.

**Waiting is still most of the time.** The third run also had two misses, and the four
misses took 41 to 131 minutes each. One job means one wait instead of three, but it does
not make that wait shorter.

The run that failed on purpose had a failing test in shard 1 and a Swift file that does
not parse. Shard 2 still ran and passed, the lint failed, and `Compare shards`, `Bundle`,
and every step after it were skipped.

### Intel Macs: tried and not adopted

On 2026-12-23, precommit checks were tried on `macos-26-intel`, in the hope of a shorter
wait. Five fresh checks of the same files were planned, two at a time. To adopt it, all
five had to pass, every wait had to stay under 5 minutes, and the median push to green had
to be 50 minutes or less. **All three conditions failed, so every run stays on
`macos-26`.**

| Check | Pushed (UTC) | Wait for a Mac | `macos` run time | Push to end | Result |
| --- | --- | --- | --- | --- | --- |
| [1](https://github.com/bobs-org/bob-mac-capture/actions/runs/51277228740) | 07:34:13 | 11m14s | 55m45s | 66m59s | Passed, 7,161 tests |
| [2](https://github.com/bobs-org/bob-mac-capture/actions/runs/51277243789) | 07:34:18 | 27m14s | 56m03s | 83m18s | Passed, 7,161 tests |
| [3](https://github.com/bobs-org/bob-mac-capture/actions/runs/51289153597) | 08:41:22 | 0m11s | 77m04s | 77m15s | Failed: `testItemStartHashShowsBackslashTip` timed out waiting for the tip |
| [4](https://github.com/bobs-org/bob-mac-capture/actions/runs/51292164084) | 08:57:44 | 6m10s | 65m43s | 71m53s | Failed: `testALongHeldListNarrowsWithinAFrame` took 59.6 ms, and its limit is 50 ms |
| 5 | | | | | Not started, because check 3 had failed |

The same files had passed on [Apple silicon](https://github.com/bobs-org/bob-mac-capture/actions/runs/51267252707)
an hour earlier, also with 7,161 tests, in 34m17s of run time.

- **Intel is slower.** Its two green runs took about 56 minutes. The 13 Apple silicon runs
  that were pushed between 04:21 and 08:31 UTC that night and went green took a median of
  34m44s.
- **Intel has a queue too.** The account's limit of five macOS jobs does not explain it:
  checks 1 and 4 waited while at most four were running.
- **The total was about the same.** Push to green took a median of 75m08s for the two green
  Intel checks and 79m48s for those 13 Apple silicon runs. No Intel job was a miss, while
  Apple silicon had eight misses that night.

### Before: three macOS jobs

Until 2026-12-23, each run used three Macs side by side: two for the test shards and one
for `package`, which held the lint, bundle, launch, and install checks. A Linux job,
`check`, then compared the shards. These numbers are why that layout was dropped.

Measured on 2026-12-22 from 06:00 to 17:20 UTC. Times are medians with the range in
parentheses. The wait counts only jobs that got a runner.

| Job | Run time | Wait for a runner | Misses |
| --- | --- | --- | --- |
| `test (1/2)` | 15m53s (12m22s to 17m47s) | 28m01s (4m15s to 59m15s) | 11 of 24 |
| `test (2/2)` | 17m22s (15m45s to 18m39s) | 44m13s (8m52s to 88m08s) | 14 of 27 |
| `package` | 11m55s (9m55s to 13m01s) | 31m56s (1m16s to 62m01s) | 19 of 28 |
| `check` | 0m19s (0m13s to 0m22s) | 0m07s (0m06s to 0m21s) | none |
| The single job before that layout | 35m16s (28m07s to 38m58s) | 24m28s (0m03s to 55m43s) | 13 of 31 |

Older branches still ran the single job that day, so both layouts met the runner shortage.
The comparison is rough: the three-job layout has only four green runs, and most of its runs
started after 12:00 UTC, when more jobs were waiting.

| Push to green | Single job | Three jobs |
| --- | --- | --- |
| Precommit check, same day | 76m23s (50m05s to 143m17s, 8 runs) | 133m22s (130m09s to 203m56s, 3 runs) |
| Master, same day | 97m08s (35m48s to 158m14s, 5 runs) | 69m13s (1 run) |
| Precommit check, before that day | 33.9 minutes (39 runs) | None ran |

**The target of about 17 minutes per check was missed.** The work itself fits: the longest
job plus `check` took a median of 17m45s in the four green runs. The rest was waiting.
Three jobs need three runners, so a shortage delays a run more often than it did with one
job. A green run also uses more macOS time in total, 42m53s instead of 35m16s.

Of the 13 runs that finished on the three-job layout, 4 passed, 5 ended with a job that got no
runner, and 4 were cancelled while a job was still waiting. A missed job waited a median
of 58 minutes before GitHub cancelled it.

The account's limit of five macOS jobs was not the cause. This repository and bob-cli
averaged 2.7 running macOS jobs and reached five in 2% of minutes.

The slowest step was the test step of shard 2, at 10m30s, followed by its build, at
6m21s.

All three green precommit checks took longer than 90 minutes, which was the gate's limit
for the whole check that day. The gate now [times the queue and the run
separately](#precommit-macos-check). These counts leave out checks that reused an earlier
green run, because those start no new run.

## Precommit macOS check

`Scripts/macos-ci-check` checks this checkout's current files on GitHub Actions. It snapshots the
working tree into a throwaway commit object through a temporary index, pushes it only to
`refs/heads/ci/precommit/<id>`, follows every required workflow for that exact SHA,
prints each required job's steps, and deletes the remote branch. HEAD, local
branches, the caller's index, and working files stay unchanged. The snapshot includes
tracked modifications, deletions, and non-ignored untracked files as they exist on
disk, including partially staged files' worktree contents. Ignored files and dirty
submodules are not uploaded; dirty submodules are refused.

| Option | Effect |
| --- | --- |
| `-f`, `--fresh` | Never use an earlier run, green or unfinished |
| `-l`, `--landed [REV]` | Check a commit already on master (default `HEAD`) instead of the working files |

Prerequisites: `python3`, `git`, authenticated `gh`, push access, and a GitHub origin
that identifies `bobs-org/bob-mac-capture`. The command never prints credentials or logs in
for you.

Waiting for a runner and running have separate limits, so a long queue cannot use up a
job's time. Override any limit with a positive finite `BOB_MACOS_CI_*_SECONDS` value:

| Variable | Default | Meaning |
| --- | --- | --- |
| `BOB_MACOS_CI_QUEUE_SECONDS` | 14400 | Time when no required job is running, across all reruns |
| `BOB_MACOS_CI_RUN_SECONDS` | 5400 | Time since the newest running job started |
| `BOB_MACOS_CI_TOTAL_SECONDS` | unset | If set, caps the whole check |
| `BOB_MACOS_CI_DISCOVERY_SECONDS` | 300 | Find every required run after the push, and see a requested rerun start |
| `BOB_MACOS_CI_COMMAND_SECONDS` | 60 | Each git/gh call, capped by remaining time; leftover below 1s (or the command cap) is the deadline |
| `BOB_MACOS_CI_CLEANUP_SECONDS` | 120 | Find and cancel unfinished runs, and delete the ref |
| `BOB_MACOS_CI_POLL_SECONDS` | unset | If set, a fixed interval between status polls; by default about 15 seconds while a job runs and 45 while all wait |
| `BOB_MACOS_CI_RETRY_SECONDS` | 10 | Pause before trying a failed call again, or rereading a result that GitHub has not finished updating |

### GitHub's rate limit

Every agent shares one quota of 5,000 GitHub calls an hour. Two rules keep the gate from
losing a check to it:

- **Polling is free while nothing changes.** Each poll sends back the last `ETag`, and
  GitHub does not charge for an unchanged answer.
- **A spent quota is a pause.** The gate waits until the reset time in the refused call's
  own headers, then goes on. This covers every `gh` call, from the login check at startup
  to the cancel during cleanup. If the reset comes after the total limit or the cleanup
  time, the gate stops with exit code `2`. A real login or permission error stops it at
  once.

Do not check the quota with `gh api rate_limit`. It has reported thousands of calls left
while GitHub was refusing real ones. `gh api -i repos/bobs-org/bob-mac-capture` shows the true
`X-RateLimit` headers.

### Required coverage

`.github/ci-gate.json` names the workflows, their required jobs, and each job's required
steps. The gate reads it from the revision being tested, so change it in the same commit
as the workflow. Today that is `ci.yml` with these jobs:

| Job | Required steps |
| --- | --- |
| `scripts` | `Check scripts` |
| `macos` | `Show toolchain`, `Build`, `Test (1/2)`, `Test (2/2)`, `Compare shards`, `Combine render fixtures`, `Upload render fixtures`, `Lint Swift formatting`, `Bundle`, `Verify plist and signature`, `Launch smoke test`, `Install and reinstall` |

Each named workflow must succeed as a whole, including jobs the file does not name.
Every named job and step must succeed; other steps may be skipped. A missing or
malformed file, or a green run without the named coverage, exits `2`.

A job that depends on another through `needs` should not run under `always()`. If the
other gets no runner, that job would fail, and the gate would report a real failure
instead of retrying. No job depends on another today.

### Runner misses

GitHub sometimes cancels a job because no hosted runner picked it up, and may still mark
the whole run failed. This can take 15 minutes, or more than an hour when runners are
short. The gate treats a cancelled job with no
steps as unverified. It asks for a rerun only when GitHub's annotation confirms the
miss, nothing else failed, and the branch still points at the tested SHA. It retries at
most four times within the queue limit. Tests that ran, user cancellations, and
superseded runs are never retried.

Only the missed jobs run again, and they must report a new result. Finished jobs keep
theirs, so they do not wait for another Mac. The gate reruns the whole workflow only if
GitHub refuses the smaller request.

### Reusing a green run

Before pushing, the gate looks for a run from the last 24 hours that tested exactly the
same files. The run must be a push to `ci/precommit/*` or master in this repository.
Every required workflow must be green for one SHA and branch, and the same job and step
checks apply as for a new run. A later real failure of the same files rules the match
out. On a match the gate prints the tested SHA and run URLs and pushes nothing. Use
`--fresh` when you need a new run.

### Keeping a pass after a rebase

A green check still counts after a conflict-free rebase onto a newer master. The gate
then exits `0` without a push. It proves the rebase itself, so nobody has to judge it.
All of these must hold:

- A `ci/precommit/*` snapshot from the last 24 hours passes every rule for reusing a
  green run.
- Its commit exists in this checkout. A snapshot made in another checkout does not count.
- Its base is an ancestor of the new base. A base is the newest commit of the local
  `origin/master` that the snapshot or the current `HEAD` contains, so committed work
  can be rebased too.
- `git merge-tree` moves the snapshot to the new base without a conflict, and the result
  is exactly the files being checked. This needs git 2.40 or newer.
- No run of the combined files has really failed in the last 24 hours.

The gate prints the tested SHA and both bases. **Nobody has tested the combined files at
that point.** The landing check does that, so always run `--landed` after the push. A
further edit, a conflict, an older git, or `--fresh` leads to a normal check.

### Joining an unfinished run

If a run on master or `ci/precommit/*` is already testing exactly the same files, and
nothing in it has failed, the gate follows it instead of pushing a second one.

- **It is never cancelled.** An interrupt or a passed limit only stops the watching.
- **Its own check reruns a missed job first.** The gate asks for the rerun itself after
  two minutes, in case that check is gone.
- **Its branch is deleted only after the run has passed or failed.**
- **A run that ends without a result is replaced.** The gate pushes a snapshot as usual.
  The time already spent in the queue still counts toward the limit.

### After landing

`--landed` checks a pushed commit without pushing, deleting, or cancelling anything. It
works in a dirty checkout. If the same files already passed, the
match ends the wait. It covers the files only: `Scripts/build-version` also uses the
commit ID, history, and tags, so master CI still has to check the landed bundle stamp. A failure of the landed commit's own run is
never overridden. Without a match, the gate follows that commit's own master push, with
the same retry rule and exit codes. It never joins another run or accepts a rebase,
because rebased files are new files. Use `--landed --fresh` when the exact SHA itself
must pass, such as for a release.

### Results and cleanup

Exit codes: `0` every required workflow, job, and step passed, in this run or in a
verified run of the same files or of the snapshot they were rebased from, and any pushed
branch was verifiably deleted; `1` a
required workflow completed with a real CI failure; `2` verification could not finish
(missing prerequisites, no matching run, a passed limit, cancellation, no hosted runner
after the reruns, missing coverage, or cleanup failure). Cleanup failure takes precedence and
returns `2` while still reporting any observed CI failure.

SIGINT and SIGTERM stop child processes, cancel this snapshot's unfinished runs, delete
only this invocation's ref, and verify it is gone. An already-absent ref is success. A
ref that now points at a different SHA is not deleted. If deletion cannot be verified,
the printed repository, ref, snapshot SHA, and deletion command are the recovery path.

A failed cancel is tried again until the cleanup time ends. GitHub can list a run minutes
after the push, so the gate also keeps looking for runs it has not seen yet, for at most
three quarters of that time. It cancels only a run that matches the workflow, the push
event, the SHA, and the branch.

**While a run may still be going, the gate keeps the branch and exits `2`.** That happens in
two cases:

- **A known run could not be cancelled.** The gate prints its URL and the exact
  `gh run cancel` command.
- **A workflow's run was never seen.** Only GitHub's own empty answers over the full
  discovery time prove that there is none. An interrupt or a failed search does not. The
  gate names the workflow and prints the commands to find its run, cancel it, and then
  delete the branch.

Run the printed commands, because a run holds a place in the macOS queue until it ends. The
deletion works only while the branch still points at the snapshot.

Offline tests, which never invoke the live gate:

```sh
just check-scripts
```

From a SASE agent, run the live gate through `sase monitor start` with profile `verify`
and `--timeout 6h`, which covers the queue limit, the run limit, and cleanup. The command
snapshots and pushes before waiting, so `verify` is the right profile. `--next` should
inspect the result, repair if needed, record verification evidence, and close the
assigned bead. Wait for `sase monitor start` itself to exit.

## Render fixtures

Each test step sets `BOB_MAC_CAPTURE_RENDER_DIR`, and each shard uploads its PNGs in `test-shard-1` or `test-shard-2`, even when its tests fail. When both shards pass, `macos` combines them into the `render-fixtures` artifact. All three are kept for 14 days. Two shards must not render different images under one name; `Combine render fixtures` fails if they do. Tests that opt in write PNGs there (menu-bar glyph, close/adjust/link-move/created-start cards, Pomodoro-block and task-block designs, Refs panel). Architecture names those families; [Build](build.md#menu-bar-glyph-fixtures) has the glyph filter. [Render fixtures](render-fixtures.md) explains the curated documentation images, provenance, refresh commands, and appearance checks.
