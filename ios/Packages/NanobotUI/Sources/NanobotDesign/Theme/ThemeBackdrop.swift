import SwiftUI

/// A style's scene behind a screen, painted as `webui/src/styles/theme-styles.css` paints the thread
/// viewport, its `::before` picture and its `.theme-scene`. Default is the plain canvas.
///
/// Like the WebUI, the scene stops moving under Reduce Motion, and Reduce Transparency or Increase
/// Contrast also keeps a topic's messages on the plain canvas.
public struct ThemeBackdrop: View {
    private let placement: BackdropPlacement
    private let still: Bool
    @Environment(\.themeStyle) private var style
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// `still` draws the picture without its motion, as for a swatch.
    public init(_ placement: BackdropPlacement, still: Bool = false) {
        self.placement = placement
        self.still = still
    }

    public var body: some View {
        let calm = reduceTransparency || contrast == .increased
        ZStack {
            Palette.canvas(style)
            if style.isPainted, !(calm && placement == .reading) {
                GeometryReader { proxy in
                    let stage = Stage(
                        size: proxy.size, dark: scheme == .dark, placement: placement,
                        moving: !still && !reduceMotion && !calm
                    )
                    switch style {
                    case .paper: PaperBackdrop(stage: stage)
                    case .sunset: SunsetBackdrop(stage: stage)
                    case .default: EmptyView()
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Stage {
    let size: CGSize
    let dark: Bool
    let placement: BackdropPlacement
    let moving: Bool

    /// The stylesheet's phone rules: `max-width: 639px` and `max-aspect-ratio: 9/10`.
    var phone: Bool { size.width < 640 }
    var portrait: Bool { phone && size.width <= size.height * 0.9 }
    /// Behind a topic the scene runs at half speed or slower, at a lower frame rate.
    var slow: Bool { placement == .reading }
    var frameInterval: Double { slow ? 1.0 / 15 : 1.0 / 30 }
}

// MARK: - Paper

struct PaperBackdrop: View {
    let stage: Stage

    var body: some View {
        ZStack(alignment: .topLeading) {
            // With the scene on top, the picture underneath is only the paper; still, it carries the light beam too.
            PaperBase(size: stage.size, dark: stage.dark, beam: !stage.moving)
                .opacity(baseOpacity)
            if stage.moving {
                TimelineView(.animation(minimumInterval: stage.frameInterval)) { timeline in
                    PaperScene(stage: stage, time: timeline.date.timeIntervalSinceReferenceDate)
                }
                .opacity(stage.slow ? 0.55 : 1)
            }
        }
    }

    private var baseOpacity: Double {
        switch stage.placement {
        case .hero: 1
        case .reading: stage.phone ? 0.6 : 0.78
        case .page: 0.9
        }
    }
}

/// `--style-paper-base`, or `--style-paper` with the beam when nothing moves above it.
struct PaperBase: View {
    let size: CGSize
    let dark: Bool
    let beam: Bool

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            if dark {
                context.fillLinear(rect, angle: 180, [CSSStop(0x2425_2AFF, 0), CSSStop(0x1E20_24FF, 0.5), CSSStop(0x1C1D_1EFF, 1)])
                context.fillFarthestCorner(rect, at: UnitPoint(x: 0.05, y: 0.75), [CSSStop(0x83A0_C118, 0), CSSStop(nil, 0.55)])
                context.fillFarthestCorner(rect, at: UnitPoint(x: 0.96, y: 0.05), beam
                    ? [CSSStop(0xC480_4A23, 0), CSSStop(nil, 0.6)] : [CSSStop(0xE098_496E, 0), CSSStop(nil, 0.58)])
                if beam {
                    context.fillLinear(rect, angle: 122, [
                        CSSStop(nil, 0.5), CSSStop(0x1012_1714, 0.57), CSSStop(0xFFBE_7212, 0.65),
                        CSSStop(0x1012_1710, 0.7), CSSStop(0xFFBE_7218, 0.78), CSSStop(nil, 0.86),
                    ])
                }
                context.fillDots(rect, every: 12, radius: 0.8, rgba: 0xFFFF_FF13)
            } else {
                context.fillLinear(rect, angle: 180, [CSSStop(0xF6F4_EFFF, 0), CSSStop(0xFBFA_F6FF, 0.5), CSSStop(0xF0EE_E9FF, 1)])
                context.fillFarthestCorner(rect, at: UnitPoint(x: 0.05, y: 0.75), [CSSStop(0xB9C8_CB40, 0), CSSStop(nil, 0.55)])
                context.fillFarthestCorner(rect, at: UnitPoint(x: 0.96, y: 0.05), beam
                    ? [CSSStop(0xF7D1_9D75, 0), CSSStop(nil, 0.6)] : [CSSStop(0xFFCC_86A8, 0), CSSStop(nil, 0.62)])
                if beam {
                    context.fillLinear(rect, angle: 122, [
                        CSSStop(nil, 0.5), CSSStop(0x8D79_6813, 0.57), CSSStop(0xFFF5_DC9C, 0.65),
                        CSSStop(0x8976_6610, 0.7), CSSStop(0xFFF4_D9BA, 0.78), CSSStop(nil, 0.86),
                    ])
                }
                context.fillDots(rect, every: 12, radius: 0.8, rgba: 0x5032_0A14)
            }
        }
    }
}

/// The moving paper: a drifting beam and glow, two layers of leaf shadow, and the fibres over them.
struct PaperScene: View {
    let stage: Stage
    let time: TimeInterval

    var body: some View {
        let size = stage.size
        let slow = stage.slow
        let shadow = stage.dark ? 0.76 : 0.25
        let canopy = [
            Pose(at: 0, rotate: -2, skewX: 1, opacity: 0.72 * shadow),
            Pose(at: 0.35, rotate: 1, skewX: -2, opacity: shadow),
            Pose(at: 0.53, rotate: 0.2, scaleY: 1.02, opacity: 0.88 * shadow),
            Pose(at: 1, rotate: 3, scaleX: 1.04, scaleY: 1.01, opacity: 0.81 * shadow),
        ]
        ZStack(alignment: .topLeading) {
            overscan(0.18) { layer in
                PaperBeam(size: layer, dark: stage.dark, phone: stage.phone)
                    .posed(Motion(poses: [
                        Pose(at: 0, x: -0.045, y: -0.022, rotate: -0.9, scaleX: 1.01, scaleY: 1.01, opacity: 0.74),
                        Pose(at: 0.5, x: 0.006, y: 0.004, rotate: 0.15, scaleX: 1.025, scaleY: 1.025),
                        Pose(at: 1, x: 0.048, y: 0.024, rotate: 1, opacity: 0.8),
                    ], duration: slow ? 52 : 24, delay: -8).pose(at: time), size: layer)
            }
            overscan(0.14) { layer in
                PaperGlow(size: layer, dark: stage.dark, phone: stage.phone)
                    .posed(Motion(poses: [
                        Pose(at: 0, x: 0.032, y: -0.02, scaleX: 0.97, scaleY: 0.97, opacity: 0.68),
                        Pose(at: 0.5, x: -0.008, y: 0.012, scaleX: 1.04, scaleY: 1.04),
                        Pose(at: 1, x: -0.036, y: 0.024, scaleX: 0.99, scaleY: 0.99, opacity: 0.74),
                    ], duration: slow ? 39 : 16, delay: -5).pose(at: time), size: layer)
            }
            shade("paper-canopy", top: -0.08, right: -0.06,
                  Motion(poses: canopy, duration: slow ? 24 : 12, delay: -9))
            shade("paper-leaves", top: -0.12, right: -0.09,
                  Motion(poses: canopy, duration: slow ? 18 : 8, delay: -3, reversed: true))
            if let fibres = ThemeArt.tile("paper-fibers", points: 300) {
                Image(uiImage: fibres)
                    .resizable(resizingMode: .tile)
                    .frame(width: size.width, height: size.height)
                    .opacity(0.09)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    /// A layer that overhangs the scene by `inset` on every side, like `inset: -18%`.
    private func overscan<Layer: View>(_ inset: Double, @ViewBuilder _ content: (CGSize) -> Layer) -> some View {
        let layer = CGSize(width: stage.size.width * (1 + 2 * inset), height: stage.size.height * (1 + 2 * inset))
        return content(layer)
            .frame(width: layer.width, height: layer.height)
            .offset(x: -stage.size.width * inset, y: -stage.size.height * inset)
    }

    /// A leaf shadow hanging in from the top right, swaying about its stem at `95% 5%`.
    @ViewBuilder
    private func shade(_ name: String, top: Double, right: Double, _ motion: Motion) -> some View {
        if let image = ThemeArt.image(name) {
            let size = stage.size
            let side = min(size.width * 1.1, max(size.width * 0.54, size.height * 0.72))
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
                .posed(motion.pose(at: time), size: CGSize(width: side, height: side), origin: UnitPoint(x: 0.95, y: 0.05))
                .offset(x: size.width * (1 - right) - side, y: size.height * top)
        }
    }
}

/// The paper's light beam, `--style-paper-beam`.
struct PaperBeam: View {
    let size: CGSize
    let dark: Bool
    let phone: Bool

    var body: some View {
        Canvas { context, size in
            context.fillLinear(phoneBox(size, phone), angle: 122, dark ? [
                CSSStop(nil, 0.44), CSSStop(0x0F11_1618, 0.52), CSSStop(0xFFBE_7217, 0.61),
                CSSStop(0x0F11_1614, 0.68), CSSStop(0xFFBE_7220, 0.77), CSSStop(nil, 0.86),
            ] : [
                CSSStop(nil, 0.44), CSSStop(0x8D79_6814, 0.52), CSSStop(0xFFF6_DFBA, 0.61),
                CSSStop(0x8976_6611, 0.68), CSSStop(0xFFF4_D8CC, 0.77), CSSStop(nil, 0.86),
            ])
        }
    }
}

/// The paper's warm glow, `--style-paper-glow`.
struct PaperGlow: View {
    let size: CGSize
    let dark: Bool
    let phone: Bool

    var body: some View {
        Canvas { context, size in
            let box = phoneBox(size, phone)
            context.fillEllipse(
                box, center: CGPoint(x: box.minX + box.width * 0.94, y: box.minY + box.height * 0.06),
                rx: box.width * 0.68, ry: box.height * 0.58,
                [CSSStop(dark ? 0xC883_4B22 : 0xF7CF_9666, 0), CSSStop(nil, 0.64)]
            )
            context.fillLinear(box, angle: 116, dark
                ? [CSSStop(nil, 0.36), CSSStop(0xC986_4C12, 0.54), CSSStop(0xFFC8_8218, 0.64), CSSStop(nil, 0.78)]
                : [CSSStop(nil, 0.36), CSSStop(0xF8DD_B530, 0.54), CSSStop(0xFFF9_EA72, 0.64), CSSStop(nil, 0.78)])
        }
    }
}

/// On a phone the beam and glow stretch to `100% 165%`, anchored at the bottom.
private func phoneBox(_ size: CGSize, _ phone: Bool) -> CGRect {
    guard phone else { return CGRect(origin: .zero, size: size) }
    return CGRect(x: 0, y: size.height * (1 - 1.65), width: size.width, height: size.height * 1.65)
}

// MARK: - Sunset

struct SunsetBackdrop: View {
    let stage: Stage

    var body: some View {
        let size = stage.size
        switch stage.placement {
        case .reading:
            ZStack {
                LinearGradient(
                    colors: stage.dark ? [Color(rgba: 0x1D1E_21FF), Color(rgba: 0x2521_20FF)]
                        : [Color(rgba: 0xEEF3_F8FF), Color(rgba: 0xFFF1_DFFF)],
                    startPoint: .top, endPoint: .bottom
                )
                SunsetPicture(stage: stage, size: size)
                    .opacity(stage.dark ? 0.41 : 0.54)
                    // `linear-gradient(to top, #0008, black 28%, #000b 75%)`
                    .mask(LinearGradient(stops: [
                        .init(color: .black.opacity(0.733), location: 0),
                        .init(color: .black.opacity(0.733), location: 0.25),
                        .init(color: .black, location: 0.72),
                        .init(color: .black.opacity(0.533), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
            }
        case .page:
            SunsetPicture(stage: stage, size: size).opacity(0.45)
        case .hero where stage.portrait && stage.dark:
            // The horizon moves up to 40%; the near forest, scaled up, carries on below it.
            let sky = CGSize(width: size.width, height: size.height * 4 / 7)
            ZStack(alignment: .topLeading) {
                if let forest = ThemeArt.image("sunset-dark-ridge-near"), forest.size.height > 0 {
                    let height = size.height * 3.2
                    Image(uiImage: forest)
                        .resizable()
                        .frame(width: height * forest.size.width / forest.size.height, height: height)
                        .offset(y: size.height - height)
                }
                SunsetPicture(stage: stage, size: sky, wideClouds: true)
                    .mask(LinearGradient(stops: [
                        .init(color: .black, location: 0.9), .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom))
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        case .hero where stage.portrait:
            CoverImage(name: "sunset-light-portrait", size: size, position: UnitPoint(x: 0.78, y: 0.4))
        case .hero:
            SunsetPicture(stage: stage, size: size)
        }
    }
}

/// `--style-sunset`, and at dusk the layers that move over it: a breathing glow, two cloud banks
/// drifting between the ridges.
struct SunsetPicture: View {
    let stage: Stage
    let size: CGSize
    var wideClouds = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            CoverImage(name: stage.dark ? "sunset-dark" : "sunset-light", size: size)
            if stage.dark, stage.moving {
                TimelineView(.animation(minimumInterval: stage.frameInterval)) { timeline in
                    DuskLayers(stage: stage, size: size, wideClouds: wideClouds, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

struct DuskLayers: View {
    let stage: Stage
    let size: CGSize
    let wideClouds: Bool
    let time: TimeInterval

    var body: some View {
        let slow = stage.slow
        let glow = CGSize(width: size.width * 1.12, height: size.height * 1.12)
        ZStack(alignment: .topLeading) {
            DuskGlow(size: glow, radius: 0.36 * max(stage.size.width, stage.size.height))
                .posed(Motion(poses: [
                    Pose(at: 0, scaleX: 0.94, scaleY: 0.94, opacity: 0.56),
                    Pose(at: 1, scaleX: 1.07, scaleY: 1.07),
                ], duration: slow ? 32 : 16, delay: -4).pose(at: time), size: glow, origin: UnitPoint(x: 0.76, y: 0.69))
                .frame(width: glow.width, height: glow.height)
                .offset(x: -size.width * 0.06, y: -size.height * 0.06)
            clouds("sunset-clouds-high-dark", top: 0.12, height: 0.66, duration: slow ? 128 : 64, delay: 0)
                .opacity(0.74)
            CoverImage(name: "sunset-dark-ridge-far", size: size)
            clouds("sunset-clouds-valley-dark", top: 0.65, height: 0.21, duration: slow ? 256 : 128, delay: -36)
                .opacity(0.64)
            CoverImage(name: "sunset-dark-ridge-near", size: size)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    /// A cloud bank twice as wide as the scene, tiled at half its width and sliding by one tile.
    @ViewBuilder
    private func clouds(_ name: String, top: Double, height: Double, duration: Double, delay: Double) -> some View {
        if let image = ThemeArt.image(name) {
            let band = CGSize(width: max(size.width * 2, wideClouds ? size.height * 4 : 2200), height: size.height * height)
            HStack(spacing: 0) {
                Image(uiImage: image).resizable()
                Image(uiImage: image).resizable()
            }
            .frame(width: band.width, height: band.height)
            .posed(Motion(poses: [Pose(at: 0, x: -0.5), Pose(at: 1)], duration: duration, delay: delay,
                          alternate: false, linear: true).pose(at: time), size: band)
            .offset(y: size.height * top)
        }
    }
}

/// `radial-gradient(circle 36vmax at 76% 69%, …)` behind the dusk sun.
struct DuskGlow: View {
    let size: CGSize
    let radius: CGFloat

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fillEllipse(
                rect, center: CGPoint(x: size.width * 0.76, y: size.height * 0.69), rx: radius, ry: radius,
                [CSSStop(0xFFB8_5E4D, 0), CSSStop(0xEB7C_3A1F, 0.44), CSSStop(nil, 0.74)]
            )
        }
    }
}
