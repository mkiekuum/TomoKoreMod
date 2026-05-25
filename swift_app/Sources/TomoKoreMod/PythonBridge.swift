import Foundation

enum PythonBridgeError: LocalizedError {
    case projectRootNotFound
    case pythonNotFound
    case processFailed(String)
    case noOutput
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .projectRootNotFound: return "Could not locate the TomoKoreMod project root."
        case .pythonNotFound: return "No usable Python interpreter was found."
        case .processFailed(let message): return message
        case .noOutput: return "Python command produced no JSON output."
        case .timedOut(let command): return "Python command timed out: \(command)"
        }
    }
}

private struct ProcessOutput {
    let stdout: Data
    let stderr: Data
    let status: Int32

    var stdoutText: String { String(data: stdout, encoding: .utf8) ?? "" }
    var stderrText: String { String(data: stderr, encoding: .utf8) ?? "" }
}

final class PythonBridge {
    static let shared = PythonBridge()

    private static let fallbackPythonPaths = [
        "/opt/homebrew/bin/python3",
        "/usr/bin/python3",
    ]

    private static func isProjectRoot(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        return fileManager.fileExists(atPath: url.appendingPathComponent("run.py").path)
            && fileManager.fileExists(atPath: url.appendingPathComponent("app/backend_bridge.py").path)
            && fileManager.fileExists(atPath: url.appendingPathComponent("python_core", isDirectory: true).path)
            && fileManager.fileExists(atPath: url.appendingPathComponent("requirements.txt").path)
    }

    static func bundledBackendCandidateURL() -> URL? {
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        return resourceURL.appendingPathComponent("backend", isDirectory: true)
    }

    private static func bundledBackendURL() -> URL? {
        guard let backend = bundledBackendCandidateURL() else { return nil }
        return isProjectRoot(backend) ? backend : nil
    }

    private static var releaseRuntimeRequested: Bool {
        ProcessInfo.processInfo.environment["TOMOKOREMOD_MODE"] == "release"
            || Bundle.main.bundleURL.pathExtension == "app"
    }

    private static func ancestors(from url: URL) -> [URL] {
        var result: [URL] = []
        var current = url.standardizedFileURL
        while true {
            result.append(current)
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return result
    }

    static func projectRootURL() -> URL {
        if let bundled = bundledBackendURL() { return bundled }

        let envBackendRoot = ProcessInfo.processInfo.environment["TOMOKOREMOD_BACKEND_ROOT"]
        if let envBackendRoot {
            let candidate = URL(fileURLWithPath: envBackendRoot, isDirectory: true)
            if isProjectRoot(candidate) { return candidate }
        }

        if releaseRuntimeRequested {
            if let backend = bundledBackendCandidateURL() { return backend }
            if let envBackendRoot { return URL(fileURLWithPath: envBackendRoot, isDirectory: true) }
        }

        if let envRoot = ProcessInfo.processInfo.environment["TOMOKOREMOD_BACKEND_ROOT"] {
            let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
            if isProjectRoot(candidate) { return candidate }
        }

        if let envRoot = ProcessInfo.processInfo.environment["TOMOKOREMOD_ROOT"] {
            let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
            if isProjectRoot(candidate) { return candidate }
        }

        var bases = [URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)]
        if let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() {
            bases.append(executableDirectory)
        }
        if let resourceDirectory = Bundle.main.resourceURL {
            bases.append(resourceDirectory)
        }

        for base in bases {
            for candidate in ancestors(from: base) where isProjectRoot(candidate) {
                return candidate
            }
        }

        return bases[0]
    }

