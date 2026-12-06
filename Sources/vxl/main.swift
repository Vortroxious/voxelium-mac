// Adapted from Voxelium for iOS (zalithios 218ba52, Sources/voxelium-cli/main.swift), GPL-3.0.
import Foundation
import LauncherCore

// Command-line front end for LauncherCore: install, sign in and launch from a
// terminal. The SwiftUI app uses the same core.

let usage = """
usage: vxl <command> [args] [--root DIR]
  list-versions [--snapshots]        versions from Mojang's manifest
  install <id> [--mirror DIR]...     client, libraries and assets, SHA-1 verified;
                                     --mirror copies verified files from another game folder first
  java                               installed Java runtimes
  java install <major>               newest Temurin (Zulu for 8 on Apple Silicon)
  login                              Microsoft sign-in in your browser (tokens go to the Keychain)
  whoami | logout
  launch <id> [--memory MB] [--dry-run] [--width W --height H] [--backend B]
                                     B: apple-gl (default), zink-kosmickrisp or zink-moltenvk
                                     (the GL layer, from $VXGL_LAYER_DIR or the app's
                                     Frameworks/vxgl)
  loaders <fabric|quilt|forge|neoforge> <mc>   loader builds for a Minecraft version
  install-loader <fabric|quilt|forge|neoforge> <mc> [build]
  setup-loader <id>                  runs a Forge/NeoForge version's installer processors
                                     (otherwise done at its first launch)
  mod-add <id> <modrinth-project>... newest compatible Modrinth version, with its required
                                     dependencies, into the version's mods folder
  pack-add <id> <modrinth-project>... newest Iris shader pack release for the version, into its
                                     shaderpacks folder
  mod-check <id>                     what Fabric/Quilt will refuse: missing mods, wrong
                                     versions, `breaks` (also shown before launch)
  inspect <mods|resourcepacks|shaderpacks> <file>...
Root: --root, else $VXL_ROOT, else ~/Library/Application Support/Voxelium for Mac.
"""

let argv = Array(CommandLine.arguments.dropFirst())
func arg(_ name: String) -> String? {
    guard let i = argv.firstIndex(of: name), i + 1 < argv.count else { return nil }
    return argv[i + 1]
}
func args(_ name: String) -> [String] {
    argv.indices.filter { argv[$0] == name && $0 + 1 < argv.count }.map { argv[$0 + 1] }
}
/// Positional arguments: everything that is not an option or an option's value.
let valued: Set<String> = ["--root", "--mirror", "--memory", "--width", "--height", "--backend"]
let positional: [String] = {
    var out: [String] = [], skip = false
    for a in argv {
        if skip { skip = false; continue }
        if valued.contains(a) { skip = true; continue }
        if a.hasPrefix("--") { continue }
        out.append(a)
    }
    return out
}()

func paths() throws -> AppPaths {
    if let r = arg("--root") ?? ProcessInfo.processInfo.environment["VXL_ROOT"] { return AppPaths(root: URL(fileURLWithPath: r)) }
    return try AppPaths.applicationDefault()
}
func formatBytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
func fail(_ msg: String) -> Never { FileHandle.standardError.write(Data("vxl: \(msg)\n".utf8)); exit(1) }

/// The Modrinth loader id of a modded version (as the app's loader badge).
func loaderID(_ r: ResolvedVersion) -> String? {
    guard r.isModded else { return nil }
    if r.info.mainClass.hasPrefix("net.fabricmc") { return "fabric" }
    if r.info.mainClass.hasPrefix("org.quiltmc") { return "quilt" }
    if r.chain.contains(where: { $0.hasPrefix("neoforge-") }) { return "neoforge" }
    if r.chain.contains(where: { $0.contains("-forge-") }) { return "forge" }
    return nil
}

