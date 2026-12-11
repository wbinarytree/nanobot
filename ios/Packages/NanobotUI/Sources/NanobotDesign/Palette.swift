import SwiftUI
import UIKit

/// nanobot's colors: the WebUI brand tokens (`webui/src/styles/tokens.css`) on warm iOS surfaces.
public enum Palette {
    public static let brand = Color(light: 0xEF8E30, dark: 0xF4A949)
    public static let brandDeep = Color(light: 0xC6681B, dark: 0xF6B866)
    public static let teal = Color(light: 0x207781, dark: 0x91D6DE)
    public static let indigo = Color(light: 0x646CA4, dark: 0xC6C9E4)
    public static let success = Color(light: 0x1E8A4A, dark: 0x6FD39A)
    public static let danger = Color(light: 0xB42318, dark: 0xF8A5A5)

    /// Screen background: warm paper in light mode, warm charcoal in dark.
    public static let canvas = Color(light: 0xFBF9F6, dark: 0x1A1918)
    /// Raised surfaces such as activity cards.
    public static let card = Color(light: 0xFFFFFF, dark: 0x252423)
    /// Recessed surfaces such as code and tool output.
    public static let inset = Color(light: 0xF4F1EC, dark: 0x1F1E1D)
    public static let hairline = Color(light: 0xE9E5DF, dark: 0x363432)
    public static let userBubble = Color(light: 0xF7E8D8, dark: 0x3A2F25)
    public static let inlineCode = Color(light: 0xB25A14, dark: 0xF6C17D)

    /// Graph lanes follow the WebUI trajectory: brand, then teal, then indigo.
    public static func lane(_ index: Int) -> Color {
        [brand, teal, indigo, brandDeep][index % 4]
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
