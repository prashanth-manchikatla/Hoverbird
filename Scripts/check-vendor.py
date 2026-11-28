#!/usr/bin/env python3
"""Check the third-party code vendored into Hoverbird (Vendor/ and mediaremote-adapter/).

Dependabot can't see vendored source or prebuilt binaries, so this script does it from
Vendor/manifest.json:

  --integrity   recompute each component's hashes and compare them with the manifest
                (fails on any difference: a vendored file changed without a manifest update)
  --write       store freshly computed hashes in the manifest (after you update a component)
  --updates     list newer upstream releases (information only, never fails)
  --advisories  ask the GitHub Advisory Database about each pinned version; fails if one is affected

With no option, --integrity runs. Network problems are warnings, never failures.
Uses GH_TOKEN or GITHUB_TOKEN for API calls when set. Python 3.9+, standard library only.

tree_sha256: SHA-256 over every file below the component's path except .DS_Store and the
component's "exclude" list, in sorted order of their POSIX relative paths. Each entry adds
  <relative path> NUL <byte length> NUL <bytes> NUL
and a symbolic link adds
  <relative path> NUL "symlink" NUL <link target> NUL
(links are never followed).
"""

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "Vendor", "manifest.json")
API = "https://api.github.com"
USER_AGENT = "hoverbird-vendor-check"


# --------------------------------------------------------------------------- hashing

def file_sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 16), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tree_entries(base, exclude):
    """Yield (relative POSIX path, absolute path) for every file and symlink below base."""
    found = []
    for directory, dirnames, filenames in os.walk(base, followlinks=False):
        # os.walk lists symlinked directories in dirnames without descending into them.
        for name in list(dirnames):
            absolute = os.path.join(directory, name)
            if os.path.islink(absolute):
                found.append(absolute)
        for name in filenames:
            found.append(os.path.join(directory, name))
    entries = []
    for absolute in found:
        relative = os.path.relpath(absolute, base).replace(os.sep, "/")
        if os.path.basename(relative) == ".DS_Store" or relative in exclude:
            continue
        entries.append((relative, absolute))
    entries.sort(key=lambda item: item[0])
    return entries


def tree_sha256(base, exclude=()):
    digest = hashlib.sha256()
    for relative, absolute in tree_entries(base, set(exclude)):
        digest.update(relative.encode("utf-8") + b"\0")
        if os.path.islink(absolute):
            digest.update(b"symlink\0" + os.readlink(absolute).encode("utf-8") + b"\0")
        else:
            with open(absolute, "rb") as handle:
                data = handle.read()
            digest.update(str(len(data)).encode("ascii") + b"\0" + data + b"\0")
    return digest.hexdigest()


# --------------------------------------------------------------------------- manifest

def load_manifest():
    with open(MANIFEST, encoding="utf-8") as handle:
        return json.load(handle)


def save_manifest(manifest):
    text = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"
    with open(MANIFEST, "w", encoding="utf-8") as handle:
        handle.write(text)


def owner_repo(component):
    match = re.match(r"^https://github\.com/([^/]+)/([^/#?]+?)(?:\.git)?/?$", component.get("upstream", ""))
    return (match.group(1), match.group(2)) if match else (None, None)


def check_integrity(manifest, write):
    """Returns (rows, failed)."""
    rows, failed = [], False
    for component in manifest["components"]:
        name = component["name"]
        base = os.path.join(ROOT, component["path"])
        if not os.path.isdir(base):
            print(f"FAIL {name}: {component['path']} is missing")
            rows.append((name, "missing"))
            failed = True
            continue
        problems = []
        actual = tree_sha256(base, component.get("exclude", []))
        if write:
            component["tree_sha256"] = actual
        elif component.get("tree_sha256") != actual:
            problems.append(f"tree_sha256 is {actual}, the manifest says {component.get('tree_sha256')}")
        for relative, expected in sorted(component.get("files", {}).items()):
            path = os.path.join(base, relative)
            if not os.path.isfile(path):
                problems.append(f"{relative} is missing")
                continue
            got = file_sha256(path)
            if write:
                component["files"][relative] = got
            elif got != expected:
                problems.append(f"{relative} is {got}, the manifest says {expected}")
        if problems:
            failed = True
            for problem in problems:
                print(f"FAIL {name}: {problem}")
            rows.append((name, "changed"))
        else:
            print(f"ok   {name} {component['version']}" + (" (hashes written)" if write else ""))
            rows.append((name, "ok"))
    if write:
        save_manifest(manifest)
    return rows, failed


# --------------------------------------------------------------------------- GitHub API

class NetworkProblem(Exception):
    pass


def api_get(path, params=None):
    url = API + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": USER_AGENT,
    })
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        request.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise NetworkProblem(f"HTTP {error.code} for {path}")
    except (urllib.error.URLError, OSError, ValueError) as error:
        raise NetworkProblem(f"{type(error).__name__} for {path}: {error}")


def version_key(text):
    """'v1.2.3' → (1, 2, 3, 1, ()); pre-releases ('1.2.3-beta.1') sort before the release."""
    match = re.match(r"^v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?$", (text or "").strip())
    if not match:
        return None
    major, minor, patch, pre = match.groups()
    pre_key = ()
    if pre:
        pre_key = tuple((0, int(part), "") if part.isdigit() else (1, 0, part) for part in pre.split("."))
    return (int(major), int(minor or 0), int(patch or 0), 0 if pre else 1, pre_key)


