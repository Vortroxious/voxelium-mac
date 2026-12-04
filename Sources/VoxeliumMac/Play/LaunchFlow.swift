// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Play/LaunchFlow.swift), GPL-3.0; adapted for macOS.
import SwiftUI
import LauncherCore

/// Starting a version from any Play button: the mod check (Fabric/Quilt mods that won't
/// load together), then the shader render-distance check, then `launchVersion`.
@MainActor
final class LaunchFlow: ObservableObject {
    @Published var advice: ShaderLaunchAdvice?
    /// What Fabric or Quilt will refuse; set while the warning is up.
    @Published var modProblems: [ModProblem]?
    private var pendingID: String?

    func play(_ id: String, model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        pendingID = id
        guard let paths = model.paths else { return checkShaders(model: model, minecraft: minecraft, accounts: accounts) }
        Task {
            // Reads every mod jar (and the jars nested in them): off the main thread.
            let problems = await Task.detached { ModCheck.problems(versionID: id, paths: paths) }.value
            guard pendingID == id else { return }
            if problems.isEmpty {
                checkShaders(model: model, minecraft: minecraft, accounts: accounts)
            } else {
                for p in problems { model.log.warning("launch", "Mod problem in \(id): \(p)") }
                modProblems = problems
            }
        }
    }

    func playDespiteMods(model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        guard let id = pendingID else { return }
        model.log.info("launch", "Mod warning for \(id): played anyway")
        checkShaders(model: model, minecraft: minecraft, accounts: accounts)
    }

    private func checkShaders(model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        guard let id = pendingID else { return }
        if let dir = model.gameDirectory(for: id), let found = ShaderLaunchAdvice.check(gameDirectory: dir) {
            model.log.info("launch", "Shader render-distance warning shown for \(id): \(found.shaderPack) at render distance \(found.renderDistance)")
            advice = found
        } else {
            start(model: model, minecraft: minecraft, accounts: accounts)
        }
    }

    func lowerAndPlay(model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        guard let id = pendingID else { return }
        if let dir = model.gameDirectory(for: id) {
            do {
                try ShaderLaunchAdvice.applySuggestion(gameDirectory: dir)
                model.log.info("launch", "Render distance lowered to \(ShaderLaunchAdvice.suggestedRenderDistance) for \(id) (shaders on)")
            } catch {
                model.log.error("launch", "Could not change options.txt for \(id): \(error)")
            }
        }
        start(model: model, minecraft: minecraft, accounts: accounts)
    }

    func playAnyway(model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        guard let id = pendingID else { return }
        model.log.info("launch", "Shader render-distance warning for \(id): played anyway at \(advice?.renderDistance ?? 0)")
        start(model: model, minecraft: minecraft, accounts: accounts)
    }

    func cancel(model: LauncherModel) {
        if let id = pendingID { model.log.info("launch", "Shader render-distance warning for \(id): cancelled") }
        pendingID = nil
    }

    func cancelForMods(model: LauncherModel) {
        if let id = pendingID { model.log.info("launch", "Mod warning for \(id): cancelled") }
        pendingID = nil
    }

    private func start(model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
        guard let id = pendingID else { return }
        pendingID = nil
        launchVersion(id, model: model, minecraft: minecraft, accounts: accounts)
    }
}

/// The mod and shader warnings for a page that holds a `LaunchFlow`.
struct LaunchFlowDialogs: ViewModifier {
    @ObservedObject var flow: LaunchFlow
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var minecraft: MinecraftLauncher
    @EnvironmentObject var accounts: AccountModel

    func body(content: Content) -> some View {
        content.alert("These mods won't load together", isPresented: Binding(
            get: { flow.modProblems != nil }, set: { if !$0 { flow.modProblems = nil } })) {
            Button("Play anyway") { flow.playDespiteMods(model: model, minecraft: minecraft, accounts: accounts) }
            Button("Cancel", role: .cancel) { flow.cancelForMods(model: model) }
        } message: {
            Text(modMessage(flow.modProblems ?? []))
        }
        .confirmationDialog("Render distance \(flow.advice?.renderDistance ?? 0) with shaders", isPresented: Binding(
            get: { flow.advice != nil }, set: { if !$0 { flow.advice = nil } }), titleVisibility: .visible) {
            Button("Lower to \(ShaderLaunchAdvice.suggestedRenderDistance) and play") { flow.lowerAndPlay(model: model, minecraft: minecraft, accounts: accounts) }
            Button("Play anyway") { flow.playAnyway(model: model, minecraft: minecraft, accounts: accounts) }
            Button("Cancel", role: .cancel) { flow.cancel(model: model) }
        } message: {
            Text("With the shader pack \(flow.advice?.shaderPack ?? "") on, render distances above \(ShaderLaunchAdvice.comfortableRenderDistance) can use more memory than the game is given (Settings → Game), and the game closes. \(ShaderLaunchAdvice.suggestedRenderDistance)–\(ShaderLaunchAdvice.comfortableRenderDistance) works well.")
        }
    }
}

/// The mod warning's text: the first few problems and what to do about them.
func modMessage(_ problems: [ModProblem]) -> String {
    let shown = problems.prefix(6).map { "• \($0)" }
    let more = problems.count > shown.count ? ["…and \(problems.count - shown.count) more (Settings → Logs)."] : []
    let loader = "The mod loader will stop at start-up. Change the mods under the version's Mods, then play again."
    return (shown + more + ["", loader]).joined(separator: "\n")
}

extension View {
    func launchFlowDialogs(_ flow: LaunchFlow) -> some View { modifier(LaunchFlowDialogs(flow: flow)) }
}

/// How an installed version is named on Voxelium's pages (the same rules as before).
extension InstalledVersion {
    /// Loader installs are named like "fabric-loader-0.19.5-1.21.11", "neoforge-21.1.264"
    /// or "1.20.1-forge-47.4.10"; anything else modded is a modpack named after itself.
    var isModpack: Bool {
        isModded && !id.hasPrefix("fabric-loader-") && !id.hasPrefix("quilt-loader-")
            && !id.hasPrefix("neoforge-") && !id.contains("-forge-")
    }
    var loaderLine: String { "\(loader ?? "Modded") \(base)" }
    var title: String { isModpack ? id : isModded ? loaderLine : id }
    var subtitle: String { isModpack ? "Modpack · \(loaderLine)" : isModded ? id : "Vanilla" }
}

/// A Play control for one version. While a game starts or runs, versions can't be launched.
struct PlayControl<Label: View>: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var minecraft: MinecraftLauncher
    @EnvironmentObject var accounts: AccountModel
    let version: InstalledVersion
    @ObservedObject var flow: LaunchFlow
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button { flow.play(version.id, model: model, minecraft: minecraft, accounts: accounts) } label: { label() }
            .disabled(minecraft.gameActive)
    }
}
