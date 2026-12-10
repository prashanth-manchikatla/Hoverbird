#!/bin/bash
#
# Hoverbird's pre-merge checks: leftover test hooks, security lint, vendored-code integrity.
# CI and the release workflow run it; run it yourself before you push.
#
#   ./Scripts/check.sh          # run every check
#   ./Scripts/check.sh --list   # list the checks
#
# Every problem is printed as `file:line: message`; the script exits 1 if there is any.
# Code checks skip lines that start with `//` (comments). They look at the app's own code
# (boringNotch/), not at vendored third-party code.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" == "--list" ]]; then
  cat <<'LIST'
leftover-hooks     No temporary test hooks: TEMP*.swift files, SelfTestHook, "TEMPORARY test hook",
                   DLDEBUG, app.hoverbird.mac.selftest / app.hoverbird.mac.TEMP notifications,
                   identifiers like TEMPPerfHook / TEMPTheaterE2E / TEMPWingsSelfTest.
ats                Resources/Info.plist doesn't turn App Transport Security off
                   (NSAllowsArbitraryLoads / NSAllowsArbitraryLoadsInWebContent).
shell-script       AppleScript `do shell script` isn't built with Swift string interpolation.
shell-launch       No Process launched through /bin/sh, /bin/bash or /bin/zsh with "-c".
keychain           No kSecAttrAccessibleAlways* Keychain items.
user-scripts       No WKUserScript injected into every frame (forMainFrameOnly: false).
plain-http         No plain http:// URLs (except localhost, the loopback addresses, Apple's plist DTD
                   and the reserved example domains).
hardened-runtime   build.sh signs through Scripts/lib/signing.sh, with the hardened runtime (--options runtime).
signing-secrets    Nothing under .signing/ is tracked by git.
release-certs      Scripts/install.sh pins exactly the certificates in .github/release_certificates.
vendor             Vendored code matches Vendor/manifest.json (Scripts/check-vendor.py --integrity).
LIST
  exit 0
