import Foundation
import Testing
@testable import LauncherCore

@Suite struct JavaDownloadsTests {
    // Shapes copied from the live APIs on 2026-12-03 (Temurin 25.0.5.1+2, Zulu 8.0.514).
    @Test func temurinPicksTheTarball() async throws {
        let http = MockHTTP()
        http.on("https://api.adoptium.net/v3/assets/latest/25/hotspot?architecture=aarch64", 200, [[
            "release_name": "jdk-25.0.5.1+2",
            "binary": ["package": ["name": "OpenJDK25U-jre_aarch64_mac_hotspot_25.0.5.1_2.tar.gz",
                                   "link": "https://github.com/adoptium/temurin25-binaries/releases/download/jdk-25.0.5.1%2B2/OpenJDK25U-jre_aarch64_mac_hotspot_25.0.5.1_2.tar.gz",
                                   "checksum": "70ADBB3CE5CF", "size": 56303568]],
        ]])
        let p = try await JavaDownloads(http: http).latest(major: 25, arch: .arm64)
        #expect(p.vendor == .temurin && p.release == "jdk-25.0.5.1+2" && p.sha256 == "70adbb3ce5cf")
        #expect(p.size == 56303568 && p.directoryName == "temurin-25-jre")
        #expect(http.requests.first?.url?.query?.contains("image_type=jre&os=mac") == true)
    }

    @Test func java8OnAppleSiliconIsZuluNewest() async throws {
        let http = MockHTTP()
        http.on("https://api.azul.com/metadata/v1/zulu/packages/?java_version=8", 200, [
            ["package_uuid": "old", "java_version": [8, 0, 492], "distro_version": [8, 94, 0, 17]],
            ["package_uuid": "new", "java_version": [8, 0, 514], "distro_version": [8, 98, 0, 201]],
        ])
        http.on("https://api.azul.com/metadata/v1/zulu/packages/new", 200, [
            "download_url": "https://cdn.azul.com/zulu/bin/zulu8.98.0.201-ca-jre8.0.514-macosx_aarch64.tar.gz",
            "name": "zulu8.98.0.201-ca-jre8.0.514-macosx_aarch64.tar.gz",
            "sha256_hash": "1731820C", "size": 40179300,
        ])
        let p = try await JavaDownloads(http: http).latest(major: 8, arch: .arm64)
        #expect(p.vendor == .zulu && p.release == "zulu8.98.0.201-ca-jre8.0.514" && p.sha256 == "1731820c")
        #expect(p.directoryName == "zulu-8-jre")
    }

    @Test func missingRuntimeIsReported() async {
        let http = MockHTTP()
        http.on("https://api.adoptium.net/v3/assets/latest/9/", 404, [String: Any]())
        await #expect(throws: JavaDownloadError.notFound(major: 9)) { try await JavaDownloads(http: http).latest(major: 9, arch: .arm64) }
    }

