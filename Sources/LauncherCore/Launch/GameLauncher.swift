import Foundation

/// Everything between "Play" and a running game: resolve the version, check its
/// files, pick (or install) Java, plan and build the command, start it.
public struct GameLauncher: Sendable {
    public let paths: AppPaths
    public var javaDownloads = JavaDownloads()
    public var transport: HTTPTransport = URLSessionTransport()
    public var planner: LaunchPlanner
    /// The GL layer for the VXGL backends (`GLLayer.locate()` by default).
    public var layer: GLLayer? = GLLayer.locate()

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
        /// A step that can be counted: `completed` of `total` done (the mod loader's
        /// first-launch set-up). Steps without a count only send `status`.
        case progress(completed: Int, total: Int)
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
        setUpLoader: Bool = true,
        extraJVM: [String] = [],
        onEvent: (@Sendable (Event) -> Void)? = nil
    ) async throws -> Prepared {
        let resolved = try VersionResolver(paths: paths).resolve(versionID)
        // Modded versions keep their mods, packs and saves in their own folder; vanilla
        // versions share the game folder (as Voxelium for iOS).
        let gameDir = resolved.isModded ? try paths.instanceDir(versionID) : paths.gameDir
        let plan = try planner.plan(version: resolved.info, identity: identity, resolution: resolution, gameDirectory: gameDir)
        try Self.check(backend: backend, for: resolved.info)
        let backendConfig = try backend.configuration(
            layer: layer, shaderCache: paths.shaderCacheDir.appendingPathComponent(backend.rawValue, isDirectory: true))
        let java = try await self.java(major: Self.javaMajor(for: resolved.info), installIfMissing: installJava, onEvent: onEvent)
        // Forge/NeoForge: their installer processors run once, before the first launch.
        if let loaderPlan = ForgeLaunch.processorPlan(for: resolved, paths: paths) {
            if setUpLoader && !ForgeInstaller.processorsDone(loaderPlan) {
                onEvent?(.status("Setting up the mod loader (first launch only)…"))
                let log = paths.logsDir.appendingPathComponent("loader-setup-\(versionID).log")
                try await ForgeProcessors.run(plan: loaderPlan, java: java, log: log) { i, n, name in
                    onEvent?(.status("Setting up the mod loader: step \(i) of \(n) (\(name))…"))
                    onEvent?(.progress(completed: i - 1, total: n))
                }
            }
            // FML's early loading window is a second GLFW window and context made on
            // another thread; on the GL layer the game's window is the only one.
            if backend.needsLayer { try ForgeLaunch.disableEarlyWindow(gameDirectory: gameDir) }
        }
        let command = try GameCommandBuilder.command(
            plan: plan, java: java, gameDirectory: gameDir, maxMemoryMB: maxMemoryMB,
            backendJVM: backendConfig.jvm, backendEnvironment: backendConfig.environment,
            backendGameArguments: backend.gameArguments(for: resolved.info), userJVM: extraJVM)
        return Prepared(version: resolved, plan: plan, java: java, command: command,
                        secrets: [identity.accessToken])
    }

    /// The VXGL layer reaches the game through its window library: the patched GLFW
    /// (up to 1.21.x) or SDL3 (26.x). LWJGL 2 versions have neither.
    public static func check(backend: GLBackend, for version: VersionInfo) throws {
        guard backend.needsLayer else { return }
        if GameWindowLibrary(version) == .other {
            throw GameLauncherError.backendNeedsLWJGL3(backend: backend, version: version.id)
        }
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
    case layerMissing
    case backendNeedsLWJGL3(backend: GLBackend, version: String)
    public var description: String {
        switch self {
        case .layerMissing: "Voxelium's GL layer isn't in this build. Choose Apple OpenGL 4.1 in Settings → Renderer."
        case .backendNeedsLWJGL3(let backend, let version):
            "\(version) uses LWJGL 2, which \(backend.shortName) doesn't support. Choose Apple OpenGL 4.1 in Settings → Renderer, or play 1.13 or newer."
        }
    }
}
