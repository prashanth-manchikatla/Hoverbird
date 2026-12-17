//
//  UpdateCheckerTests.swift
//  HoverbirdTests
//
//  Settings › About › Updates: version order and which GitHub release is offered.
//

import Foundation
import Security
@testable import Hoverbird

let updateCheckerTests = TestSuite("Update check", [
    test("What's New lists every release since yours, newest first; one release as it is") {
        func entry(_ tag: String, _ body: String, draft: Bool = false) -> [String: Any] {
            ["tag_name": tag, "html_url": "https://github.com/x/y/releases/tag/\(tag)", "draft": draft, "body": body]
        }
        let releases = [entry("v1.1.0", "### Added\n- Meeting alerts\n"), entry("v1.1.1", "### Security\n- Join links\n"),
                        entry("v1.0.3", "### Fixed\n- Older\n"), entry("v1.2.0-beta.1", "beta"), entry("v1.1.2", "draft", draft: true)]
        let notes = UpdateChecker.notesSince(in: releases, newerThan: ReleaseVersion("1.0.3")!)
        expectEqual(notes, "## Hoverbird 1.1.1\n\n### Security\n- Join links\n\n## Hoverbird 1.1.0\n\n### Added\n- Meeting alerts")
        expectEqual(UpdateChecker.notesSince(in: releases, newerThan: ReleaseVersion("1.1.0")!), "### Security\n- Join links\n",
                    "one newer release: its notes untouched")
        expectEqual(UpdateChecker.notesSince(in: releases, newerThan: ReleaseVersion("1.1.1")!), "", "nothing newer (no beta, no draft)")
        expect(UpdateChecker.notesSince(in: releases, newerThan: ReleaseVersion("1.1.1-beta.1")!).contains("beta"),
               "a beta is told about newer betas")
    },
    test("versions sort like semantic versioning") {
        let order = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11",
                     "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0"]
        let versions = order.compactMap(ReleaseVersion.init)
        expectEqual(versions.count, order.count)
        for (a, b) in zip(versions, versions.dropFirst()) { expect(a < b, "\(a) < \(b)") }
        expectEqual(ReleaseVersion("v1.2.3")?.description, "1.2.3")
        expectEqual(ReleaseVersion("1.0.0-beta.2+build.7")?.description, "1.0.0-beta.2", "build metadata is ignored")
    },
    test("text that isn't a version is rejected") {
        for bad in ["", "v", "1.2", "1.2.3.4", "1.x.3", "1.2.3-", "1.2.3-beta..1", "-1.2.3"] {
            expectNil(ReleaseVersion(bad), bad)
        }
    },
    test("a final release is offered only final releases; a beta also newer betas") {
        let releases: [[String: Any]] = [
            ["tag_name": "v1.0.0-beta.1", "html_url": "https://github.com/x/y/releases/tag/v1.0.0-beta.1", "draft": false],
            ["tag_name": "v1.0.0-beta.3", "html_url": "https://github.com/x/y/releases/tag/v1.0.0-beta.3", "draft": false],
            ["tag_name": "v1.1.0", "html_url": "https://github.com/x/y/releases/tag/v1.1.0", "draft": true],
            ["tag_name": "v1.0.0", "html_url": "https://github.com/x/y/releases/tag/v1.0.0", "draft": false],
            ["tag_name": "v9.9.9", "html_url": "https://evil.example/x", "draft": false],
        ]
        expectEqual(UpdateChecker.newest(in: releases, newerThan: ReleaseVersion("1.0.0-beta.2")!)?.version, "1.0.0")
        expectEqual(UpdateChecker.newest(in: releases, newerThan: ReleaseVersion("0.9.0")!)?.version, "1.0.0")
        expectNil(UpdateChecker.newest(in: releases, newerThan: ReleaseVersion("1.0.0")!),
                  "drafts and links outside github.com never count")
        let betas = releases.filter { ($0["tag_name"] as? String)?.contains("beta") == true }
        expectEqual(UpdateChecker.newest(in: betas, newerThan: ReleaseVersion("1.0.0-beta.1")!)?.version, "1.0.0-beta.3")
        expectNil(UpdateChecker.newest(in: betas, newerThan: ReleaseVersion("1.0.0")!), "a final release isn't offered betas")
    },
])

