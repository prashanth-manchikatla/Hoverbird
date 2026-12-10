#!/bin/bash
#
# Packages a release-signed Hoverbird.app for a GitHub release (the release workflow's Package job):
#
#   ./Scripts/package-release.sh <signed Hoverbird.app> <version> <out dir>
#
# Writes to <out dir>:
#   Hoverbird-<version>.zip        what Update Now and Scripts/install.sh download
#   Hoverbird-<version>.dmg        for a first install: open it, drag Hoverbird onto Applications
#   *.sha256                       a checksum for each
#   install.sh                     the one-line installer (releases/latest/download/install.sh)
#
# Refuses an app that isn't signed with a certificate in .github/release_certificates, or that says it's
# another version — so a wrong key in the signing secret can't reach a release.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:?usage: package-release.sh <Hoverbird.app> <version> <out dir>}"
VERSION="${2:?version}"
OUT="${3:?out dir}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { echo "package-release.sh: $*" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || fail "'$VERSION' isn't a version like 1.2.3"
[[ -d "$APP" && "$(basename "$APP")" == "Hoverbird.app" ]] || fail "$APP isn't a Hoverbird.app"

# --- The signature -----------------------------------------------------------------
ROOTS=""
while read -r cert _; do
  [[ "$cert" =~ ^[0-9a-fA-F]{40}$ ]] || continue
  ROOTS+="${ROOTS:+ or }certificate root = H\"$(tr 'A-F' 'a-f' <<<"$cert")\""
done < "$ROOT/.github/release_certificates"
[[ -n "$ROOTS" ]] || fail ".github/release_certificates lists no certificate"
# (-R and its text as two arguments: in "-R=…" codesign would read the "=" as part of the requirement.)
codesign --verify --strict --deep -R "=identifier \"app.hoverbird.mac\" and ($ROOTS)" "$APP" \
  || fail "$APP isn't signed with a release certificate from .github/release_certificates"
# (Not `| grep -q`: under pipefail its early exit can fail the pipeline.)
SIGNATURE="$(codesign -dv "$APP" 2>&1)"
[[ "$SIGNATURE" == *"flags=0x10000(runtime)"* ]] || fail "$APP isn't signed with the hardened runtime"
BUILT="$(/usr/libexec/PlistBuddy -c "Print :HBReleaseVersion" "$APP/Contents/Info.plist")"
[[ "$BUILT" == "$VERSION" ]] || fail "$APP says it's $BUILT, not $VERSION"
log "Signed with a release certificate, version $VERSION"

mkdir -p "$OUT"
ZIP="Hoverbird-$VERSION.zip"
DMG="Hoverbird-$VERSION.dmg"

# --- The zip (updates and the installer) -------------------------------------------
log "Zipping $ZIP"
rm -f "$OUT/$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$ZIP"

# --- The disk image (first installs) -----------------------------------------------
log "Making $DMG"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Hoverbird"
ditto "$APP" "$STAGE/Hoverbird/Hoverbird.app"
ln -s /Applications "$STAGE/Hoverbird/Applications"
rm -f "$OUT/$DMG"
hdiutil create -quiet -volname "Hoverbird" -srcfolder "$STAGE/Hoverbird" -fs HFS+ \
  -format UDZO -imagekey zlib-level=9 -ov "$OUT/$DMG"

# --- Checksums and the installer ---------------------------------------------------
(cd "$OUT" && shasum -a 256 "$ZIP" > "$ZIP.sha256" && shasum -a 256 "$DMG" > "$DMG.sha256")
cp "$ROOT/Scripts/install.sh" "$OUT/install.sh"
log "Packaged into $OUT:"
(cd "$OUT" && ls -l "$ZIP" "$ZIP.sha256" "$DMG" "$DMG.sha256" install.sh)
