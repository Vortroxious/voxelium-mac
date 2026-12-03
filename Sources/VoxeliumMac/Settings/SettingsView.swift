// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Settings/SettingsView.swift), GPL-3.0; adapted for macOS.
import AppKit
import SwiftUI
import LauncherCore

/// Settings: Game, Appearance, Renderer, Diagnostics, Logs and About, each on its own page.
struct SettingsView: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var updates: UpdateModel
    @EnvironmentObject var appearance: AppearanceModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    PageHeader("Settings").padding(.bottom, 4)
                    link("Game", summary: gameSummary, systemImage: "slider.horizontal.3") { GameSettingsView() }
                    Button { appearance.showPicker = true } label: {
                        row("Appearance", summary: "Accent colour: \(appearance.accent.name)", systemImage: "paintpalette.fill")
                    }
                    .buttonStyle(.plain)
                    link("Renderer", summary: "\(GLBackend.appleGL.displayName) · more with the GL layer", systemImage: "cpu") { RendererSettingsView() }
                    link("Diagnostics", summary: "Mac, Java runtimes and the data folder", systemImage: "stethoscope") { DiagnosticsView() }
                    link("Logs", summary: "What Voxelium and Minecraft wrote", systemImage: "doc.plaintext") { LogsView() }
                    link("About", summary: aboutSummary, systemImage: "info.circle") { AboutView() }
                }
                .padding(.horizontal, VX.pageMargin).padding(.bottom, 16)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .vxPage()
        }
    }

    private var gameSummary: String {
        let mb = model.settings.maxMemoryMB
        let memory = mb % 1024 == 0 ? "\(mb / 1024) GB" : "\(mb) MB"
        return "\(memory) memory"
    }

    private var aboutSummary: String {
        if case .available(let r) = updates.status { return "Voxelium \(r.version) is available" }
        return "Voxelium \(UpdateModel.currentVersion), credits and licences"
    }

    private func link<Destination: View>(_ title: String, summary: String, systemImage: String,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) { row(title, summary: summary, systemImage: systemImage) }
            .buttonStyle(.plain)
    }

    private func row(_ title: String, summary: String, systemImage: String) -> some View {
            RowCard {
                Image(systemName: systemImage).font(.body).foregroundStyle(VX.onSecondaryContainer)
                    .frame(width: 40, height: 40)
                    .background(VX.secondaryContainer, in: RoundedRectangle(cornerRadius: VX.Radius.small))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.vxHeadline).foregroundStyle(VX.onSurface)
                    Text(summary).font(.vxCaption).foregroundStyle(VX.onSurfaceVariant).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(VX.onSurfaceVariant)
            }
    }
}

/// Settings → Diagnostics: this Mac, downloaded runtimes and the data folder.
struct DiagnosticsView: View {
    @EnvironmentObject var model: LauncherModel

    var body: some View {
        List {
            Section("Mac") {
                LabeledContent("System", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent("Chip", value: MacInfo.chip)
                LabeledContent("Memory", value: ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
            }
            .vxRow()
            Section("Downloaded Java runtimes") {
                if model.runtimes.isEmpty {
                    Text("None yet. Play downloads the Java a version needs.").foregroundStyle(VX.onSurfaceVariant)
                }
                ForEach(model.runtimes, id: \.home) { rt in
                    LabeledContent(rt.name, value: "Java \(rt.javaVersion)")
                }
            }
            .vxRow()
            if let root = model.paths?.root {
                Section {
                    Text(root.path).font(.caption.monospaced()).textSelection(.enabled)
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                } header: {
                    Text("Data folder")
                }
                .vxRow()
            }
        }
        .vxList()
        .navigationTitle("Diagnostics")
    }
}

/// Settings → Renderer: how the game draws. M1 has Apple's OpenGL only; the VXGL layer
/// (OpenGL 4.6 through Zink on Metal) arrives with M2 and M3.
struct RendererSettingsView: View {
    var body: some View {
        List {
            Section {
                ForEach(GLBackend.allCases, id: \.self) { b in
                    LabeledContent(b.displayName, value: "In use")
                }
            } footer: {
                Text("Apple's OpenGL stops at version 4.1, so shader packs that need compute shaders don't run yet. Voxelium's GL layer (OpenGL 4.6 on Metal) will be offered here per version.")
            }
            .vxRow()
        }
        .vxList()
        .navigationTitle("Renderer")
    }
}

enum MacInfo {
    /// "Apple M4", from sysctl.
    static var chip: String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf)
    }
}
