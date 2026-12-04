import Foundation

/// Checks a Fabric or Quilt version's mods against each other before launch, the way
/// the loader will: `depends` (missing mods, wrong versions, wrong Minecraft) and
/// `breaks`. Without it the player only sees an exit code 1 (Sodium 0.9.3 with Iris
/// 1.11.7 on 26.3: docs/KNOWN_ISSUES.md). Forge and NeoForge are not checked; their
/// own error screen names the mod. Anything this can't read is let through: the check
/// may miss a problem, but should not invent one.
public enum ModCheck {
    /// The loader and game a version's mods will run on.
    public struct Environment: Sendable, Equatable {
        /// "fabric" or "quilt".
        public var loader: String
        public var loaderVersion: String?
        /// The vanilla version id; only checked when it is a plain release ("26.3", "1.21.11").
        public var minecraftVersion: String?

        public init(loader: String, loaderVersion: String?, minecraftVersion: String?) {
            self.loader = loader
            self.loaderVersion = loaderVersion
            self.minecraftVersion = minecraftVersion
        }

        /// Fabric or Quilt from the version's libraries; nil for vanilla, Forge and NeoForge.
        public init?(_ resolved: ResolvedVersion) {
            func version(of prefix: String) -> String? {
                resolved.info.libraries.lazy.map(\.name).first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
            }
            if let v = version(of: "org.quiltmc:quilt-loader:") {
                self.init(loader: "quilt", loaderVersion: v, minecraftVersion: resolved.baseVersionID)
            } else if let v = version(of: "net.fabricmc:fabric-loader:") {
                self.init(loader: "fabric", loaderVersion: v, minecraftVersion: resolved.baseVersionID)
            } else {
                return nil
            }
        }
    }

    /// The problems with an installed version's mods; empty when there are none, or
    /// when the version isn't Fabric or Quilt.
    public static func problems(versionID: String, paths: AppPaths) -> [ModProblem] {
        guard let resolved = try? VersionResolver(paths: paths).resolve(versionID), resolved.isModded,
              let env = Environment(resolved), let dir = try? paths.instanceDir(versionID) else { return [] }
        return problems(modsDirectory: dir.appendingPathComponent(ContentKind.mods.folderName, isDirectory: true), environment: env)
    }

