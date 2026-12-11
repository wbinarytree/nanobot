import SwiftUI

/// A short-lived notice for failures and confirmations that need no decision.
public struct ToastMessage: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public var text: String
    public var isError: Bool

    public init(_ text: String, isError: Bool = true) {
        self.text = text
        self.isError = isError
    }
}

extension View {
    /// Shows `message` in a glass capsule at the top, dismissed after a few seconds or on tap.
    public func toast(_ message: Binding<ToastMessage?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}

struct ToastModifier: ViewModifier {
    @Binding var message: ToastMessage?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let current = message {
                    Label {
                        Text(current.text).multilineTextAlignment(.leading)
                    } icon: {
                        Image(systemName: current.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(current.isError ? Palette.danger : Palette.success)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { message = nil }
                    .task(id: current.id) {
                        try? await Task.sleep(for: .seconds(4))
                        if message?.id == current.id { message = nil }
                    }
                    .accessibilityAddTraits(.isStaticText)
                }
            }
            .animation(.snappy, value: message)
            .sensoryFeedback(trigger: message) { _, now in
                guard let now else { return nil }
                return now.isError ? .error : .success
            }
    }
}
