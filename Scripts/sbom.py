#!/usr/bin/env python3
"""Write an SPDX 2.3 (JSON) software bill of materials for a Hoverbird release.

  python3 Scripts/sbom.py --version 1.2.3 --out Hoverbird-1.2.3.spdx.json [--artifact Hoverbird-1.2.3.zip]

It lists Hoverbird and every third-party component from Vendor/manifest.json (name, version,
exact upstream commit, license, package URLs), plus the prebuilt mediaremote-adapter files with
their checksums. --artifact adds the release archive's checksums to the Hoverbird package.

The output is deterministic: "created" is SOURCE_DATE_EPOCH when set, otherwise the time of the
HEAD commit, and the document namespace is derived from the version and the commit.
Python 3.9+, standard library only.
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "Vendor", "manifest.json")
REPOSITORY = "prashanth-manchikatla/Hoverbird"
# The project's notices (LICENSE, NOTICE, README, Settings › About) name GPL v3.0 without
# "or any later version", so the license is GPL-3.0-only (GPLv3 §14).
HOVERBIRD_LICENSE = "GPL-3.0-only"
SPDX_ID = re.compile(r"^SPDXRef-[A-Za-z0-9.\-]+$")


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], check=True, capture_output=True, text=True).stdout.strip()


def created_timestamp():
    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    seconds = int(epoch) if epoch else int(git("log", "-1", "--format=%ct"))
    return datetime.datetime.fromtimestamp(seconds, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def digests(path):
    sha1, sha256 = hashlib.sha1(), hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 16), b""):
            sha1.update(chunk)
            sha256.update(chunk)
    return [{"algorithm": "SHA1", "checksumValue": sha1.hexdigest()},
            {"algorithm": "SHA256", "checksumValue": sha256.hexdigest()}]


def spdx_id(text):
    return "SPDXRef-" + re.sub(r"[^A-Za-z0-9.\-]", "-", text)


def hoverbird_copyright():
    """The copyright lines at the top of NOTICE (Hoverbird's own, then boring.notch's)."""
    path = os.path.join(ROOT, "NOTICE")
    if not os.path.isfile(path):
        return "NOASSERTION"
    with open(path, encoding="utf-8", errors="replace") as handle:
        lines = [line.strip() for line in handle if re.match(r"^\s*Copyright \([Cc]\) ", line)]
    return "\n".join(lines) if lines else "NOASSERTION"


def owner_repo(url):
    match = re.match(r"^https://github\.com/([^/]+)/([^/#?]+?)(?:\.git)?/?$", url or "")
    return (match.group(1), match.group(2)) if match else (None, None)


def build(version, commit, artifact):
    with open(MANIFEST, encoding="utf-8") as handle:
        manifest = json.load(handle)
    root_id = "SPDXRef-Package-Hoverbird"
    root = {
        "name": "Hoverbird",
        "SPDXID": root_id,
        "versionInfo": version,
        "supplier": "Person: prashanth-manchikatla",
        "downloadLocation": f"git+https://github.com/{REPOSITORY}@v{version}",
        "homepage": f"https://github.com/{REPOSITORY}",
        "filesAnalyzed": False,
        "licenseConcluded": HOVERBIRD_LICENSE,
        "licenseDeclared": HOVERBIRD_LICENSE,
        "copyrightText": hoverbird_copyright(),
        "primaryPackagePurpose": "APPLICATION",
        "externalRefs": [{
            "referenceCategory": "PACKAGE-MANAGER",
            "referenceType": "purl",
            "referenceLocator": f"pkg:github/{REPOSITORY}@v{version}",
        }],
        "comment": f"Built from commit {commit}.",
    }
    if artifact:
        root["packageFileName"] = os.path.basename(artifact)
        root["checksums"] = digests(artifact)
    packages, files = [root], []
    relationships = [{"spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": root_id}]

    for component in manifest["components"]:
        owner, repo = owner_repo(component["upstream"])
        package_id = spdx_id("Package-" + component["name"])
        refs = []
        if component.get("kind") == "source" and owner:
            refs.append({"referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl",
                         "referenceLocator": f"pkg:swift/github.com/{owner}/{repo}@{component['version']}"})
        if owner:
            refs.append({"referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl",
                         "referenceLocator": f"pkg:github/{owner}/{repo}@{component['tag']}"})
        package = {
            "name": component["name"],
            "SPDXID": package_id,
            "versionInfo": component["version"],
            "supplier": f"Organization: {owner}" if owner else "NOASSERTION",
            "downloadLocation": f"git+{component['upstream']}@{component['commit']}",
            "homepage": component["upstream"],
            "filesAnalyzed": False,
            "licenseConcluded": component["license"],
            "licenseDeclared": component["license"],
            "copyrightText": component.get("copyright") or "NOASSERTION",
            "externalRefs": refs,
            "comment": (f"Vendored at {component['path']} ({component.get('kind', 'source')}). "
                        f"Local changes: {component.get('modified', 'none')}. "
                        f"tree_sha256 (Scripts/check-vendor.py): {component.get('tree_sha256', '')}."),
        }
        packages.append(package)
        relationships.append({"spdxElementId": root_id, "relationshipType": "CONTAINS", "relatedSpdxElement": package_id})
        for relative in sorted(component.get("files", {})):
            path = os.path.join(ROOT, component["path"], relative)
            file_id = spdx_id(f"File-{component['name']}-{relative}")
            files.append({
                "fileName": f"./{component['path']}/{relative}",
                "SPDXID": file_id,
                "checksums": digests(path),
                "licenseConcluded": component["license"],
                "copyrightText": package["copyrightText"],
            })
            relationships.append({"spdxElementId": package_id, "relationshipType": "CONTAINS", "relatedSpdxElement": file_id})

    return {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": f"Hoverbird-{version}",
        "documentNamespace": f"https://github.com/{REPOSITORY}/spdx/Hoverbird-{version}-{commit}",
        "creationInfo": {
            "created": created_timestamp(),
            "creators": ["Tool: Hoverbird-Scripts-sbom.py", "Person: prashanth-manchikatla"],
        },
        "packages": packages,
        "files": files,
        "relationships": relationships,
    }


def validate(document):
    """The SPDX 2.3 fields this document must have; raises ValueError naming the first problem."""
    def need(condition, message):
        if not condition:
            raise ValueError(message)

    need(document.get("spdxVersion") == "SPDX-2.3", "spdxVersion must be SPDX-2.3")
    need(document.get("dataLicense") == "CC0-1.0", "dataLicense must be CC0-1.0")
    need(document.get("SPDXID") == "SPDXRef-DOCUMENT", "the document SPDXID must be SPDXRef-DOCUMENT")
    need(bool(document.get("name")), "the document needs a name")
    need(re.match(r"^https?://[^\s#]+$", document.get("documentNamespace", "")) is not None,
         "documentNamespace must be an absolute URI without '#'")
    info = document.get("creationInfo", {})
    need(re.match(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$", info.get("created", "")) is not None,
         "creationInfo.created must be YYYY-MM-DDThh:mm:ssZ")
    need(all(re.match(r"^(Tool|Organization|Person): \S", c) for c in info.get("creators", [])) and info.get("creators"),
         "creationInfo.creators must name a Tool, Organization or Person")
    ids = {"SPDXRef-DOCUMENT"}
    for package in document.get("packages", []):
        for key in ("name", "SPDXID", "downloadLocation"):
            need(bool(package.get(key)), f"package {package.get('name')!r} lacks {key}")
        need(SPDX_ID.match(package["SPDXID"]) is not None, f"bad SPDXID {package['SPDXID']}")
        need(package["SPDXID"] not in ids, f"duplicate SPDXID {package['SPDXID']}")
        need(package.get("filesAnalyzed") is False or "packageVerificationCode" in package,
             f"{package['name']}: filesAnalyzed needs a packageVerificationCode")
        location = package["downloadLocation"]
        need(location in ("NONE", "NOASSERTION") or re.match(r"^git\+https://[^\s@]+(@\S+)?$", location) is not None,
             f"{package['name']}: bad downloadLocation {location}")
        for ref in package.get("externalRefs", []):
            need(ref.get("referenceType") != "purl" or ref.get("referenceLocator", "").startswith("pkg:"),
                 f"{package['name']}: bad purl {ref}")
        for checksum in package.get("checksums", []):
            need(checksum.get("algorithm") in ("SHA1", "SHA256") and re.match(r"^[0-9a-f]+$", checksum.get("checksumValue", "")),
                 f"{package['name']}: bad checksum {checksum}")
        ids.add(package["SPDXID"])
    for item in document.get("files", []):
        need(item.get("fileName", "").startswith("./"), f"file name must start with ./: {item.get('fileName')}")
        need(SPDX_ID.match(item.get("SPDXID", "")) is not None and item["SPDXID"] not in ids, f"bad file SPDXID {item.get('SPDXID')}")
        need(any(c.get("algorithm") == "SHA1" for c in item.get("checksums", [])), f"{item['fileName']} needs a SHA1 checksum")
        ids.add(item["SPDXID"])
    describes = [r for r in document.get("relationships", []) if r.get("relationshipType") == "DESCRIBES"]
    need(len(describes) >= 1, "the document must DESCRIBE a package")
    for relation in document.get("relationships", []):
        for key in ("spdxElementId", "relatedSpdxElement"):
            need(relation.get(key) in ids, f"relationship points at an unknown element: {relation}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--version", required=True, help="release version without the leading v, e.g. 1.2.3-beta.2")
    parser.add_argument("--out", required=True, help="output file, or - for stdout")
    parser.add_argument("--artifact", help="the release archive, to record its checksums")
    parser.add_argument("--commit", help="commit the release is built from (default: $GITHUB_SHA, else HEAD)")
    args = parser.parse_args()
    if not re.match(r"^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.\-]+)?$", args.version):
        parser.error(f"--version {args.version!r} isn't a version like 1.2.3 or 1.2.3-beta.2")
    commit = args.commit or os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD")
    document = build(args.version, commit, args.artifact)
    validate(document)
    text = json.dumps(document, indent=2, ensure_ascii=False) + "\n"
    if args.out == "-":
        sys.stdout.write(text)
    else:
        with open(args.out, "w", encoding="utf-8") as handle:
            handle.write(text)
        print(f"Wrote {args.out}: {len(document['packages'])} packages, {len(document['files'])} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
