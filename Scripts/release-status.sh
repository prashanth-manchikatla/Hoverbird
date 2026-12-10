#!/bin/bash
#
# Do people who install Hoverbird get the same Hoverbird you're running?
#
#   ./Scripts/release-status.sh [path/to/Hoverbird.app]      (default: /Applications/Hoverbird.app)
#
# Compares the Hoverbird you have installed with GitHub's latest release — what the one-line installer,
# the disk image and Update Now give everyone — and with main, and lists whatever users don't have yet:
# uncommitted changes, commits that aren't on GitHub, commits merged but not released. Exits 0 when
# everyone gets exactly what you have, 1 otherwise.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
APP="${1:-/Applications/Hoverbird.app}"
REPO="prashanth-manchikatla/Hoverbird"

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
good() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
note() { printf '\033[1;33m!\033[0m %s\n' "$*"; }

[[ -d "$APP" ]] || { echo "No Hoverbird at $APP" >&2; exit 2; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist" 2>/dev/null || true; }
VERSION="$(plist HBReleaseVersion)"
COMMIT="$(plist HBSourceCommit)"
DIRTY="$(plist HBSourceDirty)"

# Who signed it: the release key (from a release), your local key (you built it), or ad hoc.
REQUIREMENT="$(codesign -d -r- "$APP" 2>&1 || true)"
SIGNATURE="$(codesign -dvv "$APP" 2>&1 || true)"
ROOT_HASH="$(sed -n 's/.*certificate root = H"\([0-9a-f]*\)".*/\1/p' <<<"$REQUIREMENT" | head -1)"
# (No `| grep -q`: under pipefail its early exit can fail the pipeline and give a wrong answer.)
RELEASE_CERTS="$(awk '$1 ~ /^[0-9a-fA-F]{40}$/ {print tolower($1)}' .github/release_certificates)"
if [[ -n "$ROOT_HASH" && $'\n'"$RELEASE_CERTS"$'\n' == *$'\n'"$ROOT_HASH"$'\n'* ]]; then
  SIGNER="the release key"
elif [[ "$SIGNATURE" == *"Authority=Hoverbird Local Signing"* ]]; then
  SIGNER="your local key"
elif [[ "$SIGNATURE" == *"Signature=adhoc"* ]]; then
  SIGNER="no key (ad hoc)"
else
  SIGNER="an unknown key"
fi

git fetch -q origin main --tags --force 2>/dev/null || note "Couldn't refresh from GitHub; comparing with what this checkout has."
LATEST_URL="$(curl -fsSIL --proto '=https' -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" 2>/dev/null || true)"
TAG=""
[[ "$LATEST_URL" == */releases/tag/* ]] && TAG="${LATEST_URL##*/tag/}"
RELEASE_COMMIT=""
[[ -n "$TAG" ]] && RELEASE_COMMIT="$(git rev-parse -q --verify "refs/tags/$TAG^{commit}" 2>/dev/null || true)"
MAIN_COMMIT="$(git rev-parse -q --verify origin/main 2>/dev/null || true)"

EXTRA=""
[[ "$DIRTY" == "1" ]] && EXTRA=" + uncommitted changes"
say "Your Hoverbird ($APP): ${VERSION:-unknown version}, commit ${COMMIT:0:7}${EXTRA}, signed with $SIGNER"
say "GitHub: latest release ${TAG:-(none)} ${RELEASE_COMMIT:0:7}, main ${MAIN_COMMIT:0:7}"
echo

PROBLEMS=0
if [[ -z "$TAG" || -z "$RELEASE_COMMIT" ]]; then
  note "There's no final release (or its tag isn't here): the one-line installer has nothing to install."
  PROBLEMS=1
elif [[ -z "$COMMIT" ]]; then
  note "Your Hoverbird doesn't say which commit it was built from (older than 1.0.0?): rebuild it."
  PROBLEMS=1
elif ! git cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
  note "Your Hoverbird is built from commit ${COMMIT:0:7}, which isn't in this checkout or on GitHub: nobody else has it."
  PROBLEMS=1
else
  if [[ "$DIRTY" == "1" ]]; then
    note "It was built with uncommitted changes. Users get them only once they're committed, merged and released."
    PROBLEMS=1
  fi
  NEW="$(git log --oneline "$RELEASE_COMMIT..$COMMIT")"
  if [[ -n "$NEW" ]]; then
    note "It has commits $TAG doesn't — users don't have these yet:"
    sed 's/^/      /' <<<"$NEW"
    if [[ -n "$MAIN_COMMIT" ]] && ! git merge-base --is-ancestor "$COMMIT" "$MAIN_COMMIT"; then
      note "Some of them aren't on main yet (not pushed or not merged)."
    fi
    PROBLEMS=1
  fi
  MISSING="$(git log --oneline "$COMMIT..$RELEASE_COMMIT")"
  if [[ -n "$MISSING" ]]; then
    note "$TAG has commits your Hoverbird doesn't — update it (Update Now, or ./Scripts/build.sh --install on main):"
    sed 's/^/      /' <<<"$MISSING"
    PROBLEMS=1
  fi
fi
if [[ -n "$RELEASE_COMMIT" && -n "$MAIN_COMMIT" ]]; then
  UNRELEASED="$(git log --oneline "$RELEASE_COMMIT..$MAIN_COMMIT")"
  if [[ -n "$UNRELEASED" ]]; then
    note "Merged on main but not released yet (docs/releasing.md › Cut a release):"
    sed 's/^/      /' <<<"$UNRELEASED"
  fi
fi

if [[ "$PROBLEMS" == 0 ]]; then
  good "People who install Hoverbird get exactly what you have: $TAG."
  if [[ "$SIGNER" != "the release key" ]]; then
    echo "  (Yours is signed with $SIGNER and theirs with the release key: the same features; macOS keeps"
    echo "  permissions per key, so don't swap one for the other — see README › Updates.)"
  fi
fi
exit "$PROBLEMS"
