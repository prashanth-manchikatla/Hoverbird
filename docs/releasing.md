# Releasing Hoverbird

Releases are built and published only by the **Release** workflow (`.github/workflows/release.yml`),
from a signed tag on `main`. Nobody uploads a build by hand.

## Cut a release

1. **Changelog.** Rename `## [Unreleased]` in `CHANGELOG.md` to `## [1.2.3] — YYYY-MM-DD` (and start a new,
   empty `[Unreleased]`). The workflow takes the release notes from that section.
2. **Merge it to `main`** through a pull request; CI (*Build*: checks, build, tests) must pass.
3. **Tag the merged commit** with a signed, annotated tag, then push only the tag:

   ```bash
   git switch main && git pull --ff-only
   git tag -s v1.2.3 -m "Hoverbird 1.2.3"     # v1.2.3-beta.1 for a pre-release
   git push origin v1.2.3
   ```

4. **The workflow** checks that the tag is signed by a key in `.github/allowed_signers` and that its
   commit is on `main`, runs `Scripts/check.sh` and `Scripts/test.sh`, builds with `HB_VERSION`, and
   writes the zip, its SHA-256 and an SPDX SBOM. A second job — the `release` environment, the only one
   that can write to the repository, and it runs none of the repository's code — attests the zip's build
   provenance and its SBOM, creates the release as a draft, attaches the files and publishes it.
   Published releases are immutable.
5. **Check it:**

   ```bash
   gh release download v1.2.3 -R prashanth-manchikatla/Hoverbird -p 'Hoverbird-*'
   shasum -a 256 -c Hoverbird-1.2.3.zip.sha256
   gh attestation verify Hoverbird-1.2.3.zip -R prashanth-manchikatla/Hoverbird
   ```

Never move or delete a published tag; release a new version instead. (The *Release tags* ruleset refuses
both to everyone but the repository's admins.) If a run fails before publishing, fix the cause on `main`,
then — as the admin — delete the unpublished tag and the draft release, and tag again.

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
