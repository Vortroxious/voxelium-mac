// From Voxelium for iOS (zalithios 218ba52, Sources/VoxeliumCore/Launch/GameFilePlanner.swift), GPL-3.0.
import Foundation

/// Decides which libraries a version needs on this launcher and which files
/// must be downloaded to install it.
public struct GameFilePlanner: Sendable {
    public let paths: AppPaths
    public let platform: RulePlatform

    public init(paths: AppPaths, platform: RulePlatform = .current) {
        self.paths = paths
        self.platform = platform
    }

    /// On iOS every LWJGL library was replaced by the app's own build. On the Mac
    /// Mojang's LWJGL and natives are used as shipped, so nothing is replaced; the
    /// GL layer is chosen at launch with `-Dorg.lwjgl.opengl.libname` instead.
    public static func isReplacedByLauncher(_ library: Library) -> Bool { false }

    /// 1.19+ natives jars (`group:artifact:version:natives-macos[-arm64]`) go on the
    /// classpath, where LWJGL finds and extracts its own natives. Older versions'
    /// `natives` map entries (LWJGL 2 / 3.2, x86_64 only) are not supported yet.
    static func isClasspathNative(_ library: Library) -> Bool {
        library.natives == nil && (library.coordinate?.classifier?.hasPrefix("natives-") ?? false)
    }

    /// Java (non-native) libraries for the classpath, de-duplicated by
    /// group:artifact:classifier with the later entry winning (mod loader
    /// convention), in manifest order.
    public func classpathLibraries(of version: VersionInfo) -> [Library] {
        var order: [String] = []
        var byKey: [String: Library] = [:]
        for lib in version.libraries {
            guard RuleEvaluator.allows(lib.rules, on: platform), !lib.isNative || Self.isClasspathNative(lib), !Self.isReplacedByLauncher(lib) else { continue }
            let key = lib.coordinate?.key ?? lib.name
            if byKey[key] == nil { order.append(key) }
            byKey[key] = lib
        }
        return order.compactMap { byKey[$0] }
    }

    /// Everything needed to install `version` except assets objects (which
    /// require the asset index to be downloaded first; see `assetItems`).
    public func installItems(for version: VersionInfo) throws -> [DownloadItem] {
        var items: [DownloadItem] = []
        if let client = version.downloads?.client {
            items.append(DownloadItem(url: client.url, destination: try paths.clientJar(version.clientJarID), sha1: client.sha1, size: client.size))
        }
        for lib in classpathLibraries(of: version) {
            // Forge/NeoForge files their installer's processors create on first launch.
            guard let a = lib.artifact, !a.isProducedByInstaller, let path = a.path ?? lib.coordinate?.path else { continue }
            items.append(DownloadItem(url: a.url, destination: try paths.library(path), sha1: a.sha1, size: a.size))
        }
        if let idx = version.assetIndex {
            items.append(DownloadItem(url: idx.url, destination: try paths.assetIndex(idx.id), sha1: idx.sha1, size: idx.size))
        }
        if let cfg = version.logging?.client, let id = cfg.file.id {
            items.append(DownloadItem(url: cfg.file.url, destination: try paths.resolve("log_configs/\(id)", in: paths.assetsDir), sha1: cfg.file.sha1, size: cfg.file.size))
        }
        return items
    }

    public func assetItems(for index: AssetIndex, base: URL = AssetIndex.resourceBase) throws -> [DownloadItem] {
        try index.uniqueObjects.map {
            DownloadItem(url: AssetIndex.url(for: $0, base: base), destination: try paths.assetObject(hash: $0.hash), sha1: $0.hash, size: $0.size)
        }
    }
}
