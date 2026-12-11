import NanobotDesign
import NanobotModel
import NanobotProtocol
import SwiftUI

struct TranscriptRowView: View {
    let row: TranscriptRow
    /// The newest row of a running turn: still changing.
    let isLive: Bool

    var body: some View {
        switch row.content {
        case .user(let text):
            UserBubble(text: text)
        case .assistant(let text):
            AssistantMessage(text: text, isLive: isLive)
        case .reasoning(let text, let isStreaming):
            ReasoningView(text: text, isStreaming: isStreaming)
        case .activity(let calls, let notes):
            ActivityCard(calls: calls, notes: notes, isLive: isLive)
        case .fileEdits(let edits):
            FileEditsCard(edits: edits)
        case .notice(let text, let isFailure):
            NoticeView(text: text, isFailure: isFailure)
        }
    }
}

struct UserBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(verbatim: text)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(Palette.userBubble, in: .rect(cornerRadius: 21, style: .continuous))
                .contextMenu {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                    ShareLink(item: text)
                }
        }
        .padding(.top, 6)
    }
}

struct AssistantMessage: View {
    let text: String
    let isLive: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MarkdownText(text)
                .textSelection(.enabled)
            if !isLive {
                HStack(spacing: 18) {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = text
                        copied = true
                    }
                    .contentTransition(.symbolEffect(.replace))
                    ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
                }
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.tertiary)
                .buttonStyle(.plain)
                .sensoryFeedback(.success, trigger: copied) { _, now in now }
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.6))
                    copied = false
                }
            }
        }
    }
}

struct ReasoningView: View {
    let text: String
    let isStreaming: Bool
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { isOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                    Text(isStreaming ? "Thinking" : "Thought").shimmer(isStreaming)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .rotationEffect(.degrees(isOpen || isStreaming ? 90 : 0))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.indigo)
            }
            .buttonStyle(.plain)
            .disabled(isStreaming)
            if isOpen || isStreaming {
                Text(isStreaming ? String(text.suffix(400)) : text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .lineLimit(isStreaming ? 5 : nil)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Palette.indigo.opacity(0.35)).frame(width: 2)
                    }
                    .transition(.opacity)
            }
        }
    }
}

struct NoticeView: View {
    let text: String
    let isFailure: Bool

    var body: some View {
        if isFailure {
            Label {
                Text(text).font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Palette.danger.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.danger.opacity(0.22))
            }
        } else {
            Label(text, systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}
