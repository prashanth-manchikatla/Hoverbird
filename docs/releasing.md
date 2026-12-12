# Releasing Hoverbird

Releases are built and published only by the **Release** workflow (`.github/workflows/release.yml`),
from a signed tag on `main`. Nobody uploads a build by hand.

## Cut a release

0. **What's missing?** `./Scripts/release-status.sh` compares the Hoverbird you're running with the latest
   release and lists what users don't have yet: commits merged but not released, and anything on your Mac
   that isn't on `main`. Merge that first (a pull request each), so the release has everything you run.
1. **Changelog.** Rename `## [Unreleased]` in `CHANGELOG.md` to `## [1.2.3] — YYYY-MM-DD` (and start a new,
   empty `[Unreleased]`). The workflow takes the release notes from that section — and Hoverbird shows
   them to everyone in *Settings › About › Updates* (*What's New*; someone skipping versions sees every
   release's notes since theirs), so write them for people who use it.
2. **Merge it to `main`** through a pull request; CI (*Build*: checks, build, tests) must pass.
3. **Tag the merged commit** with a signed, annotated tag, then push only the tag:

   ```bash
   git switch main && git pull --ff-only
   git tag -s v1.2.3 -m "Hoverbird 1.2.3"     # v1.2.3-beta.1 for a pre-release
   git push origin v1.2.3
   ```

4. **The workflow** runs four jobs:
   - **Build** checks that the tag is signed by a key in `.github/allowed_signers` and that its commit is
     on `main`, runs `Scripts/check.sh` and `Scripts/test.sh`, and builds with `HB_VERSION`.
   - **Sign** (the `release` environment) signs the app with the [release signing key](#release-signing-key).
     It checks out nothing and runs none of the repository's code — only `security` and `codesign` — so
     no change to the repository can read the key.
   - **Package** runs `Scripts/package-release.sh`: it refuses an app that isn't signed with a certificate
     from `.github/release_certificates` or that's another version, then writes `Hoverbird-1.2.3.zip` (what
     Update Now and the installer download), `Hoverbird-1.2.3.dmg` (drag-to-Applications), a SHA-256 for
     each, `install.sh`, an SPDX SBOM and the release notes.
   - **Publish** (the `release` environment, the only job that can write to the repository; it runs none
     of the repository's code) attests the zip's, the disk image's and the installer's build provenance and
     the SBOM, creates the release as a draft, attaches the files and publishes it. Published releases are
     immutable.

   Within a day every Hoverbird sees the release: the island offers it, *What's New* opens Settings › About
   with your notes and **Update Now** right below them, which installs it (copies from a release download the zip; builds of their own build the tag).
   The one-line installer (`releases/latest/download/install.sh`) installs final releases, not
   pre-releases.
5. **Check it:**

   ```bash
   gh release download v1.2.3 -R prashanth-manchikatla/Hoverbird -p 'Hoverbird-*'
   shasum -a 256 -c Hoverbird-1.2.3.zip.sha256
   gh attestation verify Hoverbird-1.2.3.dmg -R prashanth-manchikatla/Hoverbird
   ```

   Don't install the release on the Mac you build Hoverbird on (it's signed with the release key, yours
   with your local key, and macOS keeps permissions per key): update your own build with *Update Now* or
   `./Scripts/build.sh --install` on the tag, then `./Scripts/release-status.sh` should say everyone gets
   exactly what you have.

Never move or delete a published tag; release a new version instead. (The *Release tags* ruleset refuses
both to everyone but the repository's admins.) If a run fails before publishing, fix the cause on `main`,
then — as the admin — delete the unpublished tag and the draft release, and tag again.

## Release signing key

Every release is signed with one key, **Hoverbird Release Signing** (a self-signed certificate; Apple
doesn't know it, which is why the disk image needs *Open Anyway* once). What it gives:

- **Permissions survive updates.** macOS ties Accessibility, Screen Recording, Camera… to the app's
  designated requirement — `identifier "app.hoverbird.mac" and certificate root = H"<certificate hash>"` —
  so every release signed with the same key is the same app to macOS.
- **Updates can't be swapped.** Update Now and `install.sh` install only an app signed with a certificate
  listed in `.github/release_certificates` (each Hoverbird carries its own copy of that list).

Where it lives:

| | |
|---|---|
| `RELEASE_SIGNING_P12` | GitHub secret in the `release` environment: the key and certificate as a password-protected .p12, base64 |
| `RELEASE_SIGNING_P12_PASSWORD` | GitHub secret in the `release` environment: that .p12's password |
| `.github/release_certificates` | The certificate's SHA-1 (public), pinned by the app, `install.sh` and the Package job |
| The maintainer's backup | `release-signing.p12` + its password, kept offline / in a password manager — never in the repository |
| The maintainer's signing keychain *(optional)* | `./Scripts/setup-signing.sh --release-key` puts the identity in the local signing keychain, so the maintainer's own builds and the releases are one app to macOS ([docs/building.md](building.md#stable-signing-recommended-for-development)) |

To put the key into GitHub (once, or after a rotation):

```bash
base64 -i release-signing.p12 | gh secret set RELEASE_SIGNING_P12 --env release -R prashanth-manchikatla/Hoverbird
gh secret set RELEASE_SIGNING_P12_PASSWORD --env release -R prashanth-manchikatla/Hoverbird < release-signing.p12.pass
```

**Rotating the key** (planned): make a new key, add its hash to `.github/release_certificates` (keep the old
one), and ship a release signed with the **old** key — every Hoverbird then trusts both. Then switch the
secrets to the new key; remove the old hash once no supported release needs it. macOS asks for
permissions again once, when people first run a build signed with the new key.

**If the key leaks or is lost:** remove it from GitHub, add a new key's hash, and say so in the release
notes. Copies that only trust the old key refuse the new releases (that's the point), so people reinstall
once with the one-line installer from an up-to-date README, and grant permissions once more.

## Signing tags

This repository's git config signs commits and tags with an SSH key
(`gpg.format ssh`, `user.signingkey`, `commit.gpgsign`, `tag.gpgsign`). Its public key is in
`.github/allowed_signers`, and the same key is added to the maintainer's GitHub account as a *signing key*,
so GitHub shows commits and tags as **Verified**.

The key has no passphrase, so signing never asks for one; keep `~/.ssh` private. To set it up on another
Mac, or to rotate the key:

```bash
ssh-keygen -t ed25519 -N "" -C "Hoverbird signing" -f ~/.ssh/hoverbird_signing_ed25519
git config --local gpg.format ssh
git config --local user.signingkey ~/.ssh/hoverbird_signing_ed25519.pub
git config --local commit.gpgsign true
git config --local tag.gpgsign true
gh auth refresh -h github.com -s admin:ssh_signing_key          # once: lets gh add signing keys
gh ssh-key add ~/.ssh/hoverbird_signing_ed25519.pub --type signing --title "Hoverbird signing"
```

Then add a line for the new key to `.github/allowed_signers` (`<your commit e-mail> namespaces="git" <public
key>`) in a pull request, and remove a retired key's line once no release needs it.

**The in-app updater trusts the keys of the copy that's installed**, not the ones in the release it
downloads (`build.sh` puts `allowed_signers` inside the app). So after adding a new key, keep signing
tags with the old one until a release that contains the new key has been out for a while — a tag signed
only with a key an installed copy doesn't know is refused by its *Update Now* (people can still update
by hand).
