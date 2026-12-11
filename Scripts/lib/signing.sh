# shellcheck shell=bash
#
# Signing for Scripts/build.sh (sourced; bash 3.2 compatible).
#
#   sign_app <path/to/Hoverbird.app> <bundle id> <entitlements plist>
#
# Hoverbird is signed with the hardened runtime (--options runtime). With it, macOS ignores
# DYLD_INSERT_LIBRARIES and refuses libraries that are neither Apple's nor Hoverbird's own, so no
# other program can run its code inside Hoverbird and use Hoverbird's permissions (Accessibility,
# Screen Recording, Camera, Full Disk Access…). The hardened runtime also needs the app to declare
# the protected resources it uses (Resources/Hoverbird.entitlements).
#
# The local identity (./Scripts/setup-signing.sh) lives in its own keychain, which stays LOCKED and
# out of your keychain search list between builds: macOS gives Hoverbird's permissions to anything
# signed with it. codesign only finds an identity in a keychain on the search list, so while it
# signs, the keychain is unlocked and on the list, and right after it leaves the list and is locked
# again — in that order, because a locked keychain on the list makes macOS ask for its password
# whenever an app searches the keychains.
#
# Environment: HB_SIGNING_DIR, HB_KEYCHAIN (where setup-signing.sh put things), HB_ALLOW_ADHOC=1.

HB_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KEYCHAIN="${HB_KEYCHAIN:-$HOME/Library/Keychains/hoverbird-codesign.keychain-db}"
# Where Hoverbird's in-app updater keeps the identity it set up (Settings › About › Updates).
UPDATER_SIGNING_DIR="$HOME/Library/Application Support/Hoverbird/Signing"
# .signing/ lives in the main checkout; a git worktree of it finds it there. Without one, a build
# uses the identity the in-app updater set up, if it did.
signing_dir_default() {
  local common
  if [[ -f "$HB_REPO_ROOT/.signing/keychain.pass" ]]; then
    echo "$HB_REPO_ROOT/.signing"
  elif common="$(git -C "$HB_REPO_ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" &&
       [[ -f "$(dirname "$common")/.signing/keychain.pass" ]]; then
    echo "$(dirname "$common")/.signing"
  elif [[ -f "$UPDATER_SIGNING_DIR/keychain.pass" ]]; then
    echo "$UPDATER_SIGNING_DIR"
  else
    echo "$HB_REPO_ROOT/.signing"
  fi
}
SIGNING_DIR="${HB_SIGNING_DIR:-$(signing_dir_default)}"
PASS_FILE="$SIGNING_DIR/keychain.pass"
# The same path for every build of yours, whatever TMPDIR says.
SIGNING_LOCK="$HOME/Library/Caches/app.hoverbird.build/signing.lock"

# The user keychain search list, one path per line.
keychain_search_list() {
  security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'
}

# (No `| grep -q` here: under pipefail its early exit can fail the pipeline and give a wrong answer.)
keychain_in_search_list() {
  local line
  while IFS= read -r line; do
    [[ "$line" == "$KEYCHAIN" ]] && return 0
  done < <(keychain_search_list)
  return 1
}

# Puts the signing keychain first on the search list (only ever while it's unlocked).
join_search_list() {
  keychain_in_search_list && return 0
  local list=("$KEYCHAIN") line
  while IFS= read -r line; do
    [[ -n "$line" ]] && list+=("$line")
  done < <(keychain_search_list)
  security list-keychains -d user -s "${list[@]}"
}

