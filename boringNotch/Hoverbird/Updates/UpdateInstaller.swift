//
//  UpdateInstaller.swift
//  Hoverbird
//
//  "Update Now": installs the new release and restarts into it — one of two ways, decided by how this
//  copy is signed (`method`):
//
//  A copy from a release (the disk image, Scripts/install.sh or an earlier update — signed with
//  Hoverbird's release key) DOWNLOADS the next release ready-made:
//   1. Hoverbird-<version>.zip and its .sha256 from the release on github.com (links checked to be
//      exactly this repository's release files for that tag).
//   2. The zip must match the checksum; the app inside must be Hoverbird, the version asked for, and
//      signed with a certificate from the release_certificates file inside THIS copy — the same key
//      macOS ties Hoverbird's permissions to, so they carry over.
//   3. Then step 6 below. No developer tools, no build: under a minute.
//
//  A copy you built yourself BUILDS the release from source, so it stays signed with your identity:
//   1. Apple's Command Line Tools must be there (else: offer `xcode-select --install`).
//   2. The release's source is fetched with git from github.com into Hoverbird's own folder
//      (~/Library/Caches/app.hoverbird.build/update/source) — never into a folder of yours.
//   3. Its tag must be signed by a key in the allowed_signers file inside THIS copy of Hoverbird
//      (the one the release workflow checks too), so a changed repository or account can't push code
//      to you. The tagged commit is what gets checked out and built.
//   4. Signing: the new build is signed with the same local identity as this one, so macOS keeps
//      Hoverbird's permissions. Without one, the updater sets it up once (Scripts/setup-signing.sh;
//      macOS asks for your password to trust the certificate).
//   5. Scripts/build.sh builds it in the background (a few minutes; the window shows each step).
//   6. When nothing would be interrupted (no recording, no Theater), the new app replaces this one
//      and Hoverbird restarts.
//
//  Tools run directly with argument arrays (never through a shell command line), with a fixed PATH
//  and without your git configuration. Everything they print goes to update.log next to the source.
//

import AppKit
import CryptoKit
import Defaults
import Foundation

extension Defaults.Keys {
    /// The folder with the local signing identity's password (.signing), chosen in the update window
    /// when Hoverbird couldn't find it.
    static let updateSigningDir = Key<String>("updateSigningDir", default: "")
}

enum UpdatePaths {
    static var home: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }
    /// The source and build files can always be downloaded again, so they live in Caches (next to
    /// build.sh's signing lock).
    static var work: URL { home.appendingPathComponent("Library/Caches/app.hoverbird.build/update", isDirectory: true) }
    static var source: URL { work.appendingPathComponent("source", isDirectory: true) }
    static var stagedFolder: URL { work.appendingPathComponent("staged", isDirectory: true) }
    static var staged: URL { stagedFolder.appendingPathComponent("Hoverbird.app", isDirectory: true) }
    static var log: URL { work.appendingPathComponent("update.log") }
    /// The identity the updater sets up (Scripts/lib/signing.sh looks here too).
    static var signing: URL { home.appendingPathComponent("Library/Application Support/Hoverbird/Signing", isDirectory: true) }
    static var keychain: URL { home.appendingPathComponent("Library/Keychains/hoverbird-codesign.keychain-db") }
}

@MainActor
final class UpdateInstaller: ObservableObject {
    static let shared = UpdateInstaller()

    /// Where the release's source comes from.
    nonisolated static var cloneURL: String { "https://github.com/\(UpdateChecker.repository).git" }
    /// The keys release tags must be signed with — this copy's own (build.sh puts them in the bundle).
    nonisolated static var allowedSigners: URL? { Bundle.main.url(forResource: "allowed_signers", withExtension: nil) }
    /// The certificates releases are signed with — this copy's own list (build.sh puts it in the bundle).
    nonisolated static var releaseCertificates: [String] {
        guard let url = Bundle.main.url(forResource: "release_certificates", withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parseCertificates(text)
    }

    /// How this copy updates.
    enum Method: Equatable {
        /// Signed with the release key (installed from a release): download the next one ready-made.
        case download
        /// Built from source on this Mac: build the next release from source, signed the same way.
        case build
    }

    /// A copy signed with a release certificate came from a release; any other was built from source.
    nonisolated static let method: Method = {
        guard let requirementText = releaseRequirement(releaseCertificates) else { return .build }
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return .build }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess ? .download : .build
    }()

