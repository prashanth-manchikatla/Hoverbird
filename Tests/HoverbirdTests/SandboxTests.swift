//
//  SandboxTests.swift
//  HoverbirdTests
//
//  The tests run with a throwaway home folder (see Scripts/test.sh), so app code that looks in
//  ~/Library or ~/.claude finds an empty folder instead of your data. This checks that it holds.
//

import Foundation
@testable import Hoverbird

let sandboxTests = TestSuite("Sandbox", [
    test("home is the throwaway folder test.sh made") {
        func standard(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
        let home = standard(ProcessInfo.processInfo.environment["HOME"] ?? "")
        expect(home.contains("hoverbird-tests."), "HOME is \(home)")
        expectEqual(standard(NSHomeDirectory()), home)
        expectEqual(standard(FileManager.default.homeDirectoryForCurrentUser.path), home)
        expectEqual(standard(AIFiles.home.path), home, "AI Usage looks for logs under this home")
    },
    test("the throwaway home starts empty") {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let claude = home.appendingPathComponent(".claude").path
        expect(!FileManager.default.fileExists(atPath: claude), "no ~/.claude in the sandbox")
    },
])