    /// The problems with the switched-on jars in `modsDirectory`.
    public static func problems(modsDirectory: URL, environment: Environment) -> [ModProblem] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: modsDirectory.path) else { return [] }
        var mods: [Mod] = []
        for name in names.sorted() where name.lowercased().hasSuffix(".jar") && !name.hasPrefix(".") {
            guard let zip = try? ZipReader(url: modsDirectory.appendingPathComponent(name)) else { continue }
            mods += Mod.read(zip, file: name, topLevel: true, depth: 0)
        }
        return problems(mods: mods, environment: environment)
    }

    static func problems(mods: [Mod], environment env: Environment) -> [ModProblem] {
        var result: [ModProblem] = []
        // Two jars with the same mod id in the mods folder: the loader refuses both.
        let topLevel = Dictionary(grouping: mods.filter(\.topLevel), by: \.id)
        for (_, dupes) in topLevel where dupes.count > 1 {
            result.append(ModProblem(kind: .duplicate, mod: dupes[0].name, modVersion: nil, other: dupes[0].name, otherVersion: nil,
                                     requirement: "", files: dupes.map(\.file).sorted()))
        }
        // Nested copies of the same id: the loader keeps the newest.
        var chosen: [String: Mod] = [:]
        for mod in mods {
            if let current = chosen[mod.id], !Self.isNewer(mod, than: current) { continue }
            chosen[mod.id] = mod
        }
        var provided: [String: Mod] = [:]
        for mod in chosen.values { for p in mod.provides where chosen[p] == nil { provided[p] = mod } }
        func installed(_ id: String) -> Mod? { chosen[id] ?? provided[id] }
        func builtin(_ id: String) -> (known: Bool, version: String?) {
            switch id {
            case "minecraft":
                let mc = env.minecraftVersion
                return (true, mc.flatMap { $0.allSatisfy { $0.isNumber || $0 == "." } ? $0 : nil })
            case "fabricloader", "fabric-loader": return (true, env.loader == "fabric" ? env.loaderVersion : nil)
            case "quilt_loader": return (env.loader == "quilt", env.loaderVersion)
            // Java's version, and MixinExtras (bundled with Fabric Loader 0.15+ and Quilt).
            case "java", "mixinextras": return (true, nil)
            default: return (false, nil)
            }
        }

        for mod in chosen.values.sorted(by: { ($0.topLevel ? 0 : 1, $0.name) < ($1.topLevel ? 0 : 1, $1.name) }) {
            for (dep, ranges) in mod.depends.sorted(by: { $0.key < $1.key }) where dep != mod.id {
                let b = builtin(dep)
                if b.known {
                    if let v = b.version, let ok = VersionRange.matchesAny(ranges, v), !ok {
                        result.append(ModProblem(kind: .wrongVersion, mod: mod.name, modVersion: mod.version, other: dep == "minecraft" ? "Minecraft" : dep,
                                                 otherVersion: v, requirement: ranges.joined(separator: " or "), files: [mod.file]))
                    }
                    continue
                }
                guard let other = installed(dep) else {
                    result.append(ModProblem(kind: .missing, mod: mod.name, modVersion: mod.version, other: dep, otherVersion: nil,
                                             requirement: ranges.joined(separator: " or "), files: [mod.file]))
                    continue
                }
                if let v = other.version, let ok = VersionRange.matchesAny(ranges, v), !ok {
                    result.append(ModProblem(kind: .wrongVersion, mod: mod.name, modVersion: mod.version, other: other.name,
                                             otherVersion: v, requirement: ranges.joined(separator: " or "), files: [mod.file, other.file]))
                }
            }
            for (bad, ranges) in mod.breaks.sorted(by: { $0.key < $1.key }) where bad != mod.id {
                guard let other = installed(bad), let v = other.version, VersionRange.matchesAny(ranges, v) == true else { continue }
                result.append(ModProblem(kind: .breaks, mod: mod.name, modVersion: mod.version, other: other.name,
                                         otherVersion: v, requirement: ranges.joined(separator: " or "), files: [mod.file, other.file]))
            }
        }
        // One line per problem: a mod nested in two jars can repeat one.
        var seen = Set<String>()
        return result.filter { seen.insert($0.description).inserted }
    }

    static func isNewer(_ a: Mod, than b: Mod) -> Bool {
        guard let va = a.version.flatMap(ModVersion.init), let vb = b.version.flatMap(ModVersion.init) else { return a.topLevel && !b.topLevel }
        return va > vb
    }

    /// One mod read from a jar (or a jar inside it).
    struct Mod: Sendable, Equatable {
        var id: String
        var name: String
        var version: String?
        var file: String
        var topLevel: Bool
        /// Mod id → version ranges, any of which will do.
        var depends: [String: [String]] = [:]
        var breaks: [String: [String]] = [:]
        var provides: [String] = []

        /// The mod in `zip` and the mods nested in it (Fabric `jars`, Quilt `jars`).
        static func read(_ zip: ZipReader, file: String, topLevel: Bool, depth: Int) -> [Mod] {
            var nested: [String] = []
            var mod: Mod?
            if let data = try? zip.read("quilt.mod.json"), let j = ContentManager.jsonObject(data), let q = j["quilt_loader"] as? [String: Any],
               let id = q["id"] as? String {
                let meta = q["metadata"] as? [String: Any] ?? [:]
                var m = Mod(id: id, name: meta["name"] as? String ?? id, version: q["version"] as? String, file: file, topLevel: topLevel)
                m.depends = quiltList(q["depends"])
                m.breaks = quiltList(q["breaks"])
                m.provides = (q["provides"] as? [Any] ?? []).compactMap { ($0 as? String) ?? ($0 as? [String: Any])?["id"] as? String }.map(quiltID)
                nested = (q["jars"] as? [String]) ?? []
                mod = m
            } else if let data = try? zip.read("fabric.mod.json"), let j = ContentManager.jsonObject(data), let id = j["id"] as? String {
                var m = Mod(id: id, name: j["name"] as? String ?? id, version: j["version"] as? String, file: file, topLevel: topLevel)
                m.depends = fabricMap(j["depends"])
                m.breaks = fabricMap(j["breaks"])
                m.provides = j["provides"] as? [String] ?? []
                nested = (j["jars"] as? [[String: Any]] ?? []).compactMap { $0["file"] as? String }
                mod = m
            }
            guard var mod else { return [] }
            // A nested mod is listed under the jar the player sees.
            if !topLevel { mod.file = file }
            var all = [mod]
            if depth < 3 {
                for path in nested {
                    guard let data = try? zip.read(path, limit: 64 << 20), let inner = try? ZipReader(data: data) else { continue }
                    all += read(inner, file: file, topLevel: false, depth: depth + 1)
                }
            }
            return all
        }

        /// Fabric: `"id": "range"` or `"id": ["range", "range"]`.
        static func fabricMap(_ any: Any?) -> [String: [String]] {
            guard let dict = any as? [String: Any] else { return [:] }
            var out: [String: [String]] = [:]
            for (id, value) in dict {
                if let s = value as? String { out[id] = [s] } else if let a = value as? [String] { out[id] = a.isEmpty ? ["*"] : a }
            }
            return out
        }

        /// Quilt: `["id", {"id": …, "versions": …, "optional": …}]`. Optional entries,
        /// `unless` and version objects (`any`/`all`) are left out.
        static func quiltList(_ any: Any?) -> [String: [String]] {
            var out: [String: [String]] = [:]
            for item in any as? [Any] ?? [] {
                if let s = item as? String { out[quiltID(s)] = ["*"]; continue }
                guard let o = item as? [String: Any], let id = o["id"] as? String,
                      o["optional"] as? Bool != true, o["unless"] == nil else { continue }
                if let v = o["versions"] as? String { out[quiltID(id)] = [v] }
                else if let a = o["versions"] as? [String] { out[quiltID(id)] = a.isEmpty ? ["*"] : a }
                else if o["versions"] == nil { out[quiltID(id)] = ["*"] }
            }
            return out
        }

        /// "org.example:mymod" → "mymod".
        static func quiltID(_ s: String) -> String { s.split(separator: ":").last.map(String.init) ?? s }
    }
}

