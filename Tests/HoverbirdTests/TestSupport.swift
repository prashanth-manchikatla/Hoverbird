//
//  TestSupport.swift
//  HoverbirdTests
//
//  A tiny test harness (no XCTest: it isn't available without Xcode). Each file declares a
//  `TestSuite` of `test("name") { … }` cases; main.swift lists the suites and runs them.
//
//  Assertions record a failure and carry on, so one run shows every broken expectation:
//    expect(condition, "message")      expectEqual(actual, expected)
//    expectNil(value)                  expectNotNil(value) → the unwrapped value
//    fail("message")
//  Throwing from a test also fails it. Test bodies are async and run on the main actor, so
//  they can call @MainActor app code directly.
//
//  A bug that's known but not fixed yet: `test("…", knownIssue: "why") { … }`. Its failures
//  print as KNOWN and don't fail the run; once the bug is fixed the test passes, which FAILS the
//  run ("known issue no longer reproduces") so the marker gets removed.
//

import Foundation

typealias TestBody = @MainActor () async throws -> Void

struct TestCase {
    let name: String
    /// Why this test is expected to fail for now (a known, unfixed bug), or nil.
    var knownIssue: String?
    let body: TestBody
}

struct TestSuite {
    let name: String
    let cases: [TestCase]

    init(_ name: String, _ cases: [TestCase]) {
        self.name = name
        self.cases = cases
    }
}

func test(_ name: String, knownIssue: String? = nil, _ body: @escaping TestBody) -> TestCase {
    TestCase(name: name, knownIssue: knownIssue, body: body)
}

// MARK: - Assertions

struct TestFailure {
    let message: String
    let file: String
    let line: UInt
}

/// Failures (and the number of checks) of the test that's running.
final class TestLog: @unchecked Sendable {
    static let shared = TestLog()
    private let lock = NSLock()
    private var failures: [TestFailure] = []
    private(set) var checks = 0

    func check() { lock.lock(); checks += 1; lock.unlock() }

    func record(_ failure: TestFailure) {
        lock.lock(); failures.append(failure); lock.unlock()
    }

    func takeFailures() -> [TestFailure] {
        lock.lock(); defer { failures = []; lock.unlock() }
        return failures
    }
}

func fail(_ message: String = "failed", file: StaticString = #fileID, line: UInt = #line) {
    TestLog.shared.record(TestFailure(message: message, file: "\(file)", line: line))
}

@discardableResult
func expect(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
            file: StaticString = #fileID, line: UInt = #line) rethrows -> Bool {
    TestLog.shared.check()
    let ok = try condition()
    if !ok {
        let detail = message()
        fail(detail.isEmpty ? "expectation failed" : detail, file: file, line: line)
    }
    return ok
}

@discardableResult
func expectEqual<T: Equatable>(_ actual: @autoclosure () throws -> T, _ expected: @autoclosure () throws -> T,
                               _ message: @autoclosure () -> String = "",
                               file: StaticString = #fileID, line: UInt = #line) rethrows -> Bool {
    TestLog.shared.check()
    let a = try actual(), e = try expected()
    guard a != e else { return true }
    let detail = message()
    fail("expected \(describe(e)), got \(describe(a))" + (detail.isEmpty ? "" : " — \(detail)"), file: file, line: line)
    return false
}

/// Floating-point comparison with a tolerance.
@discardableResult
func expectClose(_ actual: Double, _ expected: Double, accuracy: Double = 1e-9, _ message: @autoclosure () -> String = "",
                 file: StaticString = #fileID, line: UInt = #line) -> Bool {
    TestLog.shared.check()
    guard abs(actual - expected) > accuracy else { return true }
    let detail = message()
    fail("expected \(expected) ± \(accuracy), got \(actual)" + (detail.isEmpty ? "" : " — \(detail)"), file: file, line: line)
    return false
}

@discardableResult
func expectNil<T>(_ value: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
                  file: StaticString = #fileID, line: UInt = #line) rethrows -> Bool {
    TestLog.shared.check()
    guard let v = try value() else { return true }
    let detail = message()
    fail("expected nil, got \(describe(v))" + (detail.isEmpty ? "" : " — \(detail)"), file: file, line: line)
    return false
}

