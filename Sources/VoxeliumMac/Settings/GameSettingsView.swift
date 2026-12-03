// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Settings/GameSettingsView.swift), GPL-3.0; adapted for macOS.
import SwiftUI
import LauncherCore

/// Settings → Game: the memory Minecraft gets. It applies the next time Minecraft starts.
/// (iOS's resolution and large-interface settings are for its full-screen game view; on
/// the Mac, Minecraft has its own resizable window.)
struct GameSettingsView: View {
    @EnvironmentObject var model: LauncherModel

    /// Up to half of this Mac's memory, in 512 MB steps.
    static var memoryRange: ClosedRange<Double> {
        let half = Double(ProcessInfo.processInfo.physicalMemory / 2 / 1_048_576)
        return 1024...max(2048, (half / 512).rounded(.down) * 512)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SliderSetting(title: "Memory", summary: "Up to half of this Mac's memory. 4 GB suits vanilla; shader packs and big modpacks like 6–8 GB.",
                              value: Binding(get: { Double(model.settings.maxMemoryMB) },
                                             set: { model.settings.maxMemoryMB = Int($0) }),
                              range: Self.memoryRange, step: 512) { mb in
                    Int(mb) % 1024 == 0 ? "\(Int(mb) / 1024) GB" : "\(Int(mb)) MB"
                }
                Text("This applies the next time you start Minecraft.")
                    .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant).padding(.top, 4)
            }
            .padding(.horizontal, VX.pageMargin).padding(.vertical, 12)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .vxPage()
        .navigationTitle("Game")
    }
}
