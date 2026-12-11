import NanobotKit
import SwiftUI

struct SessionListView: View {
    @Environment(AppModel.self) private var model
    @State private var isCreating = false
    @State private var createError: String?

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            List(model.sessions) { session in
                NavigationLink(value: session.chatId) {
                    SessionRow(session: session)
                }
            }
            .overlay {
                if model.sessions.isEmpty {
                    ContentUnavailableView(
                        "No chats yet",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(model.sessionsError ?? "Start one here or in the WebUI.")
                    )
                }
            }
            .refreshable { await model.refreshSessions() }
            .navigationTitle("Chats")
            .navigationDestination(for: String.self) { chatId in
                ChatView(chat: model.chat(chatId), title: title(for: chatId))
            }
            .safeAreaInset(edge: .top) {
                ConnectionBanner(status: model.status)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: newChat) {
                        if isCreating { ProgressView() } else { Image(systemName: "square.and.pencil") }
                    }
                    .disabled(isCreating || model.status != .connected)
                    .accessibilityLabel("New chat")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if let host = model.serverURL?.host() { Text(host) }
                        Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            model.signOut()
                        }
                    } label: {
                        Image(systemName: "server.rack")
                    }
                    .accessibilityLabel("Gateway")
                }
            }
            .alert("Could not start a chat", isPresented: .constant(createError != nil)) {
                Button("OK") { createError = nil }
            } message: {
                Text(createError ?? "")
            }
        }
    }

    private func title(for chatId: String) -> String {
        model.sessions.first { $0.chatId == chatId }?.displayTitle.nonEmpty ?? "New chat"
    }

    private func newChat() {
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                model.path.append(try await model.newChat())
            } catch {
                createError = error.localizedDescription
            }
        }
    }
}

private struct SessionRow: View {
    let session: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.displayTitle.nonEmpty ?? "New chat")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if session.isRunning {
                    ProgressView().controlSize(.small)
                } else if let date = session.lastActivity {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !session.title.isEmpty, !session.preview.isEmpty {
                Text(session.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Shown only while the socket is not usable; a connected gateway needs no chrome.
struct ConnectionBanner: View {
    let status: ConnectionStatus

    var body: some View {
        if let text {
            Label(text, systemImage: isFailure ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath")
                .font(.footnote)
                .foregroundStyle(isFailure ? .red : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: .capsule)
                .padding(.bottom, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var text: String? {
        switch status {
        case .connected: nil
        case .connecting: "Connecting…"
        case .reconnecting(let reason): "Reconnecting · \(reason)"
        case .failed(let reason): reason
        }
    }

    private var isFailure: Bool {
        if case .failed = status { true } else { false }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