@discardableResult
func expectNotNil<T>(_ value: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
                     file: StaticString = #fileID, line: UInt = #line) rethrows -> T? {
    TestLog.shared.check()
    let v = try value()
    if v == nil {
        let detail = message()
        fail("expected a value, got nil" + (detail.isEmpty ? "" : " — \(detail)"), file: file, line: line)
    }
    return v
}

/// Expects `body` to throw.
func expectThrows(_ message: @autoclosure () -> String = "", file: StaticString = #fileID, line: UInt = #line,
                  _ body: () throws -> Void) {
    TestLog.shared.check()
    do {
        try body()
        let detail = message()
        fail("expected an error to be thrown" + (detail.isEmpty ? "" : " — \(detail)"), file: file, line: line)
    } catch {}
}

private func describe<T>(_ value: T) -> String {
    if let optional = value as? OptionalProtocol { return optional.describedValue }
    return String(reflecting: value)
}

private protocol OptionalProtocol { var describedValue: String { get } }
extension Optional: OptionalProtocol {
    var describedValue: String {
        switch self {
        case .some(let wrapped): return String(reflecting: wrapped)
        case .none: return "nil"
        }
    }
}

// MARK: - Fixtures

/// A fresh folder under the (sandboxed) temporary directory; removed by `cleanUp()`.
struct TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("hoverbird-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String, contents: String) throws -> URL {
        let file = url.appendingPathComponent(name)
        try Data(contents.utf8).write(to: file)
        return file
    }

    func cleanUp() { try? FileManager.default.removeItem(at: url) }
}

// MARK: - Runner

enum TestRunner {
    /// Runs the suites; returns the process exit code (0 = all passed).
    /// Arguments: `--filter <text>` (case-insensitive match on "Suite · name"), `--list`.
    @MainActor
    static func run(_ suites: [TestSuite], arguments: [String]) async -> Int32 {
        var filter: String?
        var listOnly = false
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--filter":
                guard index + 1 < arguments.count else { print("--filter needs a value"); return 2 }
                filter = arguments[index + 1]
                index += 2
            case "--list":
                listOnly = true
                index += 1
            default:
                print("Unknown option: \(arguments[index])  (use --filter <text> or --list)")
                return 2
            }
        }

        var passed = 0, failed = 0, known = 0, filtered = 0
        let started = Date()
        for suite in suites {
            for testCase in suite.cases {
                let name = "\(suite.name) · \(testCase.name)"
                if let filter, !name.localizedCaseInsensitiveContains(filter) { filtered += 1; continue }
                if listOnly { print(testCase.knownIssue == nil ? name : "\(name)  [known issue]"); continue }
                _ = TestLog.shared.takeFailures()
                let t0 = Date()
                do {
                    try await testCase.body()
                } catch {
                    TestLog.shared.record(TestFailure(message: "threw \(error)", file: "test body", line: 0))
                }
                let failures = TestLog.shared.takeFailures()
                let ms = Int((Date().timeIntervalSince(t0) * 1000).rounded())
                switch (failures.isEmpty, testCase.knownIssue) {
                case (true, nil):
                    passed += 1
                    print("PASS  \(name)  (\(ms) ms)")
                case (false, let reason?):
                    known += 1
                    print("KNOWN \(name) — \(reason)")
                    for failure in failures {
                        print("        \(failure.file):\(failure.line): \(failure.message)")
                    }
                case (true, let reason?):
                    failed += 1
                    print("FAIL  \(name)  (\(ms) ms)")
                    print("        known issue no longer reproduces (\(reason)) — remove `knownIssue:` from this test")
                case (false, nil):
                    failed += 1
                    print("FAIL  \(name)  (\(ms) ms)")
                    for failure in failures {
                        print("        \(failure.file):\(failure.line): \(failure.message)")
                    }
                }
            }
        }
        if listOnly { return 0 }
        let total = passed + failed + known
        if total == 0 {
            print("No tests match \(filter.map { "\"\($0)\"" } ?? "")")
            return 1
        }
        let seconds = String(format: "%.2f", Date().timeIntervalSince(started))
        let knownNote = known > 0 ? ", \(known) known issue\(known == 1 ? "" : "s")" : ""
        let skipped = filtered > 0 ? ", \(filtered) filtered out" : ""
        print("\(failed == 0 ? "OK" : "FAILED"): \(passed) passed, \(failed) failed\(knownNote)\(skipped) — \(TestLog.shared.checks) checks in \(seconds) s")
        return failed == 0 ? 0 : 1
    }
}
