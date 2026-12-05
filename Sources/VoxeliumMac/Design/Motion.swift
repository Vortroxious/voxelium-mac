// Voxelium for Mac: motion. New in the Mac app (Voxelium for iOS 2.5 has only the skeleton
// shimmer); the timings come from a study of other launchers, see docs/ENGINEERING_LOG.md
// ("UI motion"). Kept in one file so the iOS app could take the same tokens later.
import AppKit
import SwiftUI

extension VX {
    /// Every animation in the launcher uses one of these. Short and quick, the way macOS
    /// apps move: hover and press under 0.2 s, content changes 0.2–0.25 s.
    enum Motion {
        /// Hover and press feedback.
        static let hover = Animation.snappy(duration: 0.18)
        /// Content that changes in place: banners, steps, rows, labels.
        static let content = Animation.smooth(duration: 0.25)
        /// Switching sidebar pages.
        static let page = Animation.smooth(duration: 0.2)
        /// Layout changes: things that grow, shrink or move.
        static let layout = Animation.spring(response: 0.45, dampingFraction: 0.85)
        /// Progress bars and fills, so steps between updates glide.
        static let progress = Animation.linear(duration: 0.25)
        /// Toasts arriving.
        static let toast = Animation.bouncy(duration: 0.35)
        /// What replaces every animation when motion is off: a short fade only.
        static let reduced = Animation.easeInOut(duration: 0.15)
        /// The delay of the `index`th row of a list as it first appears: 40 ms apart, at most 0.4 s.
        static func stagger(_ index: Int) -> Double { Double(min(max(index, 0), 10)) * 0.04 }
    }
}

/// Settings → Appearance → Animations, and the system's Reduce Motion.
enum MotionStore {
    static let key = "VoxeliumAnimations"

    /// The user's switch (on unless turned off).
    static var userEnabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Whether anything may move: the switch is on and Reduce Motion is off.
    @MainActor static var enabled: Bool {
        userEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// `true` when views may move (scale, slide, zoom, shimmer); colour and opacity changes
/// happen either way. Reads the Animations switch and Reduce Motion, and updates with both.
@propertyWrapper
struct MotionEnabled: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MotionStore.key) private var user = true
    var wrappedValue: Bool { user && !reduceMotion }
}

/// `withAnimation`, with the short fade instead when motion is off.
@MainActor
func vxWithAnimation<Result>(_ animation: Animation = VX.Motion.content, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(MotionStore.enabled ? animation : VX.Motion.reduced, body)
}

extension AnyTransition {
    /// Fades and rises a little: banners, toasts, rows appearing.
    static func vxRise(_ distance: CGFloat = 6) -> AnyTransition {
        .opacity.combined(with: .offset(y: distance))
    }
}

private struct MotionTransition: ViewModifier {
    let transition: AnyTransition
    @MotionEnabled private var motion
    func body(content: Content) -> some View {
        content.transition(motion ? transition : .opacity)
    }
}

private struct MotionAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @MotionEnabled private var motion
    func body(content: Content) -> some View {
        content.animation(motion ? animation : VX.Motion.reduced, value: value)
    }
}

/// Hover feedback for cards and rows: an accent edge and, for cards that ask for it, a small
/// lift with a soft shadow.
private struct HoverHighlight<S: Shape>: ViewModifier {
    let shape: S
    let lift: Bool
    @MotionEnabled private var motion
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay {
                shape.stroke(VX.primary.opacity(hovering ? 0.55 : 0), lineWidth: 1).allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(hovering && lift && motion ? 0.22 : 0), radius: hovering ? 10 : 0, y: hovering ? 4 : 0)
            .offset(y: hovering && lift && motion ? -2 : 0)
            .onHover { h in
                withAnimation(motion ? VX.Motion.hover : VX.Motion.reduced) { hovering = h }
            }
    }
}

/// When each load (by key) first showed a row, so rows that scroll in later skip the stagger.
@MainActor private enum AppearClock {
    static var started: [AnyHashable: Date] = [:]
    /// Rows that appear this long after their load's first row show at once.
    static let window: TimeInterval = 0.6

    static func isFirstLoad(_ key: AnyHashable) -> Bool {
        let now = Date()
        if started.count > 200 { started.removeAll() }
        guard let start = started[key] else { started[key] = now; return true }
        return now.timeIntervalSince(start) < window
    }
}