/// The in-app updater: which release a build made from source is offered, and the decisions the
/// update window's steps make before anything runs.
let selfUpdateTests = TestSuite("Self-update", [
    test("only plain version tags reach git") {
        for good in ["v1.2.3", "v1.0.0-beta.2", "v10.20.30-rc.1", "v1.0.0-pre-release.3"] {
            expect(UpdateChecker.isSafeTag(good), good)
        }
        for bad in ["1.2.3", "v1.2", "-v1.2.3", "v1.2.3 ", "v1.2.3;rm", "v1.2.3/../x", "v1.2.3..4", "v1.2.3+build",
                    "--upload-pack=x", "v1.2.3\nx", "refs/tags/v1.2.3", ""] {
            expect(!UpdateChecker.isSafeTag(bad), bad)
        }
    },
    test("a build made from source is offered the newest release, pre-releases too, never drafts") {
        let releases: [[String: Any]] = [
            ["tag_name": "v1.0.0-beta.1", "html_url": "https://github.com/x/y/releases/tag/v1.0.0-beta.1", "draft": false,
             "body": "### Added\n- One"],
            ["tag_name": "v1.0.0-beta.2", "html_url": "https://github.com/x/y/releases/tag/v1.0.0-beta.2", "draft": false,
             "body": "### Added\n- Two"],
            ["tag_name": "v2.0.0", "html_url": "https://github.com/x/y/releases/tag/v2.0.0", "draft": true],
            ["tag_name": "v9.0.0;x", "html_url": "https://github.com/x/y/releases/tag/v9", "draft": false],
        ]
        let newest = UpdateChecker.newest(in: releases)
        expectEqual(newest?.version, "1.0.0-beta.2")
        expectEqual(newest?.tag, "v1.0.0-beta.2")
        expectEqual(newest?.notes, "### Added\n- Two")
        expectNil(UpdateChecker.newest(in: []))
    },
    test("GitHub's compare tells a source build whether people who install Hoverbird have what it has") {
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "ahead"), .behind, "the release has new commits: offer it")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "identical"), .upToDate, "exactly the release")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "behind"), .unreleased, "main is past the release: users don't have that yet")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "identical", dirty: true), .unreleased, "uncommitted changes")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "ahead", dirty: true), .custom, "updating would replace uncommitted changes")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: "diverged"), .custom, "changes of your own")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: nil, notFound: true), .notOnGitHub, "a commit GitHub doesn't know")
        expectEqual(UpdateChecker.sourceStatus(compareStatus: nil), .custom, "an answer without a status")
        expect(UpdateChecker.parityText(.upToDate, release: "1.0.0").contains("the same as Hoverbird 1.0.0"))
        expect(UpdateChecker.parityText(.unreleased, release: "1.0.0").contains("aren't released yet"))
        expect(UpdateChecker.parityText(.notOnGitHub, release: "1.0.0").contains("aren't on GitHub"))
    },
    test("Settings › About names the real release; a build of your own says so") {
        expectEqual(UpdateChecker.releaseName(release: ReleaseVersion("1.2.0"), shortVersion: "1.2.0"), "Hoverbird 1.2.0")
        expectEqual(UpdateChecker.releaseName(release: ReleaseVersion("1.3.0-beta.1"), shortVersion: "1.3.0"), "Hoverbird 1.3.0-beta.1")
        expectEqual(UpdateChecker.releaseName(release: nil, shortVersion: "1.2.0"), "Hoverbird 1.2.0 (your build)")
        expectEqual(UpdateChecker.releaseName(release: nil, shortVersion: nil), "Hoverbird (your build)")
    },
    test("only full lowercase commit hashes count") {
        expectEqual(UpdateChecker.validCommit("7f538cc0a1b2c3d4e5f60718293a4b5c6d7e8f90"), "7f538cc0a1b2c3d4e5f60718293a4b5c6d7e8f90")
        expectNil(UpdateChecker.validCommit("7f538cc"))
        expectNil(UpdateChecker.validCommit("__COMMIT__"))
        expectNil(UpdateChecker.validCommit(""))
        expectNil(UpdateChecker.validCommit("7F538CC0A1B2C3D4E5F60718293A4B5C6D7E8F90"))
        expectNil(UpdateChecker.validCommit(nil))
    },
    test("signing: the same identity when its password is found, set up once when there's none") {
        let has: (Set<String>) -> (String) -> Bool = { dirs in { dirs.contains($0) } }
        let own = "/Users/me/Library/Application Support/Hoverbird/Signing"
        expectEqual(UpdateInstaller.signingPlan(keychainExists: false, candidates: ["", "/src/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has(["/src/.signing"])),
                    .setUp(own), "no identity yet → set it up in the updater's folder")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: ["", "/src/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has(["/src/.signing"])),
                    .existing("/src/.signing"), "the folder this build recorded")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: ["/picked/.signing", "/src/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has(["/picked/.signing", "/src/.signing"])),
                    .existing("/picked/.signing"), "a folder you chose comes first")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: ["", "/gone/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has([own])),
                    .existing(own), "the identity the updater set up")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: ["", "/gone/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has([])),
                    .askForFolder, "never sign ad-hoc behind your back")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: [""], updaterDir: own,
                                                allowAdHoc: true, hasPassword: has([])),
                    .adHoc, "only when you chose Build Without It")
        expectEqual(UpdateInstaller.signingPlan(keychainExists: true, candidates: ["relative/.signing"], updaterDir: own,
                                                allowAdHoc: false, hasPassword: has(["relative/.signing"])),
                    .askForFolder, "relative paths don't count")
    },
    test("a picked folder is the .signing folder or the source folder holding it") {
        let has: (String) -> Bool = { $0 == "/src/.signing" }
        expectEqual(UpdateInstaller.signingFolder(in: "/src", hasPassword: has), "/src/.signing")
        expectEqual(UpdateInstaller.signingFolder(in: "/src/.signing", hasPassword: has), "/src/.signing")
        expectNil(UpdateInstaller.signingFolder(in: "/elsewhere", hasPassword: has))
    },
    test("developer tools: git and a Swift compiler under the active developer folder") {
        let clt = "/Library/Developer/CommandLineTools"
        let xcode = "/Applications/Xcode.app/Contents/Developer"
        let present: Set<String> = [clt + "/usr/bin/git", clt + "/usr/bin/swiftc",
                                    xcode + "/usr/bin/git", xcode + "/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"]
        let exists: (String) -> Bool = { present.contains($0) }
        expect(UpdateInstaller.hasDeveloperTools(developerDir: clt + "\n", exists: exists), "Command Line Tools")
        expect(UpdateInstaller.hasDeveloperTools(developerDir: xcode, exists: exists), "Xcode")
        expect(!UpdateInstaller.hasDeveloperTools(developerDir: "/Library/Developer/Elsewhere", exists: exists))
        expect(!UpdateInstaller.hasDeveloperTools(developerDir: "", exists: exists), "xcode-select printed nothing")
        expect(!UpdateInstaller.hasDeveloperTools(developerDir: nil, exists: exists))
    },
    test("build progress lines lose colours and long paths; other output is ignored") {
        expectEqual(UpdateInstaller.progressLine("\u{1B}[1;34m==>\u{1B}[0m Compiling module Defaults (31 files)"),
                    "Compiling module Defaults (31 files)")
        expectEqual(UpdateInstaller.progressLine("==> Using SDK: /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"),
                    "Using SDK: MacOSX26.5.sdk")
        expectEqual(UpdateInstaller.progressLine("==> Assembling /Users/me/Library/Caches/app.hoverbird.build/update/source/build/Hoverbird.app"),
                    "Assembling Hoverbird.app")
        expectNil(UpdateInstaller.progressLine("warning: something"))
        expectNil(UpdateInstaller.progressLine("==> "))
    },
    test("a finished build must be Hoverbird, the release asked for, from the signed commit") {
        let commit = String(repeating: "a", count: 40)
        let good: [String: Any] = ["CFBundleIdentifier": "app.hoverbird.mac", "HBReleaseVersion": "1.2.0", "HBSourceCommit": commit]
        expectNil(UpdateInstaller.problem(withBuiltInfo: good, version: "1.2.0", commit: commit, bundleID: "app.hoverbird.mac"))
        var other = good; other["CFBundleIdentifier"] = "com.example.other"
        expectNotNil(UpdateInstaller.problem(withBuiltInfo: other, version: "1.2.0", commit: commit, bundleID: "app.hoverbird.mac"))
        var dev = good; dev["HBReleaseVersion"] = "dev"
        expectNotNil(UpdateInstaller.problem(withBuiltInfo: dev, version: "1.2.0", commit: commit, bundleID: "app.hoverbird.mac"))
        var elsewhere = good; elsewhere["HBSourceCommit"] = String(repeating: "b", count: 40)
        expectNotNil(UpdateInstaller.problem(withBuiltInfo: elsewhere, version: "1.2.0", commit: commit, bundleID: "app.hoverbird.mac"))
        expectNotNil(UpdateInstaller.problem(withBuiltInfo: [:], version: "1.2.0", commit: commit, bundleID: "app.hoverbird.mac"))
    },
    test("a release's ready-made app: only this repository's own download links for that tag") {
        let base = "https://github.com/\(UpdateChecker.repository)/releases/download/v1.2.0/"
        func entry(_ assets: [[String: Any]]) -> [String: Any] {
            ["tag_name": "v1.2.0", "html_url": "https://github.com/x/y/releases/tag/v1.2.0", "draft": false, "assets": assets]
        }
        let good = UpdateChecker.release(from: entry([
            ["name": "Hoverbird-1.2.0.zip", "browser_download_url": base + "Hoverbird-1.2.0.zip", "size": 8_000_000],
            ["name": "Hoverbird-1.2.0.zip.sha256", "browser_download_url": base + "Hoverbird-1.2.0.zip.sha256", "size": 85],
            ["name": "Hoverbird-1.2.0.dmg", "browser_download_url": base + "Hoverbird-1.2.0.dmg", "size": 9_000_000],
        ]))?.1
        expectEqual(good?.zip?.absoluteString, base + "Hoverbird-1.2.0.zip")
        expectEqual(good?.checksum?.absoluteString, base + "Hoverbird-1.2.0.zip.sha256")
        expectEqual(good?.zipSize, 8_000_000)
        let foreign = UpdateChecker.release(from: entry([
            ["name": "Hoverbird-1.2.0.zip", "browser_download_url": "https://evil.example/Hoverbird-1.2.0.zip"],
            ["name": "Hoverbird-1.2.0.zip.sha256", "browser_download_url": base + "Hoverbird-1.2.0.zip.sha256"],
        ]))?.1
        expectNil(foreign?.zip, "a link outside this repository's releases")
        let otherTag = UpdateChecker.release(from: entry([
            ["name": "Hoverbird-1.2.0.zip", "browser_download_url": base.replacingOccurrences(of: "v1.2.0", with: "v1.1.0") + "Hoverbird-1.2.0.zip"],
            ["name": "Hoverbird-1.2.0.zip.sha256", "browser_download_url": base + "Hoverbird-1.2.0.zip.sha256"],
        ]))?.1
        expectNil(otherTag?.zip, "another release's file")
        let noChecksum = UpdateChecker.release(from: entry([
            ["name": "Hoverbird-1.2.0.zip", "browser_download_url": base + "Hoverbird-1.2.0.zip"],
        ]))?.1
        expectNil(noChecksum?.zip, "never without its checksum")
        expectNotNil(noChecksum, "the release itself still counts (a copy built from source builds it)")
    },
    test("release certificates: parsed from the file, turned into a requirement macOS accepts") {
        let file = """
        # comment line
        824CC8DC9246F484DFEE0B6D5DD0B0F6A1E643E5  Hoverbird Release Signing (2026)
          aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
        not-a-hash
        1234
        """
        let certificates = UpdateInstaller.parseCertificates(file)
        expectEqual(certificates, ["824cc8dc9246f484dfee0b6d5dd0b0f6a1e643e5", String(repeating: "a", count: 40)])
        let text = UpdateInstaller.releaseRequirement(certificates)
        expectEqual(text, "identifier \"app.hoverbird.mac\" and (certificate root = H\"824cc8dc9246f484dfee0b6d5dd0b0f6a1e643e5\" or certificate root = H\"\(String(repeating: "a", count: 40))\")")
        var requirement: SecRequirement?
        expectEqual(SecRequirementCreateWithString((text ?? "") as CFString, [], &requirement), errSecSuccess, "macOS parses it")
        expectNil(UpdateInstaller.releaseRequirement([]), "no certificates, no download updates")
    },
    test("the signature check really asks codesign for the requirement (not a syntax error)") {
        let requirement = UpdateInstaller.releaseRequirement(["824cc8dc9246f484dfee0b6d5dd0b0f6a1e643e5"]) ?? ""
        // An Apple tool is validly signed but isn't Hoverbird: codesign must answer 3 ("doesn't satisfy").
        // 1 would mean it couldn't read the requirement — every update would be refused.
        let result = try await UpdateInstaller.run("/usr/bin/codesign", UpdateInstaller.signatureCheck(requirement, app: "/usr/bin/true"), log: nil)
        expectEqual(result.status, 3, result.output)
    },
    test("a downloaded update: the checksum file and the app's Info.plist") {
        let hash = String(repeating: "ab", count: 32)
        expectEqual(UpdateInstaller.checksum(in: "\(hash)  Hoverbird-1.2.0.zip\n"), hash)
        expectEqual(UpdateInstaller.checksum(in: hash.uppercased()), hash)
        expectNil(UpdateInstaller.checksum(in: "nope  Hoverbird-1.2.0.zip"))
        expectNil(UpdateInstaller.checksum(in: ""))
        let good: [String: Any] = ["CFBundleIdentifier": "app.hoverbird.mac", "HBReleaseVersion": "1.2.0"]
        expectNil(UpdateInstaller.problem(withDownloadedInfo: good, version: "1.2.0", bundleID: "app.hoverbird.mac"))
        expectNotNil(UpdateInstaller.problem(withDownloadedInfo: good, version: "1.3.0", bundleID: "app.hoverbird.mac"))
        expectNotNil(UpdateInstaller.problem(withDownloadedInfo: ["CFBundleIdentifier": "com.example", "HBReleaseVersion": "1.2.0"],
                                             version: "1.2.0", bundleID: "app.hoverbird.mac"))
    },
    test("update steps: a copy from a release downloads; one built from source builds") {
        expectEqual(UpdateInstaller.Step.steps(for: .download, settingUpSigning: false), [.download, .verify, .install])
        expectEqual(UpdateInstaller.Step.steps(for: .build, settingUpSigning: false), [.tools, .download, .verify, .build, .install])
        expectEqual(UpdateInstaller.Step.steps(for: .build, settingUpSigning: true), [.tools, .download, .verify, .signing, .build, .install])
        expectEqual(UpdateInstaller.Step.download.title(for: .download), "Download the new version")
        expectEqual(UpdateInstaller.Step.download.title(for: .build), "Download the source")
        expectEqual(UpdateInstaller.method, .build, "the test build is signed locally or ad hoc, never with the release key")
    },
    test("reminders: a new version is offered; after Later or no answer, again once it's due; never a skipped one") {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        expect(UpdateChecker.shouldOffer("1.2.0", announced: "1.1.0", skipped: "", remindAfter: now.addingTimeInterval(9_999), now: now),
               "a version you haven't been offered")
        expect(!UpdateChecker.shouldOffer("1.2.0", announced: "1.2.0", skipped: "", remindAfter: now.addingTimeInterval(60), now: now),
               "offered, not due yet")
        expect(UpdateChecker.shouldOffer("1.2.0", announced: "1.2.0", skipped: "", remindAfter: now.addingTimeInterval(-60), now: now),
               "due again")
        expect(!UpdateChecker.shouldOffer("1.2.0", announced: "1.1.0", skipped: "1.2.0", remindAfter: .distantPast, now: now),
               "Skip This Version")
        expect(UpdateChecker.remindAfterLater > 2.5 * 24 * 3600 && UpdateChecker.remindAfterLater <= 3 * 24 * 3600,
               "Later: about three days (a bit less, so the daily check that falls on day three counts)")
        expect(UpdateChecker.remindAfterUnanswered < 23 * 3600, "unanswered: the next daily check (23 h apart)")
        expect(UpdateChecker.offerShownFor >= 30, "the island offer stays long enough to read: \(UpdateChecker.offerShownFor) s")
    },
    test("checks: a day after one that worked; a failed one again in 10, 20, 40, 80 minutes, then every two hours") {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let hour: TimeInterval = 3600
        expect(!UpdateChecker.isDue(now: now, lastSuccess: now.addingTimeInterval(-22 * hour), lastFailure: .distantPast, failures: 0),
               "checked 22 hours ago")
        expect(UpdateChecker.isDue(now: now, lastSuccess: now.addingTimeInterval(-24 * hour), lastFailure: .distantPast, failures: 0),
               "a day ago (a Mac that slept through it: the next hourly look, or a minute after waking)")
        expect(UpdateChecker.isDue(now: now, lastSuccess: .distantPast, lastFailure: .distantPast, failures: 0), "never checked")
        expectEqual(UpdateChecker.retryDelay(failures: 0), 0)
        expectEqual(UpdateChecker.retryDelay(failures: 1), 10 * 60)
        expectEqual(UpdateChecker.retryDelay(failures: 2), 20 * 60)
        expectEqual(UpdateChecker.retryDelay(failures: 4), 80 * 60)
        expectEqual(UpdateChecker.retryDelay(failures: 5), 2 * hour, "at most two hours")
        expectEqual(UpdateChecker.retryDelay(failures: 500), 2 * hour, "offline for weeks")
        let failedAt = now.addingTimeInterval(-9 * 60)
        expect(!UpdateChecker.isDue(now: now, lastSuccess: .distantPast, lastFailure: failedAt, failures: 1), "failed 9 minutes ago")
        expect(UpdateChecker.isDue(now: now.addingTimeInterval(60), lastSuccess: .distantPast, lastFailure: failedAt, failures: 1),
               "10 minutes after it failed")
        expect(UpdateChecker.isDue(now: now.addingTimeInterval(60), lastSuccess: now.addingTimeInterval(-hour), lastFailure: failedAt,
                                   failures: 1),
               "a Check Now that failed is tried again too, though the last check that worked was recent")
    },
    test("release notes: headings, bullets with wrapped lines, paragraphs") {
        let notes = """
        The first public beta.
        Second line.

        ### Added

        - **The island:** black glass with adjustable tint,
          optional Liquid Glass.
        - Focus sessions.
        <!-- hidden -->
        ## Fixed
        * A crash
        """
        expectEqual(ReleaseNotesView.blocks(notes), [
            .paragraph("The first public beta. Second line."),
            .heading("Added"),
            .bullet("**The island:** black glass with adjustable tint, optional Liquid Glass."),
            .bullet("Focus sessions."),
            .heading("Fixed"),
            .bullet("A crash"),
        ])
        expectEqual(ReleaseNotesView.blocks(""), [])
    },
])
