import Foundation

/// The exact command that starts Minecraft: `java <jvm args> <main class> <game args>`.
public struct GameCommand: Sendable, Equatable {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]
    public var workingDirectory: URL

    /// The command line with the access token hidden, for logs and the Logs screen.
    public func redacted(secrets: [String]) -> String {
        ([executable.path] + arguments).map { arg in
            secrets.filter { !$0.isEmpty && $0 != "0" }.reduce(arg) { $0.replacingOccurrences(of: $1, with: "<hidden>") }
        }.joined(separator: " ")
    }
}

public enum GameCommandError: Error, Equatable, CustomStringConvertible {
    case missingFiles([URL])
    case javaTooOld(needed: Int, found: Int)

    public var description: String {
        switch self {
        case .missingFiles(let f): "\(f.count) game files are missing (first: \(f.first?.lastPathComponent ?? "?")). Install the version again."
        case .javaTooOld(let n, let f): "This version needs Java \(n), but Java \(f) was chosen."
        }
    }
}

public enum GameCommandBuilder {
    /// Builds the launch command for `plan` on `java`. `maxMemoryMB` becomes -Xmx
    /// (and a quarter of it -Xms). The GL backend adds its own JVM arguments and
    /// environment (`backendJVM`, `backendEnvironment`) and game arguments
    /// (`backendGameArguments`); native Apple GL adds none. `userJVM` is the version's own
    /// Java arguments: after Voxelium's (so `-Xmx` there wins) and before Minecraft's.
    public static func command(
        plan: LaunchPlan,
        java: JavaRuntime,
        gameDirectory: URL,
        maxMemoryMB: Int,
        backendJVM: [String] = [],
        backendEnvironment: [String: String] = [:],
        backendGameArguments: [String] = [],
        userJVM: [String] = [],
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> GameCommand {
        guard plan.missingFiles.isEmpty else { throw GameCommandError.missingFiles(plan.missingFiles) }
        if let need = plan.requiredJavaMajor, java.majorVersion < need {
            throw GameCommandError.javaTooOld(needed: need, found: java.majorVersion)
        }
        let memory = ["-Xmx\(maxMemoryMB)m", "-Xms\(max(512, maxMemoryMB / 4))m"]
        var env = baseEnvironment
        // A JAVA_TOOL_OPTIONS or _JAVA_OPTIONS from the user's shell would change the game's JVM silently.
        env["JAVA_TOOL_OPTIONS"] = nil
        env["_JAVA_OPTIONS"] = nil
        env["JAVA_HOME"] = java.home.path
        env.merge(backendEnvironment) { _, new in new }
        return GameCommand(
            executable: java.home.appendingPathComponent("bin/java"),
            arguments: memory + backendJVM + userJVM + plan.jvmArguments + [plan.mainClass] + plan.gameArguments + backendGameArguments,
            environment: env,
            workingDirectory: gameDirectory
        )
    }
}

/// A running game: its raw output goes to `logFile`; readable lines (log4j XML
/// turned into "[LEVEL] thread: message") go to `onLine` and `recentLines`.
public final class GameProcess: @unchecked Sendable {
    public let command: GameCommand
    public let logFile: URL
    private let process = Process()
    private let lock = NSLock()
    private var partial = Data()
    private var log4j = Log4jLines()
    private var tail: [String] = []
    private var handle: FileHandle?
    private var exitContinuation: CheckedContinuation<Int32, Never>?
    private var exitStatus: Int32?
    public static let tailLines = 400

    public init(command: GameCommand, logFile: URL) {
        self.command = command
        self.logFile = logFile
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    /// The last `tailLines` lines of output (for the game-ended sheet and crash viewer).
    public var recentLines: [String] { lock.withLock { tail } }

    public func start(onLine: (@Sendable (String) -> Void)? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: command.workingDirectory, withIntermediateDirectories: true)
        fm.createFile(atPath: logFile.path, contents: nil)
        handle = try FileHandle(forWritingTo: logFile)

        process.executableURL = command.executable
        process.arguments = command.arguments
        process.environment = command.environment
        process.currentDirectoryURL = command.workingDirectory
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self else { return }
            if data.isEmpty { h.readabilityHandler = nil; self.flush(onLine); return }
            self.consume(data, onLine)
        }
        process.terminationHandler = { [weak self] p in
            guard let self else { return }
            // Let the reader drain what is left before reporting the exit.
            pipe.fileHandleForReading.readabilityHandler = nil
            let rest = pipe.fileHandleForReading.readDataToEndOfFile()
            if !rest.isEmpty { self.consume(rest, onLine) }
            self.flush(onLine)
            let cont: CheckedContinuation<Int32, Never>? = self.lock.withLock {
                self.exitStatus = p.terminationStatus
                try? self.handle?.close()
                defer { self.exitContinuation = nil }
                return self.exitContinuation
            }
            cont?.resume(returning: p.terminationStatus)
        }
        try process.run()
    }

    /// Waits for the game to exit and returns its exit status.
    public func waitForExit() async -> Int32 {
        await withCheckedContinuation { c in
            let done: Int32? = lock.withLock {
                if let s = exitStatus { return s }
                exitContinuation = c
                return nil
            }
            if let done { c.resume(returning: done) }
        }
    }

    public var isRunning: Bool { process.isRunning }

    /// Asks the game to quit (SIGTERM), like closing its window.
    public func terminate() { if process.isRunning { process.terminate() } }

    private func consume(_ data: Data, _ onLine: (@Sendable (String) -> Void)?) {
        let lines: [String] = lock.withLock {
            try? handle?.write(contentsOf: data)
            partial.append(data)
            var out: [String] = []
            while let nl = partial.firstIndex(of: 0x0A) {
                out += log4j.feed(String(decoding: partial[partial.startIndex..<nl], as: UTF8.self))
                partial.removeSubrange(partial.startIndex...nl)
            }
            remember(out)
            return out
        }
        lines.forEach { onLine?($0) }
    }

    private func flush(_ onLine: (@Sendable (String) -> Void)?) {
        let last: String? = lock.withLock {
            guard !partial.isEmpty else { return nil }
            let lines = log4j.feed(String(decoding: partial, as: UTF8.self))
            partial.removeAll()
            remember(lines)
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        if let last { onLine?(last) }
    }

    private func remember(_ lines: [String]) {
        tail.append(contentsOf: lines)
        if tail.count > Self.tailLines { tail.removeFirst(tail.count - Self.tailLines) }
    }
}