/// Rows and the version list first appear one after another, 40 ms apart, rising 6 pt.
/// `key` names the load: a new key (new search, new folder) plays it again; rows that
/// scroll into view later just appear.
private struct Appear<K: Hashable>: ViewModifier {
    let index: Int
    let key: K
    @MotionEnabled private var motion
    @State private var shownKey: K?

    func body(content: Content) -> some View {
        let shown = shownKey == key || !motion
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
            .onAppear { reveal(key) }
            .onChange(of: key) { _, new in reveal(new) }
    }

    private func reveal(_ k: K) {
        guard shownKey != k else { return }
        if motion && AppearClock.isFirstLoad(AnyHashable(k)) {
            withAnimation(VX.Motion.content.delay(VX.Motion.stagger(index))) { shownKey = k }
        } else {
            shownKey = k
        }
    }
}

/// Shakes once each time `trigger` changes: a failure. With motion off it flashes red instead.
private struct Shake: ViewModifier {
    /// Changes once per failure (the hash of what the caller passed).
    let trigger: Int
    @MotionEnabled private var motion
    @State private var flash = false

    func body(content: Content) -> some View {
        if motion {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, x in
                view.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-6, duration: 0.07)
                    LinearKeyframe(6, duration: 0.07)
                    LinearKeyframe(-3, duration: 0.07)
                    LinearKeyframe(3, duration: 0.07)
                    LinearKeyframe(0, duration: 0.07)
                }
            }
        } else {
            content
                .overlay { RoundedRectangle(cornerRadius: VX.Radius.medium).fill(VX.error.opacity(flash ? 0.25 : 0)).allowsHitTesting(false) }
                .onChange(of: trigger) { _, _ in
                    flash = true
                    withAnimation(.easeOut(duration: 0.5)) { flash = false }
                }
        }
    }
}

extension View {
    /// `.transition`, replaced by a plain fade when motion is off.
    func vxTransition(_ transition: AnyTransition) -> some View { modifier(MotionTransition(transition: transition)) }

    /// `.animation(_:value:)`, with the short fade when motion is off.
    func vxAnimation<V: Equatable>(_ animation: Animation = VX.Motion.content, value: V) -> some View {
        modifier(MotionAnimation(animation: animation, value: value))
    }

    /// Hover feedback in the shape of the view: an accent edge, and a lift when `lift`.
    func vxHover<S: Shape>(_ shape: S, lift: Bool = false) -> some View { modifier(HoverHighlight(shape: shape, lift: lift)) }

    /// Hover feedback for a rounded card.
    func vxHover(cornerRadius: CGFloat = VX.Radius.medium, lift: Bool = false) -> some View {
        vxHover(RoundedRectangle(cornerRadius: cornerRadius), lift: lift)
    }

    /// The first-load stagger for the `index`th row of the load named `key`.
    func vxAppear<K: Hashable>(index: Int, key: K) -> some View { modifier(Appear(index: index, key: key)) }

    /// One shake (or red flash) each time `trigger` changes.
    func vxShake<T: Hashable>(trigger: T) -> some View { modifier(Shake(trigger: trigger.hashValue)) }
}

/// A plain button that shrinks a little while pressed (still when motion is off).
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, scale: scale)
    }

    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        @MotionEnabled private var motion
        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && motion ? scale : 1)
                .opacity(configuration.isPressed && !motion ? 0.75 : 1)
                .animation(VX.Motion.hover, value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var vxPressable: PressableStyle { PressableStyle() }
}

/// Where each page of search results started, so a new search staggers in from the top and
/// "Load more" staggers in from its first new row, while rows already shown stay put.
struct PagedAppear {
    private var search = UUID().uuidString
    private var starts: [Int] = [0]

    /// A new search: everything staggers in again.
    mutating func reset() { search = UUID().uuidString; starts = [0] }

    /// A page added after `count` rows.
    mutating func append(at count: Int) { if starts.last != count { starts.append(count) } }

    /// The stagger index and load key of row `i`.
    func slot(_ i: Int) -> (index: Int, key: String) {
        let start = starts.last { $0 <= i } ?? 0
        return (i - start, "\(search)-\(start)")
    }
}

extension View {
    /// The stagger for row `i` of paged results.
    func vxAppear(_ i: Int, in paging: PagedAppear) -> some View {
        let slot = paging.slot(i)
        return vxAppear(index: slot.index, key: slot.key)
    }
}
