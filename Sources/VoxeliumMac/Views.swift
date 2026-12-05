// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Views.swift), GPL-3.0; adapted for macOS.
import SwiftUI
import LauncherCore

/// Starts Minecraft for an installed version (vanilla or modded).
@MainActor
func launchVersion(_ id: String, model: LauncherModel, minecraft: MinecraftLauncher, accounts: AccountModel) {
    guard let paths = model.paths else { return }
    model.settings.selectedVersion = id  // the Play page's "Last played"
    Task { await minecraft.launch(versionID: id, paths: paths, settings: model.settings, accounts: accounts,
                                     backend: model.settings.renderer(for: id)) }
}
