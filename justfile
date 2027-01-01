set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

default: test

format-lint:
    if command -v swift-format >/dev/null 2>&1; then \
      swift-format lint --recursive Package.swift Sources Tests; \
    else \
      ./Scripts/xcode-swift.sh format lint --recursive Package.swift Sources Tests; \
    fi

build:
    ./Scripts/xcode-swift.sh build

test:
    ./Scripts/xcode-swift.sh test

# Gate for hosts without Xcode (Linux): parse-lint every Swift file, then build and
# test the portable CaptureCore/RefsCore targets with the PATH Swift toolchain.
# This calls `swift` directly, so it needs its own guard against agent builds on a Mac.
portable-check:
    ./Scripts/refuse-agent-build
    if command -v swift-format >/dev/null 2>&1; then \
      swift-format lint --recursive Package.swift Sources Tests; \
    else \
      swift format lint --recursive Package.swift Sources Tests; \
    fi
    swift build --build-tests
    swift test

typecheck-tests:
    ./Scripts/typecheck-tests.sh

bundle identity="-":
    ./Scripts/bundle.sh --identity "{{identity}}"

# An empty identity means "resolve": install.sh signs with the stable
# "Bob Mac Capture Local" identity, creating it when missing, and falls back
# to ad-hoc with a warning if creation needs a GUI Terminal. Before building,
# install checks the identity and offers to unlock a locked login keychain in a
# terminal. A mismatched login keychain password also blocks signing and offers
# a one-run unlock with the previous password. bundle keeps its ad-hoc default.
install target="~/Applications" identity="":
    ./Scripts/install.sh --target "{{target}}" --identity "{{identity}}"

# Checks, without building or installing, that codesign can use the install
# signing identity from this session. In a terminal, it offers to unlock a
# locked login keychain or a mismatched login keychain with the previous
# password for this run.
signing-check identity="":
    ./Scripts/install.sh --check-signing --identity "{{identity}}"

# Creates the stable local signing identity from a GUI Terminal on the Mac.
signing-identity:
    ./Scripts/create-signing-identity.sh

all: format-lint build test bundle

# Import reviewed synthetic panel images from the latest successful master CI.
docs-media:
    ./Scripts/docs-media.sh

# Preview this checkout's mounted pages through bob-cli's full documentation gate.
docs-check:
    ./Scripts/docs-check.sh

# Offline importer and preview-wrapper behavior tests.
docs-test:
    bash -n Scripts/build-version Scripts/docs-media.sh Scripts/docs-check.sh Scripts/snooze-accept.sh \
      Scripts/generate-task-type-fixtures.sh Scripts/generate-item-start-alias-fixtures.sh \
      Scripts/generate-clip-fixtures.sh \
      Scripts/generate-directive-fixtures.sh Scripts/generate-drawer-fixtures.sh \
      Scripts/generate-list-fixtures.sh Scripts/generate-newline-edit-fixture.sh \
      Scripts/generate-move-preview-fixtures.sh \
      Scripts/generate-transfer-preview-fixtures.sh Scripts/generate-merge-in-preview-fixtures.sh \
      Scripts/generate-move-choice-fixtures.sh Scripts/generate-record-fixtures.sh \
      Scripts/generate-pomodoro-past-fixtures.sh Scripts/generate-took-fixtures.sh \
      Scripts/generate-gmail-preview-fixtures.sh \
      Scripts/generate-route-scope-fixtures.sh Scripts/generate-home-scope-fixtures.sh \
      Scripts/generate-task-tag-fixtures.sh Scripts/generate-draft-dependency-fixtures.sh \
      Scripts/generate-task-template-fixtures.sh \
      Scripts/generate-relation-describe-fixtures.sh \
      Scripts/generate-block-id-prompt-fixtures.sh \
      Scripts/generate-draft-link-fixtures.sh \
      Scripts/generate-ref-parent-fixtures.sh \
      Scripts/generate-sase-block-fixtures.sh Scripts/generate-sase-machine-fixtures.sh \
      Scripts/generate-sase-recipe-line-fixtures.sh Scripts/generate-sase-auto-fixtures.sh \
      Scripts/generate-agent-todo-fixtures.sh Scripts/generate-agent-home-fixtures.sh \
      Scripts/generate-agent-ids-fixtures.sh Scripts/generate-picker-task-marks-fixtures.sh \
      Scripts/generate-agenda-todo-fixture.sh Scripts/generate-agenda-task-marks-fixture.sh \
      Scripts/generate-preview-task-marks-fixtures.sh Scripts/generate-refs-daily-fixtures.sh \
      Scripts/generate-live-todo-fixtures.sh Scripts/generate-spelling-fixtures.sh \
      Scripts/generate-question-fixtures.sh \
      Scripts/generate-snippet-authoring-fixtures.sh \
      Scripts/generate-task-duplicate-fixtures.sh
    python3 -B Scripts/test_docs_scripts.py

# Offline script tests, including the macOS CI precommit gate.
check-scripts: docs-test
    python3 -B Scripts/test_macos_ci_check.py
    python3 -B Scripts/test_capture_perf_report.py
    python3 -B Scripts/test_build_version.py
    python3 -B Scripts/test_ci_test_shards.py
    python3 -B Scripts/test_fake_bob_locks.py
    python3 -B Scripts/test_agent_build_guard.py
