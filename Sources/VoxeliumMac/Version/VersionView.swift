// From Voxelium for iOS (zalithios 218ba52, App/Voxelium/Version/VersionView.swift), GPL-3.0; adapted for macOS.
import SwiftUI
import LauncherCore

/// One installed version: its mods, resource packs, shader packs, worlds and settings.
struct VersionView: View {
    @EnvironmentObject var model: LauncherModel
    let version: InstalledVersion
    @StateObject private var flow = LaunchFlow()
    @State private var tab: Tab = .content(.mods)
    /// The tab before the last change, so the pane slides in from the side of the new tab.
    @State private var forward = true
    @Namespace private var chips

    enum Tab: Hashable {
        case content(ContentKind)
        case worlds
        case settings
    }

    private var tabs: [Tab] {
        (version.isModded ? ContentKind.allCases : [.resourcePacks]).map(Tab.content) + [.worlds, .settings]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header.padding(.horizontal, VX.pageMargin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tabs, id: \.self) { t in
                        ToggleChip(title: title(t), selected: tab == t, namespace: chips) { select(t) }
                    }
                }
                .padding(.horizontal, VX.pageMargin)
            }
            ZStack {
                Group {
                    switch tab {
                    case .content(let kind): ContentPane(version: version, kind: kind)
                    case .worlds: WorldsPane(version: version)
                    case .settings: VersionSettingsPane(version: version)
                    }
                }
                .id(tab)
                .vxTransition(.asymmetric(insertion: .push(from: forward ? .trailing : .leading),
                                          removal: .push(from: forward ? .trailing : .leading)))
            }
            .frame(maxHeight: .infinity)
            .clipped()
        }
        .padding(.top, 4)
        .vxPage()
        .launchFlowDialogs(flow)
        .onAppear { if !tabs.contains(tab) { tab = tabs[0] } }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(version.title).font(.vxTitle).foregroundStyle(VX.onSurface).lineLimit(2).minimumScaleFactor(0.7)
                    LoaderBadge(loader: version.loader, isModpack: version.isModpack)
                }
                if version.isModded {
                    Text(version.subtitle).font(.vxCaption).foregroundStyle(VX.onSurfaceVariant).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            PlayControl(version: version, flow: flow) {
                SwiftUI.Label("Play", systemImage: "play.fill")
                    .font(.body.weight(.heavy)).foregroundStyle(VX.onPrimary)
                    .padding(.horizontal, 18).frame(minHeight: 44)
                    .background(VX.primary, in: Capsule())
            }
            .buttonStyle(.vxPressable)
        }
    }

    /// Changes tab: the chip's capsule slides, and the pane pushes in from the side of the
    /// new tab (left or right of the old one).
    private func select(_ t: Tab) {
        guard t != tab else { return }
        forward = (tabs.firstIndex(of: t) ?? 0) > (tabs.firstIndex(of: tab) ?? 0)
        vxWithAnimation(VX.Motion.page) { tab = t }
    }

    private func title(_ t: Tab) -> String {
        switch t {
        case .content(let kind): kind.title
        case .worlds: "Worlds"
        case .settings: "Settings"
        }
    }
}

