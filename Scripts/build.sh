#!/bin/bash
#
# Build Hoverbird.app using only the Command Line Tools' Swift compiler.
# (No Xcode and no SwiftPM needed.)
#
#   ./Scripts/build.sh            # build  -> build/Hoverbird.app
#   ./Scripts/build.sh --install  # build, copy to /Applications, (re)launch
#   ./Scripts/build.sh --debug    # unoptimised build (faster compile)
#
# Environment:
#   HB_VERSION=1.2.3[-beta.1]  the release version (the release workflow passes the tag's)
#   HB_SIGNING_DIR / HB_KEYCHAIN  where ./Scripts/setup-signing.sh put the local identity
#   HB_ALLOW_ADHOC=1           sign ad-hoc if the local identity is set up but can't sign
#   HB_REPORT_ENDPOINT=https://script.google.com/macros/s/<id>/exec
#                              where Ask Hoverbird's Report sends (else the report-endpoint file in
#                              the signing folder; neither: Report isn't offered). Never committed.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Hoverbird"
BUNDLE_ID="app.hoverbird.mac"
# CFBundleShortVersionString takes numbers only. A release build also keeps the full version
# (1.0.0-beta.2) in HBReleaseVersion, for Settings › About and the update check; local builds
# say "dev" there, and their number is the newest release they contain (see below).
RELEASE_VERSION="${HB_VERSION:-}"
# The same rule as the release workflow's tag check (semantic version, optional pre-release part).
VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
if [[ -n "$RELEASE_VERSION" ]]; then
  if [[ ! "$RELEASE_VERSION" =~ $VERSION_PATTERN ]]; then
    echo "HB_VERSION must look like 1.2.3 or 1.2.3-beta.1 (got '$RELEASE_VERSION')" >&2
    exit 2
  fi
  VERSION="${RELEASE_VERSION%%-*}"
else
  # A build of your own: the newest Hoverbird release its commit contains (v1.2.0 → 1.2.0), so Finder
  # and Settings › About show the real version. A release is a final version tag signed with a key in
  # .github/allowed_signers — the history also holds boring.notch's own tags (v2.7.3…), which aren't
  # Hoverbird versions. 1.0.0 only without release tags (a shallow CI checkout). The update check
  # doesn't use this number for a build of your own: it compares HBSourceCommit.
  VERSION="1.0.0"
  while IFS= read -r tag; do
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
    if git -c gpg.ssh.allowedSignersFile="$ROOT/.github/allowed_signers" verify-tag "$tag" >/dev/null 2>&1; then
      VERSION="${tag#v}"
      break
    fi
  done < <(git tag --merged HEAD --list 'v[0-9]*' --sort=-v:refname 2>/dev/null || true)
  RELEASE_VERSION="dev"
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
# The commit this build is made from (HBSourceCommit): the in-app updater asks GitHub whether a
# newer release contains it. Empty outside a git checkout.
SOURCE_COMMIT="$(git rev-parse HEAD 2>/dev/null || true)"
[[ "$SOURCE_COMMIT" =~ ^[0-9a-f]{40}$ ]] || SOURCE_COMMIT=""
# Uncommitted changes (HBSourceDirty=1): Settings › About then says this build has changes no release has.
SOURCE_DIRTY=0
if [[ -n "$SOURCE_COMMIT" && -n "$(git status --porcelain 2>/dev/null)" ]]; then SOURCE_DIRTY=1; fi
MIN_MACOS="14.0"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos${MIN_MACOS}"

INSTALL=0
OPT_FLAGS=(-O -whole-module-optimization)
CONFIG="release"
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --debug) OPT_FLAGS=(-Onone -g); CONFIG="debug" ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