# Takes the signing keychain off the search list; never writes an empty list.
leave_search_list() {
  keychain_in_search_list || return 0
  local kept=() line
  while IFS= read -r line; do
    [[ -n "$line" && "$line" != "$KEYCHAIN" ]] && kept+=("$line")
  done < <(keychain_search_list)
  if [[ ${#kept[@]} -gt 0 ]]; then
    security list-keychains -d user -s "${kept[@]}"
  fi
}

# One build at a time uses the keychain: another build could lock it in the middle of a signature.
acquire_signing_lock() {
  local waited=0 owner age
  mkdir -p "$(dirname "$SIGNING_LOCK")"
  until mkdir "$SIGNING_LOCK" 2>/dev/null; do
    owner="$(cat "$SIGNING_LOCK/pid" 2>/dev/null || true)"
    age=$(( $(date +%s) - $(stat -f %m "$SIGNING_LOCK" 2>/dev/null || date +%s) ))
    # Left behind by a build that died (its process is gone, or it died before writing its pid).
    if { [[ -n "$owner" ]] && ! kill -0 "$owner" 2>/dev/null; } || { [[ -z "$owner" ]] && (( age > 60 )); }; then
      # Renaming is atomic: of several builds that see the same stale lock, only one takes it away.
      mv "$SIGNING_LOCK" "$SIGNING_LOCK.stale.$$" 2>/dev/null && rm -rf "$SIGNING_LOCK.stale.$$"
      continue
    fi
    waited=$((waited + 1))
    if (( waited > 600 )); then
      echo "Another build has held $SIGNING_LOCK for 5 minutes." >&2
      return 1
    fi
    sleep 0.5
  done
  echo $$ > "$SIGNING_LOCK/pid"
}

# Off the search list first, then locked; then the build lock is released.
release_signing_lock() {
  leave_search_list || true
  if ! keychain_in_search_list; then
    security lock-keychain "$KEYCHAIN" 2>/dev/null || true
  fi
  rm -rf "$SIGNING_LOCK"
}

# codesign with the hardened runtime: the framework (it runs in the separate perl process, see
# mediaremote-adapter/SOURCE.md), then the app with its entitlements. The test client in Resources
# keeps its own signature: it loads that framework, which the hardened runtime's library check
# would refuse.
codesign_bundle() {
  local app="$1" bundle_id="$2" entitlements="$3"; shift 3
  codesign --force --timestamp=none --options runtime "$@" \
    "$app/Contents/Frameworks/MediaRemoteAdapter.framework" &&
  codesign --force --timestamp=none --options runtime --entitlements "$entitlements" "$@" \
    --identifier "$bundle_id" "$app"
}

# Signs with the local identity if it's set up, else ad-hoc, and sets SIGNED_WITH.
# Call it directly (not in $(…)): it installs traps that must clean up the real keychain state.
sign_app() {
  local app="$1" bundle_id="$2" entitlements="$3" identity=""
  SIGNED_WITH=""
  if [[ -f "$KEYCHAIN" && ! -f "$PASS_FILE" && "${HB_ALLOW_ADHOC:-0}" != 1 ]]; then
    # The identity is set up, but its password isn't where this build looks: an ad-hoc build
    # would lose every permission once installed.
    echo "The local signing identity is set up ($KEYCHAIN) but $PASS_FILE is missing." >&2
    echo "Build from the checkout that has .signing/, set HB_SIGNING_DIR, or set HB_ALLOW_ADHOC=1." >&2
    return 1
  fi
  if [[ -f "$KEYCHAIN" && -f "$PASS_FILE" ]]; then
    acquire_signing_lock || return 1
    trap release_signing_lock EXIT
    trap 'release_signing_lock; exit 130' INT
    trap 'release_signing_lock; exit 143' TERM
    trap 'release_signing_lock; exit 129' HUP
    # Join the search list only once the keychain is really unlocked.
    if security unlock-keychain -p "$(cat "$PASS_FILE")" "$KEYCHAIN" && join_search_list; then
      # The release identity when the keychain holds it (a maintainer's Mac, set up with
      # ./Scripts/setup-signing.sh --release-key): their builds and the releases are then one app to
      # macOS, so installing either way keeps Hoverbird's permissions. Otherwise the local identity.
      local kind="release"
      identity="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/"Hoverbird Release Signing"/ {print $2; exit}')"
      if [[ -z "$identity" ]]; then
        kind="local"
        identity="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/Hoverbird Local Signing/ {print $2; exit}')"
      fi
      if [[ -n "$identity" ]] &&
         codesign_bundle "$app" "$bundle_id" "$entitlements" --sign "$identity" --keychain "$KEYCHAIN"; then
        SIGNED_WITH="$kind identity $identity"
      fi
    fi
    release_signing_lock
    trap - EXIT INT TERM HUP
    if [[ -z "$SIGNED_WITH" && "${HB_ALLOW_ADHOC:-0}" != 1 ]]; then
      # No silent ad-hoc fallback: an ad-hoc Hoverbird loses every permission once installed.
      echo "Signing with $KEYCHAIN failed: it has no Hoverbird Release Signing or Hoverbird Local Signing" >&2
      echo "identity that could sign. A checkout older than main can't use a keychain set up with" >&2
      echo "--release-key: update the checkout. Don't remove a keychain that holds the release key." >&2
      echo "To sign ad-hoc anyway: HB_ALLOW_ADHOC=1." >&2
      return 1
    fi
  fi
  if [[ -z "$SIGNED_WITH" ]]; then
    # Ad-hoc: works everywhere. macOS ties privacy permissions to this exact build, so after a
    # rebuild you re-enable Hoverbird in Privacy & Security.
    codesign_bundle "$app" "$bundle_id" "$entitlements" --sign - || return 1
    SIGNED_WITH="ad-hoc"
  fi
  codesign --verify --strict "$app" || return 1
  local info runtime_flag='flags=0x[0-9a-f]+\([^)]*runtime'
  info="$(codesign --display --verbose "$app" 2>&1)" || return 1
  if [[ ! "$info" =~ $runtime_flag ]]; then
    echo "$app isn't signed with the hardened runtime." >&2
    return 1
  fi
}