    /// A tarball laid out like Temurin's (`jdk-…-jre/Contents/Home/{release,bin/java}`)
    /// installs with its Java home at `runtimes/<name>/`, found by RuntimeCatalog.
    @Test func installsAndCatalogFindsIt() async throws {
        let tmp = try TempDir()
        let src = tmp.url.appendingPathComponent("src/jdk-25.0.5.1+2-jre/Contents/Home", isDirectory: true)
        try FileManager.default.createDirectory(at: src.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try "JAVA_VERSION=\"25.0.5\"\nOS_NAME=\"Darwin\"\nOS_ARCH=\"aarch64\"\n".write(to: src.appendingPathComponent("release"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\n".write(to: src.appendingPathComponent("bin/java"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: src.appendingPathComponent("bin/java").path)
        let tgz = tmp.url.appendingPathComponent("jre.tar.gz")
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-czf", tgz.path, "-C", tmp.url.appendingPathComponent("src").path, "jdk-25.0.5.1+2-jre"]
        try tar.run(); tar.waitUntilExit()
        let data = try Data(contentsOf: tgz)

        let url = URL(string: "https://example.invalid/jre.tar.gz")!
        let transport = MockTransport()
        transport.enqueue(url, .ok(data))
        let pkg = JavaPackage(vendor: .temurin, major: 25, release: "jdk-25.0.5.1+2", url: url, sha256: FileHash.sha256(of: data), size: nil)
        let runtimes = tmp.paths.runtimesDir
        let home = try await JavaInstaller(runtimesDir: runtimes, transport: transport).install(pkg)
        #expect(home.lastPathComponent == "temurin-25-jre")
        let found = RuntimeCatalog(directory: runtimes).discover()
        #expect(found.map(\.majorVersion) == [25] && found.first?.osArch == "aarch64")
        // No staging folders left behind.
        #expect(try FileManager.default.contentsOfDirectory(atPath: runtimes.path) == ["temurin-25-jre"])

        // A wrong checksum is refused before anything is unpacked.
        transport.enqueue(url, .ok(data))
        let bad = JavaPackage(vendor: .temurin, major: 21, release: "x", url: url, sha256: "00", size: nil)
        await #expect(throws: JavaDownloadError.self) { try await JavaInstaller(runtimesDir: runtimes, transport: transport).install(bad) }
        #expect(!FileManager.default.fileExists(atPath: runtimes.appendingPathComponent("temurin-21-jre").path))
    }
}

@Suite struct GameProcessTests {
    func runtime(_ major: Int) -> JavaRuntime {
        JavaRuntime(name: "t", home: URL(fileURLWithPath: "/rt"), javaVersion: "\(major)", majorVersion: major, osName: nil, osArch: nil, libjvm: nil)
    }

    @Test func commandOrderAndEnvironment() throws {
        let plan = LaunchPlan(mainClass: "net.minecraft.client.main.Main", classpath: [], jvmArguments: ["-XstartOnFirstThread", "-cp", "a.jar"],
                              gameArguments: ["--accessToken", "secret-token", "--username", "Steve"], requiredJavaMajor: 21, missingFiles: [])
        let cmd = try GameCommandBuilder.command(plan: plan, java: runtime(21), gameDirectory: URL(fileURLWithPath: "/g"), maxMemoryMB: 4096,
                                                 backendJVM: ["-Dx=1"], backendEnvironment: ["A": "1"],
                                                 baseEnvironment: ["PATH": "/usr/bin", "JAVA_TOOL_OPTIONS": "-Xmx1m"])
        #expect(cmd.executable.path == "/rt/bin/java")
        #expect(cmd.arguments == ["-Xmx4096m", "-Xms1024m", "-Dx=1", "-XstartOnFirstThread", "-cp", "a.jar",
                                  "net.minecraft.client.main.Main", "--accessToken", "secret-token", "--username", "Steve"])
        #expect(cmd.environment == ["PATH": "/usr/bin", "JAVA_HOME": "/rt", "A": "1"])
        #expect(!cmd.redacted(secrets: ["secret-token"]).contains("secret-token"))
    }

    @Test func refusesMissingFilesAndOldJava() {
        let missing = LaunchPlan(mainClass: "M", classpath: [], jvmArguments: [], gameArguments: [], requiredJavaMajor: 25, missingFiles: [URL(fileURLWithPath: "/x.jar")])
        #expect(throws: GameCommandError.missingFiles([URL(fileURLWithPath: "/x.jar")])) {
            try GameCommandBuilder.command(plan: missing, java: runtime(25), gameDirectory: URL(fileURLWithPath: "/g"), maxMemoryMB: 2048)
        }
        let ok = LaunchPlan(mainClass: "M", classpath: [], jvmArguments: [], gameArguments: [], requiredJavaMajor: 25, missingFiles: [])
        #expect(throws: GameCommandError.javaTooOld(needed: 25, found: 21)) {
            try GameCommandBuilder.command(plan: ok, java: runtime(21), gameDirectory: URL(fileURLWithPath: "/g"), maxMemoryMB: 2048)
        }
    }

    @Test func capturesOutputAndExitStatus() async throws {
        let tmp = try TempDir()
        let cmd = GameCommand(executable: URL(fileURLWithPath: "/bin/sh"),
                              arguments: ["-c", "echo one; echo two >&2; printf three; exit 3"],
                              environment: [:], workingDirectory: tmp.url.appendingPathComponent("game"))
        let log = tmp.url.appendingPathComponent("logs/game.log")
        let game = GameProcess(command: cmd, logFile: log)
        let seen = Lines()
        try game.start { seen.add($0) }
        #expect(await game.waitForExit() == 3)
        #expect(Set(game.recentLines) == ["one", "two", "three"])
        #expect(Set(seen.all) == ["one", "two", "three"])
        let text = try String(contentsOf: log, encoding: .utf8)
        #expect(text.contains("one\n") && text.contains("two\n") && text.hasSuffix("three"))
        #expect(await game.waitForExit() == 3)   // a second wait returns at once
    }

    final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ s: String) { lock.withLock { lines.append(s) } }
        var all: [String] { lock.withLock { lines } }
    }
}

@Suite struct Log4jLinesTests {
    @Test func eventsBecomeReadableLines() {
        var p = Log4jLines()
        let xml = """
        <log4j:Event logger="net.minecraft.client.Minecraft" timestamp="1796294806104" level="INFO" thread="Render thread">
          <log4j:Message><![CDATA[Backend library: LWJGL version 3.4.3+4]]></log4j:Message>
        </log4j:Event>
        Plain JVM output
        <log4j:Event logger="x" timestamp="1" level="ERROR" thread="main">
          <log4j:Message><![CDATA[Boom]]></log4j:Message>
          <log4j:Throwable><![CDATA[java.lang.IllegalStateException: bad
        \tat a.b(C.java:1)
        ]]></log4j:Throwable>
        </log4j:Event>
        """
        let out = xml.split(separator: "\n", omittingEmptySubsequences: false).flatMap { p.feed(String($0)) }
        #expect(out == ["[INFO] Render thread: Backend library: LWJGL version 3.4.3+4", "Plain JVM output",
                        "[ERROR] main: Boom", "java.lang.IllegalStateException: bad", "\tat a.b(C.java:1)", ""])
    }
}
