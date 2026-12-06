// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Settings/SettingsView.swift), GPL-3.0; adapted for macOS.
import AppKit
import SwiftUI
import LauncherCore

/// Settings: Game, Appearance, Renderer, Diagnostics, Logs and About, each on its own page.
struct SettingsView: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var updates: UpdateModel
    @EnvironmentObject var appearance: AppearanceModel
    @AppStorage(MotionStore.key) private var animations = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    PageHeader("Settings").padding(.bottom, 4)
                    link("Game", summary: gameSummary, systemImage: "slider.horizontal.3") { GameSettingsView() }
                    Button { appearance.showPicker = true } label: {
                        row("Appearance", summary: "Accent colour: \(appearance.accent.name) · animations \(animations ? "on" : "off")", systemImage: "paintpalette.fill")
                    }
                    .buttonStyle(.vxPressable)
                    link("Renderer", summary: model.settings.glBackend.shortName, systemImage: "cpu") { RendererSettingsView() }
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
            .buttonStyle(.vxPressable)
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

/// Settings → Renderer: how the game draws, for every version. Apple's OpenGL stops at 4.1;
/// Voxelium's GL layer gives OpenGL 4.6 through Zink on KosmicKrisp (Vulkan on Metal).
struct RendererSettingsView: View {
    @EnvironmentObject var model: LauncherModel
    private let layer = GLLayer.locate()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(GLBackend.allCases, id: \.self) { b in
                    PickRow(title: b.displayName, summary: summary(b), selected: model.settings.glBackend == b) {
                        model.settings.glBackend = b
                    }
                    .disabled(!available(b))
                    .opacity(available(b) ? 1 : 0.5)
                }
                Text("This is the default for every version; a version can have its own in its Settings tab. It applies the next time you start Minecraft. The GL layer runs Minecraft 1.13 and newer: up to 1.21.x through GLFW, 26.x through SDL3 on OpenGL.")
                    .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant).padding(.top, 4)
                let own = model.settings.versionRenderers.sorted { $0.key < $1.key }
                if !own.isEmpty {
                    Text("With their own renderer: " + own.map { "\($0.key) (\($0.value.shortName))" }.joined(separator: ", "))
                        .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant)
                }
                if let layer {
                    Text("GL layer: \(layer.directory.path)")
                        .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant).textSelection(.enabled)
                }
            }
            .padding(.horizontal, VX.pageMargin).padding(.vertical, 12)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .vxPage()
        .navigationTitle("Renderer")
    }

    private func available(_ b: GLBackend) -> Bool {
        !b.needsLayer || (layer?.supports(b) ?? false)
    }

    private func summary(_ b: GLBackend) -> String {
        if !available(b) {
            return b == .zinkKosmicKrisp && !GLLayer.processIsAppleSilicon
                ? "Needs a Mac with Apple silicon (KosmicKrisp is Metal 4 on Apple GPUs)." : "Not in this build of Voxelium."
        }
        return switch b {
        case .appleGL:
            "Built into macOS. Fast and stable, but no compute shaders, so some shader packs don't run."
        case .zinkKosmicKrisp:
            "OpenGL 4.6 with compute shaders, through Mesa Zink and KosmicKrisp on Metal. Experimental and slower for now."
        case .zinkMoltenVK:
            "The same layer on MoltenVK instead of KosmicKrisp: the one for Intel Macs, and a comparison on Apple silicon. No geometry shaders."
        }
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
