#!/bin/bash
# Run the Swift tests in a throwaway home folder.
#
# Never run a bare `swift test` on a Mac that uses ClaudeNotch: AppState loads
# and saves ~/.claudenotch/state.json, so the tests read your real settings
# (19 of them fail when auto-approve is on) and write over your real history.
#
#   tools/test.sh                     everything
#   tools/test.sh --filter HookHealth one group
#
# Needs Xcode; the Command Line Tools alone ship no XCTest.
set -euo pipefail
cd "$(dirname "$0")/.."
SCRATCH="${CLAUDENOTCH_TEST_BUILD:-.build/tests}"
swift build --build-tests --scratch-path "$SCRATCH"
HOME_DIR="$(mktemp -d)"
trap 'rm -rf "$HOME_DIR"' EXIT
HOME="$HOME_DIR" CFFIXED_USER_HOME="$HOME_DIR" \
  swift test --skip-build --scratch-path "$SCRATCH" "$@"
