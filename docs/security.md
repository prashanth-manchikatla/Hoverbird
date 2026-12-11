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
- **No commands from other apps.** Hoverbird has no URL scheme or XPC service, and of the notifications
  any app can post it follows only macOS's own (screen lock, Live Activities, media) — and it doesn't take
  their word for it: the island leaves its lock-screen mode only once the login session says the Mac is
  unlocked. CI fails on leftover test hooks.
- **Administrator rights** are used for exactly two fixed commands (Awake's lid-closed mode:
  `pmset disablesleep 1 / 0`), each after you confirm macOS's password dialog.
- **No shell.** Helper tools (`zip`, `shortcuts`, `screencapture`, `pmset`, `security`, `perl`) run
  directly with argument lists, and file names given to them can't become options. The one exception is
  Awake's two fixed `pmset` commands, which go through macOS's administrator dialog.

### When you build it yourself

`./Scripts/setup-signing.sh` creates a local signing identity so permissions survive rebuilds. macOS
gives Hoverbird's permissions to anything signed with it as `app.hoverbird.mac`, so its keychain stays
locked and off your keychain search list except while `build.sh` signs. Anything that can read
`.signing/` can still unlock it: keep that folder private, and `./Scripts/setup-signing.sh --remove`
when you stop building Hoverbird.

## What Hoverbird stores

Everything goes into `~/Library/Application Support/Hoverbird/` or Hoverbird's own website data and caches,
whose folders are readable only by you:

