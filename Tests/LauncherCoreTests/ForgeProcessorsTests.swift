import Foundation
import Testing
@testable import LauncherCore

@Suite struct ForgeProcessorsTests {
    @Test func parsesThePlanForgeInstallerWrites() throws {
        let plan = """
        processor installertools DOWNLOAD_MOJMAPS
        jar /l/installertools.jar
        cp /l/a.jar
        cp /l/b.jar
        arg --task
        arg DOWNLOAD_MOJMAPS
        arg --output
        arg /v/client mappings.txt
        out /v/client mappings.txt -
        end
        processor binarypatcher
        jar /l/binarypatcher.jar
        arg --clean
        out /v/patched.jar 0123abcd
        end

        """
        let list = try ForgeProcessors.parse(plan)
        #expect(list.count == 2)
        #expect(list[0].name == "installertools DOWNLOAD_MOJMAPS")
        #expect(list[0].classpath == ["/l/a.jar", "/l/b.jar"])
        #expect(list[0].args == ["--task", "DOWNLOAD_MOJMAPS", "--output", "/v/client mappings.txt"])
        // Paths with spaces keep them; the checksum is the last word.
        #expect(list[0].outputs.map(\.0) == ["/v/client mappings.txt"] && list[0].outputs.map(\.1) == ["-"])
        #expect(list[1].outputs.map(\.1) == ["0123abcd"])
    }

    @Test func refusesABrokenPlan() {
        #expect(throws: ForgeProcessors.Failure.badPlan("'jar' outside a processor")) {
            try ForgeProcessors.parse("jar /x.jar\nend\n")
        }
        #expect(throws: ForgeProcessors.Failure.badPlan("unknown key 'run'")) {
            try ForgeProcessors.parse("processor p\nrun x\nend\n")
        }
    }

    @Test func outputsAreCheckedBySHA1() throws {
        let dir = try TempDir()
        let file = dir.url.appendingPathComponent("out.bin")
        try Data("hello".utf8).write(to: file)
        let sha = FileHash.sha1(of: Data("hello".utf8))
        var p = ForgeProcessors.Processor(name: "p")
        p.outputs = [(file.path, sha.uppercased())]
        #expect(ForgeProcessors.outputsValid(p))
        p.outputs = [(file.path, "-")]
        #expect(ForgeProcessors.outputsValid(p))
        p.outputs = [(file.path, String(repeating: "0", count: 40))]
        #expect(!ForgeProcessors.outputsValid(p))
        p.outputs = [(dir.url.appendingPathComponent("missing").path, "-")]
        #expect(!ForgeProcessors.outputsValid(p))
    }

    @Test func readsMainClassFromTheManifest() throws {
        let dir = try TempDir()
        let meta = dir.url.appendingPathComponent("META-INF", isDirectory: true)
        try FileManager.default.createDirectory(at: meta, withIntermediateDirectories: true)
        try Data("Manifest-Version: 1.0\r\nMain-Class: net.neoforged.Tool\r\n\r\n".utf8)
            .write(to: meta.appendingPathComponent("MANIFEST.MF"))
        let jar = dir.url.appendingPathComponent("tool.jar")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = dir.url
        zip.arguments = ["-q", "-r", jar.path, "META-INF"]
        try zip.run()
        zip.waitUntilExit()
        #expect(try ForgeProcessors.mainClass(of: jar.path) == "net.neoforged.Tool")
    }
}
