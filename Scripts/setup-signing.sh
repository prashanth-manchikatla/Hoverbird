#!/bin/bash
#
# Optional: create a private code-signing identity, "Hoverbird Local Signing",
# so macOS keeps Hoverbird's privacy permissions (Accessibility, Screen Recording…)
# when you rebuild. Without it, builds are ad-hoc signed and macOS may ask again
# after each rebuild.
#
#   ./Scripts/setup-signing.sh            # set up (macOS asks for your password once, to trust the certificate)
#   ./Scripts/setup-signing.sh --harden   # bring a setup made before Nov 2026 up to date (see below)
#   ./Scripts/setup-signing.sh --remove   # undo everything
#   ./Scripts/setup-signing.sh --release-key <release-signing.p12>
#                                         # maintainers: sign this Mac's builds with the release key
#
# What it creates:
#   ~/Library/Keychains/hoverbird-codesign.keychain-db   a separate keychain holding the identity
#   .signing/keychain.pass                                  that keychain's random password (git-ignored)
#   .signing/cert.pem                                       the public certificate
# The identity never leaves your Mac and is only trusted for code signing.
#
# Keeping it safe: macOS gives Hoverbird's permissions to anything signed with this identity as
# app.hoverbird.mac. So the keychain stays locked, and off your keychain search list, except for
# the moment ./Scripts/build.sh signs (Scripts/lib/signing.sh unlocks it with .signing/keychain.pass,
# signs, takes it off the list and locks it again). It never locks itself on a timer: a locked
# keychain left on the list would make macOS ask for its password whenever an app searches the
# keychains. Anything that can read .signing/ can still unlock it, so keep that folder private,
# and run --remove when you no longer build Hoverbird.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIR="${HB_SIGNING_DIR:-$ROOT/.signing}"
NAME="Hoverbird Local Signing"
# For testing in isolation: HB_SKIP_SYSTEM=1 skips the trust setting (the step that asks for your password).
SKIP_SYSTEM="${HB_SKIP_SYSTEM:-0}"
# KEYCHAIN, leave_search_list, keychain_in_search_list (honours HB_KEYCHAIN / HB_SIGNING_DIR).
# shellcheck source=lib/signing.sh
source "$ROOT/Scripts/lib/signing.sh"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# No automatic locking (see above): build.sh locks it explicitly, off the search list.
set_lock_policy() {
  security set-keychain-settings "$KEYCHAIN"
}

if [[ "${1:-}" == "--remove" ]]; then
  security delete-keychain "$KEYCHAIN" 2>/dev/null && log "Removed $KEYCHAIN" || log "No keychain to remove"
  rm -rf "$DIR"
  log "Done. Builds are ad-hoc signed again."
  exit 0
fi

if [[ "${1:-}" == "--harden" ]]; then
  if [[ ! -f "$KEYCHAIN" || ! -f "$DIR/keychain.pass" ]]; then
    echo "Not set up yet: run ./Scripts/setup-signing.sh" >&2
    exit 1
  fi
  chmod 700 "$DIR"
  chmod 600 "$DIR/keychain.pass"
  security unlock-keychain -p "$(cat "$DIR/keychain.pass")" "$KEYCHAIN"
  leave_search_list
  set_lock_policy
  security lock-keychain "$KEYCHAIN"
  log "Done: the signing keychain is off your search list and locked; build.sh unlocks it only while it signs."
  exit 0
fi

