// Voxelium for Mac: a version's own Java arguments (its Settings tab).
import Foundation

/// Extra Java options typed for one version, such as `-XX:+UseZGC -Dfml.ignorePatchDiscrepancies=true`.
/// They go after Voxelium's memory and renderer options and before Minecraft's own, so an
/// `-Xmx` here wins over Settings → Game's memory (Java uses the last one).
public enum JVMArguments {
    public enum Problem: Error, Equatable, CustomStringConvertible {
        /// A quote was opened and not closed.
        case unclosedQuote
        /// Not an option (doesn't start with "-"), so Java would take it for the main class.
        case notAnOption(String)
        /// Changes what Java runs, which would stop Minecraft from starting.
        case notAllowed(String)

        public var description: String {
            switch self {
            case .unclosedQuote: "A quote is not closed."
            case .notAnOption(let a): "\"\(a)\" is not a Java option (options start with -)."
            case .notAllowed(let a): "\(a) can't be changed here: Voxelium sets it to start Minecraft."
            }
        }
    }

    /// Options that pick what Java runs; Voxelium builds them from the version.
    static let reserved = ["-cp", "-classpath", "--class-path", "-jar", "-m", "--module",
                           "-p", "--module-path", "--add-modules", "-version", "--version", "-help", "-h", "-?"]

    /// Splits `text` like a shell does for plain words: spaces separate, "double" or 'single'
    /// quotes keep spaces in one argument, and a backslash escapes the next character.
    public static func split(_ text: String) throws -> [String] {
        var out: [String] = []
        var current = ""
        var inWord = false
        var quote: Character?
        var escaped = false
        for ch in text {
            if escaped { current.append(ch); escaped = false; inWord = true; continue }
            if let q = quote {
                if ch == q { quote = nil } else if ch == "\\" && q == "\"" { escaped = true } else { current.append(ch) }
                continue
            }
            switch ch {
            case "\\": escaped = true; inWord = true
            case "\"", "'": quote = ch; inWord = true
            case " ", "\t", "\n", "\r":
                if inWord { out.append(current); current = ""; inWord = false }
            default: current.append(ch); inWord = true
            }
        }
        if quote != nil || escaped { throw Problem.unclosedQuote }
        if inWord { out.append(current) }
        return out
    }

    /// The arguments in `text`, or the first problem with them.
    public static func parse(_ text: String) throws -> [String] {
        let args = try split(text)
        for a in args {
            guard a.hasPrefix("-") else { throw Problem.notAnOption(a) }
            let name = a.split(separator: "=", maxSplits: 1).first.map(String.init) ?? a
            if reserved.contains(name) { throw Problem.notAllowed(name) }
        }
        return args
    }
}

extension LauncherSettings {
    /// A version's own Java arguments as typed (empty when it has none).
    public func jvmArgumentsText(for versionID: String) -> String {
        versionJVMArguments[versionID] ?? ""
    }

    /// The Java arguments a version starts with. Text with a problem gives none (the
    /// version's Settings tab shows the problem), so a typo never stops the game.
    public func jvmArguments(for versionID: String) -> [String] {
        (try? JVMArguments.parse(jvmArgumentsText(for: versionID))) ?? []
    }

    /// Sets a version's own Java arguments; empty text removes them.
    public mutating func setJVMArguments(_ text: String, for versionID: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        versionJVMArguments[versionID] = trimmed.isEmpty ? nil : trimmed
    }
}
