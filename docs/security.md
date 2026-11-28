# Security

Hoverbird holds some of macOS's most powerful permissions and sees a lot of what happens on your Mac.
This page says what's worth protecting, how Hoverbird protects it, and what it can't protect against.
To report a problem, see [SECURITY.md](../SECURITY.md); for every file and network request, see
[privacy.md](privacy.md).

## What's worth protecting

- **The permissions you grant.** Accessibility can read and drive every app; Screen Recording sees your
  screen; then Camera, Microphone, Automation (Apple Events), Calendars, Location — and Full Disk Access
  if you turn on Cinema's *Reuse my browser sign-in*.
- **What Hoverbird sees**: notifications (one-time codes included), clipboard history, notes, AI prompts
  and usage, the Theater's sign-ins, and — only if you turn on live limits — Claude Code's sign-in.

## Keeping the permissions to Hoverbird

- **Hardened runtime.** Every build is signed with it (`Scripts/lib/signing.sh`), so macOS refuses
  `DYLD_INSERT_LIBRARIES` and libraries that are neither Apple's nor Hoverbird's: another program can't
  run code inside Hoverbird and borrow its permissions. The entitlements list only the protected
  resources its features use (`Resources/Hoverbird.entitlements`). The build fails without it.
- **No commands from other apps.** Hoverbird has no URL scheme, no XPC service and listens to no
  distributed notification that makes it act (any app can post one). CI fails on leftover test hooks.
- **Administrator rights** are used for exactly two fixed commands (Awake's lid-closed mode:
  `pmset disablesleep 1 / 0`), each after you confirm macOS's password dialog.
- **No shell.** Helper tools (`zip`, `shortcuts`, `screencapture`, `pmset`, `security`, `perl`) run
  directly with argument lists; file names given to them can't become options.

### When you build it yourself

`./Scripts/setup-signing.sh` creates a local signing identity so permissions survive rebuilds. macOS
gives Hoverbird's permissions to anything signed with it as `app.hoverbird.mac`, so its keychain stays
locked and off your keychain search list except while `build.sh` signs. Anything that can read
`.signing/` can still unlock it: keep that folder private, and `./Scripts/setup-signing.sh --remove`
when you stop building Hoverbird.

## What Hoverbird stores

Everything goes into `~/Library/Application Support/Hoverbird/` or Hoverbird's own website data, readable
only by you (owner-only files and folders):

| What | Notes |
|---|---|
| Clipboard history | Never what password managers copy (they mark it concealed) or the one-time codes Hoverbird copies, which are also cleared from the clipboard after 90 seconds |
| Notes | — |
| Diagnostics | Only when you export them; your name, this Mac's name, Wi-Fi network, devices, e-mail addresses, phone numbers and long numbers are masked, and Notification Center appears only as structure |
| Debug logs (`*-debug.txt`) | Only while a debug switch in `tuning.json` is on |
| The Theater's website data | Your Theater sign-ins. Sign-ins copied from your browser stay in memory and are never written |
| `Theater/webcrypto.key` | The key WebKit uses for keys that pages store (Netflix's) |
| API keys | In the Keychain, on this Mac only |
| Claude Code's sign-in | Never stored; read through `/usr/bin/security` only while live limits are on, never refreshed |

**The limit:** owner-only files keep other accounts out, but any app you run can read your files —
Hoverbird, like most Mac apps, isn't sandboxed. That's why the most sensitive things aren't written at
all. The Keychain would protect them from other apps, but without an Apple Developer ID macOS ties
Keychain items to each build, so every update would ask for your password; the WebCrypto key and the
clipboard history therefore live in files.

## The Theater

The Theater is a full-screen browser without an address bar, signed in to your streaming services, so:

- only the service's own pages and the sign-in pages it uses open inside it; a link you click to anywhere
  else opens in your browser (which shows the address and has phishing protection), and nothing else
  opens — not an ad's redirect, not a link into an app;
- on a sign-in page, the note under the notch shows the page's address, and warns if it isn't secure;
- pages never get the camera, the microphone or your location;
- *Reuse my browser sign-in* (off until you turn it on, needs Full Disk Access) copies only the
  service's own cookies and local storage — never anything under a suffix shared by unrelated sites,
  like `co.uk` or `gov.in` — and keeps them in memory;
- *Keep sign-ins for 30 days* (off until you turn it on) keeps the sign-ins a site would end when
  Hoverbird quits;
- a page that keeps crashing is reloaded at most three times a minute.

## Lock screen and screen sharing

With *Show on lock screen* on, the island shows only what macOS's own lock screen shows — what's playing,
timers, charging, and the recording and microphone indicators — and none of its tools; an open island
closes when the Mac locks. *Hide Hoverbird from screenshots & screen sharing* covers every Hoverbird
window. It's off by default, because people screenshot the island; turn it on before you share your
screen if your notifications or clipboard might show.

## Releases and the supply chain

- Releases are built by GitHub Actions from a signed tag on `main`, after the checks and tests. The
  build job can't write to the repository; the publish job doesn't run the repository's code. Each zip
  gets a build-provenance attestation and an SBOM, and releases can't be changed once published.
  [Verify a download](../README.md#verify-a-download) with `gh attestation verify`.
- Every GitHub Action is pinned to a full commit SHA, only GitHub's own actions plus one reviewed
  third-party action may run, and Dependabot proposes updates. CodeQL scans the Swift code and the
  workflows.
- Vendored code is pinned and hashed in `Vendor/manifest.json`; CI checks the hashes, and a weekly
  workflow reports newer upstream releases and GitHub security advisories. The prebuilt MediaRemote
  adapter files are pinned by SHA-256 (`mediaremote-adapter/SOURCE.md`).

## Known limitations

- **Not notarized.** Hoverbird isn't signed with an Apple Developer ID yet, so macOS can't vouch for it
  (hence *Open Anyway*), and ad-hoc release builds may lose permissions after an update.
- **Other apps can read your files** (see above).
- **Live limits** use the sign-ins the CLI tools keep, against the same usage endpoints the tools
  themselves call. They're read-only and never stored, but may stop working when a provider changes them.
- **The local signing identity** can sign code as Hoverbird for anyone who can read `.signing/`.