/// A version's own actions: check its files, the launch plan, delete.
struct VersionSettingsPane: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var minecraft: MinecraftLauncher
    @Environment(\.dismiss) private var dismiss
    let version: InstalledVersion
    @State private var confirmDelete = false
    @State private var deleteError: String?

    private var manifestEntry: VersionManifest.Entry? {
        model.manifest?.versions(of: [.release, .snapshot, .oldBeta, .oldAlpha]).first { $0.id == version.id }
    }

    var body: some View {
        List {
            if !version.isModded, let entry = manifestEntry {
                Section {
                    SettingRow("Verify / repair files", summary: "Checks every file and downloads what is missing or damaged.") {
                        Button("Verify") { Task { await model.install(entry) } }
                            .buttonStyle(OutlineButtonStyle(height: 36))
                            .disabled(isBusy(entry.id))
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    InstallRowStatus(id: entry.id).listRowBackground(Color.clear)
                }
            }
            VersionRendererSection(version: version)
            VersionJavaArgumentsSection(version: version)
            Section {
                SettingRow("Launch plan", summary: "Shows how Minecraft would start, without starting it.") {
                    Button("Prepare") { model.preparePlan(version.id) }
                        .buttonStyle(OutlineButtonStyle(height: 36))
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if let plan = model.lastPlan {
                    LabeledContent("Main class", value: plan.mainClass).vxRow()
                    LabeledContent("Java", value: plan.requiredJavaMajor.map(String.init) ?? "?").vxRow()
                    LabeledContent("Classpath entries", value: "\(plan.classpath.count)").vxRow()
                    LabeledContent("Missing files", value: "\(plan.missingFiles.count)").vxRow()
                }
            }
            if let dir = model.gameDirectory(for: version.id) {
                Section {
                    Text(dir.path).font(.caption.monospaced()).foregroundStyle(VX.onSurfaceVariant).textSelection(.enabled).vxRow()
                } header: {
                    Text("Game folder")
                } footer: {
                    Text(version.isModded ? "This version has its own game folder: mods, config and worlds stay apart from other versions." : "Vanilla versions share one game folder.")
                }
            }
            Section {
                SettingRow("Delete version", summary: version.isModded ? "Removes this version and its game folder." : "Removes this version; shared worlds stay.") {
                    Button("Delete") {
                        let blockers = model.versionsBuilding(on: version.id)
                        if blockers.isEmpty { confirmDelete = true }
                        else { deleteError = VersionDeleteError.neededBy(version.id, blockers).description }
                    }
                    .buttonStyle(OutlineButtonStyle(tint: VX.error, height: 36))
                    .disabled(minecraft.gameActive)
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        }
        .vxList()
        .confirmationDialog("Delete \(version.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    deleteError = await model.deleteVersion(version.id)
                    if deleteError == nil { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
        .alert("Not deleted", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    private func isBusy(_ id: String) -> Bool {
        switch model.installState[id] {
        case .preparing, .downloading: true
        default: false
        }
    }

    private var deleteMessage: String {
        guard version.isModded else {
            return "Removes Minecraft \(version.id). Worlds, resource packs and settings of vanilla versions are shared and stay."
        }
        let worlds = model.paths.map { VersionDeleter(paths: $0).worldCount(of: version.id) } ?? 0
        let worldText = worlds == 0 ? "its worlds" : "its \(worlds) world\(worlds == 1 ? "" : "s")"
        return "This also deletes \(worldText), mods, shader packs and settings in its game folder. To keep a world, share it from Worlds first. This can't be undone."
    }
}

/// The progress line of a version that is installing or being checked.
/// A version's renderer: the default from Settings → Renderer, or its own choice.
struct VersionRendererSection: View {
    @EnvironmentObject var model: LauncherModel
    let version: InstalledVersion
    private let layer = GLLayer.locate()

    var body: some View {
        let own = model.settings.versionRenderers[version.id]
        Section {
            PickRow(title: "Use the default", summary: model.settings.glBackend.displayName, selected: own == nil) {
                model.settings.setRenderer(nil, for: version.id)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
            ForEach(GLBackend.allCases, id: \.self) { b in
                PickRow(title: b.displayName, summary: available(b) ? nil : (b == .zinkKosmicKrisp && !GLLayer.processIsAppleSilicon ? "Needs a Mac with Apple silicon." : "Not in this build of Voxelium."), selected: own == b) {
                    model.settings.setRenderer(b, for: version.id)
                }
                .disabled(!available(b))
                .opacity(available(b) ? 1 : 0.5)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
            }
        } header: {
            Text("Renderer")
        } footer: {
            Text("For this version only; the default is in Settings → Renderer. Applies the next time this version starts.")
        }
    }

    private func available(_ b: GLBackend) -> Bool {
        !b.needsLayer || (layer?.supports(b) ?? false)
    }
}

/// A version's own Java arguments: typed, checked as you type, saved when they're valid.
struct VersionJavaArgumentsSection: View {
    @EnvironmentObject var model: LauncherModel
    let version: InstalledVersion
    @State private var text = ""
    @State private var loaded = false

    private var problem: String? {
        do { _ = try JVMArguments.parse(text); return nil } catch { return String(describing: error) }
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                TextField("For example -XX:+UseZGC", text: $text, axis: .vertical)
                    .font(.callout.monospaced()).lineLimit(1...4).autocorrectionDisabled()
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(VX.background, in: RoundedRectangle(cornerRadius: VX.Radius.small + 2))
                    .overlay { RoundedRectangle(cornerRadius: VX.Radius.small + 2).stroke(problem == nil ? VX.outline : VX.error, lineWidth: 1) }
                    .accessibilityLabel("Java arguments")
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.vxCaption).foregroundStyle(VX.error)
                        .vxTransition(.vxRise(-4))
                }
            }
            .vxAnimation(VX.Motion.content, value: problem)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
        } header: {
            Text("Java arguments")
        } footer: {
            Text("For this version only, from its next start. They come after Voxelium's own, so -Xmx here replaces the memory in Settings → Game. Leave empty for none.")
        }
        .onAppear {
            guard !loaded else { return }
            text = model.settings.jvmArgumentsText(for: version.id)
            loaded = true
        }
        .onChange(of: text) { _, new in
            // Saved only when valid, so a half-typed quote never reaches the game.
            guard loaded, problem == nil, new != model.settings.jvmArgumentsText(for: version.id) else { return }
            model.settings.setJVMArguments(new, for: version.id)
        }
    }
}

/// A version's install or repair progress: the bar glides between updates, the counts roll,
/// a finished install ticks with a bounce and a failure shakes.
struct InstallRowStatus: View {
    @EnvironmentObject var model: LauncherModel
    let id: String
    @MotionEnabled private var motion

    var body: some View {
        let state = model.installState[id]
        Group {
            switch state {
            case .preparing:
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Preparing…").font(.vxCaption) }
                    .transition(.opacity)
            case .downloading(let stage, let done, let total, let failed):
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: Double(done), total: Double(max(total, 1))).tint(VX.primary)
                        .animation(VX.Motion.progress, value: done)
                    HStack(spacing: 0) {
                        Text("\(stage): ")
                        Text("\(done)").monospacedDigit().contentTransition(.numericText(value: Double(done)))
                        Text("/\(total)").monospacedDigit()
                        Text(" · \(Int(Double(done) / Double(max(total, 1)) * 100))%").monospacedDigit()
                            .contentTransition(.numericText())
                        if failed > 0 { Text(" · \(failed) failed").foregroundStyle(VX.error) }
                    }
                    .font(.vxCaption).foregroundStyle(VX.onSurfaceVariant)
                    .animation(VX.Motion.progress, value: done)
                }
                .transition(.opacity)
            case .finished(let ok, let failed):
                HStack(spacing: 5) {
                    Image(systemName: failed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .symbolEffect(.bounce, value: motion ? ok : 0)
                    Text(failed == 0 ? "All \(ok) files verified" : "\(failed) files failed — see Settings → Logs")
                }
                .font(.vxCaption).foregroundStyle(failed == 0 ? VX.primary : VX.error)
                .vxShake(trigger: failed)
                .vxTransition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
            case .failed(let msg):
                Text(msg).font(.vxCaption).foregroundStyle(VX.error)
                    .vxShake(trigger: msg)
                    .transition(.opacity)
            case .idle, nil:
                EmptyView()
            }
        }
        .vxAnimation(VX.Motion.content, value: Self.phase(state))
    }

    /// Which kind of state it is (so changes between kinds animate, not every count).
    private static func phase(_ s: LauncherModel.InstallState?) -> Int {
        switch s {
        case .preparing: 1
        case .downloading: 2
        case .finished: 3
        case .failed: 4
        case .idle, nil: 0
        }
    }
}
