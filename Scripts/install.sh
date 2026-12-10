#!/bin/bash
#
# Installs Hoverbird — or reinstalls it, or brings it up to date — from its latest release:
#
#   curl -fsSL https://github.com/prashanth-manchikatla/Hoverbird/releases/latest/download/install.sh | bash
#
# What it does, in order:
#   1. Finds the newest release on github.com (or the one in HOVERBIRD_VERSION).
#   2. Downloads its Hoverbird-<version>.zip and the SHA-256 the release lists, and checks they match.
#   3. Checks that the app inside is Hoverbird, signed with Hoverbird's release key (the certificates
#      below — the same list as .github/release_certificates). Anything else is refused.
#   4. Quits a running Hoverbird, puts the new one in /Applications (~/Applications if you can't write
#      to /Applications) and opens it. A Hoverbird you built yourself is never replaced without asking:
#      macOS ties its permissions to your signing key, and the release is signed with another one.
# Nothing is installed before every check has passed. Files curl downloads aren't marked as "from the
# internet", so macOS doesn't stop the first launch; the checks above take Gatekeeper's place.
#
# Options (environment variables):
#   HOVERBIRD_VERSION=1.2.3          install that release instead of the newest
#   HOVERBIRD_APP_DIR=<folder>       install there instead of /Applications
#   HOVERBIRD_REPLACE_OWN_BUILD=1    replace a Hoverbird you built yourself without asking
#
# Only Apple's own tools are used (curl, shasum, ditto, codesign, pgrep, open) — no Xcode, no Homebrew.
#
# Everything lives in main(), called on the last line, so a download cut off halfway runs nothing.

main() {
  set -euo pipefail

  local repo="prashanth-manchikatla/Hoverbird"
  local bundle_id="app.hoverbird.mac"
  # Hoverbird's release signing certificates (SHA-1). Keep in sync with .github/release_certificates
  # (Scripts/check.sh fails when they differ).
  local certs=(
    824cc8dc9246f484dfee0b6d5dd0b0f6a1e643e5
  )

  say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
  die() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

  [[ "$(uname -s)" == "Darwin" ]] || die "Hoverbird runs on macOS only."
  [[ "$(uname -m)" == "arm64" ]] || die "Hoverbird needs a Mac with Apple silicon."
  local major
  major="$(sw_vers -productVersion | cut -d. -f1)"
  (( major >= 14 )) || die "Hoverbird needs macOS 14 Sonoma or later (this Mac has $(sw_vers -productVersion))."

  local version="${HOVERBIRD_VERSION:-}"
  version="${version#v}"
  if [[ -z "$version" ]]; then
    # GitHub sends …/releases/latest on to …/releases/tag/v1.2.3: no API, no JSON.
    local latest
    latest="$(curl -fsSIL --proto '=https' --tlsv1.2 -o /dev/null -w '%{url_effective}' \
      "https://github.com/$repo/releases/latest")" || die "Couldn't reach github.com."
    [[ "$latest" == */releases/tag/v* ]] \
      || die "GitHub has no final Hoverbird release yet (pre-releases are skipped). To install one: HOVERBIRD_VERSION=<version> and run this again."
    version="${latest##*/tag/v}"
  fi
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] \
    || die "Couldn't find a Hoverbird release (got '$version')."

  local tmp
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064  # expand now: $tmp is local
  trap "rm -rf '$tmp'" EXIT
  local zip="Hoverbird-$version.zip"
  local base="https://github.com/$repo/releases/download/v$version"

  say "Downloading Hoverbird $version"
  curl -fL --proto '=https' --tlsv1.2 --progress-bar -o "$tmp/$zip" "$base/$zip" \
    || die "Couldn't download $base/$zip"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/$zip.sha256" "$base/$zip.sha256" \
    || die "Couldn't download the checksum ($base/$zip.sha256)"

  say "Checking it"
  local expected actual
  expected="$(awk 'NR == 1 {print tolower($1)}' "$tmp/$zip.sha256")"
  actual="$(shasum -a 256 "$tmp/$zip" | awk '{print $1}')"
  [[ "$expected" =~ ^[0-9a-f]{64}$ && "$actual" == "$expected" ]] \
    || die "The download doesn't match the checksum the release lists. Nothing was installed."
  ditto -x -k "$tmp/$zip" "$tmp/unzipped" || die "Couldn't unzip $zip."
  local app="$tmp/unzipped/Hoverbird.app"
  [[ -d "$app" ]] || die "$zip has no Hoverbird.app in it."
  local roots="" cert
  for cert in "${certs[@]}"; do
    roots+="${roots:+ or }certificate root = H\"$cert\""
  done
  codesign --verify --strict --deep -R "=identifier \"$bundle_id\" and ($roots)" "$app" 2>/dev/null \
    || die "This copy isn't signed with Hoverbird's release key, so it wasn't installed."
  local built
  built="$(/usr/libexec/PlistBuddy -c "Print :HBReleaseVersion" "$app/Contents/Info.plist" 2>/dev/null || true)"
  [[ "$built" == "$version" ]] || die "The app says it's version '$built', not $version. Nothing was installed."

  local dir="${HOVERBIRD_APP_DIR:-}"
  if [[ -z "$dir" ]]; then
    dir="/Applications"
    if [[ ! -w "$dir" ]]; then
      dir="$HOME/Applications"
      say "You can't write to /Applications, so Hoverbird goes to $dir"
    fi
  fi
  mkdir -p "$dir"

  # A Hoverbird that isn't from a release: macOS ties Hoverbird's permissions to the key a copy is
  # signed with, and the release key is a different one.
  local existing="$dir/Hoverbird.app"
  if [[ -d "$existing" ]] && ! codesign --verify -R "=identifier \"$bundle_id\" and ($roots)" "$existing" 2>/dev/null; then
    local existing_version existing_signature own_build=0
    existing_version="$(/usr/libexec/PlistBuddy -c "Print :HBReleaseVersion" "$existing/Contents/Info.plist" 2>/dev/null || true)"
    existing_signature="$(codesign -dvv "$existing" 2>&1 || true)"
    # Built from source ("dev"), or signed with a key that isn't a release key (Hoverbird Local Signing):
    # macOS has given that key a set of permissions that the release wouldn't have.
    if [[ "$existing_version" == "dev" || "$existing_signature" == *"Authority="* ]]; then own_build=1; fi
    if [[ "$own_build" == 1 ]]; then
      # Replacing it would cost every permission, and your next build would switch it back. Never
      # without asking.
      cat >&2 <<OWN

