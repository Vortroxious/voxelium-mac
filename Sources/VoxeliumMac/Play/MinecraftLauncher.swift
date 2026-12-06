// The Mac counterpart of Voxelium for iOS's MinecraftLauncher (App/Voxelium/MinecraftLauncher.swift,
// GPL-3.0): the same states for the Play page, but the game runs as its own Java process.
import Foundation
import LauncherCore

@MainActor
final class MinecraftLauncher: ObservableObject {
    enum State: Equatable {
        case idle
        case starting(String)
        case running(String)
        case finished(ok: Bool, message: String)
    }

    @Published private(set) var state: State = .idle
    /// The running game's output, newest last (Settings → Logs shows the launcher log;
    /// the game-ended sheet shows these lines).
    @Published private(set) var gameLines: [String] = []
    @Published private(set) var lastLogFile: URL?
    /// The version being started or run (or that ran last), so its Play button shows the state.
    @Published private(set) var activeVersion: String?
    /// How far a countable start-up step is (0–1), when there is one; nil otherwise.
    @Published private(set) var startProgress: Double?
    private var game: GameProcess?
    private let log = Logger.shared

    var gameActive: Bool {
        switch state {
        case .starting, .running: true
        default: false
        }
    }

    func launch(versionID: String, paths: AppPaths, settings: LauncherSettings, accounts: AccountModel,
                backend: GLBackend = .appleGL) async {
        guard !gameActive else { return }
        gameLines = []
        activeVersion = versionID
        startProgress = nil
        guard accounts.account != nil else {
            state = .finished(ok: false, message: "Sign in with your Microsoft account in Accounts to play.")
            return
        }
        state = .starting("Checking your Microsoft sign-in…")
        let identity: LaunchIdentity
        do {
            identity = try await accounts.launchIdentity()
        } catch {
            state = .finished(ok: false, message: "Microsoft sign-in: \(error)")
            log.error("launch", "Microsoft token refresh failed: \(error)")
            return
        }

        let launcher = GameLauncher(paths: paths)
        do {
            state = .starting("Preparing \(versionID)…")
            let prepared = try await launcher.prepare(
                versionID: versionID, identity: identity, maxMemoryMB: settings.maxMemoryMB, backend: backend,
                extraJVM: settings.jvmArguments(for: versionID)
            ) { event in
                Task { @MainActor in
                    switch event {
                    case .status(let s): self.state = .starting(s)
                    case .installingJava(let pkg):
                        self.startProgress = nil
                        self.state = .starting("Downloading Java \(pkg.major) (\(pkg.vendor.rawValue))…")
                    case .progress(let done, let total):
                        self.startProgress = total > 0 ? Double(done) / Double(total) : nil
                    }
                }
            }
            startProgress = nil
            state = .starting("Starting Minecraft \(versionID)…")
            let game = try launcher.start(prepared) { line in
                Task { @MainActor in self.append(line) }
            }
            self.game = game
            lastLogFile = game.logFile
            state = .running("Minecraft \(versionID) is running (\(backend.displayName), Java \(prepared.java.majorVersion)).")
            let status = await game.waitForExit()
            self.game = nil
            log.info("launch", "Minecraft \(versionID) exited with status \(status)")
            state = status == 0
                ? .finished(ok: true, message: "Minecraft \(versionID) closed.")
                : .finished(ok: false, message: Self.explain(status: status, lines: game.recentLines))
        } catch {
            log.error("launch", "Could not start \(versionID): \(error)")
            state = .finished(ok: false, message: String(describing: error))
        }
    }

    /// Asks the running game to quit.
    func stop() { game?.terminate() }

    private func append(_ line: String) {
        gameLines.append(line)
        if gameLines.count > GameProcess.tailLines { gameLines.removeFirst(gameLines.count - GameProcess.tailLines) }
    }

    /// A short reason for an exit, from the game's last lines.
    static func explain(status: Int32, lines: [String]) -> String {
        let hint = lines.last { $0.contains("Exception") || $0.contains("Error") || $0.contains("FATAL") }
        return "Minecraft stopped with exit code \(status)." + (hint.map { " Last error: \($0.trimmingCharacters(in: .whitespaces).prefix(240))" } ?? "")
    }
}
