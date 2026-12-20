import SwiftUI

/// The WebUI's Appearance styles (`webui/src/styles/theme-styles.css`). Like the WebUI, which keeps the
/// choice in the browser, the app keeps it on the device.
public enum ThemeStyle: String, CaseIterable, Identifiable, Sendable {
    case `default`, paper, sunset

    public static let storageKey = "nanobot.themeStyle"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .default: "Default"
        case .paper: "Paper"
        case .sunset: "Sunset"
        }
    }

    /// Paper and Sunset paint a scene and warm the canvas, the user's bubble and the accent.
    public var isPainted: Bool { self != .default }
}

/// Where a backdrop sits. The WebUI paints each place differently.
public enum BackdropPlacement: Sendable {
    /// The overview: the whole scene at full strength.
    case hero
    /// Behind a topic: fainter and slower, fading toward the composer.
    case reading
    /// Behind settings: the still picture at reduced strength.
    case page
}

extension EnvironmentValues {
    @Entry public var themeStyle: ThemeStyle = .default
}

extension Palette {
    /// `--background`, warmed under a style.
    public static func canvas(_ style: ThemeStyle) -> Color {
        style.isPainted ? Color(light: 0xFCFAF8, dark: 0x1D1E20) : canvas
    }

    /// The user's message surface; `--style-message` under a style.
    public static func userBubble(_ style: ThemeStyle) -> Color {
        style.isPainted ? Color(light: 0xF8EDE0, dark: 0x39332F) : userBubble
    }

    /// The send button; `--style-accent` under a style.
    public static func accent(_ style: ThemeStyle) -> Color {
        style.isPainted ? Color(light: 0xC85214, dark: 0xEF9847) : brand
    }

    /// `--liquid-glass-surface-bg`: the frosted card that lists sit on over a scene.
    static let paintedSurface = Color(light: 0xFFFFFF, dark: 0x313133)
}

/// A list row's surface: the canvas under Default, a frosted card over a style's scene.
public struct SurfaceBackground: View {
    private let highlighted: Bool
    @Environment(\.themeStyle) private var style
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(highlighted: Bool = false) {
        self.highlighted = highlighted
    }

    public var body: some View {
        if style.isPainted {
            ZStack {
                if !reduceTransparency { Rectangle().fill(.ultraThinMaterial) }
                Palette.paintedSurface.opacity(reduceTransparency ? 1 : 0.7)
                if highlighted { Palette.ink.opacity(0.06) }
            }
        } else if highlighted {
            Palette.ink.opacity(0.04)
        } else {
            Palette.canvas
        }
    }
}

extension View {
    /// The screen's canvas: plain under Default, the style's scene under Paper or Sunset.
    public func themedBackground(_ placement: BackdropPlacement) -> some View {
        background { ThemeBackdrop(placement).ignoresSafeArea() }
    }
}
