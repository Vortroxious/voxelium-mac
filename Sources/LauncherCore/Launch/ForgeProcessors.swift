import Foundation

/// Runs a Forge/NeoForge version's installer processors (binary patcher, remapper, …)
/// once, before its first launch. The plan is the one `ForgeInstaller` writes
/// (`voxelium-processors.txt`); on iOS the processors ran in the game's JVM through
/// voxelium-boot (one JVM per app launch), on the Mac each runs as its own `java`
/// process, as Mojang-style installers do.
///
/// Plan format, one key per line:
///   processor <name> / jar <path> / cp <path>… / arg <value>… / out <path> <sha1|-> / end
/// A `<plan>.done` file is written once every processor succeeded.
public enum ForgeProcessors {
    public struct Processor: Equatable, Sendable {
        public var name = ""
        public var jar = ""
        public var classpath: [String] = []
        public var args: [String] = []
        /// Output path → expected SHA-1, or "-" for any content.
        public var outputs: [(String, String)] = []

        public static func == (a: Processor, b: Processor) -> Bool {
            a.name == b.name && a.jar == b.jar && a.classpath == b.classpath && a.args == b.args
                && a.outputs.map(\.0) == b.outputs.map(\.0) && a.outputs.map(\.1) == b.outputs.map(\.1)
        }
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case badPlan(String)
        case noMainClass(String)
        case failed(name: String, status: Int32, log: String)
        case badOutput(name: String, file: String, detail: String)

        public var description: String {
            switch self {
            case .badPlan(let m): "The mod loader's setup plan is unreadable: \(m)"
            case .noMainClass(let jar): "The mod loader's setup tool \(jar) has no Main-Class."
            case .failed(let name, let status, let log): "Setting up the mod loader failed at \(name) (exit \(status)). Log: \(log)"
            case .badOutput(let name, let file, let detail): "Setting up the mod loader failed: \(name) wrote \(file) \(detail)."
            }
        }
    }

    public static func parse(_ text: String) throws -> [Processor] {
        var list: [Processor] = []
        var current: Processor?
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let s = String(line)
            let key = s.split(separator: " ", maxSplits: 1).first.map(String.init) ?? s
            let value = s.count > key.count ? String(s.dropFirst(key.count + 1)) : ""
            if key == "processor" {
                current = Processor(name: value)
                continue
            }
            guard var p = current else { throw Failure.badPlan("'\(key)' outside a processor") }
            switch key {
            case "jar": p.jar = value
            case "cp": p.classpath.append(value)
            case "arg": p.args.append(value)
            case "out":
                guard let sp = value.lastIndex(of: " ") else { throw Failure.badPlan("out without a checksum") }
                p.outputs.append((String(value[..<sp]), String(value[value.index(after: sp)...])))
            case "end":
                list.append(p)
                current = nil
                continue
            default: throw Failure.badPlan("unknown key '\(key)'")
            }
            current = p
        }
        return list
    }

    /// The jar's `Main-Class` from its manifest.
    static func mainClass(of jar: String) throws -> String {
        guard let data = try ZipReader(url: URL(fileURLWithPath: jar)).read("META-INF/MANIFEST.MF"),
              let text = String(data: data, encoding: .utf8) else { throw Failure.noMainClass(jar) }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Main-Class:") {
                let main = line.dropFirst("Main-Class:".count).trimmingCharacters(in: .whitespaces)
                if !main.isEmpty { return main }
            }
        }
        throw Failure.noMainClass(jar)
    }

    static func outputsValid(_ p: Processor) -> Bool {
        p.outputs.allSatisfy { path, sha in
            guard FileManager.default.fileExists(atPath: path) else { return false }
            return sha == "-" || (try? FileHash.sha1(of: URL(fileURLWithPath: path)))?.lowercased() == sha.lowercased()
        }
    }

    /// Runs every processor whose outputs are not already in place, logging to `log`.
    /// `onStep(index, count, name)` reports progress. Writes `<plan>.done` at the end.
    public static func run(plan: URL, java: JavaRuntime, log: URL,
                           onStep: (@Sendable (Int, Int, String) -> Void)? = nil) async throws {
        let list = try parse(String(contentsOf: plan, encoding: .utf8))
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        func note(_ s: String) { handle.write(Data((s + "\n").utf8)) }

        note("Setting up the mod loader: \(list.count) steps (first launch only), Java \(java.javaVersion)")
        for (i, p) in list.enumerated() {
            onStep?(i + 1, list.count, p.name)
            if !p.outputs.isEmpty && outputsValid(p) {
                note("step \(i + 1)/\(list.count) \(p.name): already done")
                continue
            }
            note("step \(i + 1)/\(list.count) \(p.name)")
            let main = try mainClass(of: p.jar)
            let process = Process()
            process.executableURL = java.home.appendingPathComponent("bin/java")
            process.arguments = ["-cp", ([p.jar] + p.classpath).joined(separator: ":"), main] + p.args
            process.standardOutput = handle
            process.standardError = handle
            var env = ProcessInfo.processInfo.environment
            env["JAVA_TOOL_OPTIONS"] = nil
            env["_JAVA_OPTIONS"] = nil
            env["JAVA_HOME"] = java.home.path
            process.environment = env
            let status: Int32 = try await withCheckedThrowingContinuation { cont in
                process.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
                do { try process.run() } catch { process.terminationHandler = nil; cont.resume(throwing: error) }
            }
            guard status == 0 else { throw Failure.failed(name: p.name, status: status, log: log.path) }
            for (path, sha) in p.outputs {
                guard FileManager.default.fileExists(atPath: path) else {
                    throw Failure.badOutput(name: p.name, file: path, detail: "(missing)")
                }
                if sha != "-" {
                    let got = try FileHash.sha1(of: URL(fileURLWithPath: path))
                    if got.lowercased() != sha.lowercased() {
                        try? FileManager.default.removeItem(atPath: path)
                        throw Failure.badOutput(name: p.name, file: path, detail: "with SHA-1 \(got), expected \(sha)")
                    }
                }
            }
        }
        try Data("ok\n".utf8).write(to: URL(fileURLWithPath: plan.path + ".done"))
        note("Mod loader set up.")
    }
}