func printReport(_ report: DownloadReport) {
    let counts = report.outcomes.values.reduce(into: [String: Int]()) { c, o in
        switch o {
        case .alreadyValid: c["present", default: 0] += 1
        case .downloaded: c["downloaded", default: 0] += 1
        case .copiedFromMirror: c["from mirror", default: 0] += 1
        }
    }
    print("done: \(counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")), \(report.failures.count) failed")
    for (item, err) in report.failures.prefix(10) { print("  FAIL \(item.destination.lastPathComponent): \(err)") }
}

func progressPrinter() -> @Sendable (GameInstaller.Stage, DownloadProgress) -> Void {
    { stage, p in
        if p.completed % 250 == 0 || p.completed == p.total { print("  [\(stage)] \(p.completed)/\(p.total) failed=\(p.failed)") }
    }
}

Logger.shared.minimumLevel = .warning
guard let command = positional.first else { print(usage); exit(2) }
let rest = Array(positional.dropFirst())

do {
    let p = try paths()
    try p.createLayout()
    var downloader = DownloadManager()
    downloader.mirrors = args("--mirror").map { LocalMirror(sourceRoot: URL(fileURLWithPath: $0), destinationRoot: p.gameDir) }
    let installer = GameInstaller(paths: p, downloader: downloader)
    let accounts = AccountStore()

    switch command {
    case "list-versions":
        let manifest = try await installer.fetchManifest()
        let types: Set<VersionType> = argv.contains("--snapshots") ? [.release, .snapshot] : [.release]
        print("latest release: \(manifest.latest.release), snapshot: \(manifest.latest.snapshot)")
        for v in manifest.versions(of: types).prefix(40) { print("\(v.id)\t\(v.type.rawValue)\t\(v.releaseTime)") }

    case "install":
        guard let id = rest.first else { print(usage); exit(2) }
        let manifest = try await installer.fetchManifest()
        guard let entry = manifest.entry(id: id) else { fail("unknown version \(id)") }
        let version = try await installer.fetchVersion(entry)
        let items = try installer.planner.installItems(for: version)
        print("\(version.id): Java \(GameLauncher.javaMajor(for: version)), \(items.count) game files (\(formatBytes(items.compactMap(\.size).reduce(0, +)))), assets \(formatBytes(version.assetIndex?.totalSize ?? 0))")
        let report = try await installer.install(version, progress: progressPrinter())
        printReport(report)
        if !report.succeeded { exit(1) }

    case "java":
        if rest.first == "install" {
            guard let major = rest.dropFirst().first.flatMap(Int.init) else { print(usage); exit(2) }
            let pkg = try await JavaDownloads().latest(major: major)
            print("installing \(pkg.vendor.rawValue) \(pkg.release) (\(formatBytes(pkg.size ?? 0)))")
            let home = try await JavaInstaller(runtimesDir: p.runtimesDir).install(pkg)
            print("installed at \(home.path)")
        } else {
            let found = RuntimeCatalog(directory: p.runtimesDir).discover()
            if found.isEmpty { print("no runtimes in \(p.runtimesDir.path)") }
            for r in found { print("\(r.majorVersion)\t\(r.javaVersion)\t\(r.osArch ?? "?")\t\(r.home.path)") }
        }

    case "login":
        print("1. Open this page and sign in with your Microsoft account:\n\n\(MicrosoftAuth.liveAuthorizeURL.absoluteString)\n")
        print("2. Your browser ends on a blank login.live.com page. Copy its whole address and paste it here:")
        guard let line = readLine(), let url = URL(string: line.trimmingCharacters(in: .whitespacesAndNewlines)) else { fail("no address pasted") }
        let code = try MicrosoftAuth.liveCode(from: url).get()
        let auth = accounts.auth
        let ms = try await auth.redeemLiveCode(code)
        let account = try await auth.minecraftAccount(from: ms)
        try accounts.save(account)
        print("Signed in as \(account.username). Tokens are in the Keychain (\(AccountStore.service)).")

    case "whoami":
        guard let a = accounts.load() else { print("not signed in"); exit(1) }
        print("\(a.username) (\(a.uuid)), Minecraft token valid until \(a.minecraftTokenExpiry)")

    case "logout":
        try accounts.delete()
        print("signed out")

    case "launch":
        guard let id = rest.first else { print(usage); exit(2) }
        let launcher = GameLauncher(paths: p)
        let identity: LaunchIdentity
        if argv.contains("--dry-run"), accounts.load() == nil {
            identity = LaunchIdentity(playerName: "Player", uuid: "00000000000000000000000000000000", accessToken: "dry-run", userType: "msa")
        } else {
            identity = try await accounts.launchIdentity().identity
        }
        guard let backend = GLBackend(rawValue: arg("--backend") ?? GLBackend.appleGL.rawValue) else {
            fail("unknown backend \(arg("--backend") ?? ""); one of \(GLBackend.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        let size = arg("--width").flatMap(Int.init).flatMap { w in arg("--height").flatMap(Int.init).map { (w, $0) } }
        let extraJVM: [String]
        do { extraJVM = try JVMArguments.parse(arg("--jvm") ?? "") } catch { fail("--jvm: \(error)") }
        let prepared = try await launcher.prepare(
            versionID: id, identity: identity, maxMemoryMB: arg("--memory").flatMap(Int.init) ?? 4096, backend: backend, resolution: size,
            installJava: !argv.contains("--dry-run"), setUpLoader: !argv.contains("--dry-run"), extraJVM: extraJVM
        ) { event in
            switch event {
            case .status(let s): print(s)
            case .installingJava(let pkg): print("installing \(pkg.vendor.rawValue) \(pkg.release)…")
            case .progress: break
            }
        }
        print("Java \(prepared.java.javaVersion) at \(prepared.java.home.path); renderer: \(backend.displayName)")
        for problem in ModCheck.problems(versionID: id, paths: p) { print("warning: \(problem)") }
        if argv.contains("--dry-run") {
            let backendKeys = try backend.configuration(layer: launcher.layer, shaderCache: p.shaderCacheDir).environment.keys
            for key in backendKeys.sorted() { print("\(key)=\(prepared.command.environment[key] ?? "")") }
            print(prepared.command.redacted(secrets: prepared.secrets))
            break
        }
        let game = try launcher.start(prepared) { print($0) }
        print("game started (pid \(game.processIdentifier)), log: \(game.logFile.path)")
        let status = await game.waitForExit()
        print("game exited with status \(status)")
        exit(status)

    case "loaders":
        guard rest.count >= 2, let loader = ModLoader(rawValue: rest[0]) else { print(usage); exit(2) }
        let builds = try await ModLoaderMeta().versions(for: loader, minecraft: rest[1])
        let rec = ModLoaderMeta.recommended(builds)?.version
        for b in builds.prefix(15) { print("\(b.version)\t\(b.stable ? "stable" : "unstable")\(b.version == rec ? "\t(recommended)" : "")") }

    case "install-loader":
        guard rest.count >= 2, let loader = ModLoader(rawValue: rest[0]) else { print(usage); exit(2) }
        let mc = rest[1]
        let build: String
        if rest.count >= 3 { build = rest[2] } else {
            guard let rec = ModLoaderMeta.recommended(try await ModLoaderMeta().versions(for: loader, minecraft: mc)) else { fail("no \(loader) build for \(mc)") }
            build = rec.version
        }
        let (id, report) = try await installer.installLoader(loader, minecraft: mc, version: build, progress: progressPrinter())
        print("\(id):"); printReport(report)
        if !report.succeeded { exit(1) }

    case "setup-loader":
        guard let id = rest.first else { print(usage); exit(2) }
        let resolved = try VersionResolver(paths: p).resolve(id)
        guard let plan = ForgeLaunch.processorPlan(for: resolved, paths: p) else { print("\(id) has nothing to set up"); break }
        if ForgeInstaller.processorsDone(plan) { print("\(id) is set up already"); break }
        let java = try await GameLauncher(paths: p).java(major: GameLauncher.javaMajor(for: resolved.info), installIfMissing: true)
        let log = p.logsDir.appendingPathComponent("loader-setup-\(id).log")
        let start = Date()
        try await ForgeProcessors.run(plan: plan, java: java, log: log) { i, n, name in print("step \(i)/\(n) \(name)") }
        print("\(id) set up in \(Int(Date().timeIntervalSince(start))) s on Java \(java.javaVersion); log: \(log.path)")

    case "mod-add":
        guard rest.count >= 2 else { print(usage); exit(2) }
        let id = rest[0]
        let resolved = try VersionResolver(paths: p).resolve(id)
        guard let loader = loaderID(resolved) else { fail("\(id) has no mod loader") }
        let mc = resolved.baseVersionID
        let manager = ContentManager(gameDirectory: try p.instanceDir(id))
        let modrinth = ModrinthInstaller()
        for project in rest.dropFirst() {
            let versions = try await modrinth.api.versions(project: project, loaders: [loader], gameVersion: mc)
            guard let version = ModrinthAPI.preferred(versions) else { fail("\(project) has no \(loader) build for \(mc)") }
            let installed = try await modrinth.installedProjects(manager, kind: .mods)
            let plan = try await modrinth.plan(version, title: project, kind: .mods, gameVersion: mc, gameLoader: loader,
                                               installed: Set(installed.keys), installedModIDs: manager.installedModIDs())
            if !plan.unavailable.isEmpty { fail("\(project): no build of \(plan.unavailable.joined(separator: ", ")) for \(mc)") }
            let report = try await modrinth.install(plan, kind: .mods, into: manager, replacing: installed)
            for item in plan.items { print("\(item.title) \(item.version.versionNumber)\(item.isDependency ? " (dependency)" : "")") }
            printReport(report)
            if !report.succeeded { exit(1) }
        }
        for problem in ModCheck.problems(versionID: id, paths: p) { print("warning: \(problem)") }

    case "pack-add":
        guard rest.count >= 2 else { print(usage); exit(2) }
        let id = rest[0]
        let resolved = try VersionResolver(paths: p).resolve(id)
        let mc = resolved.baseVersionID
        let manager = ContentManager(gameDirectory: resolved.isModded ? try p.instanceDir(id) : p.gameDir)
        let modrinth = ModrinthInstaller()
        for project in rest.dropFirst() {
            let versions = try await modrinth.api.versions(
                project: project, loaders: ModrinthAPI.loaders(for: .shaderPacks, gameLoader: nil), gameVersion: mc)
            guard let version = ModrinthAPI.preferred(versions) else { fail("\(project) has no Iris build for \(mc)") }
            let installed = try await modrinth.installedProjects(manager, kind: .shaderPacks)
            let plan = try await modrinth.plan(version, title: project, kind: .shaderPacks, gameVersion: mc, gameLoader: nil,
                                               installed: [])
            let report = try await modrinth.install(plan, kind: .shaderPacks, into: manager, replacing: installed)
            print("\(project) \(version.versionNumber)")
            printReport(report)
            if !report.succeeded { exit(1) }
        }

    case "mod-check":
        guard let id = rest.first else { print(usage); exit(2) }
        let problems = ModCheck.problems(versionID: id, paths: p)
        if problems.isEmpty { print("\(id): no mod problems found") }
        for problem in problems { print(problem) }
        if !problems.isEmpty { exit(1) }

    case "inspect":
        guard rest.count >= 2, let kind = ContentKind(rawValue: rest[0]) else { print(usage); exit(2) }
        for path in rest.dropFirst() {
            let item = ContentManager.inspect(URL(fileURLWithPath: path), kind: kind, isFolder: false)
            print("\(item.fileName): name=\(item.name) version=\(item.version ?? "-") loaders=\(item.mod?.loaders.joined(separator: ",") ?? "-") id=\(item.mod?.id ?? "-")")
            if let pr = item.problem { print("  problem: \(pr)") }
        }

    default:
        print(usage)
        exit(2)
    }
} catch {
    fail("\(error)")
}
