import NanobotDesign
import NanobotModel
import SwiftUI

struct ChatScreen: View {
    @Bindable var store: ChatStore
    let workspace: Workspace
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isNearBottom = true
    @State private var confirmsDelete = false
    @State private var keepsTop = false
    @State private var releaseTop: Task<Void, Never>?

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
        // Open at the end, and keep the end in place as output arrives. A short topic starts at the
        // top, as in the WebUI, so a row that opens grows down. While a row the reader tapped
        // opens or closes, keep the top instead: the row stays under the finger.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(keepsTop ? .top : .bottom, for: .sizeChanges)
        .defaultScrollAnchor(store.transcript.visibleRows.isEmpty ? .bottom : .top, for: .alignment)
        .environment(\.disclose, Disclose { holdTop() })
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: EdgeInsets.self) { $0.contentInsets } action: { _, _ in
            // The bars and the keyboard can settle after the end is first shown, and a topic opened
            // again picks its end before its bars are in: until the reader scrolls, show the end.
            if !position.isPositionedByUser { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: store.revision) {
            // Follow new output only while the reader is already at the end.
            if isNearBottom { position.scrollTo(edge: .bottom) }
        }
        .background(Palette.canvas)
        // Floats over the transcript, just above the bar. Inside the bar it would make the bar taller
        // as it came and went, shifting the transcript and hiding the end it points to.
        .overlay(alignment: .bottom) {
            ZStack {
                if !isNearBottom {
                    Button("Jump to latest", systemImage: "arrow.down") {
                        withAnimation(.smooth) { position.scrollTo(edge: .bottom) }
                    }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .padding(.bottom, 10)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy, value: isNearBottom)
        }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 10) {
                ConnectionBanner(status: workspace.status)
                Composer(store: store, isConnected: workspace.isConnected)
            }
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

    /// For the length of a row's animation, size changes keep the top of the transcript in place.
    private func holdTop() {
        keepsTop = true
        releaseTop?.cancel()
        releaseTop = Task {
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { keepsTop = false }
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

/// Opens or closes part of a transcript row. The chat screen supplies it to keep the row where the
/// reader tapped it: at the end of a topic the scroll view otherwise keeps the end in place, and
/// pushes the row up by whatever opens.
struct Disclose {
    var holdPlace: @MainActor () -> Void = {}

    @MainActor func callAsFunction(_ change: () -> Void) {
        holdPlace()
        withAnimation(.snappy, change)
    }
}

extension EnvironmentValues {
    @Entry var disclose = Disclose()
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