    var projectRoot: URL { Self.projectRootURL() }
    var isReleaseMode: Bool {
        if Self.releaseRuntimeRequested { return true }
        guard let bundled = Self.bundledBackendURL() else { return false }
        return bundled.standardizedFileURL == projectRoot.standardizedFileURL
    }
    var userDataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("TomoKoreMod", isDirectory: true)
    }
    var runPy: URL { projectRoot.appendingPathComponent("run.py") }
    var requirementsURL: URL { projectRoot.appendingPathComponent("requirements.txt") }
    var dataDirectory: URL { isReleaseMode ? userDataDirectory : projectRoot.appendingPathComponent("data", isDirectory: true) }
    var defaultOutputDirectory: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop", isDirectory: true)
    }
    var logFileURL: URL { dataDirectory.appendingPathComponent("logs", isDirectory: true).appendingPathComponent("app.log") }
    var managedVenvDirectory: URL { (isReleaseMode ? userDataDirectory : projectRoot).appendingPathComponent(".venv", isDirectory: true) }
    var venvPython: URL { managedVenvDirectory.appendingPathComponent("bin/python") }

    var venvExists: Bool {
        FileManager.default.isExecutableFile(atPath: venvPython.path)
    }

    var currentPythonURL: URL? {
        if FileManager.default.isExecutableFile(atPath: venvPython.path) {
            return venvPython
        }
        return Self.fallbackPythonPaths
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    var pythonDisplayPath: String { currentPythonURL?.path ?? "No Python interpreter found." }
    var venvStatusText: String { venvExists ? "Installed: \(venvPython.path)" : "Python environment not installed." }
    var projectRootDisplayPath: String { isReleaseMode ? "Bundled backend" : projectRoot.path }
    var runPyDisplayPath: String { isReleaseMode ? "Bundled launcher" : runPy.path }

    private func runProcess(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval,
        commandName: String
    ) async throws -> ProcessOutput {
        let projectRoot = self.projectRoot
        let modeValue = self.isReleaseMode ? "release" : "development"
        let userDataDirectory = self.userDataDirectory
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessOutput, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = projectRoot

                var environment = ProcessInfo.processInfo.environment
                environment["TOMOKOREMOD_BACKEND_ROOT"] = projectRoot.path
                environment["TOMOKOREMOD_ROOT"] = projectRoot.path
                environment["TOMOKOREMOD_MODE"] = modeValue
                environment["TOMOKOREMOD_USER_DATA_DIR"] = userDataDirectory.path
                environment["PYTHONDONTWRITEBYTECODE"] = "1"
                process.environment = environment

                let outputPipe = Pipe()
                let errorPipe = Pipe()
                process.standardOutput = outputPipe
                process.standardError = errorPipe

                do {
                    try process.run()
                } catch {
                    LaunchLog.append("Python process failed to start for \(commandName): \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                    return
                }

                var stdout = Data()
                var stderr = Data()
                let outputGroup = DispatchGroup()

                outputGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdout = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    outputGroup.leave()
                }

                outputGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderr = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    outputGroup.leave()
                }

                let deadline = Date().addingTimeInterval(timeout)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }

                if process.isRunning {
                    process.terminate()
                    process.waitUntilExit()
                    _ = outputGroup.wait(timeout: .now() + 2)
                    continuation.resume(throwing: PythonBridgeError.timedOut(commandName))
                    return
                }

                process.waitUntilExit()
                _ = outputGroup.wait(timeout: .now() + 2)
                continuation.resume(returning: ProcessOutput(stdout: stdout, stderr: stderr, status: process.terminationStatus))
            }
        }
    }

    private func isJSON(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    private func rawFailure(command: String, output: ProcessOutput, detail: String? = nil) -> PythonBridgeError {
        var message = "Python command failed: \(command)"
        if let detail, !detail.isEmpty { message += "\n\(detail)" }
        message += "\nexit: \(output.status)"
        message += "\nstdout:\n\(output.stdoutText.isEmpty ? "<empty>" : output.stdoutText)"
        message += "\nstderr:\n\(output.stderrText.isEmpty ? "<empty>" : output.stderrText)"
        return .processFailed(message)
    }

    private func runBridge(arguments: [String], timeout: TimeInterval = 120) async throws -> ProcessOutput {
        guard let python = currentPythonURL else { throw PythonBridgeError.pythonNotFound }
        let output = try await runProcess(
            executable: python,
            arguments: [runPy.path, "bridge"] + arguments,
            timeout: timeout,
            commandName: arguments.first ?? "bridge"
        )

        if output.status != 0, !isJSON(output.stdout) {
            throw rawFailure(command: arguments.first ?? "bridge", output: output)
        }
        if output.stdout.isEmpty { throw PythonBridgeError.noOutput }
        return output
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from output: ProcessOutput, command: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: output.stdout)
        } catch {
            throw rawFailure(command: command, output: output, detail: "stdout was not valid JSON: \(error.localizedDescription)")
        }
    }

    func selfTestDiagnostics() async throws -> String {
        let output = try await runBridge(arguments: ["self-test"], timeout: 60)
        guard isJSON(output.stdout) else {
            throw rawFailure(command: "self-test", output: output, detail: "stdout was not JSON.")
        }
        let jsonObject = try JSONSerialization.jsonObject(with: output.stdout)
        let prettyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])
        return String(data: prettyData, encoding: .utf8) ?? output.stdoutText
    }

    func installOrRepairDependencies() async throws -> String {
        let seedPython = currentPythonURL ?? Self.fallbackPythonPaths
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        guard let seedPython else { throw PythonBridgeError.pythonNotFound }

        var transcript: [String] = []
        if !venvExists {
            try? FileManager.default.createDirectory(at: managedVenvDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
            let create = try await runProcess(
                executable: seedPython,
                arguments: ["-m", "venv", managedVenvDirectory.path],
                timeout: 120,
                commandName: "python -m venv"
            )
            transcript.append(create.stdoutText)
            transcript.append(create.stderrText)
            if create.status != 0 { throw rawFailure(command: "python -m venv", output: create) }
        }

        let install = try await runProcess(
            executable: venvPython,
            arguments: ["-m", "pip", "install", "-r", requirementsURL.path],
            timeout: 600,
            commandName: "pip install -r requirements.txt"
        )
        transcript.append(install.stdoutText)
        transcript.append(install.stderrText)
        if install.status != 0 { throw rawFailure(command: "pip install -r requirements.txt", output: install) }

        return transcript.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
    }

    func convertFile(input: URL, outputDirectory: URL, mode: ConversionMode, level: Int = 19) async throws -> PythonConversionResult {
        let output = try await runBridge(arguments: [
            "convert", "--input", input.path,
            "--output", outputDirectory.path,
            "--mode", mode.pythonMode,
            "--level", "\(level)",
        ])
        // backend returns a batch-like object with outputs array
        let batch = try decodeJSON(PythonConversionBatchResult.self, from: output, command: "convert")
        let first = batch.outputs?.first(where: { $0.input == input.path }) ?? batch.outputs?.first
        if let first = first { return first }
        throw PythonBridgeError.noOutput
    }

    func convertFile(input: URL, outputDirectory: URL, mode: ConversionMode, outputName: String?, level: Int = 19) async throws -> PythonConversionBatchResult {
        var args = ["convert", "--input", input.path, "--output", outputDirectory.path, "--mode", mode.pythonMode]
        if let name = outputName { args.append(contentsOf: ["--output-name", name]) }
        args.append(contentsOf: ["--level", "\(level)"])
        let output = try await runBridge(arguments: args)
        return try decodeJSON(PythonConversionBatchResult.self, from: output, command: "convert")
    }

    func importToLibrary(input: URL) async throws -> LibraryActionResponse {
        let output = try await runBridge(arguments: ["import-library", "--input", input.path])
        return try decodeJSON(LibraryActionResponse.self, from: output, command: "import-library")
    }

    func importOutputs() async throws -> [String: Any] {
        let output = try await runBridge(arguments: ["import-outputs"]) 
        let json = try JSONSerialization.jsonObject(with: output.stdout)
        return json as? [String: Any] ?? [:]
    }

    func getSettings() async throws -> [String: Any] {
        let output = try await runBridge(arguments: ["get-settings"]) 
        let obj = try JSONSerialization.jsonObject(with: output.stdout)
        if let dict = obj as? [String: Any], let settings = dict["settings"] as? [String: Any] {
            return settings
        }
        return [:]
    }

    func saveSettings(settings: [String: Any]) async throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: settings)
        let jsonText = String(data: data, encoding: .utf8) ?? "{}"
        let output = try await runBridge(arguments: ["save-settings", "--json", jsonText])
        let obj = try JSONSerialization.jsonObject(with: output.stdout)
        return obj as? [String: Any] ?? [:]
    }

    func resetSettings() async throws -> [String: Any] {
        let output = try await runBridge(arguments: ["reset-settings"]) 
        let obj = try JSONSerialization.jsonObject(with: output.stdout)
        return obj as? [String: Any] ?? [:]
    }

    func clearLogs() async throws {
        _ = try await runBridge(arguments: ["clear-logs"])
    }

    func exportDiagnostics() async throws -> String {
        let output = try await runBridge(arguments: ["export-diagnostics"]) 
        let obj = try JSONSerialization.jsonObject(with: output.stdout)
        if let dict = obj as? [String: Any], let path = dict["path"] as? String { return path }
        return ""
    }

    func rebuildLibraryIndex() async throws -> [String: Any] {
        let output = try await runBridge(arguments: ["rebuild-library-index"]) 
        let obj = try JSONSerialization.jsonObject(with: output.stdout)
        return obj as? [String: Any] ?? [:]
    }

    func listLibrary() async throws -> [LibraryItem] {
        let output = try await runBridge(arguments: ["list-library"])
        return try decodeJSON(LibraryListResponse.self, from: output, command: "list-library").items
    }

    func removeLibraryItem(id: String) async throws -> LibraryActionResponse {
        let output = try await runBridge(arguments: ["remove-library", "--id", id])
        return try decodeJSON(LibraryActionResponse.self, from: output, command: "remove-library")
    }

    func selfTest() async throws -> SelfTestResponse {
        let output = try await runBridge(arguments: ["self-test"], timeout: 60)
        return try decodeJSON(SelfTestResponse.self, from: output, command: "self-test")
    }
}