    enum Step: Int, CaseIterable, Comparable {
        case tools, download, verify, signing, build, install

        /// The steps an update by `method` goes through.
        static func steps(for method: Method, settingUpSigning: Bool) -> [Step] {
            switch method {
            case .download: return [.download, .verify, .install]
            case .build: return allCases.filter { $0 != .signing || settingUpSigning }
            }
        }

        func title(for method: Method) -> String {
            switch (self, method) {
            case (.download, .download): "Download the new version"
            case (.verify, .download): "Check it's signed with Hoverbird's release key"
            case (.tools, _): "Check Apple's developer tools"
            case (.download, _): "Download the source"
            case (.verify, _): "Check the developer's signature"
            case (.signing, _): "Set up signing (once)"
            case (.build, _): "Build Hoverbird"
            case (.install, _): "Install and restart"
            }
        }

        var title: String { title(for: UpdateInstaller.method) }

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    enum Phase: Equatable {
        case idle
        case running(Step)
        /// The Command Line Tools aren't installed.
        case needsTools
        /// The signing identity exists, but Hoverbird doesn't know where its password is.
        case needsSigningFolder
        /// Built and ready; waits until a recording ends / the Theater closes (`reason`).
        case waitingToRestart(String)
        case failed(Step, String)
    }

    /// How the new build gets signed.
    enum SigningPlan: Equatable {
        /// With the existing identity, whose password is in this folder.
        case existing(String)
        /// Set the identity up first (its password goes in this folder), then sign with it.
        case setUp(String)
        /// The identity exists, but no known folder has its password.
        case askForFolder
        /// You chose to build without it (macOS asks for the permissions again).
        case adHoc
    }

    struct Failure: Error {
        let step: Step
        let message: String
    }

    @Published private(set) var phase: Phase = .idle
    /// The latest line from the build ("Compiling Hoverbird (512 files)").
    @Published private(set) var detail = ""
    @Published private(set) var buildStarted: Date?
    /// This run sets up signing (so the window lists that step).
    @Published private(set) var setsUpSigning = false
    private(set) var release: UpdateChecker.Release?

    private var task: Task<Void, Never>?
    /// Each run's number: a cancelled run that finishes late doesn't touch a newer one's state.
    private var generation = 0
    private var process: Process?
    private var allowAdHoc = false
    private var restartNow = false
    private var toolsWatch: Task<Void, Never>?
    private var log: FileHandle?

    var isWorking: Bool {
        switch phase {
        case .running, .waitingToRestart: return true
        default: return false
        }
    }

    private init() {
        // Quitting Hoverbird stops a build it started.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UpdateInstaller.shared.process?.terminate() }
        }
    }

    // MARK: Actions (the update window)

    func start(_ release: UpdateChecker.Release) {
        guard !isWorking, UpdateChecker.isSafeTag(release.tag) else { return }
        self.release = release
        restartNow = false
        toolsWatch?.cancel()
        UpdateChecker.shared.dismissOffer()
        generation += 1
        let run = generation
        switch Self.method {
        case .download:
            phase = .running(.download)
            task = Task { await self.download(release, generation: run) }
        case .build:
            phase = .running(.tools)
            task = Task { await self.run(release, generation: run) }
        }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        process?.terminate()
        closeLog()
        toolsWatch?.cancel()
        if case .waitingToRestart = phase { UpdateInstaller.removeStagedApp() }
        phase = .idle
        detail = ""
    }

    /// Back to the start after a failure (or after Close), so the window offers Update Now again.
    func reset() {
        guard !isWorking else { return }
        toolsWatch?.cancel()
        phase = .idle
        detail = ""
    }

    func restartImmediately() { restartNow = true }

    /// Apple's own installer for the Command Line Tools; the update carries on once they're there.
    func installDeveloperTools() {
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/xcode-select"), arguments: ["--install"])
        toolsWatch?.cancel()
        toolsWatch = Task { @MainActor [weak self] in
            for _ in 0..<240 {   // up to an hour
                try? await Task.sleep(for: .seconds(15))
                guard let self, !Task.isCancelled, self.phase == .needsTools else { return }
                if await Self.developerToolsInstalled(), let release = self.release {
                    self.phase = .idle
                    self.start(release)
                    return
                }
            }
        }
    }

    func retry() {
        guard let release, !isWorking else { return }
        start(release)
    }

