// From Voxelium for iOS (zalithios 218ba52, Tests/VoxeliumCoreTests/PlannerTests.swift), GPL-3.0.
import Foundation
import Testing
@testable import LauncherCore

@Suite struct PlannerTests {
    // Expected counts were computed independently with a Python script over the
    // same fixtures, evaluating rules as osx/arm64 (docs/ENGINEERING_LOG.md, M1).
    // On the Mac, Mojang's LWJGL and its natives-macos jars stay on the classpath.
    @Test func classpathLibrariesForModernVersion() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.20.1"))
        let libs = GameFilePlanner(paths: tmp.paths).classpathLibraries(of: v)
        #expect(libs.count == 58)
        #expect(libs.first?.name == "ca.weblite:java-objc-bridge:1.1")
        #expect(libs.filter(\.isNative).count == 14)
        #expect(libs.contains { $0.name == "org.lwjgl:lwjgl:3.3.1:natives-macos-arm64" })
        #expect(!libs.contains { $0.name.hasSuffix("natives-linux") || $0.name.hasSuffix("natives-windows") })
    }

    @Test func classpathLibrariesForLegacyVersion() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.12.2"))
        #expect(GameFilePlanner(paths: tmp.paths).classpathLibraries(of: v).count == 32)
    }

    @Test func laterDuplicateLibraryWins() throws {
        let tmp = try TempDir()
        let json = #"{"id":"x","mainClass":"M","libraries":[{"name":"a:b:1"},{"name":"c:d:1"},{"name":"a:b:2"}]}"#
        let v = try VersionInfo.decode(Data(json.utf8))
        let names = GameFilePlanner(paths: tmp.paths).classpathLibraries(of: v).map(\.name)
        #expect(names == ["a:b:2", "c:d:1"])
    }

    @Test func libraryWithoutDownloadsDerivesURLFromMavenRepo() throws {
        let json = #"{"name":"net.fabricmc:fabric-loader:0.16.0","url":"https://maven.fabricmc.net/"}"#
        let lib = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
        #expect(lib.artifact?.url.absoluteString == "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.16.0/fabric-loader-0.16.0.jar")
        #expect(lib.artifact?.sha1 == nil)
    }

    @Test func installItemsIncludeClientIndexAndLogging() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.20.1"))
        let items = try GameFilePlanner(paths: tmp.paths).installItems(for: v)
        #expect(items.count == 58 + 3)
        let client = try #require(items.first { $0.destination.lastPathComponent == "1.20.1.jar" })
        #expect(client.sha1 == "0c3ec587af28e5a785c0b4a7b8a30f9a8f78f838")
        #expect(items.contains { $0.destination.path.hasSuffix("assets/indexes/5.json") })
        #expect(items.allSatisfy { $0.destination.path.hasPrefix(tmp.paths.root.path) })
    }

    @Test func assetItemsUseHashLayout() throws {
        let tmp = try TempDir()
        let idx = try AssetIndex.decode(Fixture.data("assetindex-5"))
        let items = try GameFilePlanner(paths: tmp.paths).assetItems(for: idx)
        #expect(items.count == 3575)
        let one = try #require(items.first)
        let hash = try #require(one.sha1)
        #expect(one.destination.path.hasSuffix("assets/objects/\(hash.prefix(2))/\(hash)"))
    }

    @Test func launchPlanModern() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.20.1"))
        let plan = try LaunchPlanner(paths: tmp.paths).plan(version: v, identity: LaunchIdentity.test("Steve"))
        #expect(plan.mainClass == "net.minecraft.client.main.Main")
        #expect(plan.requiredJavaMajor == 17)
        #expect(plan.classpath.count == 59)
        #expect(plan.missingFiles.count == 59)
        #expect(plan.jvmArguments.contains("-XstartOnFirstThread"))   // the JSON's osx rule
        let joined = (plan.jvmArguments + plan.gameArguments).joined(separator: " ")
        #expect(!joined.contains("${"))
        #expect(plan.gameArguments.contains("Steve"))
        #expect(!plan.gameArguments.contains("--demo"))
        #expect(!plan.gameArguments.contains("--width"))
        #expect(plan.jvmArguments.contains { $0.hasPrefix("-Dlog4j.configurationFile=") })
    }

    @Test func launchPlanCustomResolution() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.20.1"))
        let plan = try LaunchPlanner(paths: tmp.paths).plan(version: v, identity: LaunchIdentity.test("Steve"), resolution: (1280, 720))
        let i = try #require(plan.gameArguments.firstIndex(of: "--width"))
        #expect(plan.gameArguments[i + 1] == "1280")
    }

    @Test func launchPlanLegacy() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Fixture.data("1.12.2"))
        let plan = try LaunchPlanner(paths: tmp.paths).plan(version: v, identity: LaunchIdentity.test("Steve"))
        #expect(plan.requiredJavaMajor == 8)
        #expect(plan.jvmArguments.contains("-cp"))
        #expect(!plan.gameArguments.joined().contains("${"))
    }

    @Test func modLoaderProfilesAreRejectedExplicitly() throws {
        let tmp = try TempDir()
        let v = try VersionInfo.decode(Data(#"{"id":"fabric","inheritsFrom":"1.20.1","mainClass":"M","libraries":[]}"#.utf8))
        #expect(throws: LaunchPlanError.inheritanceNotSupported("fabric")) {
            try LaunchPlanner(paths: tmp.paths).plan(version: v, identity: LaunchIdentity.test("Steve"))
        }
    }

    @Test func substitutionKeepsUnknownPlaceholders() {
        #expect(LaunchPlanner.substitute("a${x}b${y}c", ["x": "1"]) == "a1b${y}c")
        #expect(LaunchPlanner.substitute("${unterminated", [:]) == "${unterminated")
        #expect(LaunchPlanner.substitute("plain", [:]) == "plain")
    }
}

/// A stand-in Microsoft identity for planner tests (no offline accounts exist on the Mac).
extension LaunchIdentity {
    static func test(_ name: String) -> LaunchIdentity {
        LaunchIdentity(playerName: name, uuid: "0123456789abcdef0123456789abcdef", accessToken: "test-token", userType: "msa")
    }
}