def latest_upstream(owner, repo):
    release = api_get(f"/repos/{owner}/{repo}/releases/latest")
    if release and release.get("tag_name"):
        return release["tag_name"]
    tags = api_get(f"/repos/{owner}/{repo}/tags", {"per_page": 100}) or []
    versions = [tag["name"] for tag in tags if version_key(tag.get("name")) and "-" not in tag["name"]]
    return max(versions, key=version_key) if versions else None


def check_updates(manifest, warnings):
    rows = []
    for component in manifest["components"]:
        owner, repo = owner_repo(component)
        if not owner:
            rows.append((component["name"], component["version"], "?"))
            continue
        try:
            latest = latest_upstream(owner, repo)
        except NetworkProblem as problem:
            warnings.append(f"{component['name']}: couldn't check for updates ({problem})")
            rows.append((component["name"], component["version"], "?"))
            continue
        pinned_key, latest_key = version_key(component["version"]), version_key(latest)
        if latest and pinned_key and latest_key and latest_key > pinned_key:
            print(f"update {component['name']}: {component['version']} → {latest}")
        else:
            print(f"ok     {component['name']}: {component['version']} is the newest release" + (f" ({latest})" if latest else ""))
        rows.append((component["name"], component["version"], latest or "?"))
    return rows


RANGE_PART = re.compile(r"^\s*(>=|<=|>|<|=)?\s*v?([0-9][0-9A-Za-z.\-]*)\s*$")


def in_range(version, expression):
    """True/False for a GitHub vulnerable_version_range like '>= 1.0.0, < 1.2.3'; None if unparseable."""
    key = version_key(version)
    if key is None or not expression:
        return None
    for part in expression.split(","):
        match = RANGE_PART.match(part)
        if not match:
            return None
        operator, bound = match.group(1) or "=", version_key(match.group(2))
        if bound is None:
            return None
        if not {"=": key == bound, ">": key > bound, ">=": key >= bound,
                "<": key < bound, "<=": key <= bound}[operator]:
            return False
    return True


def check_advisories(manifest, warnings):
    """Returns (rows, affected)."""
    rows, affected_any = [], False
    for component in manifest["components"]:
        owner, repo = owner_repo(component)
        if not owner:
            continue
        package = f"github.com/{owner}/{repo}"
        try:
            advisories = api_get("/advisories", {"ecosystem": "swift", "affects": package, "per_page": 100}) or []
        except NetworkProblem as problem:
            warnings.append(f"{component['name']}: couldn't query advisories ({problem})")
            rows.append((component["name"], "?"))
            continue
        hits = []
        for advisory in advisories:
            if advisory.get("withdrawn_at"):
                continue
            for vulnerability in advisory.get("vulnerabilities") or []:
                name = ((vulnerability.get("package") or {}).get("name") or "").lower()
                if name not in (package.lower(), f"https://{package}".lower()):
                    continue
                verdict = in_range(component["version"], vulnerability.get("vulnerable_version_range"))
                ghsa = advisory.get("ghsa_id", "?")
                if verdict is None:
                    warnings.append(f"{component['name']}: {ghsa} has a version range this script can't read "
                                    f"({vulnerability.get('vulnerable_version_range')!r}) — check it by hand")
                elif verdict:
                    hits.append(f"{ghsa} ({advisory.get('severity', '?')}): {advisory.get('summary', '').strip()}")
        if hits:
            affected_any = True
            for hit in hits:
                print(f"FAIL {component['name']} {component['version']} is affected by {hit}")
            rows.append((component["name"], "; ".join(hits)))
        else:
            print(f"ok   {component['name']} {component['version']}: no known advisory")
            rows.append((component["name"], "none"))
    return rows, affected_any


# --------------------------------------------------------------------------- main

def write_summary(sections):
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if not path:
        return
    with open(path, "a", encoding="utf-8") as handle:
        handle.write("## Vendored dependencies\n\n")
        for title, header, rows in sections:
            handle.write(f"### {title}\n\n| {' | '.join(header)} |\n|{'---|' * len(header)}\n")
            for row in rows:
                handle.write("| " + " | ".join(str(cell).replace("|", "\\|") for cell in row) + " |\n")
            handle.write("\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--integrity", action="store_true", help="compare the vendored files with the manifest")
    parser.add_argument("--write", action="store_true", help="store the current hashes in the manifest")
    parser.add_argument("--updates", action="store_true", help="list newer upstream releases")
    parser.add_argument("--advisories", action="store_true", help="fail if a GitHub advisory affects a pinned version")
    args = parser.parse_args()
    if not (args.integrity or args.write or args.updates or args.advisories):
        args.integrity = True

    manifest = load_manifest()
    warnings, sections, failed = [], [], False
    if args.integrity or args.write:
        rows, bad = check_integrity(manifest, write=args.write)
        failed |= bad
        sections.append(("Integrity", ("Component", "Files"), rows))
    if args.updates:
        sections.append(("Updates", ("Component", "Pinned", "Latest upstream"), check_updates(manifest, warnings)))
    if args.advisories:
        rows, affected = check_advisories(manifest, warnings)
        failed |= affected
        sections.append(("Advisories", ("Component", "Affecting the pinned version"), rows))
    for warning in warnings:
        print(f"warning: {warning}", file=sys.stderr)
    if warnings:
        sections.append(("Warnings", ("Warning",), [(warning,) for warning in warnings]))
    write_summary(sections)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
