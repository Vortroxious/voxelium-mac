// From Voxelium for iOS (zalithios 218ba52, Sources/VoxeliumCore/Manifest/Rules.swift), GPL-3.0.
import Foundation

/// A Mojang `rules` entry, used on libraries and on conditional arguments.
public struct Rule: Codable, Sendable, Equatable {
    public enum Action: String, Codable, Sendable { case allow, disallow }

    public struct OS: Codable, Sendable, Equatable {
        public let name: String?
        public let arch: String?
        /// A regular expression matched against the OS version.
        public let version: String?
    }

    public let action: Action
    public let os: OS?
    public let features: [String: Bool]?
}

/// The platform that rules are evaluated against. On the Mac this is Mojang's own
/// `osx` key, so Mojang's macOS libraries and LWJGL natives are used as shipped
/// (Voxelium for iOS evaluated as `linux` and replaced LWJGL instead).
public struct RulePlatform: Sendable, Equatable {
    public var osName: String
    public var osArch: String
    public var osVersion: String
    public var features: [String: Bool]

    public init(osName: String, osArch: String, osVersion: String = "", features: [String: Bool] = [:]) {
        self.osName = osName
        self.osArch = osArch
        self.osVersion = osVersion
        self.features = features
    }

    /// This Mac: `osx`, `arm64` or `x86_64`, and the macOS version (some old
    /// versions' rules match on it).
    public static let current: RulePlatform = {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return RulePlatform(osName: "osx", osArch: arch, osVersion: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
    }()
}

public enum RuleEvaluator {
    /// Standard launcher semantics: no rules means allowed; otherwise start
    /// disallowed and let each matching rule set the outcome (last match wins).
    public static func allows(_ rules: [Rule]?, on platform: RulePlatform) -> Bool {
        guard let rules, !rules.isEmpty else { return true }
        var allowed = false
        for rule in rules where matches(rule, platform) {
            allowed = rule.action == .allow
        }
        return allowed
    }

    static func matches(_ rule: Rule, _ p: RulePlatform) -> Bool {
        if let os = rule.os {
            if let name = os.name, name != p.osName { return false }
            if let arch = os.arch, !archMatches(arch, p.osArch) { return false }
            if let version = os.version {
                guard let re = try? NSRegularExpression(pattern: version),
                      re.firstMatch(in: p.osVersion, range: NSRange(p.osVersion.startIndex..., in: p.osVersion)) != nil
                else { return false }
            }
        }
        if let features = rule.features {
            for (key, value) in features where (p.features[key] ?? false) != value { return false }
        }
        return true
    }

    /// Mojang uses `x86` for 32-bit Intel; treat x86/x64 aliases loosely.
    static func archMatches(_ ruleArch: String, _ arch: String) -> Bool {
        if ruleArch == arch { return true }
        let aliases: [String: Set<String>] = ["x86": ["x86", "i386", "i686"], "arm64": ["arm64", "aarch64"], "aarch64": ["arm64", "aarch64"]]
        return aliases[ruleArch]?.contains(arch) ?? false
    }
}