    /// "Choose Folder…": your Hoverbird source folder (or its .signing folder).
    func chooseSigningFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.message = "Choose your Hoverbird source folder — the one with the .signing folder in it."
        panel.prompt = "Choose"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let dir = Self.signingFolder(in: url.path, hasPassword: Self.hasPassword) else {
            let alert = NSAlert()
            alert.messageText = "No signing setup in that folder"
            alert.informativeText = "Choose the folder you build Hoverbird from: it has a .signing folder with keychain.pass in it."
            alert.runModal()
            return
        }
        Defaults[.updateSigningDir] = dir
        retry()
    }

    /// "Build Without It": ad-hoc signed this time.
    func buildWithoutSigning() {
        allowAdHoc = true
        retry()
    }

    // MARK: The run

    private func run(_ release: UpdateChecker.Release, generation run: Int) async {
        defer { if run == generation { closeLog() } }
        do {
            try prepareWorkFolder()
            openLog()
            write("Hoverbird update to \(release.version) (\(release.tag)), from \(UpdateChecker.currentDescription), \(Date())")

            try begin(.tools)
            let hasTools = await Self.developerToolsInstalled()
            try Task.checkCancellation()
            guard hasTools else {
                write("The Command Line Tools aren't installed.")
                phase = .needsTools
                return
            }

            try begin(.download)
            try await fetch(release.tag)

            try begin(.verify)
            let commit = try await verifyAndCheckOut(release.tag)

            let plan = Self.signingPlan(keychainExists: FileManager.default.fileExists(atPath: UpdatePaths.keychain.path),
                                        candidates: [Defaults[.updateSigningDir], Self.recordedSigningDir ?? ""],
                                        updaterDir: UpdatePaths.signing.path,
                                        allowAdHoc: allowAdHoc, hasPassword: Self.hasPassword)
            var signingEnvironment: [String: String] = [:]
            switch plan {
            case .askForFolder:
                write("The signing identity is set up, but its password wasn't found.")
                phase = .needsSigningFolder
                return
            case .existing(let dir):
                signingEnvironment["HB_SIGNING_DIR"] = dir
            case .setUp(let dir):
                setsUpSigning = true
                try begin(.signing)
                try await setUpSigning(in: dir)
                signingEnvironment["HB_SIGNING_DIR"] = dir
            case .adHoc:
                signingEnvironment["HB_ALLOW_ADHOC"] = "1"
            }
            write("Signing: \(plan)")
            // Ask Hoverbird's Report keeps working in the new build: the same relay URL this copy was built with.
            if let endpoint = AskReport.validEndpoint(Bundle.main.object(forInfoDictionaryKey: "HBReportEndpoint") as? String) {
                signingEnvironment["HB_REPORT_ENDPOINT"] = endpoint.absoluteString
            }

            try begin(.build)
            buildStarted = Date()
            try await build(version: release.version, environment: signingEnvironment)
            try await checkBuild(version: release.version, commit: commit)

            try begin(.install)
            try await installWhenFree(version: release.version)
        } catch {
            guard run == generation else { return }
            finish(with: error)
        }
    }

    private func finish(with error: Error) {
        switch error {
        case is CancellationError:
            write("Cancelled.")
            phase = .idle
        case let failure as Failure:
            if Task.isCancelled {
                write("Cancelled.")
                phase = .idle
            } else {
                write("FAILED (\(failure.step.title)): \(failure.message)")
                phase = .failed(failure.step, failure.message)
            }
        default:
            write("FAILED: \(error.localizedDescription)")
            phase = .failed(currentStep, error.localizedDescription)
        }
    }

    private var currentStep: Step {
        if case .running(let step) = phase { return step }
        return .tools
    }

    // MARK: The run (a copy from a release: download the new one ready-made)

    private func download(_ release: UpdateChecker.Release, generation run: Int) async {
        defer { if run == generation { closeLog() } }
        do {
            try prepareWorkFolder()
            openLog()
            write("Hoverbird update to \(release.version) (\(release.tag)), ready-made, from \(UpdateChecker.currentDescription), \(Date())")
            guard let zipURL = release.zip, let checksumURL = release.checksum else {
                throw Failure(step: .download, message: "This release has no ready-made app attached. Download it from its page on GitHub instead.")
            }

            try begin(.download)
            let megabytes = release.zipSize > 0 ? " (\(ByteCountFormatter.string(fromByteCount: Int64(release.zipSize), countStyle: .file)))" : ""
            detail = "Downloading Hoverbird \(release.version)\(megabytes) from GitHub"
            let folder = UpdatePaths.work.appendingPathComponent("download", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let zipFile = folder.appendingPathComponent(zipURL.lastPathComponent)
            try await Self.fetch(zipURL, to: zipFile, limit: 300_000_000)
            let checksumFile = folder.appendingPathComponent(checksumURL.lastPathComponent)
            try await Self.fetch(checksumURL, to: checksumFile, limit: 4096)
            write("Downloaded \(zipURL.absoluteString)")

            try begin(.verify)
            let listed = Self.checksum(in: (try? String(contentsOf: checksumFile, encoding: .utf8)) ?? "")
            let actual = try await Self.sha256(of: zipFile)
            write("SHA-256 \(actual) (the release lists \(listed ?? "none"))")
            guard let listed, listed == actual else {
                throw Failure(step: .verify, message: "The download doesn't match the checksum the release lists, so it wasn't installed. Nothing was changed.")
            }
            let unzipped = folder.appendingPathComponent("unzipped", isDirectory: true)
            let unzip = try await Self.run("/usr/bin/ditto", ["-x", "-k", zipFile.path, unzipped.path], log: log,
                                           started: { [weak self] p in Task { @MainActor in self?.process = p } })
            try Task.checkCancellation()
            let app = unzipped.appendingPathComponent("Hoverbird.app", isDirectory: true)
            guard unzip.status == 0, FileManager.default.fileExists(atPath: app.path) else {
                throw Failure(step: .verify, message: "The download has no Hoverbird.app in it.")
            }
            guard let requirement = Self.releaseRequirement(Self.releaseCertificates,
                                                            bundleID: Bundle.main.bundleIdentifier ?? "app.hoverbird.mac") else {
                throw Failure(step: .verify, message: "This copy of Hoverbird has no list of release certificates to check against.")
            }
            let signature = try await Self.run("/usr/bin/codesign", Self.signatureCheck(requirement, app: app.path), log: log)
            guard signature.status == 0 else {
                throw Failure(step: .verify, message: "The download isn't signed with Hoverbird's release key, so it wasn't installed. Nothing was changed.")
            }
            let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
            if let problem = Self.problem(withDownloadedInfo: info, version: release.version,
                                          bundleID: Bundle.main.bundleIdentifier ?? "app.hoverbird.mac") {
                throw Failure(step: .verify, message: problem)
            }
            detail = "Signed with Hoverbird's release key"
            try? FileManager.default.removeItem(at: UpdatePaths.stagedFolder)
            try FileManager.default.createDirectory(at: UpdatePaths.stagedFolder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: app, to: UpdatePaths.staged)
            try? FileManager.default.removeItem(at: folder)

            try begin(.install)
            try await installWhenFree(version: release.version)
        } catch {
            guard run == generation else { return }
            finish(with: error)
        }
    }

    /// Downloads `url` (https only; GitHub's redirect to its file servers is followed) to `file`.
    nonisolated static func fetch(_ url: URL, to file: URL, limit: Int64) async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("Hoverbird/\(UpdateChecker.currentVersion?.description ?? "dev")", forHTTPHeaderField: "User-Agent")
        let (temporary, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Failure(step: .download, message: "GitHub didn't send \(url.lastPathComponent) (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? Int64) ?? 0
        guard size > 0, size <= limit else {
            throw Failure(step: .download, message: "\(url.lastPathComponent) isn't the size it should be.")
        }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    nonisolated static func sha256(of file: URL) async throws -> String {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }

    private func begin(_ step: Step) throws {
        try Task.checkCancellation()
        phase = .running(step)
        detail = ""
        write("== \(step.title)")
    }

    // MARK: Steps

    private func fetch(_ tag: String) async throws {
        let fm = FileManager.default
        let source = UpdatePaths.source
        if !fm.fileExists(atPath: source.appendingPathComponent(".git").path) {
            try? fm.removeItem(at: source)
            detail = "Downloading Hoverbird's source from GitHub (first time: a few MB)"
            try await git(["clone", "--filter=blob:none", "--no-checkout", "--", Self.cloneURL, source.path],
                          in: UpdatePaths.work, step: .download)
        } else {
            try await git(["remote", "set-url", "origin", Self.cloneURL], step: .download)
        }
        detail = "Fetching \(tag)"
        try await git(["fetch", "--force", "--no-tags", "origin", "+refs/tags/\(tag):refs/tags/\(tag)"], step: .download)
    }

    /// Checks the tag's signature against this copy's allowed_signers, then checks out the tagged commit.
    private func verifyAndCheckOut(_ tag: String) async throws -> String {
        guard let signers = Self.allowedSigners, FileManager.default.fileExists(atPath: signers.path) else {
            throw Failure(step: .verify, message: "This copy of Hoverbird can't check signatures (it has no allowed_signers file). Update it once with ./Scripts/build.sh --install.")
        }
        let type = try await git(["cat-file", "-t", "refs/tags/\(tag)"], step: .verify).output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard type == "tag" else {
            throw Failure(step: .verify, message: "\(tag) isn't a signed release tag, so Hoverbird won't build it.")
        }
        let verify = try await Self.run("/usr/bin/git", ["-C", UpdatePaths.source.path,
                                                         "-c", "gpg.ssh.allowedSignersFile=\(signers.path)",
                                                         "verify-tag", tag],
                                        log: log, started: { [weak self] p in Task { @MainActor in self?.process = p } })
        try Task.checkCancellation()
        guard verify.status == 0 else {
            // git's own words ("Good signature … No principal matched") are in the log; they'd only confuse here.
            throw Failure(step: .verify, message: "\(tag) isn't signed by Hoverbird's developer, so Hoverbird won't build it. Nothing was changed.")
        }
        detail = "Signed by Hoverbird's developer"
        let commit = try await git(["rev-parse", "refs/tags/\(tag)^{commit}"], step: .verify).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let commit = UpdateChecker.validCommit(commit) else {
            throw Failure(step: .verify, message: "Couldn't read the commit \(tag) points at.")
        }
        try await git(["-c", "advice.detachedHead=false", "checkout", "--force", "--detach", commit], step: .verify)
        // Leftovers from an earlier update go; ignored files stay (the build cache, so later updates are quicker).
        try await git(["clean", "-ffd", "--quiet"], step: .verify)
        let head = try await git(["rev-parse", "HEAD"], step: .verify).output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard head == commit else { throw Failure(step: .verify, message: "The checked-out source isn't the signed commit.") }
        return commit
    }

    private func setUpSigning(in dir: String) async throws {
        detail = "macOS asks for your login password once, to trust Hoverbird's signing certificate"
        let script = UpdatePaths.source.appendingPathComponent("Scripts/setup-signing.sh").path
        let result = try await Self.run("/bin/bash", [script], in: UpdatePaths.source,
                                        environment: ["HB_SIGNING_DIR": dir], log: log,
                                        started: { [weak self] p in Task { @MainActor in self?.process = p } })
        guard result.status == 0 else {
            // Half set up (the trust step was cancelled or failed): take it away so the next try starts clean.
            _ = try? await Self.run("/bin/bash", [script, "--remove"], in: UpdatePaths.source,
                                    environment: ["HB_SIGNING_DIR": dir], log: log)
            try Task.checkCancellation()
            throw Failure(step: .signing, message: "Signing wasn't set up (the password dialog was cancelled or failed). Try again, or build without it.\n\(Self.tail(result.output, lines: 3))")
        }
    }

    private func build(version: String, environment: [String: String]) async throws {
        detail = "Starting the build"
        let script = UpdatePaths.source.appendingPathComponent("Scripts/build.sh").path
        var env = environment
        env["HB_VERSION"] = version
        let result = try await Self.run("/bin/bash", [script], in: UpdatePaths.source, environment: env, log: log,
                                        line: { line in
                                            guard let text = Self.progressLine(line) else { return }
                                            Task { @MainActor in UpdateInstaller.shared.detail = text }
                                        },
                                        started: { [weak self] p in Task { @MainActor in self?.process = p } })
        try Task.checkCancellation()
        guard result.status == 0 else {
            throw Failure(step: .build, message: "The build failed. The log has the details.\n\(Self.tail(result.output, lines: 4))")
        }
    }

    /// The new app is really Hoverbird, the release asked for, from the signed commit, with a valid signature.
    private func checkBuild(version: String, commit: String) async throws {
        let built = UpdatePaths.source.appendingPathComponent("build/Hoverbird.app", isDirectory: true)
        let info = NSDictionary(contentsOf: built.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
        if let problem = Self.problem(withBuiltInfo: info, version: version, commit: commit,
                                      bundleID: Bundle.main.bundleIdentifier ?? "app.hoverbird.mac") {
            throw Failure(step: .build, message: problem)
        }
        let verify = try await Self.run("/usr/bin/codesign", ["--verify", "--strict", built.path], log: log)
        guard verify.status == 0 else {
            throw Failure(step: .build, message: "The new app's signature didn't verify.\n\(Self.tail(verify.output, lines: 3))")
        }
        let fm = FileManager.default
        try? fm.removeItem(at: UpdatePaths.stagedFolder)
        try fm.createDirectory(at: UpdatePaths.stagedFolder, withIntermediateDirectories: true)
        try fm.moveItem(at: built, to: UpdatePaths.staged)
        detail = "Built Hoverbird \(version)"
    }

    /// Restarts into the new version once nothing would be cut off.
    private func installWhenFree(version: String) async throws {
        while let reason = busyReason, !restartNow {
            phase = .waitingToRestart(reason)
            try await Task.sleep(for: .seconds(3))
        }
        phase = .running(.install)
        try install(version: version)
    }

    private var busyReason: String? {
        if CaptureManager.shared.isRecording { return "your screen recording ends" }
        if WebcamManager.shared.isRecording { return "your camera recording ends" }
        if CinemaTheater.shared.isOpen { return "you close the Theater" }
        return nil
    }

    private func install(version: String) throws {
        let fm = FileManager.default
        let destination = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard destination.pathExtension == "app", fm.fileExists(atPath: UpdatePaths.staged.path) else {
            throw Failure(step: .install, message: "The new app went missing before it could be installed.")
        }
        let folder = destination.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: folder.path) else {
            throw Failure(step: .install, message: "Hoverbird can't write to \(folder.path). Move Hoverbird.app to your Applications folder and try again.")
        }
        write("Installing over \(destination.path)")
        do {
            _ = try fm.replaceItemAt(destination, withItemAt: UpdatePaths.staged)
        } catch {
            throw Failure(step: .install, message: "macOS didn't let Hoverbird replace itself (\(error.localizedDescription)). If System Settings › Privacy & Security › App Management lists Hoverbird, turn it on and try again.")
        }
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        _ = try? Process.run(URL(fileURLWithPath: lsregister), arguments: ["-f", destination.path])
        Defaults[.pendingUpdateVersion] = version
        UserDefaults.standard.synchronize()
        write("Restarting into \(version)")
        closeLog()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    // Installed, but the new copy didn't start: say so; quitting now would leave no island.
                    UpdateInstaller.shared.phase = .failed(.install, "Hoverbird \(version) is installed but didn't start (\(error.localizedDescription)). Quit Hoverbird and open it again.")
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    // MARK: Files

    private func prepareWorkFolder() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: UpdatePaths.work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Keep Spotlight / Launchpad from listing the copy that's being built.
        fm.createFile(atPath: UpdatePaths.work.appendingPathComponent(".metadata_never_index").path, contents: nil)
    }

    private func openLog() {
        closeLog()
        let path = UpdatePaths.log.path
        FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        log = FileHandle(forWritingAtPath: path)
    }

    private func closeLog() {
        try? log?.close()
        log = nil
    }

    private func write(_ text: String) {
        try? log?.write(contentsOf: Data((text + "\n").utf8))
    }

    static func showLog() {
        guard FileManager.default.fileExists(atPath: UpdatePaths.log.path) else { return }
        NSWorkspace.shared.open(UpdatePaths.log)
    }

    static func removeStagedApp() {
        try? FileManager.default.removeItem(at: UpdatePaths.stagedFolder)
    }

    /// Settings › About › Updates › Remove: the downloaded source and the build cache.
    static func removeWorkFiles() {
        guard !shared.isWorking else { return }
        try? FileManager.default.removeItem(at: UpdatePaths.work)
    }

    nonisolated static func workFilesSize() async -> Int64 {
        await Task.detached(priority: .utility) { size(of: UpdatePaths.work) }.value
    }

    nonisolated private static func size(of folder: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: Decisions (pure, tested)

    /// The folder `HBSigningDir` names: where this build's signing password was when it was built.
    nonisolated static var recordedSigningDir: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "HBSigningDir") as? String,
              raw.hasPrefix("/"), !raw.hasPrefix("__") else { return nil }
        return raw
    }

    nonisolated static func hasPassword(_ dir: String) -> Bool {
        FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent("keychain.pass"))
    }

    nonisolated static func signingPlan(keychainExists: Bool, candidates: [String], updaterDir: String,
                                        allowAdHoc: Bool, hasPassword: (String) -> Bool) -> SigningPlan {
        // No identity yet: set one up, in the updater's own folder.
        guard keychainExists else { return .setUp(updaterDir) }
        for dir in candidates + [updaterDir] where dir.hasPrefix("/") && hasPassword(dir) {
            return .existing(dir)
        }
        return allowAdHoc ? .adHoc : .askForFolder
    }

    /// The signing folder for a folder you picked: it, or its .signing folder.
    nonisolated static func signingFolder(in picked: String, hasPassword: (String) -> Bool) -> String? {
        let nested = (picked as NSString).appendingPathComponent(".signing")
        if hasPassword(picked) { return picked }
        if hasPassword(nested) { return nested }
        return nil
    }

    nonisolated static func hasDeveloperTools(developerDir: String?, exists: (String) -> Bool) -> Bool {
        guard let dir = developerDir?.trimmingCharacters(in: .whitespacesAndNewlines), dir.hasPrefix("/") else { return false }
        let compilers = [dir + "/usr/bin/swiftc", dir + "/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"]
        return exists(dir + "/usr/bin/git") && compilers.contains(where: exists)
    }

    /// `xcode-select -p` only reads a setting (the git and swiftc stubs in /usr/bin would offer to
    /// install the tools instead), then the tools themselves must be there.
    nonisolated static func developerToolsInstalled() async -> Bool {
        guard let result = try? await run("/usr/bin/xcode-select", ["-p"], log: nil), result.status == 0 else { return false }
        return hasDeveloperTools(developerDir: result.output) { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// A build.sh / setup-signing.sh progress line ("==> Compiling module Defaults (31 files)"),
    /// without colours and with paths shortened to their last part; nil for other output.
    nonisolated static func progressLine(_ raw: String) -> String? {
        let plain = raw.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        guard plain.hasPrefix("==> ") else { return nil }
        var text = String(plain.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: #"(/[^\s/()]+)+/([^\s/()]+)"#, with: "$2", options: .regularExpression)
        return text.isEmpty ? nil : text
    }

    /// The certificates in a release_certificates file: the first word of each line that's a SHA-1.
    nonisolated static func parseCertificates(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let word = line.split(whereSeparator: \.isWhitespace).first else { return nil }
            let hash = word.lowercased()
            return hash.count == 40 && hash.allSatisfy(\.isHexDigit) ? hash : nil
        }
    }

    /// The code requirement a release must meet: Hoverbird, signed with one of `certificates`.
    nonisolated static func releaseRequirement(_ certificates: [String], bundleID: String = "app.hoverbird.mac") -> String? {
        guard !certificates.isEmpty else { return nil }
        let roots = certificates.map { "certificate root = H\"\($0)\"" }.joined(separator: " or ")
        return "identifier \"\(bundleID)\" and (\(roots))"
    }

    /// codesign's arguments for "is `app` validly signed and does it meet `requirement`": exit 0 yes,
    /// 3 validly signed but not meeting it. -R and the requirement are two arguments; the leading "="
    /// makes codesign read it as text (joined as "-R=…", it would read that "=" as part of the text).
    nonisolated static func signatureCheck(_ requirement: String, app: String) -> [String] {
        ["--verify", "--strict", "--deep", "-R", "=" + requirement, app]
    }

    /// The SHA-256 in a release's .sha256 file ("<hash>  Hoverbird-1.2.3.zip").
    nonisolated static func checksum(in text: String) -> String? {
        guard let word = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let hash = word.lowercased()
        return hash.count == 64 && hash.allSatisfy(\.isHexDigit) ? hash : nil
    }

    /// What's wrong with a downloaded app's Info.plist, if anything.
    nonisolated static func problem(withDownloadedInfo info: [String: Any], version: String, bundleID: String) -> String? {
        guard info["CFBundleIdentifier"] as? String == bundleID else { return "The download isn't Hoverbird (bundle identifier \(info["CFBundleIdentifier"] as? String ?? "missing"))." }
        guard info["HBReleaseVersion"] as? String == version else { return "The download says it's version \(info["HBReleaseVersion"] as? String ?? "?"), not \(version)." }
        return nil
    }

    /// What's wrong with a finished build's Info.plist, if anything.
    nonisolated static func problem(withBuiltInfo info: [String: Any], version: String, commit: String, bundleID: String) -> String? {
        guard info["CFBundleIdentifier"] as? String == bundleID else { return "The build isn't Hoverbird (bundle identifier \(info["CFBundleIdentifier"] as? String ?? "missing"))." }
        guard info["HBReleaseVersion"] as? String == version else { return "The build says it's version \(info["HBReleaseVersion"] as? String ?? "?"), not \(version)." }
        guard info["HBSourceCommit"] as? String == commit else { return "The build wasn't made from the signed commit." }
        return nil
    }

    nonisolated static func tail(_ text: String, lines: Int) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines)
            .map { $0.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression) }
            .joined(separator: "\n")
    }

    // MARK: Running tools

    struct ToolResult {
        let status: Int32
        let output: String
    }

    /// A fixed, minimal environment: Apple's tool folders only, your home, no git config of yours
    /// (no credential helpers, URL rewrites or hooks), no prompts.
    nonisolated static var environment: [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                   "HOME": NSHomeDirectory(),
                   "LANG": "en_US.UTF-8",
                   "GIT_TERMINAL_PROMPT": "0",
                   "GIT_CONFIG_NOSYSTEM": "1",
                   "GIT_CONFIG_GLOBAL": "/dev/null"]
        for key in ["USER", "LOGNAME", "TMPDIR"] { if let value = inherited[key] { env[key] = value } }
        return env
    }

    @discardableResult
    private func git(_ arguments: [String], in directory: URL? = nil, step: Step) async throws -> ToolResult {
        let result = try await Self.run("/usr/bin/git", ["-C", (directory ?? UpdatePaths.source).path] + arguments, log: log,
                                        started: { [weak self] p in Task { @MainActor in self?.process = p } })
        try Task.checkCancellation()
        guard result.status == 0 else {
            throw Failure(step: step, message: "git \(arguments.first ?? "") failed.\n\(Self.tail(result.output, lines: 3))")
        }
        return result
    }

    /// Runs `tool` with `arguments` (no shell); output goes to `log` line by line.
    nonisolated static func run(_ tool: String, _ arguments: [String], in directory: URL? = nil,
                                environment extra: [String: String] = [:], log: FileHandle?,
                                line: (@Sendable (String) -> Void)? = nil,
                                started: (@Sendable (Process) -> Void)? = nil) async throws -> ToolResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        process.environment = environment.merging(extra) { $1 }
        // Normal priority: at utility, macOS keeps the compiler on the efficiency cores and the build
        // takes several times longer. It runs only after you click Update Now.
        process.qualityOfService = .default
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let collector = OutputCollector(log: log, line: line)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ToolResult, Error>) in
                collector.onDone = { status, output in continuation.resume(returning: ToolResult(status: status, output: output)) }
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty {
                        handle.readabilityHandler = nil
                        collector.finishOutput()
                    } else {
                        collector.append(data)
                    }
                }
                process.terminationHandler = { collector.finishProcess($0.terminationStatus) }
                do {
                    try process.run()
                    started?(process)
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    collector.onDone = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

/// Collects a tool's output; reports once both the output has ended and the process has exited.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let log: FileHandle?
    private let line: (@Sendable (String) -> Void)?
    private var pending = Data()
    private var kept: [String] = []
    private var outputEnded = false
    private var status: Int32?
    var onDone: ((Int32, String) -> Void)?

    init(log: FileHandle?, line: (@Sendable (String) -> Void)?) {
        self.log = log
        self.line = line
    }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let text = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
            pending.removeSubrange(pending.startIndex...newline)
            keep(text)
        }
    }

    func finishOutput() {
        lock.lock()
        if !pending.isEmpty { keep(String(decoding: pending, as: UTF8.self)); pending.removeAll() }
        outputEnded = true
        let done = takeDone()
        lock.unlock()
        done?()
    }

    func finishProcess(_ code: Int32) {
        lock.lock()
        status = code
        let done = takeDone()
        lock.unlock()
        done?()
    }

    private func keep(_ text: String) {
        // The log without the scripts' terminal colours.
        let plain = text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        try? log?.write(contentsOf: Data((plain + "\n").utf8))
        kept.append(text)
        if kept.count > 400 { kept.removeFirst(kept.count - 400) }
        line?(text)
    }

    /// Called with the lock held.
    private func takeDone() -> (() -> Void)? {
        guard outputEnded, let status, let onDone else { return nil }
        self.onDone = nil
        let output = kept.joined(separator: "\n")
        return { onDone(status, output) }
    }
}
