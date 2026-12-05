// Voxelium for Mac: the picture behind the top of the Play page. Inspired by the official
// launcher's key art and X Minecraft Launcher's blurred background, but made from the user's
// own game: their newest screenshot, else the icon of the world they played last
// (LauncherCore's ScreenshotFinder). Without either it is a quiet accent gradient.
import AppKit
import CoreImage
import SwiftUI
import LauncherCore

struct HeroBackdrop: View {
    let picture: ScreenshotFinder.Found?
    /// Stops the slow zoom (the game is running: the GPU is the game's).
    let paused: Bool
    @MotionEnabled private var motion
    @Environment(\.controlActiveState) private var windowState
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: [VX.primary.opacity(0.28), VX.secondaryContainer.opacity(0.35), VX.background],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image {
                ZoomingImage(image: image, zooming: shouldZoom)
                    .opacity(0.85)
                    .transition(.opacity)
            }
            // Darkens toward the page so titles and cards stay easy to read, and ends in the
            // page colour so there is no edge.
            LinearGradient(stops: [.init(color: VX.background.opacity(0.35), location: 0),
                                   .init(color: VX.background.opacity(0.65), location: 0.55),
                                   .init(color: VX.background, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: picture) {
            let loaded = await Self.load(picture)
            withAnimation(.easeOut(duration: 0.6)) { image = loaded }
        }
    }

    private var shouldZoom: Bool {
        motion && !paused && image != nil && windowState != .inactive
    }


    // MARK: Loading

    /// Blurred bitmaps by file and date: made once (off the main thread), then only scaled.
    @MainActor private static var cache: [ScreenshotFinder.Found: CGImage] = [:]

    private static func load(_ picture: ScreenshotFinder.Found?) async -> CGImage? {
        guard let picture else { return nil }
        if let hit = cache[picture] { return hit }
        let made = await Task.detached(priority: .utility) { blurred(picture) }.value
        if let made {
            if cache.count > 8 { cache.removeAll() }
            cache[picture] = made
        }
        return made
    }

    /// The picture at most 1280 px wide (a world icon, 64 px, is first smoothed up to 512),
    /// blurred so it reads as colour and light rather than detail.
    private nonisolated static func blurred(_ picture: ScreenshotFinder.Found) -> CGImage? {
        guard var input = CIImage(contentsOf: picture.url) else { return nil }
        let width = input.extent.width
        guard width > 0 else { return nil }
        let target: CGFloat = picture.kind == .worldIcon ? 512 : min(1280, width)
        let scale = target / width
        if abs(scale - 1) > 0.01 {
            input = input.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
        }
        let extent = input.extent
        let radius: CGFloat = picture.kind == .worldIcon ? 28 : 16
        let output = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: extent)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: extent)
    }
}

/// The picture, filling its frame, with a Ken Burns zoom (1.0 → 1.06 over 24 s and back)
/// while `zooming`. A Core Animation layer: the window server runs the zoom, so the app's
/// own CPU stays idle (a SwiftUI `scaleEffect` animation redrew the page every frame,
/// 12–15% CPU).
private struct ZoomingImage: NSViewRepresentable {
    let image: CGImage
    let zooming: Bool

    final class LayerView: NSView {
        let picture = CALayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            picture.contentsGravity = .resizeAspectFill
            picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer?.addSublayer(picture)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = bounds
            CATransaction.commit()
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> LayerView { LayerView() }

    func updateNSView(_ view: LayerView, context: Context) {
        if view.picture.contents as! CGImage? !== image { view.picture.contents = image }
        let key = "kenBurns"
        let running = view.picture.animation(forKey: key) != nil
        if zooming && !running {
            let zoom = CABasicAnimation(keyPath: "transform.scale")
            zoom.fromValue = 1.0
            zoom.toValue = 1.06
            zoom.duration = 24
            zoom.autoreverses = true
            zoom.repeatCount = .infinity
            zoom.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.picture.add(zoom, forKey: key)
        } else if !zooming && running {
            // Settle back from wherever it is instead of jumping.
            let current = (view.picture.presentation()?.value(forKeyPath: "transform.scale") as? Double) ?? 1
            view.picture.removeAnimation(forKey: key)
            let settle = CABasicAnimation(keyPath: "transform.scale")
            settle.fromValue = current
            settle.toValue = 1.0
            settle.duration = 1.2
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.picture.add(settle, forKey: "settle")
        }
    }
}