/// Something the loader will refuse at start-up.
public struct ModProblem: Sendable, Equatable, CustomStringConvertible {
    public enum Kind: Sendable, Equatable {
        /// `mod` needs `other`, which isn't installed.
        case missing
        /// `mod` needs `other` in `requirement`, and `otherVersion` is installed.
        case wrongVersion
        /// `mod` lists `other` (at `otherVersion`) as incompatible.
        case breaks
        /// The same mod twice in the mods folder.
        case duplicate
    }

    public let kind: Kind
    public let mod: String
    public let modVersion: String?
    public let other: String
    public let otherVersion: String?
    public let requirement: String
    /// The jars involved, as named in the mods folder.
    public let files: [String]

    public var description: String {
        let m = [mod, modVersion].compactMap { $0 }.joined(separator: " ")
        let o = [other, otherVersion].compactMap { $0 }.joined(separator: " ")
        switch kind {
        case .missing:
            return "\(m) needs \(other)\(requirement == "*" ? "" : " \(requirement)"), which isn't installed."
        case .wrongVersion:
            return "\(m) needs \(other) \(requirement), but \(o) is installed."
        case .breaks:
            return "\(m) doesn't work with \(o) (it marks \(other) \(requirement) as incompatible)."
        case .duplicate:
            return "\(mod) is in the mods folder twice: \(files.joined(separator: ", "))."
        }
    }
}

/// A mod version as Fabric reads it ("0.9.3+mc26.3" → 0.9.3; "1.21-4.5" → 1.21 pre-release
/// 4.5). Versions that aren't of this form give nil and are not compared.
public struct ModVersion: Comparable, Sendable {
    let core: [Int]
    /// Pre-release identifiers; nil for a release.
    let pre: [String]?

