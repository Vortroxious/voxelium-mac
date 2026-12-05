// Voxelium for Mac: short notes at the bottom of the window ("Fabric 1.21.11 is installed").
// Adapted from Modrinth App's toasts (slide up with a slight scale, a bar showing the time
// left); see docs/ENGINEERING_LOG.md ("UI motion"). Errors are not toasts: they stay on the
// page as banners or sheets until read.
import SwiftUI
import LauncherCore

@MainActor
final class ToastCenter: ObservableObject {
    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let symbol: String
    }

    /// One at a time; a new one replaces the one showing.
    @Published private(set) var current: Toast?

    /// How long a toast stays while the pointer isn't on it.
    static let duration: TimeInterval = 3.5

    func show(_ text: String, symbol: String = "checkmark.circle.fill") {
        Logger.shared.info("ui", "Toast: \(text)")
        vxWithAnimation(VX.Motion.toast) { current = Toast(text: text, symbol: symbol) }
    }

    func dismiss(_ toast: Toast) {
        guard current?.id == toast.id else { return }
        vxWithAnimation(VX.Motion.content) { current = nil }
    }
}

/// Where toasts appear: put on the window's content.
struct ToastHost: ViewModifier {
    @EnvironmentObject var toasts: ToastCenter

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = toasts.current {
                ToastView(toast: toast) { toasts.dismiss(toast) }
                    .id(toast.id)
                    .padding(.bottom, 18)
                    .vxTransition(.move(edge: .bottom).combined(with: .scale(scale: 0.92)).combined(with: .opacity))
            }
        }
    }
}

extension View {
    func toastHost() -> some View { modifier(ToastHost()) }
}

private struct ToastView: View {
    let toast: ToastCenter.Toast
    let dismiss: () -> Void
    @MotionEnabled private var motion
    @State private var remaining = ToastCenter.duration
    @State private var hovering = false
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol).font(.body.weight(.semibold)).foregroundStyle(VX.primary)
                .symbolEffect(.bounce, value: motion && appeared)
            Text(toast.text).font(.subheadline.weight(.semibold)).foregroundStyle(VX.onSurface)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(VX.onSurfaceVariant)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.vxPressable)
            .accessibilityLabel("Close")
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 10)
        .frame(maxWidth: 460)
        .background {
            Capsule().fill(.regularMaterial)
            Capsule().fill(VX.surfaceHigh.opacity(0.85))
        }
        // The time left: a thin bar along the bottom edge, still while the pointer is on it.
        .overlay(alignment: .bottomLeading) {
            GeometryReader { geo in
                Capsule().fill(VX.primary.opacity(0.7))
                    .frame(width: geo.size.width * max(0, remaining / ToastCenter.duration), height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, 18).padding(.bottom, 1)
            .allowsHitTesting(false)
        }
        .overlay { Capsule().stroke(VX.outline, lineWidth: 1) }
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .onHover { hovering = $0 }
        .onAppear { appeared = true }
        .task {
            let step = 0.05
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(step))
                if Task.isCancelled { return }
                if !hovering { withAnimation(.linear(duration: step)) { remaining -= step } }
            }
            dismiss()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
