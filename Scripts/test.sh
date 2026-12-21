#!/bin/bash
#
# Run Hoverbird's tests (Tests/HoverbirdTests) using only the Command Line Tools' Swift compiler.
# (No Xcode, no SwiftPM, no XCTest.)
#
#   ./Scripts/test.sh                   # build what changed, run every test
#   ./Scripts/test.sh --filter Link     # only tests whose "Suite · name" contains "Link"
#   ./Scripts/test.sh --list            # list the tests without running them
#   ./Scripts/test.sh --build-only      # compile, don't run
#
# How it works: the app's sources are compiled as a testable library module `Hoverbird`
# (-enable-testing), with the @main entry point renamed to `Hoverbird_main` so the test
# executable can have its own `main` (SwiftPM does the same for testable executables).
# The tests `@testable import Hoverbird`, link that library + the vendored modules, and run
# with HOME pointed at a throwaway folder, so nothing can touch your real data.
# The exit code is the result: 0 = every test passed.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=Scripts/lib/swiftc-common.sh
source "$ROOT/Scripts/lib/swiftc-common.sh"

usage() {
  sed -n '3,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

RUN_ARGS=()
BUILD_ONLY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --filter)
      [[ $# -ge 2 ]] || { echo "--filter needs a value" >&2; exit 2; }
      RUN_ARGS+=(--filter "$2"); shift 2 ;;
    --filter=*) RUN_ARGS+=(--filter "${1#--filter=}"); shift ;;
    --list) RUN_ARGS+=(--list); shift ;;
    --build-only) BUILD_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

MIN_MACOS="14.0"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos${MIN_MACOS}"

# Same flags and folders as `./Scripts/build.sh --debug`, so the vendored modules (and their
# stamps) are shared instead of compiled twice.
OPT_FLAGS=(-Onone -g)
BUILD_DIR="$ROOT/.build/manual/debug"
MOD_DIR="$BUILD_DIR/modules"
LIB_DIR="$BUILD_DIR/lib"
STAMP_DIR="$BUILD_DIR/stamps"
TEST_DIR="$ROOT/.build/manual/test"
mkdir -p "$MOD_DIR" "$LIB_DIR" "$STAMP_DIR" "$TEST_DIR/modules" "$TEST_DIR/lib" "$TEST_DIR/stamps"

SDK="$(pick_sdk)"
COMMON_FLAGS=(-sdk "$SDK" -target "$TARGET" "${OPT_FLAGS[@]}" -module-cache-path "$BUILD_DIR/module-cache")

build_vendored_modules

# Prints the first errors of a failed compile, then exits.
compile_failed() {
  local what="$1" logfile="$2"
  grep -E ': error:' -A3 "$logfile" | head -150 >&2 || tail -60 "$logfile" >&2
  echo "Compiling $what FAILED ($(grep -c ': error:' "$logfile" || true) errors). Full log: $logfile" >&2
  exit 1
}

# --- The app, as a testable library ------------------------------------------------
APP_SOURCES=()
while IFS= read -r -d '' f; do APP_SOURCES+=("$f"); done < <(app_sources)
# -D HOVERBIRD_TESTS: code under `#if HOVERBIRD_TESTS` (hooks the tests use) is in this build only, never the app.
APP_FLAGS=("${COMMON_FLAGS[@]}" -swift-version 5 -module-name Hoverbird -parse-as-library -enable-testing
  -D HOVERBIRD_TESTS
  -Xfrontend -entry-point-function-name -Xfrontend Hoverbird_main
  -I "$MOD_DIR")
APP_LIB="$TEST_DIR/lib/libHoverbird.a"
APP_MODULE="$TEST_DIR/modules/Hoverbird.swiftmodule"
APP_HASH="$( (printf '%s\n' "${APP_FLAGS[@]}"; printf '%s\n' "${APP_SOURCES[@]}"; cat "${APP_SOURCES[@]}"; \
  for m in "${VENDORED_MODULES[@]}"; do cat "$STAMP_DIR/${m%%:*}"; done) | shasum -a 256 | cut -d' ' -f1)"