The Hoverbird in $dir is one you built yourself (./Scripts/build.sh).
macOS ties Hoverbird's permissions — Accessibility, Screen Recording, Camera… — to the key a copy is
signed with, and the release is signed with Hoverbird's release key. If it replaces your build, features
that need those permissions stop working until you grant every permission again, and your next
./Scripts/build.sh --install switches back and needs them granted again too.
To keep your own build up to date, use Update Now in Hoverbird (it builds new releases from source)
or ./Scripts/build.sh --install.

OWN
      if [[ "${HOVERBIRD_REPLACE_OWN_BUILD:-}" != "1" ]]; then
        local answer=""
        # Piped into bash, stdin is the script itself: ask on the terminal.
        if ( exec < /dev/tty ) 2>/dev/null; then
          read -r -p "Replace your build with the release anyway? [y/N] " answer < /dev/tty || answer=""
        fi
        [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]] \
          || die "Left your Hoverbird as it is. (To replace it anyway: HOVERBIRD_REPLACE_OWN_BUILD=1.)"
      fi
    else
      # An older release (signed ad hoc, like 1.0.0-beta.1): its permissions never carried over anyway.
      say "Replacing Hoverbird ${existing_version:-from an older release}: macOS asks for its permissions once more; updates from now on keep them."
    fi
  fi

  if pgrep -x Hoverbird >/dev/null; then
    say "Quitting the Hoverbird that's running"
    pkill -x Hoverbird || true
    local i
    for i in $(seq 1 40); do
      pgrep -x Hoverbird >/dev/null || break
      sleep 0.25
    done
  fi

  say "Installing to $dir/Hoverbird.app"
  rm -rf "$dir/Hoverbird.app"
  ditto "$app" "$dir/Hoverbird.app" || die "Couldn't copy Hoverbird.app to $dir."

  say "Opening Hoverbird $version"
  open "$dir/Hoverbird.app"
  cat <<'DONE'

Hoverbird is installed. Grant the permissions for the features you want when it asks
(or later in Settings › Permissions). From now on it tells you when there's a new version
and updates itself: Settings › About › Updates.
DONE
}

main "$@"
