import NanobotKit
import SwiftUI

struct ChatView: View {
    @Environment(AppModel.self) private var app
    let chat: ChatModel
    let title: String

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(chat.transcript.visibleRows) { row in
                    TranscriptRowView(row: row)
                }
                if chat.transcript.isWorking {
                    WorkingIndicator()
                }
            }
            .padding()
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if chat.isLoading { ProgressView() }
        }
        .safeAreaInset(edge: .top) {
            ConnectionBanner(status: app.status)
        }
        .safeAreaInset(edge: .bottom) {
            ComposerView(chat: chat)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await chat.open() }
        .onDisappear { app.closeChat(chat.chatId) }
    }
}

private struct WorkingIndicator: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Working…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ComposerView: View {
    @Bindable var chat: ChatModel
    @State private var sent = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = chat.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message nanobot", text: $chat.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .accessibilityIdentifier("composer")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                // Like the TUI, a message sent mid-turn joins the running conversation.
                if chat.transcript.isWorking && !chat.canSend {
                    Button {
                        Task { await chat.stop() }
                    } label: {
                        Image(systemName: "stop.circle.fill").font(.title)
                    }
                    .accessibilityLabel("Stop")
                } else {
                    Button {
                        sent += 1
                        Task { await chat.submit() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                    }
                    .disabled(!chat.canSend)
                    .accessibilityLabel("Send")
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .sensoryFeedback(.impact(weight: .light), trigger: sent)
    }
}