# Maintainers: builds on this Mac sign with Hoverbird's release key, so your own builds and the
# releases are one app to macOS — installing either way keeps Hoverbird's permissions. The keychain
# that was there (your local identity) is kept, renamed, so this can be undone by moving it back.
if [[ "${1:-}" == "--release-key" ]]; then
  P12="${2:-}"
  if [[ ! -f "$P12" ]]; then
    echo "Usage: $0 --release-key <release-signing.p12>   (its password in <p12>.pass, or you're asked)" >&2
    exit 2
  fi
  P12_PASS=""
  [[ -f "$P12.pass" ]] && P12_PASS="$(cat "$P12.pass")"
  if [[ -z "$P12_PASS" ]]; then
    read -r -s -p "Password for $P12: " P12_PASS < /dev/tty
    echo
  fi
  mkdir -p "$DIR"
  chmod 700 "$DIR"
  if [[ -f "$KEYCHAIN" ]]; then
    BACKUP="${KEYCHAIN%.keychain-db}-before-release-key-$(date +%Y%m%d-%H%M%S).keychain-db"
    leave_search_list
    security lock-keychain "$KEYCHAIN" 2>/dev/null || true
    mv "$KEYCHAIN" "$BACKUP"
    [[ -f "$DIR/keychain.pass" ]] && cp -p "$DIR/keychain.pass" "$DIR/keychain.pass.before-release-key"
    log "Kept the previous signing keychain as $BACKUP"
  fi
  if [[ -f "$DIR/keychain.pass" ]]; then
    PASS="$(cat "$DIR/keychain.pass")"
  else
    PASS="$(/usr/bin/openssl rand -hex 24)"
    printf '%s' "$PASS" > "$DIR/keychain.pass"
    chmod 600 "$DIR/keychain.pass"
  fi
  security create-keychain -p "$PASS" "$KEYCHAIN"
  set_lock_policy
  security unlock-keychain -p "$PASS" "$KEYCHAIN"
  security import "$P12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYCHAIN" >/dev/null
  IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/"Hoverbird Release Signing"/ {print $2; exit}')"
  leave_search_list
  security lock-keychain "$KEYCHAIN"
  if [[ -z "$IDENTITY" ]]; then
    echo "$P12 has no 'Hoverbird Release Signing' identity" >&2
    exit 1
  fi
  log "Builds on this Mac now sign with the release key ($IDENTITY)."
  log "Grant Hoverbird's permissions once more (Settings › Permissions › Allow All); rebuilds, updates and"
  log "the releases keep them from now on."
  exit 0
fi

if [[ -f "$KEYCHAIN" && -f "$DIR/keychain.pass" ]]; then
  log "Already set up ($KEYCHAIN). Use --harden to update an older setup, --remove to start over."
  exit 0
fi

mkdir -p "$DIR"
chmod 700 "$DIR"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# macOS's own openssl (LibreSSL) writes .p12 files the Keychain can import. A Homebrew OpenSSL
# 3 or later needs -legacy for that (OpenSSL 4 is on PATH first on many Macs).
OPENSSL=/usr/bin/openssl
[[ -x "$OPENSSL" ]] || OPENSSL=openssl
PASS="$("$OPENSSL" rand -hex 24)"
printf '%s' "$PASS" > "$DIR/keychain.pass"
chmod 600 "$DIR/keychain.pass"

cat > "$DIR/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $NAME
O = Hoverbird Local
[ ext ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

log "Creating a self-signed code-signing certificate"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$DIR/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$DIR/cert.pem" 2>/dev/null
# (bash 3.2 on macOS: empty arrays are expanded with the ${a[@]+…} idiom under set -u.)
if "$OPENSSL" version | grep -qE '^OpenSSL ([3-9]|[1-9][0-9])'; then LEGACY=(-legacy); else LEGACY=(); fi
"$OPENSSL" pkcs12 -export ${LEGACY[@]+"${LEGACY[@]}"} -inkey "$WORK/key.pem" -in "$DIR/cert.pem" \
  -name "$NAME" -out "$WORK/identity.p12" -passout pass:"$PASS"

log "Creating the keychain $KEYCHAIN"
security create-keychain -p "$PASS" "$KEYCHAIN"
set_lock_policy
security unlock-keychain -p "$PASS" "$KEYCHAIN"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYCHAIN" >/dev/null

if [[ "$SKIP_SYSTEM" != 1 ]]; then
  log "Trusting the certificate for code signing (macOS asks for your password)"
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$DIR/cert.pem"
fi

IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk -v n="$NAME" 'index($0, n) {print $2; exit}')"
[[ -n "$IDENTITY" ]] || { echo "Could not find the new identity in $KEYCHAIN" >&2; exit 1; }
# build.sh names this keychain itself, so it doesn't need to be in the search list.
leave_search_list
security lock-keychain "$KEYCHAIN"
log "Ready: $NAME ($IDENTITY). ./Scripts/build.sh will use it from now on."
