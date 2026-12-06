import Foundation
import Testing
@testable import LauncherCore

@Suite struct JVMArgumentsTests {
    @Test func splitsLikeAShellForPlainWords() throws {
        #expect(try JVMArguments.split("") == [])
        #expect(try JVMArguments.split("  -XX:+UseZGC   -Dfoo=bar\n") == ["-XX:+UseZGC", "-Dfoo=bar"])
        #expect(try JVMArguments.split(#"-Dname="two words" -Dq='a b'"#) == ["-Dname=two words", "-Dq=a b"])
        #expect(try JVMArguments.split(#"-Dpath=a\ b -Dx="say \"hi\"""#) == ["-Dpath=a b", #"-Dx=say "hi""#])
        #expect(try JVMArguments.split(#"-Dempty="""#) == ["-Dempty="])
        #expect(throws: JVMArguments.Problem.unclosedQuote) { try JVMArguments.split(#"-Dx="open"#) }
        #expect(throws: JVMArguments.Problem.unclosedQuote) { try JVMArguments.split(#"-Dx=\"#) }
    }

    @Test func onlyOptionsThatDontChangeWhatJavaRuns() throws {
        #expect(try JVMArguments.parse("-Xmx8G -XX:+UseG1GC -Dfml.earlyprogresswindow=false") ==
                ["-Xmx8G", "-XX:+UseG1GC", "-Dfml.earlyprogresswindow=false"])
        #expect(throws: JVMArguments.Problem.notAnOption("UseZGC")) { try JVMArguments.parse("-Xmx4G UseZGC") }
        #expect(throws: JVMArguments.Problem.notAllowed("-cp")) { try JVMArguments.parse("-cp other.jar") }
        #expect(throws: JVMArguments.Problem.notAllowed("-jar")) { try JVMArguments.parse("-jar x.jar") }
        #expect(throws: JVMArguments.Problem.notAllowed("--module-path")) { try JVMArguments.parse("--module-path=/x") }
        // An option that only starts like a reserved one is fine.
        #expect(try JVMArguments.parse("-javaagent:/a.jar") == ["-javaagent:/a.jar"])
    }

    @Test func settingsKeepTextPerVersionAndTolerateOldFiles() throws {
        var s = LauncherSettings()
        #expect(s.jvmArguments(for: "1.21.11") == [])
        s.setJVMArguments("  -XX:+UseZGC -Dx=\"a b\" ", for: "1.21.11")
        s.setJVMArguments("-Dbroken=\"", for: "26.3")
        #expect(s.jvmArgumentsText(for: "1.21.11") == "-XX:+UseZGC -Dx=\"a b\"")
        #expect(s.jvmArguments(for: "1.21.11") == ["-XX:+UseZGC", "-Dx=a b"])
        // Text with a problem gives no arguments, so the game still starts.
        #expect(s.jvmArguments(for: "26.3") == [])
        s.setJVMArguments("   ", for: "26.3")
        #expect(s.versionJVMArguments.keys.sorted() == ["1.21.11"])

        let back = try JSONDecoder().decode(LauncherSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        let old = try JSONDecoder().decode(LauncherSettings.self, from: Data(#"{"playerName":"P"}"#.utf8))
        #expect(old.versionJVMArguments.isEmpty)
        let damaged = try JSONDecoder().decode(LauncherSettings.self, from: Data(#"{"playerName":"Q","versionJVMArguments":7}"#.utf8))
        #expect(damaged.playerName == "Q" && damaged.versionJVMArguments.isEmpty)
    }

    @Test func theVersionsArgumentsComeAfterVoxeliumsAndBeforeMinecrafts() throws {
        let plan = LaunchPlan(mainClass: "M", classpath: [], jvmArguments: ["-cp", "a.jar"], gameArguments: ["--username", "S"],
                              requiredJavaMajor: 21, missingFiles: [])
        let java = JavaRuntime(name: "t", home: URL(fileURLWithPath: "/rt"), javaVersion: "21", majorVersion: 21, osName: nil, osArch: nil, libjvm: nil)
        let cmd = try GameCommandBuilder.command(plan: plan, java: java, gameDirectory: URL(fileURLWithPath: "/g"), maxMemoryMB: 4096,
                                                 backendJVM: ["-Dorg.lwjgl.opengl.libname=/l"], userJVM: ["-Xmx8G", "-XX:+UseZGC"],
                                                 baseEnvironment: [:])
        #expect(cmd.arguments == ["-Xmx4096m", "-Xms1024m", "-Dorg.lwjgl.opengl.libname=/l", "-Xmx8G", "-XX:+UseZGC",
                                  "-cp", "a.jar", "M", "--username", "S"])
    }
}
