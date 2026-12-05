// Voxelium for Mac: the Play buttons change in place while a game starts and runs.
// The idea comes from X Minecraft Launcher's launch button and GDLauncher's tiles (one control
// whose label, icon and fill follow the game), drawn in Voxelium's style; see
// docs/ENGINEERING_LOG.md ("UI motion").
import SwiftUI
import LauncherCore

/// What a version's Play button shows.
enum LaunchPhase: Equatable {
    /// Ready to play (or another version is busy, then the button is disabled).
    case ready
    /// Starting: a short name for the step, and how far it is when that can be counted.
    case starting(String, progress: Double?)
    /// The game runs: the button stops it.
    case running

    @MainActor init(version: String, minecraft: MinecraftLauncher) {
        guard minecraft.activeVersion == version else { self = .ready; return }
        switch minecraft.state {
        case .starting(let message): self = .starting(Self.short(message), progress: minecraft.startProgress)
        case .running: self = .running
        case .idle, .finished: self = .ready
        }
    }

    /// The step in two or three words; the banner above keeps the whole sentence.
    static func short(_ message: String) -> String {
        let m = message.lowercased()
        if m.contains("sign-in") || m.contains("sign in") { return "Signing in…" }
        if m.contains("java") { return "Getting Java…" }
        if m.contains("mod loader") { return "Setting up…" }
        if m.hasPrefix("starting") { return "Starting…" }
        if m.contains("download") { return "Downloading…" }
        return "Preparing…"
    }
}

/// The big Play button on the last-played card. While the game starts it shows the step
/// (filling from the left when the step can be counted, with a shimmer when it can't); while
/// it runs it becomes Stop.
struct LaunchButton: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var minecraft: MinecraftLauncher
    @EnvironmentObject var accounts: AccountModel
    let version: InstalledVersion
    @ObservedObject var flow: LaunchFlow
    @MotionEnabled private var motion
    @State private var hovering = false

    var body: some View {
        let phase = LaunchPhase(version: version.id, minecraft: minecraft)
        Button {
            if phase == .running { minecraft.stop() } else { flow.play(version.id, model: model, minecraft: minecraft, accounts: accounts) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon(phase))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, options: .repeating, isActive: motion && isStarting(phase))
                Text(title(phase)).contentTransition(.interpolate)
                if case .starting(_, let p?) = phase {
                    Text(p, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().contentTransition(.numericText(value: p))
                        .opacity(0.8)
                }
            }
            .font(.headline.weight(.heavy))
            .foregroundStyle(phase == .running ? VX.onSurface : VX.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background { background(phase) }
            .overlay { Capsule().stroke(phase == .running ? VX.outline : .clear, lineWidth: 1) }
            .overlay { Capsule().fill(Color.white.opacity(hovering && enabled(phase) ? 0.08 : 0)).allowsHitTesting(false) }
            .contentShape(Capsule())
            .onHover { h in withAnimation(VX.Motion.hover) { hovering = h } }
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .disabled(!enabled(phase))
        .opacity(enabled(phase) || isStarting(phase) ? 1 : 0.5)
        .vxAnimation(VX.Motion.content, value: phase)
        .accessibilityLabel(accessibility(phase))
    }

    private func enabled(_ phase: LaunchPhase) -> Bool {
        switch phase {
        case .ready: !minecraft.gameActive
        case .starting: false
        case .running: true
        }
    }

    private func isStarting(_ phase: LaunchPhase) -> Bool {
        if case .starting = phase { true } else { false }
    }

    private func icon(_ phase: LaunchPhase) -> String {
        switch phase {
        case .ready: "play.fill"
        case .starting: "hourglass"
        case .running: "stop.fill"
        }
    }

    private func title(_ phase: LaunchPhase) -> String {
        switch phase {
        case .ready: "Play"
        case .starting(let step, _): step
        case .running: "Stop Minecraft"
        }
    }

    private func accessibility(_ phase: LaunchPhase) -> String {
        switch phase {
        case .ready: "Play \(version.title)"
        case .starting(let step, let p): "\(version.title): \(step)" + (p.map { " \(Int($0 * 100)) percent" } ?? "")
        case .running: "Stop Minecraft"
        }
    }

    @ViewBuilder private func background(_ phase: LaunchPhase) -> some View {
        switch phase {
        case .ready:
            Capsule().fill(VX.primary)
        case .running:
            Capsule().fill(VX.surfaceHigh)
        case .starting(_, let progress):
            if let progress {
                // The counted part fills from the left over a dimmer track.
                Capsule().fill(VX.primary.opacity(0.45))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(VX.primary)
                                .frame(width: max(geo.size.height, geo.size.width * progress))
                                .animation(VX.Motion.progress, value: progress)
                        }
                    }
                    .clipShape(Capsule())
            } else {
                Capsule().fill(VX.primary.opacity(0.8)).shimmering()
            }
        }
    }
}

/// The round Play button of an installed version's row: a play icon, a small spinner while
/// that version starts, and a stop icon while it runs.
struct RowLaunchButton: View {
    @EnvironmentObject var model: LauncherModel
    @EnvironmentObject var minecraft: MinecraftLauncher
    @EnvironmentObject var accounts: AccountModel
    let version: InstalledVersion
    @ObservedObject var flow: LaunchFlow
    @MotionEnabled private var motion
    @State private var hovering = false

    var body: some View {
        let phase = LaunchPhase(version: version.id, minecraft: minecraft)
        Button {
            if phase == .running { minecraft.stop() } else { flow.play(version.id, model: model, minecraft: minecraft, accounts: accounts) }
        } label: {
            ZStack {
                Circle().fill(phase == .running ? VX.surfaceHighest : VX.secondaryContainer)
                if case .starting = phase {
                    ProgressView().controlSize(.small).tint(VX.primary)
                        .transition(.opacity)
                } else {
                    Image(systemName: phase == .running ? "stop.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(VX.primary)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 44, height: 44)
            .scaleEffect(hovering && motion ? 1.06 : 1)
            .vxHover(Circle())
            .onHover { h in withAnimation(VX.Motion.hover) { hovering = h } }
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .disabled(phase == .ready ? minecraft.gameActive : !(phase == .running))
        .opacity(phase == .ready && minecraft.gameActive ? 0.45 : 1)
        .vxAnimation(VX.Motion.content, value: phase)
        .accessibilityLabel(phase == .running ? "Stop Minecraft" : "Play \(version.title)")
    }
}
