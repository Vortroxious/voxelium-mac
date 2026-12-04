import Foundation
import Testing
@testable import LauncherCore

@Suite struct ModCheckTests {
    let env = ModCheck.Environment(loader: "fabric", loaderVersion: "0.20.1", minecraftVersion: "26.3")

    /// A mod jar holding `fabric.mod.json` (and any nested jars).
    func fabricJar(_ json: [String: Any], nested: [(String, Data)] = []) throws -> Data {
        let tmp = try TempDir()
        let entries = [("fabric.mod.json", try JSONSerialization.data(withJSONObject: json))] + nested
        return try Data(contentsOf: try storedZip(entries, to: tmp.url.appendingPathComponent("m.jar")))
    }

    func modsFolder(_ jars: [String: Data]) throws -> TempDir {
        let tmp = try TempDir()
        for (name, data) in jars { try data.write(to: tmp.url.appendingPathComponent(name)) }
        return tmp
    }

    // The pair that failed on 2026-12-04: Sodium 0.9.3 breaks every Iris up to 1.12.0.
    func sodium(_ version: String) throws -> Data {
        try fabricJar(["id": "sodium", "name": "Sodium", "version": "\(version)+mc26.3",
                       "depends": ["minecraft": "26.3.x", "fabricloader": ">=0.16.0", "fabric-api-base": "*"],
                       // As the real jars: 0.9.2 breaks Iris <=1.11.2, 0.9.3 Iris <=1.12.0.
                       "breaks": ["iris": version == "0.9.3" ? "<=1.12.0" : "<=1.11.2", "embeddium": "*"],
                       "jars": [["file": "META-INF/jars/fabric-api-base.jar"]]],
                      nested: [("META-INF/jars/fabric-api-base.jar",
                                try fabricJar(["id": "fabric-api-base", "version": "2.0.6+fcdff87f02"]))])
    }

    func iris(_ version: String) throws -> Data {
        try fabricJar(["id": "iris", "name": "Iris", "version": "\(version)+mc26.3",
                       "depends": ["fabricloader": ">=0.12.3", "sodium": ["0.9.x"]]])
    }

    @Test func sodium093BreaksIris1117() throws {
        let dir = try modsFolder(["sodium.jar": try sodium("0.9.3"), "iris.jar": try iris("1.11.7")])
        let problems = ModCheck.problems(modsDirectory: dir.url, environment: env)
        #expect(problems.map(\.kind) == [.breaks])
        #expect(problems.first?.description == "Sodium 0.9.3+mc26.3 doesn't work with Iris 1.11.7+mc26.3 (it marks Iris <=1.12.0 as incompatible).")
        #expect(problems.first?.files == ["sodium.jar", "iris.jar"])
    }

    @Test func sodium092WithIrisIsFine() throws {
        let dir = try modsFolder(["sodium.jar": try sodium("0.9.2"), "iris.jar": try iris("1.11.7")])
        #expect(ModCheck.problems(modsDirectory: dir.url, environment: env).isEmpty)
    }