    public init?(_ string: String) {
        var s = Substring(string)
        if let plus = s.firstIndex(of: "+") { s = s[..<plus] }
        var pre: [String]?
        if let dash = s.firstIndex(of: "-") {
            pre = s[s.index(after: dash)...].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            s = s[..<dash]
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        var core: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isNumber), let n = Int(p) else { return nil }
            core.append(n)
        }
        guard !core.isEmpty else { return nil }
        self.core = core
        self.pre = pre
    }

    init(core: [Int], pre: [String]?) {
        self.core = core
        self.pre = pre
    }

    public static func == (a: ModVersion, b: ModVersion) -> Bool { !(a < b) && !(b < a) }

    public static func < (a: ModVersion, b: ModVersion) -> Bool {
        for i in 0 ..< max(a.core.count, b.core.count) {
            let x = i < a.core.count ? a.core[i] : 0, y = i < b.core.count ? b.core[i] : 0
            if x != y { return x < y }
        }
        switch (a.pre, b.pre) {
        case (nil, nil), (nil, _?): return false
        case (_?, nil): return true
        case let (pa?, pb?):
            for i in 0 ..< min(pa.count, pb.count) where pa[i] != pb[i] {
                switch (Int(pa[i]), Int(pb[i])) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return pa[i] < pb[i]
                }
            }
            return pa.count < pb.count
        }
    }
}

/// Fabric's version ranges: `*`, `=`, `>=`, `>`, `<=`, `<`, `^` (same major), `~` (same
/// minor), `1.2.x` wildcards, several separated by spaces (all must hold).
public enum VersionRange {
    /// Whether `version` is in any of `ranges`; nil when something can't be read.
    public static func matchesAny(_ ranges: [String], _ version: String) -> Bool? {
        guard let v = ModVersion(version) else { return nil }
        var unknown = false
        for r in ranges {
            switch matches(r, v) {
            case true?: return true
            case nil: unknown = true
            case false?: break
            }
        }
        return unknown ? nil : false
    }

    static func matches(_ range: String, _ v: ModVersion) -> Bool? {
        let terms = range.split(whereSeparator: \.isWhitespace)
        if terms.isEmpty { return true }
        for term in terms {
            guard let ok = matchesTerm(String(term), v) else { return nil }
            if !ok { return false }
        }
        return true
    }

    static func matchesTerm(_ term: String, _ v: ModVersion) -> Bool? {
        if term == "*" { return true }
        var op = ""
        var rest = Substring(term)
        for candidate in [">=", "<=", ">", "<", "=", "^", "~"] where rest.hasPrefix(candidate) {
            op = candidate
            rest = rest.dropFirst(candidate.count)
            break
        }
        if rest == "*" { return true }
        // "1.2.x": everything that starts 1.2 (Fabric: >=1.2.0- <1.3.0-).
        let core = rest.split(separator: "+").first.map(String.init) ?? String(rest)
        let pieces = core.split(separator: "-", maxSplits: 1).first?.split(separator: ".").map(String.init) ?? []
        if let w = pieces.firstIndex(where: { ["x", "X", "*"].contains($0) }) {
            guard op.isEmpty || op == "=" else { return nil }
            let prefix = pieces[..<w].compactMap { Int($0) }
            guard prefix.count == w else { return nil }
            return prefix.enumerated().allSatisfy { i, n in (i < v.core.count ? v.core[i] : 0) == n }
        }
        guard let bound = ModVersion(String(rest)) else { return nil }
        switch op {
        case "", "=": return v == bound
        case ">=": return v >= bound
        case ">": return v > bound
        case "<=": return v <= bound
        case "<": return v < bound
        case "^": return v >= bound && (v.core.first ?? 0) == (bound.core.first ?? 0)
        case "~":
            func minor(_ x: ModVersion) -> Int { x.core.count > 1 ? x.core[1] : 0 }
            return v >= bound && (v.core.first ?? 0) == (bound.core.first ?? 0) && minor(v) == minor(bound)
        default: return nil
        }
    }
}