| What | Notes |
|---|---|
| Clipboard history | Never what password managers copy (they mark it concealed), and never the one-time codes Hoverbird copies — whatever the setting — which also stay on this Mac (not Universal Clipboard) and are cleared from the clipboard after 90 seconds |
| Notes | — |
| Diagnostics | Only when you export them; your name, this Mac's name, Wi-Fi network, devices, e-mail addresses, phone numbers and long numbers are masked, and Notification Center appears only as structure |
| Debug logs (`*-debug.txt`) | Only while a debug switch in `tuning.json` is on |
| The Theater's website data | Your Theater sign-ins. Sign-ins copied from your browser stay in memory and are never written |
| `Theater/webcrypto.key` | The key WebKit uses for keys that pages store (Netflix's) |
| API keys | In the Keychain, on this Mac only |
| Claude Code's sign-in | Never stored; read through `/usr/bin/security` only while live limits are on, never refreshed |

**The limit:** owner-only folders keep other accounts out, but any app you run can read your files —
Hoverbird, like most Mac apps, isn't sandboxed. That's why the most sensitive things aren't written at
all. The Keychain would protect them from other apps, but without an Apple Developer ID macOS ties
Keychain items to each build, so every update would ask for your password; the WebCrypto key and the
clipboard history therefore live in files.

## The Theater

The Theater is a full-screen browser without an address bar, signed in to your streaming services, so:

- only the pages of the service you opened there (not any other service's) and the sign-in pages services
  use open inside it; on a course platform anyone can publish on, only the creator's own site. A link you
  really click to anywhere else opens in your browser (which shows the address and has phishing
  protection), a few at most; nothing else opens — not an ad's redirect, not a script's click, not a link
  into an app;
- on a sign-in page, the note under the notch shows the page's address — taken from the web view, which a
  page can't fake — and warns if it isn't secure;
- pages never get the camera, the microphone or your location;
- *Reuse my browser sign-in* (off until you turn it on, needs Full Disk Access) copies only the
  service's own cookies and local storage — never anything under a suffix shared by unrelated sites,
  like `co.uk` or `gov.in` — and keeps them in memory;
- *Keep sign-ins for 30 days* (off until you turn it on) keeps the sign-ins a site would end when
  Hoverbird quits;
- a page that keeps crashing is reloaded at most three times a minute.

## Lock screen and screen sharing

With *Show on lock screen* on, the island shows only what's playing (its title and the play buttons, no
artwork), timers and focus, charging, and the recording and microphone indicators — none of its tools and
nothing personal; an open island closes when the Mac locks, and the camera stops. *Hide Hoverbird from screenshots & screen sharing* covers every Hoverbird
window. It's off by default, because people screenshot the island; turn it on before you share your
screen if your notifications or clipboard might show.

The Cinema mini player floats on its own window layer, above your Spaces and full-screen apps but below
the lock screen and macOS's password prompts, so those always cover it. It also leaves the screen when the
Mac locks, the display sleeps, the screen saver starts or another user takes over the screen, and it comes
back only after macOS confirms the screen is unlocked. Hoverbird reaches that layer through undocumented
SkyLight functions (`SLSMainConnectionID`, `SLSSpaceCreate`, `SLSSpaceSetAbsoluteLevel`, `SLSShowSpaces`,
`SLSSpaceAddWindowsAndRemoveFromSpaces`, `SLSRemoveWindowsFromSpaces`), looked up while it runs. If a macOS
update removes one, the mini player still works but slides with the Space instead of staying put.

## Releases and the supply chain

- Releases are built by GitHub Actions from a signed tag on `main`, after the checks and tests. The
  build job can't write to the repository; the sign job holds the release key and runs none of the
  repository's code; the publish job doesn't run it either. Each zip
  gets a build-provenance attestation and an SBOM, and releases can't be changed once published.
  [Verify a download](../README.md#verify-a-download) with `gh attestation verify`.
- Every GitHub Action is pinned to a full commit SHA, only GitHub's own actions plus one reviewed
  third-party action may run, and Dependabot proposes updates. CodeQL scans the Swift code and the
  workflows.
- Vendored code is pinned and hashed in `Vendor/manifest.json`; CI checks the hashes, and a weekly
  workflow reports newer upstream releases and GitHub security advisories. The prebuilt MediaRemote
  adapter files are pinned by SHA-256 (`mediaremote-adapter/SOURCE.md`).

### Installing and updating

Every release is signed with Hoverbird's release key ([docs/releasing.md › Release signing key](releasing.md#release-signing-key));
the certificate hashes it may use are in `.github/release_certificates`, and every Hoverbird carries a copy.

- **The one-line installer** (`Scripts/install.sh`, attached to each release) downloads the release's zip
  over HTTPS from `github.com`, checks it against the SHA-256 the release lists, and installs it only if
  the app is Hoverbird, the version asked for, signed with a listed certificate (`codesign --verify -R`).
  Files curl downloads aren't quarantined, so Gatekeeper doesn't check the first launch — these checks
  take its place. It uses only Apple's tools.
- **Update Now on a copy from a release** downloads the next release's zip and its checksum — only from
  links that are exactly this repository's release files for that tag — and installs it only after the
  same checks, against the certificate list inside the copy that's running (never the downloaded one).
  macOS ties the permissions to that certificate, so they carry over.
- **Update Now on a build of your own** builds the release from source instead, so it stays signed with
  your identity: the source comes from `github.com` with git into `~/Library/Caches/app.hoverbird.build/update/`
  (never a folder of yours), only from an annotated tag **signed by a key in the `allowed_signers` file of
  the copy you're running**, and the result must say it's that version, from that commit, with a valid
  signature. On a Mac without a local identity the first update creates one (`Scripts/setup-signing.sh`;
  macOS asks for your password to trust the certificate), with its password in
  `~/Library/Application Support/Hoverbird/Signing/` (owner-only).
- Either way, git, the build scripts, `ditto` and `codesign` run directly with argument lists (no shell
  command line), with a fixed `PATH` and none of your git configuration, and the old app is replaced only
  when nothing would be cut off (a recording, the Theater). What the tools print goes to `update.log`;
  *Settings › About › Updates › Remove* deletes downloaded files.

## Known limitations

- **Not notarized.** Hoverbird isn't signed with an Apple Developer ID yet, so macOS can't vouch for it
  (hence *Open Anyway* for the disk image). Releases are signed with Hoverbird's own release key, which
  keeps permissions across updates — but whoever holds that key can sign code macOS treats as Hoverbird,
  so it lives only in the release environment's secrets, an offline backup and, on the maintainer's Mac,
  the local signing keychain (`setup-signing.sh --release-key`; locked and off the search list except
  while a build signs — anything that can read `.signing/` can use it).
- **Other apps can read your files** (see above).
- **Live limits** use the sign-ins the CLI tools keep, against the same usage endpoints the tools
  themselves call. They're read-only and never stored, but may stop working when a provider changes them.
- **The local signing identity** can sign code as Hoverbird for anyone who can read `.signing/`.
- **The hardened runtime** refuses old-style virtual-camera plug-ins (DAL: older OBS, Camo, Snap Camera),
  so those cameras don't appear in the mirror; cameras made as Camera Extensions do.
- **Sign-ins that pass through another site** — company single sign-on, a bank's card check — don't open
  inside the Theater. Use the service in your browser for those.
