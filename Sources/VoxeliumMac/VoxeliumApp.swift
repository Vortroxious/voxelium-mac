// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/VoxeliumApp.swift), GPL-3.0; adapted for macOS.
import AppKit
import SwiftUI
import LauncherCore

@main
struct VoxeliumApp: App {
    @NSApplicationDelegateAdaptor(VoxeliumAppDelegate.self) private var appDelegate
    @StateObject private var model = LauncherModel()
    @StateObject private var minecraft = MinecraftLauncher()
    @StateObject private var accounts = AccountModel()
    @StateObject private var updates = UpdateModel()
    @StateObject private var appearance = AppearanceModel()

    var body: some Scene {
        WindowGroup("Voxelium") {
            ContentView()
                .environmentObject(model)
                .environmentObject(minecraft)
                .environmentObject(accounts)
                .environmentObject(updates)
                .environmentObject(appearance)
                .frame(minWidth: 760, minHeight: 560)
                .task {
                    await model.start()
                    await updates.checkIfDue(offline: model.isOffline)
                }
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Go") {
                ForEach(Array(AppTab.allCases.enumerated()), id: \.offset) { i, t in
                    Button(t.title) { NotificationCenter.default.post(name: .voxeliumSelectTab, object: t) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }
            CommandMenu("Game") {
                Button("Stop Minecraft") { minecraft.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!minecraft.gameActive)
            }
        }
    }
}

/// Runs as a regular app (Dock icon, menu bar) even when started from `swift run`.
final class VoxeliumAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The four places of the sidebar, in the iOS tab bar's order (Controls is iOS-only).
enum AppTab: Hashable, CaseIterable {
    case play, install, accounts, settings

    var title: String {
        switch self {
        case .play: "Play"
        case .install: "Install"
        case .accounts: "Accounts"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .play: "play.fill"
        case .install: "arrow.down.circle"
        case .accounts: "person.crop.circle"
        case .settings: "gearshape"
        }
    }
}

/// One sidebar entry: icon and title, on the accent's container colour when selected.
private struct SidebarItem: View {
    let tab: AppTab
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.icon).font(.body.weight(.semibold)).frame(width: 22)
                    .foregroundStyle(selected ? VX.primary : VX.onSurfaceVariant)
                Text(tab.title).font(.vxHeadline).foregroundStyle(selected ? VX.onPrimaryContainer : VX.onSurface)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(minHeight: 36)
            .background(selected ? VX.primaryContainer : .clear, in: RoundedRectangle(cornerRadius: VX.Radius.small))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ContentView: View {
    @EnvironmentObject var minecraft: MinecraftLauncher
    @EnvironmentObject var appearance: AppearanceModel
    @State private var tab: AppTab = .play
    /// Minecraft reached `.running` in this launch, so a failure after it is the game's own.
    @State private var gameWasRunning = false
    @State private var gameEnded: GameEnded?

    struct GameEnded: Identifiable { let id = UUID(); let message: String }

    var body: some View {
        NavigationSplitView {
            // The iOS tab bar as a sidebar, drawn in Voxelium's colours (a List's selection
            // would use the system accent colour instead of the chosen one).
            VStack(alignment: .leading, spacing: 4) {
                ForEach(AppTab.allCases, id: \.self) { t in
                    SidebarItem(tab: t, selected: tab == t) { tab = t }
                }
                Spacer()
                HStack(spacing: 8) {
                    VoxeliumMark(size: 26)
                    Text("Voxelium").font(.vxHeadline).foregroundStyle(VX.onSurface)
                }
                .padding(.horizontal, 6)
            }
            .padding(10)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch tab {
                case .play: PlayView(tab: $tab)
                case .install: InstallView()
                case .accounts: AccountsView()
                case .settings: SettingsView()
                }
            }
            .vxPage()
        }
        .tint(VX.primary)
        // iOS buttons without a style are plain tinted text; macOS draws push buttons.
        .buttonStyle(.borderless)
        // A new accent colour redraws every page (the selected page stays).
        .id(appearance.accent.id)
        .sheet(isPresented: $appearance.showPicker) { AppearanceSheet() }
        // A game that ran and then ended with an error gets the game-ended sheet; problems
        // before it starts are shown on Play.
        .onChange(of: minecraft.state) { _, state in
            switch state {
            case .running: gameWasRunning = true
            case .finished(let ok, let message):
                if gameWasRunning && !ok { gameEnded = GameEnded(message: message) }
                gameWasRunning = false
            default: break
            }
        }
        .sheet(item: $gameEnded) { GameEndedSheet(message: $0.message) }
        .onReceive(NotificationCenter.default.publisher(for: .voxeliumSelectTab)) { n in
            if let t = n.object as? AppTab { tab = t }
        }
    }
}

extension Notification.Name {
    /// The Go menu's ⌘1–⌘4.
    static let voxeliumSelectTab = Notification.Name("VoxeliumSelectTab")
}
