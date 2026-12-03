import Foundation

/// How the game draws (PLAN.md §4). M1 has Apple's own OpenGL 4.1 only; the
/// VXGL backends arrive with M2/M3.
public enum GLBackend: String, Sendable, CaseIterable, Codable {
    case appleGL = "apple-gl"

    public var displayName: String {
        switch self {
        case .appleGL: "Apple OpenGL 4.1"
        }
    }

    var jvmArguments: [String] { [] }
    var environment: [String: String] { [:] }
}

/// Everything between "Play" and a running game: resolve the version, check its
/// files, pick (or install) Java, plan and build the command, start it.
public struct GameLauncher: Sendable {
    public let paths: AppPaths
    public var javaDownloads = JavaDownloads()
    public var transport: HTTPTransport = URLSessionTransport()
    public var planner: LaunchPlanner

    public init(paths: AppPaths) {
        self.paths = paths
        planner = LaunchPlanner(paths: paths)
    }

    public struct Prepared: Sendable {
        public let version: ResolvedVersion
        public let plan: LaunchPlan
        public let java: JavaRuntime
        public let command: GameCommand
        /// The token and anything else to hide when the command is shown.
        public let secrets: [String]
    }

    public enum Event: Sendable {
        case status(String)
        case installingJava(JavaPackage)
    }

    /// The Java major to use for a version: the launcher's own runtime that
    /// covers what the version asks for (16 → 17).
    public static func javaMajor(for version: VersionInfo) -> Int {
        let need = GameRuntime.javaMajor(for: version)
        return GameRuntime.java(for: need) ?? need
    }

    /// An installed runtime of exactly that major, or a freshly installed one.
    public func java(major: Int, installIfMissing: Bool, onEvent: (@Sendable (Event) -> Void)? = nil) async throws -> JavaRuntime {
        let catalog = RuntimeCatalog(directory: paths.runtimesDir)
        if let rt = catalog.discover().first(where: { $0.majorVersion == major }) { return rt }
        guard installIfMissing else { throw JavaDownloadError.notFound(major: major) }
        onEvent?(.status("Finding Java \(major)…"))
        let pkg = try await javaDownloads.latest(major: major)
        onEvent?(.installingJava(pkg))
        try await JavaInstaller(runtimesDir: paths.runtimesDir, transport: transport).install(pkg)
        guard let rt = catalog.discover().first(where: { $0.majorVersion == major }) else { throw JavaDownloadError.notFound(major: major) }
        return rt
    }

    public func prepare(
        versionID: String,
        identity: LaunchIdentity,
        maxMemoryMB: Int,
        backend: GLBackend = .appleGL,
        resolution: (width: Int, height: Int)? = nil,
        installJava: Bool = true,
        onEvent: (@Sendable (Event) -> Void)? = nil
    ) async throws -> Prepared {
        let resolved = try VersionResolver(paths: paths).resolve(versionID)
        // Forge/NeoForge need their installer processors run first (ForgeLaunch);
        // that comes with mod-loader support on the Mac, after M1.
        if ForgeLaunch.processorPlan(for: resolved, paths: paths) != nil { throw GameLauncherError.forgeNotYet }
        // Modded versions keep their mods, packs and saves in their own folder; vanilla
        // versions share the game folder (as Voxelium for iOS).
        let gameDir = resolved.isModded ? try paths.instanceDir(versionID) : paths.gameDir
        let plan = try planner.plan(version: resolved.info, identity: identity, resolution: resolution, gameDirectory: gameDir)
        let java = try await self.java(major: Self.javaMajor(for: resolved.info), installIfMissing: installJava, onEvent: onEvent)
        let command = try GameCommandBuilder.command(
            plan: plan, java: java, gameDirectory: gameDir, maxMemoryMB: maxMemoryMB,
            backendJVM: backend.jvmArguments, backendEnvironment: backend.environment)
        return Prepared(version: resolved, plan: plan, java: java, command: command,
                        secrets: [identity.accessToken])
    }

    /// Starts the prepared game, logging to `logs/game-<version>-<time>.log`.
    public func start(_ prepared: Prepared, onLine: (@Sendable (String) -> Void)? = nil) throws -> GameProcess {
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withTime])
            .replacingOccurrences(of: ":", with: "")
        let log = paths.logsDir.appendingPathComponent("game-\(prepared.version.info.id)-\(stamp).log")
        Logger.shared.info("launch", "Starting \(prepared.version.info.id) on Java \(prepared.java.javaVersion): \(prepared.command.redacted(secrets: prepared.secrets))")
        let game = GameProcess(command: prepared.command, logFile: log)
        try game.start(onLine: onLine)
        return game
    }
}

public enum GameLauncherError: Error, Equatable, CustomStringConvertible {
    case forgeNotYet
    public var description: String {
        switch self {
        case .forgeNotYet: "Forge and NeoForge can't be launched on the Mac yet. Fabric, Quilt and vanilla can."
        }
    }
}
