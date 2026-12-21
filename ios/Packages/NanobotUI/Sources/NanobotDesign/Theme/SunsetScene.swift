import SwiftUI

/// Sunset: the WebUI's painted valley. At dusk a glow breathes behind the sun and clouds drift between
/// the ridges. On a phone held upright the horizon sits higher, leaving the topics room below it.
struct SunsetScene: View {
    let stage: Stage

    var body: some View {
        let size = stage.size
        if stage.portrait && stage.dark {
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
        } else if stage.portrait {
            CoverImage(name: "sunset-light-portrait", size: size, position: UnitPoint(x: 0.78, y: 0.4))
        } else {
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
            if stage.dark, let motion = stage.motion {
                Moving(motion) { time in
                    DuskLayers(stage: stage, size: size, wideClouds: wideClouds, time: time)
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
        let glow = CGSize(width: size.width * 1.12, height: size.height * 1.12)
        ZStack(alignment: .topLeading) {
            DuskGlow(size: glow, radius: 0.36 * max(stage.size.width, stage.size.height))
                .posed(Motion(poses: [
                    Pose(at: 0, scaleX: 0.94, scaleY: 0.94, opacity: 0.56),
                    Pose(at: 1, scaleX: 1.07, scaleY: 1.07),
                ], duration: 16, delay: -4).pose(at: time), size: glow, origin: UnitPoint(x: 0.76, y: 0.69))
                .frame(width: glow.width, height: glow.height)
                .offset(x: -size.width * 0.06, y: -size.height * 0.06)
            clouds("sunset-clouds-high-dark", top: 0.12, height: 0.66, duration: 64, delay: 0)
                .opacity(0.74)
            CoverImage(name: "sunset-dark-ridge-far", size: size)
            clouds("sunset-clouds-valley-dark", top: 0.65, height: 0.21, duration: 128, delay: -36)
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
