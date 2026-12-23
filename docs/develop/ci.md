---
title: "Mac Capture CI"
description: "GitHub Actions gates for Bob Mac Capture: sharded tests, format, bundle, launch signpost, and installer restart."
---

CI facts for the Mac app. Local recipes are in [Build](build.md). Launch and install-restart signposts are in [Diagnostics](https://bobs-org.github.io/reference/mac-capture/diagnostics/#signposts).

## Workflow

GitHub Actions runs for pushes to `master`, pushes to `ci/**`, and pull requests. The
`ci/**` trigger exists so `Scripts/macos-ci-check` can run the workflow from a throwaway
branch without opening a pull request. Three `macos-26` jobs run side by side, so a
failure in one does not hide the others. `check` starts once both test shards pass.

| Job | Runner | Work |
| --- | --- | --- |
| `test (1/2)`, `test (2/2)` | `macos-26` | `swift build --build-tests`, then one shard of the tests |
| `package` | `macos-26` | Offline script tests, Swift format lint, bundle, plist and signature, launch, install and reinstall |
| `check` | `ubuntu-latest` | Prove that the shards ran every test once, and combine their render fixtures |

One run needs up to three of the account's five macOS slots, and overlapping runs share
those slots.

### Test shards

`Scripts/ci-test-shards` runs the tests and checks the result:

- `.github/test-shard-1.txt` lists the test classes of shard 1. Every other class,
  including a new one, runs in shard 2.
- Each shard lists all tests after building, then runs its own classes through one exact
  `--filter` pattern. SwiftPM passes the selected test IDs to `xctest` as one argument,
  so a shard with more than 700 KB of IDs runs in several batches.
- A 20-minute watchdog covers all of a shard's batches. When it fires, it samples
  `xctest`, prints the stack, and uploads it as `test-hang-samples-1` or
  `test-hang-samples-2`. Compiling has its own step and does not count.
- Each shard uploads the IDs it discovered and finished. `check` fails if the two
  discovery lists differ, a shard is empty, or any test is missing, repeated, or in the
  wrong shard. Tests that XCTest skips count as run and are listed separately.

The shard report reads XCTest results only, so a Swift Testing test fails the job
instead of going uncounted.

`check` prints each shard's test time. If they drift apart by more than about two
minutes, move classes between the shards by editing the list. `report.json` in the
`test-shard-1` and `test-shard-2` artifacts has the time of every test.

`swift build --build-tests` compiles every product, including `refs-rank` and
`capture-sase-lsp-bench`, so there is no separate `swift build`.

### Package job

`package` first runs the offline Python script tests with the runner's Python; they never
invoke the live gate. Checkout uses `fetch-depth: 0` so the bundle stamp can include the
commit count. The job then checks Swift formatting, bundle assembly, `plutil -lint`,
signature verification, the bundle identifier, and the stamped `BobDisplayVersion` /
`BobGitCommit` / `CFBundleVersion` (a `.dirty` stamp fails the job; do not strip the
marker). A red format lint skips the rest of this job but not the test shards.

It also launches the bundled app and requires the `launch-complete` signpost to appear in
the unified log before quitting it, so a broken entry point (no delegate assigned, no
menu bar item, no hotkey) fails CI instead of shipping silently. The installer gate then
installs into a temporary `HOME` while stopped (must not auto-launch), relaunches that
exact bundle through a running reinstall (old PID gone, one new PID, a fresh
`launch-complete` and `install-restart-notification-requested`), and reinstalls once more
while stopped (must stay stopped). An ordinary launch of the installed copy must not emit
the install-restart notification signpost.

## Measured times

Measured on 2026-12-22 from 06:00 to 17:20 UTC. Times are medians with the range in
parentheses. The wait counts only jobs that got a runner. A miss is a job that GitHub
cancelled because it found no runner.

| Job | Run time | Wait for a runner | Misses |
| --- | --- | --- | --- |
| `test (1/2)` | 15m53s (12m22s to 17m47s) | 28m01s (4m15s to 59m15s) | 11 of 24 |
| `test (2/2)` | 17m22s (15m45s to 18m39s) | 44m13s (8m52s to 88m08s) | 14 of 27 |
| `package` | 11m55s (9m55s to 13m01s) | 31m56s (1m16s to 62m01s) | 19 of 28 |
| `check` | 0m19s (0m13s to 0m22s) | 0m07s (0m06s to 0m21s) | none |
| The single job before the split | 35m16s (28m07s to 38m58s) | 24m28s (0m03s to 55m43s) | 13 of 31 |

Older branches still ran the single job that day, so both layouts met the runner shortage.
The comparison is rough: the new layout has only four green runs, and most of its runs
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

Of the 13 runs that finished on the new layout, 4 passed, 5 ended with a job that got no
runner, and 4 were cancelled while a job was still waiting. A missed job waited a median
of 58 minutes before GitHub cancelled it.

The account's limit of five macOS jobs was not the cause. This repository and bob-cli
averaged 2.7 running macOS jobs and reached five in 2% of minutes.

The slowest step left is the test step of shard 2, at 10m30s, followed by its build, at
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
| `-f`, `--fresh` | Never reuse an earlier green run |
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
| `BOB_MACOS_CI_CLEANUP_SECONDS` | 120 | Cancel unfinished runs and delete the ref |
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
| `test (1/2)`, `test (2/2)` | `Show toolchain`, `Build`, `Test` |
| `check` | `Compare shards`, `Combine render fixtures`, `Upload render fixtures` |
| `package` | `Check scripts`, `Lint Swift formatting`, `Bundle`, `Verify plist and signature`, `Launch smoke test`, `Install and reinstall` |

Each named workflow must succeed as a whole, including jobs the file does not name.
Every named job and step must succeed; other steps may be skipped. A missing or
malformed file, or a green run without the named coverage, exits `2`.

A job that depends on others, such as `check`, should not run under `always()`. If one of
them gets no runner, that job would fail, and the gate would report a real failure
instead of retrying.

### Runner misses

GitHub sometimes cancels a job because no hosted runner picked it up, and may still mark
the whole run failed. This can take 15 minutes, or more than an hour when runners are
short. The gate treats a cancelled job with no
steps as unverified. It asks for a rerun only when GitHub's annotation confirms the
miss, nothing else failed, and the branch still points at the tested SHA. It retries at
most four times within the queue limit and accepts only results from the new attempt.
Tests that ran, user cancellations, and superseded runs are never retried.

### Reusing a green run

Before pushing, the gate looks for a run from the last 24 hours that tested exactly the
same files. The run must be a push to `ci/precommit/*` or master in this repository.
Every required workflow must be green for one SHA and branch, and the same job and step
checks apply as for a new run. A later real failure of the same files rules the match
out. On a match the gate prints the tested SHA and run URLs and pushes nothing. Use
`--fresh` when you need a new run.

### After landing

`--landed` checks a pushed commit without pushing, deleting, or cancelling anything. It
works in a dirty checkout. If the same files already passed, the
match ends the wait. It covers the files only: `Scripts/build-version` also uses the
commit ID, history, and tags, so master CI still has to check the landed bundle stamp. A failure of the landed commit's own run is
never overridden. Without a match, the gate follows that commit's own master push, with
the same retry rule and exit codes. Use `--landed --fresh` when the exact SHA itself
must pass, such as for a release.

### Results and cleanup

Exit codes: `0` every required workflow, job, and step passed, in this run or a
verified run of the same files, and any pushed branch was verifiably deleted; `1` a
required workflow completed with a real CI failure; `2` verification could not finish
(missing prerequisites, no matching run, a passed limit, cancellation, no hosted runner
after the reruns, missing coverage, or cleanup failure). Cleanup failure takes precedence and
returns `2` while still reporting any observed CI failure.

SIGINT and SIGTERM stop child processes, cancel this snapshot's unfinished runs, delete
only this invocation's ref, and verify it is gone. An already-absent ref is success. A
ref that now points at a different SHA is not deleted. If deletion cannot be verified,
the printed repository, ref, snapshot SHA, and deletion command are the recovery path.

A failed cancel is tried again until the cleanup time ends. If the run may still be
going, the gate keeps the branch, prints the run URL and the `gh run cancel` command, and
exits `2`. Run that command: the run holds a place in the macOS queue until it ends.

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

The Test step sets `BOB_MAC_CAPTURE_RENDER_DIR`, and each shard uploads its PNGs in `test-shard-1` or `test-shard-2`, even when the job fails. When both shards pass, `check` combines them into the `render-fixtures` artifact. All three are kept for 14 days. Two shards must not render different images under one name; `check` fails if they do. Tests that opt in write PNGs there (menu-bar glyph, close/adjust/link-move/created-start cards, Pomodoro-block and task-block designs, Refs panel). Architecture names those families; [Build](build.md#menu-bar-glyph-fixtures) has the glyph filter. [Render fixtures](render-fixtures.md) explains the curated documentation images, provenance, refresh commands, and appearance checks.
