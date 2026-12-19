import NanobotDesign
import NanobotModel
import SwiftUI

struct ChatScreen: View {
    @Bindable var store: ChatStore
    let workspace: Workspace
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isNearBottom = true
    @State private var confirmsDelete = false

    private var session: SessionSummary? { workspace.sessions.session(for: store.chatId) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                content
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: store.revision) {
            // Follow new output only while the reader is already at the end.
            if isNearBottom { position.scrollTo(edge: .bottom) }
        }
        .background(Palette.canvas)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 10) {
                if !isNearBottom {
                    Button("Jump to latest", systemImage: "arrow.down") {
                        withAnimation(.smooth) { position.scrollTo(edge: .bottom) }
                    }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .transition(.scale.combined(with: .opacity))
                }
                ConnectionBanner(status: workspace.status)
                Composer(store: store, isConnected: workspace.isConnected)
            }
            .animation(.snappy, value: isNearBottom)
        }
        .navigationTitle(workspace.sessions.title(for: store.chatId))
        .navigationSubtitle(workspace.modelName(for: store.chatId) ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.reload() } }
                    if session != nil {
                        ShareLink(item: transcriptText, subject: Text(workspace.sessions.title(for: store.chatId))) {
                            Label("Share Transcript", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button("Delete Topic", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    }
                }
            }
        }
        .confirmationDialog("Delete this topic?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete Topic", role: .destructive) {
                if let session { Task { await workspace.delete(session) } }
            }
        } message: {
            Text("It will be deleted from the gateway for every device.")
        }
        .task { await store.open() }
        .sensoryFeedback(.impact(weight: .light), trigger: store.sentCount)
        .sensoryFeedback(.success, trigger: store.finishedCount)
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading where store.transcript.rows.isEmpty:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 120)
        case .failed(let reason):
            ContentUnavailableView {
                Label("Couldn't open this topic", systemImage: "bubble.left.and.exclamationmark.bubble.right")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again") { Task { await store.reload() } }.buttonStyle(.glass)
            }
            .padding(.top, 80)
        default:
            let rows = store.transcript.visibleRows
            if rows.isEmpty && !store.transcript.isWorking {
                EmptyChat { prompt in store.draft = prompt }
            }
            ForEach(rows) { row in
                TranscriptRowView(row: row, isLive: store.transcript.isWorking && row.id == rows.last?.id)
                    .id(row.id)
            }
            if store.transcript.isWorking && !store.transcript.isStreamingAnswer {
                WorkingIndicator(since: store.workingSince)
            }
            // Lazy stacks only estimate content size, so the end's visibility decides "at the bottom".
            Color.clear
                .frame(height: 1)
                .onScrollVisibilityChange(threshold: 0.01) { visible in isNearBottom = visible }
        }
    }

    private var transcriptText: String {
        store.transcript.visibleRows.compactMap { row in
            switch row.content {
            case .user(let text): "You: \(text)"
            case .assistant(let text): "nanobot: \(text)"
            default: nil
            }
        }
        .joined(separator: "\n\n")
    }
}

/// A brand-new chat: the mark and a few prompts that show what the agent is for.
struct EmptyChat: View {
    let choose: (String) -> Void

    private static let starters = [
        ("sparkles", "What can you help me with?"),
        ("brain.head.profile", "What do you remember about me?"),
        ("calendar.badge.clock", "What's on my schedule?"),
    ]

    var body: some View {
        VStack(spacing: 22) {
            BrandMark().frame(width: 64, height: 64)
            Text("What should we work on?")
                .font(.title2.weight(.semibold))
            VStack(spacing: 10) {
                ForEach(Self.starters, id: \.1) { icon, prompt in
                    Button {
                        choose(prompt)
                    } label: {
                        Label(prompt, systemImage: icon)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    .tint(Palette.brandDeep)
                }
            }
            .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
    }
}

/// Between events: the turn is alive but has nothing new to show.
struct WorkingIndicator: View {
    let since: Date?

    var body: some View {
        HStack(spacing: 6) {
            PulseDot(size: 7)
            Text("Working…")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .shimmer()
            if let since {
                Text(timerInterval: since...Date.distantFuture, countsDown: false)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, -5)
        .transition(.opacity)
    }
}
