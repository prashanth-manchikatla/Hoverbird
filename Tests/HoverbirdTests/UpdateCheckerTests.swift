//
//  UpdateCheckerTests.swift
//  HoverbirdTests
//
//  Settings › About › Updates: version order and which GitHub release is offered.
//

import Foundation
@testable import Hoverbird

let updateCheckerTests = TestSuite("Update check", [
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
