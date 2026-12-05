import Foundation
import Testing
@testable import LauncherCore

@Suite struct ScreenshotFinderTests {
    let fm = FileManager.default

    /// Writes a small file at `path` under `base`, dated `age` seconds ago.
    @discardableResult
    func put(_ path: String, in base: URL, age: TimeInterval) throws -> URL {
        let url = base.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("png".utf8).write(to: url)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }

    @Test func theNewestScreenshotWinsAndOtherFilesAreIgnored() throws {
        let tmp = try TempDir()
        try put("screenshots/2026-12-01_10.00.00.png", in: tmp.url, age: 300)
        let newest = try put("screenshots/2026-12-05_21.00.00.png", in: tmp.url, age: 10)
        try put("screenshots/notes.txt", in: tmp.url, age: 1)
        try put("screenshots/.hidden.png", in: tmp.url, age: 1)
        try fm.createDirectory(at: tmp.url.appendingPathComponent("screenshots/folder.png"), withIntermediateDirectories: true)
        let found = ScreenshotFinder(gameDirectory: tmp.url).latestScreenshot()
        #expect(found?.url.lastPathComponent == newest.lastPathComponent)
        #expect(found?.kind == .screenshot)
    }

    @Test func aMissingFolderFindsNothing() throws {
        let tmp = try TempDir()
        let finder = ScreenshotFinder(gameDirectory: tmp.url.appendingPathComponent("nothing-here"))
        #expect(finder.latestScreenshot() == nil)
        #expect(finder.latestWorldIcon() == nil)
        #expect(ScreenshotFinder.backdrop(preferring: nil, others: []) == nil)
    }

    @Test func theWorldPlayedLastGivesItsIcon() throws {
        let tmp = try TempDir()
        try put("saves/Old/icon.png", in: tmp.url, age: 500)
        try put("saves/Recent/icon.png", in: tmp.url, age: 5)
        try fm.createDirectory(at: tmp.url.appendingPathComponent("saves/NoIcon"), withIntermediateDirectories: true)
        let found = ScreenshotFinder(gameDirectory: tmp.url).latestWorldIcon()
        #expect(found?.url.deletingLastPathComponent().lastPathComponent == "Recent")
        #expect(found?.kind == .worldIcon)
    }

    @Test func theBackdropPrefersTheChosenFolderThenTheNewestScreenshotAnywhere() throws {
        let tmp = try TempDir()
        let chosen = tmp.url.appendingPathComponent("chosen")
        let other = tmp.url.appendingPathComponent("other")
        let third = tmp.url.appendingPathComponent("third")
        try put("saves/World/icon.png", in: chosen, age: 1)
        try put("screenshots/a.png", in: other, age: 100)
        let newer = try put("screenshots/b.png", in: third, age: 50)
        // A screenshot anywhere beats the chosen folder's world icon.
        #expect(ScreenshotFinder.backdrop(preferring: chosen, others: [other, third, chosen])?.url.resolvingSymlinksInPath().path == newer.resolvingSymlinksInPath().path)
        // The chosen folder's own screenshot beats newer ones elsewhere.
        let own = try put("screenshots/own.png", in: chosen, age: 1000)
        #expect(ScreenshotFinder.backdrop(preferring: chosen, others: [other, third])?.url.resolvingSymlinksInPath().path == own.resolvingSymlinksInPath().path)
        // Without any screenshot, the chosen folder's world icon comes first.
        let bare = tmp.url.appendingPathComponent("bare")
        let icon = try put("saves/Mine/icon.png", in: bare, age: 900)
        try put("saves/Theirs/icon.png", in: tmp.url.appendingPathComponent("bare2"), age: 1)
        #expect(ScreenshotFinder.backdrop(preferring: bare, others: [tmp.url.appendingPathComponent("bare2")])?.url.resolvingSymlinksInPath().path == icon.resolvingSymlinksInPath().path)
    }
}