if [[ -f "$TEST_DIR/stamps/app" ]] && [[ "$(cat "$TEST_DIR/stamps/app")" == "$APP_HASH" ]] \
   && [[ -f "$APP_LIB" ]] && [[ -e "$APP_MODULE" ]]; then
  :
else
  log "Compiling Hoverbird for testing (${#APP_SOURCES[@]} files)"
  rm -f "$TEST_DIR/stamps/app"
  if ! swiftc "${APP_FLAGS[@]}" \
      -emit-module -emit-module-path "$APP_MODULE" \
      -emit-library -static -o "$APP_LIB" \
      "${APP_SOURCES[@]}" > "$TEST_DIR/compile-app.log" 2>&1; then
    compile_failed "Hoverbird" "$TEST_DIR/compile-app.log"
  fi
  echo "$APP_HASH" > "$TEST_DIR/stamps/app"
fi

# --- The test executable ---------------------------------------------------------------
TEST_SOURCES=()
while IFS= read -r -d '' f; do TEST_SOURCES+=("$f"); done < <(find "$ROOT/Tests/HoverbirdTests" -name '*.swift' -print0 | sort -z)
[[ ${#TEST_SOURCES[@]} -gt 0 ]] || { echo "No tests in Tests/HoverbirdTests" >&2; exit 1; }
TEST_BIN="$TEST_DIR/HoverbirdTests"
TEST_FLAGS=("${COMMON_FLAGS[@]}" -swift-version 5 -module-name HoverbirdTests
  -I "$TEST_DIR/modules" -I "$MOD_DIR"
  -L "$TEST_DIR/lib" -L "$LIB_DIR" -lHoverbird "${VENDORED_LINK_FLAGS[@]}" "${WEAK_FRAMEWORK_FLAGS[@]}")
TEST_HASH="$( (printf '%s\n' "${TEST_FLAGS[@]}" "$APP_HASH"; printf '%s\n' "${TEST_SOURCES[@]}"; cat "${TEST_SOURCES[@]}") \
  | shasum -a 256 | cut -d' ' -f1)"
if [[ -f "$TEST_DIR/stamps/tests" ]] && [[ "$(cat "$TEST_DIR/stamps/tests")" == "$TEST_HASH" ]] && [[ -x "$TEST_BIN" ]]; then
  :
else
  log "Compiling tests (${#TEST_SOURCES[@]} files)"
  rm -f "$TEST_DIR/stamps/tests"
  if ! swiftc "${TEST_FLAGS[@]}" -o "$TEST_BIN" "${TEST_SOURCES[@]}" > "$TEST_DIR/compile-tests.log" 2>&1; then
    compile_failed "the tests" "$TEST_DIR/compile-tests.log"
  fi
  echo "$TEST_HASH" > "$TEST_DIR/stamps/tests"
fi

[[ "$BUILD_ONLY" == 1 ]] && { log "Built $TEST_BIN"; exit 0; }

# --- Run, with a throwaway home folder ----------------------------------------------------
# HOME and CFFIXED_USER_HOME point at a fresh folder: preferences (UserDefaults), Application
# Support and ~/.claude lookups all land there, never in your real data.
TMP_ROOT="${TMPDIR:-/tmp}"
SANDBOX_HOME="$(mktemp -d "${TMP_ROOT%/}/hoverbird-tests.XXXXXX")"
trap 'rm -rf "$SANDBOX_HOME"' EXIT
set +e
HOME="$SANDBOX_HOME" CFFIXED_USER_HOME="$SANDBOX_HOME" HOVERBIRD_TESTS=1 \
  "$TEST_BIN" ${RUN_ARGS[@]+"${RUN_ARGS[@]}"}
STATUS=$?
set -e
exit "$STATUS"
