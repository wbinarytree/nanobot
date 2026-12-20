import NanobotDesign
import SwiftUI

/// The WebUI's Appearance styles as swatches, each a still of its own scene.
struct StylePicker: View {
    @Binding var selection: ThemeStyle

    var body: some View {
        HStack(spacing: 12) {
            ForEach(ThemeStyle.allCases) { style in
                let chosen = selection == style
                Button {
                    selection = style
                } label: {
                    VStack(spacing: 8) {
                        ThemeBackdrop(.hero, still: true)
                            .environment(\.themeStyle, style)
                            .frame(height: 92)
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(chosen ? Palette.ink : Palette.hairline, lineWidth: chosen ? 2 : 1)
                            }
                        Text(style.title)
                            .font(.subheadline.weight(chosen ? .semibold : .regular))
                            .foregroundStyle(chosen ? Palette.ink : Palette.muted)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        .animation(.snappy, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
