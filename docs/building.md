# Building Hoverbird

Hoverbird builds with **only Apple's Command Line Tools** — no Xcode project, no package manager. The
build script calls `swiftc` directly, compiles the vendored dependencies once and caches them, then
assembles and signs `Hoverbird.app`.

## Requirements

- macOS 14 or later on Apple silicon
- Command Line Tools: `xcode-select --install` (a full Xcode works too)
- A macOS SDK whose Swift interfaces your compiler can read — the script finds one for you
  (macOS 26 SDK recommended; Liquid Glass needs it)

## Build

```bash
git clone https://github.com/prashanth-manchikatla/Hoverbird.git
cd Hoverbird

./Scripts/build.sh             # → build/Hoverbird.app (optimized)
./Scripts/build.sh --debug     # unoptimized, faster to compile
./Scripts/build.sh --install   # build, move to /Applications, relaunch
```

The first build compiles the vendored modules (`Vendor/`) and takes a few minutes; later builds only
recompile the app. Warnings and errors go to `.build/manual/<config>/compile.log`.

`--install` *moves* the app to `/Applications` (so Spotlight and Launchpad only ever see one copy) and
restarts it. Plain builds stay in `build/`, which is kept out of Spotlight.

Every build is signed with the **hardened runtime** and the entitlements in
`Resources/Hoverbird.entitlements` (camera, microphone, Apple Events, calendars, location). With it,
macOS refuses `DYLD_INSERT_LIBRARIES` and libraries that are neither Apple's nor Hoverbird's own, so no
other program can run code inside Hoverbird and use its permissions. The build fails if the signature
lacks it. A feature that needs a new kind of protected resource needs its entitlement added there.

`HB_VERSION=1.2.3-beta.1 ./Scripts/build.sh` builds a release version (the release workflow passes the
tag's); without it a build is a `dev` build. Every build records the commit it was made from
(`HBSourceCommit`), so the update check can ask GitHub whether a newer release has commits yours doesn't —
Settings › About shows it as *your build of abc1234*. A build signed with your local identity also records
where its password is (`HBSigningDir`), so an update Hoverbird builds for you signs with the same identity.

## Checks and tests

```bash
./Scripts/check.sh    # leftover test hooks, security lint, vendored-code integrity
./Scripts/test.sh     # the unit tests in Tests/HoverbirdTests (--filter <text>, --list)
```

CI runs both on every pull request, and the release workflow runs them again before it builds.
`test.sh` compiles the app as a testable library (the first run takes a few minutes, later runs only
recompile what changed) and runs the tests with `HOME` pointed at a throwaway folder, so they never
touch your data.

Vendored code is pinned in `Vendor/manifest.json` (version, upstream commit, license, a hash of the
files). After updating a vendored module, run `python3 Scripts/check-vendor.py --write` and update its
entry; a weekly workflow reports newer upstream releases and any GitHub security advisory for them.

## Stable signing (recommended for development)

macOS ties privacy permissions — Accessibility, Screen Recording — to an app's code signature. Builds are
ad-hoc signed by default, so macOS may ask for those permissions again after every rebuild. Give your
builds a stable signature once:

```bash
./Scripts/setup-signing.sh             # macOS asks for your password once, to trust the certificate
./Scripts/setup-signing.sh --remove    # undo
```

This creates a private, self-signed identity named **Hoverbird Local Signing** in its own keychain
(`~/Library/Keychains/hoverbird-codesign.keychain-db`) with a random password in `.signing/`
(git-ignored). `build.sh` uses it automatically when present; without it, builds are ad-hoc signed. When
the in-app updater set the identity up (*Update Now* on a Mac without one), its password is in
`~/Library/Application Support/Hoverbird/Signing/` instead, and `build.sh` finds it there too. If
the identity is set up but can't sign, the build stops instead of quietly signing ad-hoc (an ad-hoc
build would lose every permission once installed); `HB_ALLOW_ADHOC=1` signs ad-hoc anyway.

