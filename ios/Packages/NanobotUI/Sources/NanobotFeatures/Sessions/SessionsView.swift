import NanobotDesign
import NanobotModel
import SwiftUI

struct SessionsView: View {
    @Bindable var workspace: Workspace
    let signOut: () -> Void
    @State private var pendingDelete: SessionSummary?
    @State private var showsSettings = false

    private var store: SessionsStore { workspace.sessions }

    var body: some View {
        @Bindable var store = store
        List(selection: $workspace.selection) {
            ForEach(store.sections, id: \.section) { group in
                Section {
                    ForEach(group.sessions) { session in
                        SessionRow(session: session)
                            .tag(session.chatId)
                            .listRowBackground(rowBackground(session))
                            .swipeActions(edge: .trailing) {
                                // The swipe is the confirmation; the row leaves as it ends.
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    Task { await workspace.delete(session) }
                                }
                            }
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = session }
                            }
                    }
                } header: {
                    Text(group.section.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.canvas)
        .overlay { emptyState }
        .searchable(text: $store.query, prompt: "Search chats")
        .refreshable { await store.load() }
        .navigationTitle("Chats")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New chat", systemImage: "square.and.pencil") {
                    Task { await workspace.newChat() }
                }
                .disabled(!workspace.isConnected || workspace.isCreatingChat)
            }
        }
        .safeAreaInset(edge: .bottom) {
            ConnectionBanner(status: workspace.status).padding(.bottom, 8)
        }
        .confirmationDialog(
            "Delete this chat?", isPresented: .init(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { session in
            Button("Delete Chat", role: .destructive) {
                Task { await workspace.delete(session) }
            }
        } message: { session in
            Text("“\(session.displayTitle)” will be deleted from the gateway for every device.")
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(workspace: workspace, signOut: signOut)
        }
    }

    private func rowBackground(_ session: SessionSummary) -> some View {
        Group {
            if workspace.selection == session.chatId {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.brand.opacity(0.14))
                    .padding(.horizontal, 8)
            } else {
                Color.clear
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch store.phase {
        case .loading where store.sessions.isEmpty:
            ProgressView()
        case .failed(let reason):
            ContentUnavailableView {
                Label("Couldn't load chats", systemImage: "wifi.exclamationmark")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
                    .buttonStyle(.glass)
            }
        case .loaded where store.sessions.isEmpty:
            ContentUnavailableView {
                BrandMark().frame(width: 76, height: 76).padding(.bottom, 4)
                Text("No chats yet")
            } description: {
                Text("Chats you start here continue in the WebUI and terminal, and the other way round.")
            } actions: {
                Button("Start a chat", systemImage: "square.and.pencil") {
                    Task { await workspace.newChat() }
                }
                .buttonStyle(.glassProminent)
                .disabled(!workspace.isConnected)
            }
        case .loaded where store.sections.isEmpty:
            ContentUnavailableView.search(text: store.query)
        default:
            EmptyView()
        }
    }
}

struct SessionRow: View {
    let session: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(session.displayTitle)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if session.needsAttention {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.brand)
                        .accessibilityLabel("Needs attention")
                }
                if let date = session.lastActivity {
                    Text(Self.timestamp(date))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if session.isRunning {
                HStack(spacing: 2) {
                    PulseDot(size: 6)
                    Text("Running")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.brandDeep)
                        .shimmer()
                }
                .padding(.leading, -4)
            } else if let preview = secondaryLine {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 6)
    }

    private var secondaryLine: String? {
        let preview = session.preview.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preview.isEmpty, !session.title.isEmpty, preview != session.title else { return nil }
        return preview
    }

    static func timestamp(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if let week = calendar.date(byAdding: .day, value: -6, to: now), date > week {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// Shown only while the socket is not usable.
struct ConnectionBanner: View {
    let status: ConnectionStatus

    var body: some View {
        Group {
            switch status {
            case .connected:
                EmptyView()
            case .connecting:
                StatusPill("Connecting…", isBusy: true)
            case .reconnecting(let reason):
                StatusPill("Reconnecting · \(reason)", isBusy: true)
            case .failed(let reason):
                StatusPill(reason, systemImage: "exclamationmark.triangle.fill", tint: Palette.danger)
            }
        }
        .animation(.snappy, value: status)
    }
}
