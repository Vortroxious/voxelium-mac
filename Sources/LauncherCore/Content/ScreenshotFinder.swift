// Voxelium for Mac: the picture behind the Play page.
import Foundation

/// Finds the user's own picture of a game folder for the Play page's backdrop: the newest
/// screenshot (F2 in the game, `screenshots/*.png`), else the icon of the world played last
/// (`saves/<world>/icon.png`, which Minecraft writes when a world is left). Only reads files
/// the game wrote on this Mac.
public struct ScreenshotFinder: Sendable {
    public enum Kind: Sendable, Hashable { case screenshot, worldIcon }

    public struct Found: Sendable, Hashable {
        public let url: URL
        public let kind: Kind
        public let date: Date
    }

    public let gameDirectory: URL

    public init(gameDirectory: URL) { self.gameDirectory = gameDirectory }

    /// The newest screenshot in this game folder.
    public func latestScreenshot(fileManager fm: FileManager = .default) -> Found? {
        let dir = gameDirectory.appendingPathComponent("screenshots", isDirectory: true)
        return Self.newest(Self.files(in: dir, fileManager: fm).filter { $0.pathExtension.lowercased() == "png" },
                           kind: .screenshot, fileManager: fm)
    }

    /// The icon of the world in this folder that was written last.
    public func latestWorldIcon(fileManager fm: FileManager = .default) -> Found? {
        let saves = gameDirectory.appendingPathComponent("saves", isDirectory: true)
        let icons = Self.files(in: saves, fileManager: fm).map { $0.appendingPathComponent("icon.png") }
            .filter { fm.fileExists(atPath: $0.path) }
        return Self.newest(icons, kind: .worldIcon, fileManager: fm)
    }

    /// The backdrop for the first folder, else the newest across the others: a screenshot
    /// wins over a world icon wherever it is.
    public static func backdrop(preferring first: URL?, others: [URL], fileManager fm: FileManager = .default) -> Found? {
        let firstFinder = first.map { ScreenshotFinder(gameDirectory: $0) }
        var seen = Set<String>()
        let rest = others.filter { $0.standardizedFileURL.path != first?.standardizedFileURL.path }
            .filter { seen.insert($0.standardizedFileURL.path).inserted }
            .map { ScreenshotFinder(gameDirectory: $0) }
        if let shot = firstFinder?.latestScreenshot(fileManager: fm) { return shot }
        if let shot = rest.compactMap({ $0.latestScreenshot(fileManager: fm) }).max(by: { $0.date < $1.date }) { return shot }
        if let icon = firstFinder?.latestWorldIcon(fileManager: fm) { return icon }
        return rest.compactMap { $0.latestWorldIcon(fileManager: fm) }.max { $0.date < $1.date }
    }

    private static func files(in dir: URL, fileManager fm: FileManager) -> [URL] {
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                                     options: [.skipsHiddenFiles])) ?? []
    }

    private static func newest(_ urls: [URL], kind: Kind, fileManager fm: FileManager) -> Found? {
        urls.compactMap { url -> Found? in
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let date = attrs[.modificationDate] as? Date else { return nil }
            return Found(url: url, kind: kind, date: date)
        }
        .max { $0.date < $1.date }
    }
}
