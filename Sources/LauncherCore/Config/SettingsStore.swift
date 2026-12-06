// From Voxelium for iOS (zalithios 218ba52, Sources/VoxeliumCore/Config/SettingsStore.swift), GPL-3.0.
import Foundation

/// Launcher settings persisted as JSON. Never stores credentials; account
/// tokens belong in the Keychain (not implemented yet).
public struct LauncherSettings: Codable, Sendable, Equatable {
    public var selectedVersion: String?
    public var playerName: String
    public var maxMemoryMB: Int
    public var showSnapshots: Bool
    public var downloadConcurrency: Int
    /// Game render resolution as a fraction of the screen's native pixels (0.25–1).
    public var renderScale: Double
    /// Launch with the signed-in Microsoft account (when there is one) instead of the offline profile.
    public var useMicrosoftAccount: Bool
    /// Adjust the render scale so Minecraft shows its largest interface (hotbar); see
    /// `effectiveRenderScale`. On by default.
    public var largeInterface: Bool
    /// How the game draws: Apple's OpenGL 4.1 or the Voxelium GL layer (Settings → Renderer).
    /// The default for every version without its own choice in `versionRenderers`.
    public var glBackend: GLBackend
    /// Renderers chosen for single versions (version ID → backend), set in a version's
    /// Settings tab. A version not listed uses `glBackend`.
    public var versionRenderers: [String: GLBackend]
    /// Java arguments typed for single versions (version ID → text), set in a version's
    /// Settings tab; see `JVMArguments`.
    public var versionJVMArguments: [String: String]

    public static let renderScaleRange: ClosedRange<Double> = 0.25...1.0

    public init(selectedVersion: String? = nil, playerName: String = "Player", maxMemoryMB: Int = 4096, showSnapshots: Bool = false, downloadConcurrency: Int = 8, renderScale: Double = 0.5, useMicrosoftAccount: Bool = true, largeInterface: Bool = true, glBackend: GLBackend = .appleGL, versionRenderers: [String: GLBackend] = [:], versionJVMArguments: [String: String] = [:]) {
        self.selectedVersion = selectedVersion
        self.playerName = playerName
        self.maxMemoryMB = maxMemoryMB
        self.showSnapshots = showSnapshots
        self.downloadConcurrency = downloadConcurrency
        self.renderScale = renderScale
        self.useMicrosoftAccount = useMicrosoftAccount
        self.largeInterface = largeInterface
        self.glBackend = glBackend
        self.versionRenderers = versionRenderers
        self.versionJVMArguments = versionJVMArguments
    }

    /// The renderer a version starts with: its own choice, else the default.
    public func renderer(for versionID: String) -> GLBackend {
        versionRenderers[versionID] ?? glBackend
    }

    /// Sets a version's own renderer; nil goes back to the default.
    public mutating func setRenderer(_ backend: GLBackend?, for versionID: String) {
        versionRenderers[versionID] = backend
    }

    /// Tolerates missing keys so older files keep loading after new fields are added.
    public init(from decoder: Decoder) throws {
        let d = LauncherSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedVersion = try c.decodeIfPresent(String.self, forKey: .selectedVersion)
        playerName = try c.decodeIfPresent(String.self, forKey: .playerName) ?? d.playerName
        maxMemoryMB = try c.decodeIfPresent(Int.self, forKey: .maxMemoryMB) ?? d.maxMemoryMB
        showSnapshots = try c.decodeIfPresent(Bool.self, forKey: .showSnapshots) ?? d.showSnapshots
        downloadConcurrency = try c.decodeIfPresent(Int.self, forKey: .downloadConcurrency) ?? d.downloadConcurrency
        renderScale = try c.decodeIfPresent(Double.self, forKey: .renderScale) ?? d.renderScale
        useMicrosoftAccount = try c.decodeIfPresent(Bool.self, forKey: .useMicrosoftAccount) ?? d.useMicrosoftAccount
        largeInterface = try c.decodeIfPresent(Bool.self, forKey: .largeInterface) ?? d.largeInterface
        // An unknown backend (from a newer build) falls back to the default.
        glBackend = (try? c.decodeIfPresent(GLBackend.self, forKey: .glBackend)) ?? d.glBackend
        // Per entry: a backend this build doesn't know drops that entry only.
        let raw = (try? c.decodeIfPresent([String: String].self, forKey: .versionRenderers)) ?? nil
        versionRenderers = (raw ?? [:]).compactMapValues(GLBackend.init(rawValue:))
        versionJVMArguments = ((try? c.decodeIfPresent([String: String].self, forKey: .versionJVMArguments)) ?? nil) ?? [:]
    }

    /// The render scale the game window really uses (mirrors `vxEffectiveRenderScale` in
    /// `VXGLFW.m`). Minecraft's auto GUI scale is the largest k with framebuffer height/k
    /// ≥ 240 (and width/k ≥ 320), so a framebuffer just over a multiple of 240 px tall shows
    /// the biggest interface the screen allows. With `largeInterface`, the requested scale
    /// snaps to the nearest such resolution with k ≥ 3, and is never below k = 3's.
    /// `gameWidth`/`gameHeight` are the game area in points; `nativeScale` is pixels per point.
    public static func effectiveRenderScale(requested: Double, largeInterface: Bool,
                                            gameWidth: Double, gameHeight: Double, nativeScale: Double) -> Double {
        guard largeInterface, gameHeight > 0 else { return requested }
        let h = gameHeight * nativeScale, w = gameWidth * nativeScale
        var best = requested, bestDiff = Double.infinity
        for k in 3...16 {
            let rk = (240.0 * Double(k) + 1) / h
            if rk > 1 || w * rk / Double(k) < 320 { break }
            if k == 3 && requested <= rk { return rk }
            let diff = abs(rk - requested) - (rk >= requested ? 1e-6 : 0)
            if diff < bestDiff { bestDiff = diff; best = rk }
        }
        return best
    }
}

public struct SettingsStore: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }
    public init(paths: AppPaths) { self.url = paths.configDir.appendingPathComponent("settings.json") }

    /// Returns defaults when the file is missing. A corrupt file is moved
    /// aside (settings.json.corrupt) and defaults are returned.
    public func load(log: Logger = .shared) -> LauncherSettings {
        guard let data = try? Data(contentsOf: url) else { return LauncherSettings() }
        do {
            return try JSONDecoder().decode(LauncherSettings.self, from: data)
        } catch {
            log.error("settings", "Corrupt settings file, resetting: \(error)")
            let aside = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            return LauncherSettings()
        }
    }

    public func save(_ settings: LauncherSettings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(settings).write(to: url, options: .atomic)
    }
}