BUILD_DIR="$ROOT/.build/manual/$CONFIG"
MOD_DIR="$BUILD_DIR/modules"
LIB_DIR="$BUILD_DIR/lib"
STAMP_DIR="$BUILD_DIR/stamps"
OUT_DIR="$ROOT/build"
APP="$OUT_DIR/$APP_NAME.app"
mkdir -p "$MOD_DIR" "$LIB_DIR" "$STAMP_DIR" "$OUT_DIR"
# Test builds in build/ shouldn't appear next to the installed app in Spotlight / Launchpad.
touch "$OUT_DIR/.metadata_never_index"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# SDK picking + vendored modules, shared with Scripts/test.sh (same flags → shared modules).
# shellcheck source=lib/swiftc-common.sh
source "$ROOT/Scripts/lib/swiftc-common.sh"
SDK="$(pick_sdk)"
log "Using SDK: $SDK"

COMMON_FLAGS=(-sdk "$SDK" -target "$TARGET" "${OPT_FLAGS[@]}" -module-cache-path "$BUILD_DIR/module-cache")

# --- Vendored dependency modules (rebuilt only when their sources change) ------
build_vendored_modules

# --- The app itself --------------------------------------------------------------
APP_SOURCES=()
while IFS= read -r -d '' f; do APP_SOURCES+=("$f"); done < <(app_sources)
log "Compiling $APP_NAME (${#APP_SOURCES[@]} files, $CONFIG)"
COMPILE_LOG="$BUILD_DIR/compile.log"
set +e
swiftc "${COMMON_FLAGS[@]}" -swift-version 5 \
  -module-name "$APP_NAME" -parse-as-library \
  -I "$MOD_DIR" -L "$LIB_DIR" \
  "${VENDORED_LINK_FLAGS[@]}" "${WEAK_FRAMEWORK_FLAGS[@]}" \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -Xlinker -dead_strip \
  -o "$BUILD_DIR/$APP_NAME" \
  "${APP_SOURCES[@]}" > "$COMPILE_LOG" 2>&1
STATUS=$?
set -e
WARNINGS="$(grep -c ': warning:' "$COMPILE_LOG" || true)"
if [[ $STATUS -ne 0 ]]; then
  grep -E ': error:' -A3 "$COMPILE_LOG" | head -150 >&2 || cat "$COMPILE_LOG" | tail -60 >&2
  echo "Build FAILED ($(grep -c ': error:' "$COMPILE_LOG" || true) errors, $WARNINGS warnings). Full log: $COMPILE_LOG" >&2
  exit 1
fi
log "Compiled OK ($WARNINGS warnings, see $COMPILE_LOG)"

# --- Assemble the .app bundle -----------------------------------------------------
# Signing (see the end): sourced here because the bundle records where the local identity's
# password lives (HBSigningDir), so an update Hoverbird builds itself signs with the same identity.
# shellcheck source=lib/signing.sh
source "$ROOT/Scripts/lib/signing.sh"
RECORDED_SIGNING_DIR=""
if [[ -f "$KEYCHAIN" && -f "$PASS_FILE" && "$SIGNING_DIR" =~ ^/[A-Za-z0-9\ ._/+@~-]+$ ]]; then
  RECORDED_SIGNING_DIR="$SIGNING_DIR"
fi

# Ask Hoverbird's Report: the relay's URL (a Google Apps Script web app) comes from outside the repo,
# HB_REPORT_ENDPOINT or the untracked report-endpoint file in the signing folder. Only that URL shape
# is accepted; without one the build doesn't offer Report.
REPORT_ENDPOINT="${HB_REPORT_ENDPOINT:-}"
if [[ -z "$REPORT_ENDPOINT" && -f "$SIGNING_DIR/report-endpoint" ]]; then
  REPORT_ENDPOINT="$(tr -d '[:space:]' < "$SIGNING_DIR/report-endpoint")"
fi
REPORT_PATTERN='^https://script\.google\.com/macros/s/[A-Za-z0-9_-]{20,}/exec$'
if [[ -n "$REPORT_ENDPOINT" && ! "$REPORT_ENDPOINT" =~ $REPORT_PATTERN ]]; then
  echo "The report endpoint isn't an Apps Script web app URL (https://script.google.com/macros/s/<id>/exec): building without Report" >&2
  REPORT_ENDPOINT=""
fi
if [[ -n "$REPORT_ENDPOINT" ]]; then log "Report: on"; else log "Report: off (no report endpoint)"; fi