elif [[ $# -gt 0 ]]; then
  echo "Usage: $0 [--list]" >&2
  exit 2
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILURES="$WORK/failures"
: > "$FAILURES"

fail() { printf '%s:%s: %s\n' "$1" "$2" "$3" >> "$FAILURES"; }

# --- Swift code checks (one pass over the app's sources) ---------------------------------
cat > "$WORK/scan.pl" <<'PERL'
use strict;
use warnings;
use File::Find;

my @files;
find({ no_chdir => 1, wanted => sub { push @files, $File::Find::name if /\.swift\z/ && -f $_ } }, 'boringNotch');

sub report { my ($file, $line, $message) = @_; print "$file:$line: $message\n"; }

for my $file (sort @files) {
    my $base = $file; $base =~ s{.*/}{};
    report($file, 1, "leftover temporary test file (TEMP*.swift) - delete it before merging") if $base =~ /\ATEMP/;
    open(my $fh, '<', $file) or next;
    my ($shell_line, $shell_left) = (0, 0);
    while (my $line = <$fh>) {
        my $n = $.;
        next if $line =~ m{\A\s*//};
        if ($line =~ /(SelfTestHook|TEMPORARY test hook|DLDEBUG|app\.hoverbird\.mac\.(?:selftest|TEMP))/) {
            report($file, $n, "leftover test hook ($1) - remove it before merging");
        }
        if ($line =~ /\b(TEMP[A-Z][A-Za-z0-9]*(?:Hook|Test|E2E|Probe|SelfTest))\b/) {
            report($file, $n, "leftover test hook ($1) - remove it before merging");
        }
        if ($line =~ /do shell script/ && $line =~ /\\\(/) {
            report($file, $n, "AppleScript `do shell script` built with string interpolation - use a fixed command (an enum), never a string from elsewhere");
        }
        if ($line =~ m{"/bin/(?:sh|bash|zsh)"} && $line =~ /"-c"/) {
            report($file, $n, "Process launched through a shell with -c - run the tool directly with an arguments array");
        }
        if ($line =~ m{\b(?:executableURL|launchPath)\b.*"/bin/(?:sh|bash|zsh)"}) {
            ($shell_line, $shell_left) = ($n, 8);
        } elsif ($shell_left > 0) {
            $shell_left--;
            if ($line =~ /\barguments\s*=\s*\[\s*"-c"/) {
                report($file, $shell_line, "Process launched through a shell with -c - run the tool directly with an arguments array");
                $shell_left = 0;
            }
        }
        if ($line =~ /\bkSecAttrAccessibleAlways/) {
            report($file, $n, "kSecAttrAccessibleAlways* keeps the item readable while the Mac is locked - use an AfterFirstUnlock / WhenUnlocked class");
        }
        if ($line =~ /forMainFrameOnly:\s*false/) {
            report($file, $n, "WKUserScript injected into every frame (forMainFrameOnly: false) - inject into the main frame only");
        }
        while ($line =~ m{"http://([^"\s]+)}g) {
            my $rest = $1;
            next if $rest =~ m{\A(?:localhost|127\.0\.0\.1|\[::1\])(?:[:/?#]|\z)};
            next if $rest =~ m{\A(?:www\.)?apple\.com/DTDs/};
            next if $rest =~ m{\A(?:[A-Za-z0-9-]+\.)*(?:example\.(?:com|net|org)|[A-Za-z0-9-]+\.(?:example|invalid|test))(?:[:/?#]|\z)};
            report($file, $n, "plain http:// URL (http://$rest) - use https://");
        }
    }
    close($fh);
}
PERL
perl "$WORK/scan.pl" >> "$FAILURES"

# --- Info.plist: App Transport Security stays on --------------------------------------------
PLIST="Resources/Info.plist"
if [[ -f "$PLIST" ]]; then
  grep -nE '<key>NSAllowsArbitraryLoads(InWebContent)?</key>' "$PLIST" | while IFS=: read -r line _; do
    fail "$PLIST" "$line" "App Transport Security is turned off - allow only what's needed (NSAllowsLocalNetworking for localhost)"
  done || true
fi

# --- The release is signed with the hardened runtime -----------------------------------------
# build.sh signs through Scripts/lib/signing.sh (sign_app).
if ! grep -qE -- '^[^#]*--options[= ]"?runtime' Scripts/lib/signing.sh 2>/dev/null; then
  fail "Scripts/lib/signing.sh" 1 "codesign must use the hardened runtime (--options runtime)"
fi
if ! grep -qE '^[^#]*source "\$ROOT/Scripts/lib/signing.sh"' Scripts/build.sh ||
   ! grep -qE '^[^#]*sign_app ' Scripts/build.sh; then
  fail "Scripts/build.sh" 1 "build.sh must sign with Scripts/lib/signing.sh (sign_app)"
fi

# --- No signing secrets in git ----------------------------------------------------------------
if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git ls-files -- .signing | while IFS= read -r path; do
    fail "$path" 1 "signing secrets must never be committed (.signing/ is git-ignored)"
  done
else
  echo "warning: not a git checkout - skipped the .signing/ check" >&2
fi

# --- The installer pins the release certificates the app pins ----------------------------------
CERTS_FILE=".github/release_certificates"
if [[ -f "$CERTS_FILE" && -f Scripts/install.sh ]]; then
  # (No pipes into grep -q: under pipefail they can give false results.)
  LISTED="$(awk '$1 ~ /^[0-9a-fA-F]{40}$/ {print tolower($1)}' "$CERTS_FILE" | sort)"
  PINNED="$(awk '/^ *local certs=\(/ {inside=1; next} inside && /^ *\)/ {inside=0} inside {gsub(/ /, ""); if ($0 ~ /^[0-9a-fA-F]{40}$/) print tolower($0)}' Scripts/install.sh | sort)"
  if [[ -z "$LISTED" ]]; then
    fail "$CERTS_FILE" 1 "lists no release certificate"
  elif [[ "$LISTED" != "$PINNED" ]]; then
    fail "Scripts/install.sh" 1 "the certs=( ... ) list must equal $CERTS_FILE (install.sh pins: ${PINNED//$'\n'/ }; the file lists: ${LISTED//$'\n'/ })"
  fi
else
  fail "$CERTS_FILE" 1 "$CERTS_FILE and Scripts/install.sh must both exist"
fi

# --- Vendored code matches its manifest ---------------------------------------------------------
if command -v python3 >/dev/null 2>&1; then
  if ! python3 -I Scripts/check-vendor.py --integrity > "$WORK/vendor.txt" 2>&1; then
    grep -E '^FAIL' "$WORK/vendor.txt" | sed 's/^FAIL //' | while IFS= read -r problem; do
      fail "Vendor/manifest.json" 1 "vendored code doesn't match the manifest: $problem"
    done || true
    grep -qE '^FAIL' "$WORK/vendor.txt" || fail "Vendor/manifest.json" 1 "check-vendor.py failed: $(tail -1 "$WORK/vendor.txt")"
  fi
else
  echo "warning: python3 not found - skipped the vendored-code check" >&2
fi

# --- Report -----------------------------------------------------------------------------------
COUNT="$(wc -l < "$FAILURES" | tr -d ' ')"
if [[ "$COUNT" -gt 0 ]]; then
  sort -t: -k1,1 -k2,2n "$FAILURES"
  echo "check.sh: $COUNT problem(s)" >&2
  exit 1
fi
echo "check.sh: all checks passed"