    @Test func missingAndWrongVersions() throws {
        let dir = try modsFolder(["iris.jar": try iris("1.11.7"),
                                  "old.jar": try fabricJar(["id": "old", "name": "Old", "version": "1.0",
                                                            "depends": ["minecraft": "~1.21.11", "fabricloader": ">=0.99"]])])
        let lines = Set(ModCheck.problems(modsDirectory: dir.url, environment: env).map(\.description))
        #expect(lines == ["Iris 1.11.7+mc26.3 needs sodium 0.9.x, which isn't installed.",
                          "Old 1.0 needs Minecraft ~1.21.11, but Minecraft 26.3 is installed.",
                          "Old 1.0 needs fabricloader >=0.99, but fabricloader 0.20.1 is installed."])
    }

    @Test func providedNestedAndBuiltinIDsCount() throws {
        // fabric-api provides "fabric"; nested modules satisfy other mods; MixinExtras ships with the loader.
        let api = try fabricJar(["id": "fabric-api", "version": "0.141.0+26.3", "provides": ["fabric"],
                                 "jars": [["file": "META-INF/jars/rendering.jar"]]],
                                nested: [("META-INF/jars/rendering.jar", try fabricJar(["id": "fabric-rendering-v1", "version": "5.1.0"]))])
        let user = try fabricJar(["id": "user", "version": "1.0",
                                  "depends": ["fabric": "*", "fabric-rendering-v1": ">=5", "mixinextras": ">=0.4", "java": ">=21"]])
        let dir = try modsFolder(["api.jar": api, "user.jar": user])
        #expect(ModCheck.problems(modsDirectory: dir.url, environment: env).isEmpty)
    }

    @Test func disabledJarsAndDuplicates() throws {
        let dir = try modsFolder(["a.jar": try iris("1.11.7"), "b.jar": try iris("1.11.6"),
                                  "sodium.jar.disabled": try sodium("0.9.3")])
        let problems = ModCheck.problems(modsDirectory: dir.url, environment: env)
        #expect(Set(problems.map(\.kind)) == [.duplicate, .missing])
        #expect(problems.contains { $0.description == "Iris is in the mods folder twice: a.jar, b.jar." })
    }

    @Test func snapshotsAndUnreadableVersionsAreLetThrough() throws {
        let snapshot = ModCheck.Environment(loader: "fabric", loaderVersion: "0.20.1", minecraftVersion: "26.4-snapshot-2")
        let odd = try fabricJar(["id": "odd", "version": "${version}", "depends": ["minecraft": "26.3.x"]])
        let user = try fabricJar(["id": "user", "version": "1", "depends": ["odd": ">=2"], "breaks": ["odd": "*"]])
        let dir = try modsFolder(["odd.jar": odd, "user.jar": user])
        #expect(ModCheck.problems(modsDirectory: dir.url, environment: snapshot).isEmpty)
    }

    @Test func quiltMetadata() throws {
        let tmp = try TempDir()
        let q: [String: Any] = ["quilt_loader": ["id": "qmod", "version": "2.0.0", "metadata": ["name": "Q Mod"],
                                                 "depends": ["quilt_loader", ["id": "org.example:needed", "versions": ">=1.0"],
                                                             ["id": "maybe", "optional": true]],
                                                 "breaks": [["id": "iris", "versions": "<1.12"]]]]
        let jar = try storedZip([("quilt.mod.json", try JSONSerialization.data(withJSONObject: q))], to: tmp.url.appendingPathComponent("q.jar"))
        let dir = try modsFolder(["q.jar": try Data(contentsOf: jar), "iris.jar": try iris("1.11.7")])
        let quilt = ModCheck.Environment(loader: "quilt", loaderVersion: "0.29.0", minecraftVersion: "26.3")
        let lines = Set(ModCheck.problems(modsDirectory: dir.url, environment: quilt).map(\.description))
        #expect(lines == ["Q Mod 2.0.0 needs needed >=1.0, which isn't installed.",
                          "Q Mod 2.0.0 doesn't work with Iris 1.11.7+mc26.3 (it marks Iris <1.12 as incompatible).",
                          "Iris 1.11.7+mc26.3 needs sodium 0.9.x, which isn't installed."])
    }

    @Test func fabricVersionRanges() {
        func m(_ range: String, _ v: String) -> Bool? { VersionRange.matchesAny([range], v) }
        #expect(m("*", "1.0") == true)
        #expect(m("0.9.x", "0.9.3+mc26.3") == true && m("0.9.x", "0.10.0") == false)
        #expect(m("26.3.x", "26.3") == true)
        #expect(m("<=1.12.0", "1.11.7+mc26.3") == true && m("<=1.12.0", "1.12.1") == false)
        #expect(m(">=0.16.0", "0.20.1") == true && m(">0.20.1", "0.20.1") == false)
        #expect(m("^1.2.3", "1.9.0") == true && m("^1.2.3", "2.0.0") == false)
        #expect(m("~1.2.3", "1.2.9") == true && m("~1.2.3", "1.3.0") == false)
        #expect(m(">=1.0 <2.0", "1.5") == true && m(">=1.0 <2.0", "2.0") == false)
        #expect(m("1.0.0", "1.0") == true)
        // Pre-releases come before their release.
        #expect(m("<2.0.2-1.21.2", "2.0.2-1.21.1") == true && m("<2.0.2", "2.0.2-beta") == true && m("<2.0.2", "2.0.2") == false)
        #expect(m("<=3.4.0-fabric", "3.4.0") == false)
        // Unreadable versions or ranges: unknown, not a problem.
        #expect(m(">=1.0", "${version}") == nil && m(">=x.y", "1.0") == nil)
        #expect(VersionRange.matchesAny(["<1.0", "1.5.x"], "1.5.2") == true)
    }
}