**Maintainers: one key for everything.** If you also have the release signing key
([docs/releasing.md](releasing.md#release-signing-key)), sign your builds with it instead:

```bash
./Scripts/setup-signing.sh --release-key path/to/release-signing.p12   # password from release-signing.p12.pass
```

Then your builds, Claude's test builds, *Update Now*, the one-line installer and the disk image all produce
the same app to macOS, and nothing you install loses Hoverbird's permissions. Grant them once more after
switching. The previous keychain is kept, renamed (`hoverbird-codesign-before-release-key-*.keychain-db`),
so moving it back undoes the switch. A checkout older than this option can't sign with such a keychain and
stops (it doesn't fall back to another key): update the checkout — don't run `--remove`.

macOS gives Hoverbird's permissions to anything signed with this identity, so its keychain stays
**locked and off your keychain search list** except for the moment `build.sh` signs. Anything that can
read `.signing/` can still unlock it: keep that folder private, and run `--remove` when you stop
building Hoverbird. Set up before November 2026? Your first build moves the keychain off the search
list and locks it; `./Scripts/setup-signing.sh --harden` does the same right away.

## Updating a build of your own

A copy you built yourself updates itself too: when a new release is out, the island offers it and
**Update Now** builds that release from source — it doesn't download the ready-made one, which is signed
with Hoverbird's release key rather than yours, and macOS would ask for every permission again.

1. Apple's Command Line Tools must be installed (Hoverbird offers `xcode-select --install` if not).
2. The release's source is fetched with git into `~/Library/Caches/app.hoverbird.build/update/source`
   (never into your checkout), and its tag must be signed by a key in the `allowed_signers` file inside
   the Hoverbird you're running.
3. It's built with `Scripts/build.sh`, signed with the same local identity as your build (`HBSigningDir`
   tells the updater where its password is), and swapped in; Hoverbird restarts. A Mac without a local
   identity gets one the first time (`Scripts/setup-signing.sh`; macOS asks for your password once).

A build tells releases apart by commit (`HBSourceCommit`) and records whether it had uncommitted changes
(`HBSourceDirty`). It's offered a release only when the release has commits it doesn't — so a build of `main`
isn't offered an older release, and a build with changes of its own sees the release in *Settings › About*
but isn't reminded in the island.

### Does everyone have what you have?

People who install Hoverbird get the latest release. *Settings › About › Updates* tells you how your build
compares — the same as the latest release, changes that aren't released yet, or commits that aren't on
GitHub — and so does this, with the list of what users don't have:

```bash
./Scripts/release-status.sh        # exit 0: everyone gets exactly what you're running
```

`./Scripts/build.sh --install` also says so when the build it installs has uncommitted changes or a
commit that isn't on `main`. Don't install the release over your own build to compare: it's the same code,
but signed with the release key, and macOS keeps permissions per key.

## Opening in Xcode

`Package.swift` mirrors the source layout, so you can open the folder in Xcode for code navigation and
previews. The canonical build — the one that produces a working app bundle with its resources and
frameworks — is `Scripts/build.sh`.

## Project layout

| Path | What's there |
|---|---|
| `boringNotch/` | The app. Upstream boring.notch code plus `boringNotch/Hoverbird/`, where everything Hoverbird adds lives, one folder per feature |
| `Vendor/` | Vendored Swift dependencies (see `Vendor/README.md`) |
| `mediaremote-adapter/` | The MediaRemote adapter that sends media commands (required since macOS 15.4) |
| `Resources/` | `Info.plist`, app icon, images |
| `Scripts/` | `build.sh`, `setup-signing.sh`, `check.sh`, `test.sh`, `check-vendor.py`, `sbom.py`, `make_icons.sh` (app icon from `Resources/Icon/AppIcon.svg`), `install.sh` (the one-command installer), `package-release.sh` (a release's zip, disk image and checksums), `release-status.sh` (does everyone have what you're running?); shared helpers in `Scripts/lib/` |
| `Tests/` | Unit tests (`Tests/HoverbirdTests`), run by `Scripts/test.sh` |
| `docs/` | Documentation and README assets |

See [architecture.md](architecture.md) for how the pieces fit together.

## Runtime files

Hoverbird keeps a few files in `~/Library/Application Support/Hoverbird/`. The folder and everything in it
are readable only by you:

| File | Purpose |
|---|---|
| `notes.json` | Your to-dos and note |
| `clipboard.json` | Clipboard history (never password-manager copies or one-time codes) |
| `ai-pricing.json` | Extra or overriding model prices for AI Usage (optional) |
| `ai-debug.txt` | The *shape* of live-limit responses — keys and numbers only, never tokens |
| `tuning.json` | Tuning knobs (`liveVideoDebug`, `cinemaDebug`, `liveVideoMotionThreshold`, …). The debug switches write `*-debug.txt` logs next to it — turn them off when you're done |
| `liveactivity-rules.json` | Extra matching rules for mirrored iPhone Live Activities |
| `diagnostics.txt` | Written by *Settings › iPhone & Notifications › Export diagnostics*, with personal details masked |

## Troubleshooting

<details>
<summary><b>“No usable macOS SDK found”</b></summary>

Your compiler can't read any installed SDK. Update the Command Line Tools
(`softwareupdate --list`), or point the script at an SDK: `SDKROOT=/path/to/MacOSX26.sdk ./Scripts/build.sh`.
</details>

<details>
<summary><b>macOS keeps asking for Accessibility / Screen Recording</b></summary>

Run `./Scripts/setup-signing.sh` once, rebuild, and grant the permissions one last time. If an entry is
stuck, remove Hoverbird from the list in *System Settings › Privacy & Security* and add it again.
</details>

<details>
<summary><b>`swift build` crashes</b></summary>

Some Command Line Tools releases ship a broken SwiftPM. That's why the build script uses `swiftc` directly
— use `./Scripts/build.sh`.
</details>