log "Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BUILD_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/" -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" \
  -e "s/__RELEASE__/$RELEASE_VERSION/" -e "s/__COMMIT__/$SOURCE_COMMIT/" -e "s/__DIRTY__/$SOURCE_DIRTY/" \
  -e "s|__SIGNING_DIR__|$RECORDED_SIGNING_DIR|" -e "s|__REPORT_ENDPOINT__|$REPORT_ENDPOINT|" \
  "$ROOT/Resources/Info.plist" > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Resources
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/" 2>/dev/null || true
cp "$ROOT"/Resources/Images/*.png "$APP/Contents/Resources/" 2>/dev/null || true
cp "$ROOT/boringNotch/boring.m4a" "$APP/Contents/Resources/"
cp "$ROOT/mediaremote-adapter/mediaremote-adapter.pl" "$APP/Contents/Resources/"
ditto "$ROOT/mediaremote-adapter/MediaRemoteAdapterTestClient" "$APP/Contents/Resources/MediaRemoteAdapterTestClient"
# License files ship inside every copy of the app: the GPL-3.0 text, Hoverbird's notices
# and the third-party licenses (GPL-3.0 §4 and §6; the MIT and BSD licenses also need their
# notices in binary copies). Settings › About shows them.
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$ROOT/THIRD_PARTY_LICENSES" "$APP/Contents/Resources/"
# The keys release tags must be signed with: the updater checks a new version's tag against the
# copy inside the app you already have, never against the one it downloads.
cp "$ROOT/.github/allowed_signers" "$APP/Contents/Resources/allowed_signers"
# The certificates releases are signed with: an update downloaded ready-made must carry one of them.
cp "$ROOT/.github/release_certificates" "$APP/Contents/Resources/release_certificates"
KS_BUNDLE="$APP/Contents/Resources/KeyboardShortcuts_KeyboardShortcuts.bundle"
mkdir -p "$KS_BUNDLE"
cp -R "$ROOT/Vendor/KeyboardShortcuts/Localization/"*.lproj "$KS_BUNDLE/"
# Frameworks
ditto "$ROOT/mediaremote-adapter/MediaRemoteAdapter.framework" "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"

# --- Code signing -------------------------------------------------------------------
# Hardened runtime + entitlements, with the local identity or ad-hoc: see Scripts/lib/signing.sh
# (sourced above).
sign_app "$APP" "$BUNDLE_ID" "$ROOT/Resources/Hoverbird.entitlements" || exit 1
log "Signed ($SIGNED_WITH, hardened runtime)"

SIZE="$(du -sh "$APP" | cut -f1)"
log "Built $APP ($SIZE)"
# Not an installed app: keep it out of LaunchServices so only /Applications/Hoverbird.app is listed.
[[ "$INSTALL" == 1 ]] || "$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true

# --- Install + launch ----------------------------------------------------------------
if [[ "$INSTALL" == 1 ]]; then
  DEST="/Applications/$APP_NAME.app"
  if pgrep -x "$APP_NAME" >/dev/null; then
    log "Quitting running $APP_NAME"
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.3; done
    pkill -x "$APP_NAME" 2>/dev/null || true
  fi
  log "Installing to $DEST"
  rm -rf "$DEST"
  # Move (not copy): a second Hoverbird.app left in build/ shows up in Spotlight/Launchpad.
  mv "$APP" "$DEST"
  "$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
  "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
  open "$DEST"
  log "Launched $DEST"
  # What people who install Hoverbird get is the latest release: say when this build has more.
  if [[ "$RELEASE_VERSION" == "dev" && -n "$SOURCE_COMMIT" ]]; then
    if [[ "$SOURCE_DIRTY" == 1 ]]; then
      log "Note: this build has uncommitted changes. People who install Hoverbird won't have them until they're merged and released (./Scripts/release-status.sh)."
    elif ! git merge-base --is-ancestor "$SOURCE_COMMIT" origin/main 2>/dev/null; then
      log "Note: this build's commit isn't on main. People who install Hoverbird won't have it until it's merged and released (./Scripts/release-status.sh)."
    fi
  fi
fi
