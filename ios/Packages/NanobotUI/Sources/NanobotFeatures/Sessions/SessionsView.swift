import NanobotDesign
import NanobotModel
import SwiftUI

/// The WebUI's overview on a phone: project tabs, then live topics and one quiet list per project.
struct SessionsView: View {
    @Bindable var workspace: Workspace
    let signOut: () -> Void
    @State private var showsSettings = false
    @State private var showsActive = false
    @State private var confirmsSignOut = false
    @State private var isSearching = false
    @State private var renaming: Topic?
    @State private var pendingDelete: [Topic] = []
    @FocusState private var searchFocused: Bool

    private var store: SessionsStore { workspace.sessions }
    private var catalog: TopicCatalog { store.catalog }

    var body: some View {
        let catalog = self.catalog
        List(selection: $workspace.selection) {
            if store.showsArchive {
                ArchiveRows(workspace: workspace, catalog: catalog, pendingDelete: $pendingDelete)
            } else {
                openSections(catalog)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(Palette.canvas)
        .overlay { emptyState(catalog) }
        .refreshable { await store.load() }
        .safeAreaBar(edge: .top) { header(catalog) }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 8) {
                if !store.selection.isEmpty { SelectionBar(workspace: workspace, catalog: catalog, pendingDelete: $pendingDelete) }
                ConnectionBanner(status: workspace.status)
            }
            .padding(.bottom, 8)
            .animation(.snappy, value: store.selection.isEmpty)
        }
        .navigationTitle("Topics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbar { toolbar(catalog) }
        .sheet(isPresented: $showsSettings) {
            SettingsView(workspace: workspace, signOut: signOut)
        }
        .sheet(isPresented: $showsActive) {
            ActiveTopicsSheet(topics: catalog.live) { topic in
                showsActive = false
                workspace.selection = topic.id
            }
        }
        .confirmationDialog("Switch host?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive, action: signOut)
        } message: {
            Text("Signing out forgets the password on this device. Your topics stay on the gateway.")
        }
        .deleteConfirmation($pendingDelete) { topics in
            Task { await workspace.delete(topics) }
        }
        .renameAlert($renaming) { topic, title in
            Task { await workspace.rename(topic, to: title) }
        }
    }

    // MARK: Open topics

    @ViewBuilder
    private func openSections(_ catalog: TopicCatalog) -> some View {
        let live = store.scope == .all ? catalog.live(matching: store.query) : []
        if !live.isEmpty {
            Section {
                rows(live)
            } header: {
                TopicSectionHeader(title: "Active")
            }
        }
        ForEach(catalog.sections(in: store.scope, matching: store.query)) { section in
            Section {
                rows(section.topics)
            } header: {
                TopicSectionHeader(title: section.project.name) {
                    if section.project.isGeneral {
                        Button("New topic in \(section.project.name)", systemImage: "square.and.pencil") {
                            Task { await workspace.newChat() }
                        }
                        .disabled(!workspace.isConnected || workspace.isCreatingChat)
                    }
                    Menu("Actions for \(section.project.name)", systemImage: "ellipsis") {
                        Button("Archived", systemImage: "archivebox") {
                            store.scope = .project(section.project.id)
                            store.showsArchive = true
                        }
                    }
                }
            }
        }
    }

    private func rows(_ topics: [Topic]) -> some View {
        ForEach(topics) { topic in
            TopicRow(
                topic: topic,
                isSelected: store.selection.contains(topic.key),
                isSelecting: !store.selection.isEmpty,
                toggleSelection: { toggle(topic) }
            ) {
                TopicActions(topic: topic, workspace: workspace, renaming: $renaming, pendingDelete: $pendingDelete) {
                    toggle(topic)
                }
            }
            .tag(store.selection.isEmpty ? Optional(topic.id) : nil)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 10))
            .listRowBackground(store.selection.contains(topic.key) ? Palette.ink.opacity(0.04) : Palette.canvas)
            // The swipe is the confirmation; the row leaves as it ends.
            .swipeActions(edge: .trailing) {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    Task { await workspace.delete(topic.session) }
                }
                Button("Archive", systemImage: "archivebox") {
                    Task { await workspace.setArchived([topic], archived: true) }
                }
                .tint(Palette.muted)
            }
            .swipeActions(edge: .leading) {
                Button(topic.pinned ? "Unpin" : "Pin", systemImage: topic.pinned ? "pin.slash" : "pin") {
                    Task { await workspace.setPinned(topic, !topic.pinned) }
                }
                .tint(Palette.brand)
            }
            .contextMenu {
                TopicActions(topic: topic, workspace: workspace, renaming: $renaming, pendingDelete: $pendingDelete) {
                    toggle(topic)
                }
            }
        }
    }

    private func toggle(_ topic: Topic) {
        if store.selection.remove(topic.key) == nil { store.selection.insert(topic.key) }
    }

    // MARK: Header

    private func header(_ catalog: TopicCatalog) -> some View {
        @Bindable var store = store
        return VStack(spacing: 10) {
            if isSearching {
                SearchField(text: $store.query, focused: $searchFocused) {
                    store.query = ""
                    isSearching = false
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            TopicTabs(
                tabs: catalog.tabs(archived: store.showsArchive),
                scope: $store.scope
            ) {
                Menu("More actions", systemImage: "ellipsis") {
                    Button(store.showsArchive ? "Active" : "Archived", systemImage: store.showsArchive ? "arrow.left" : "archivebox") {
                        store.showsArchive.toggle()
                        store.selection = []
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .animation(.snappy, value: isSearching)
    }

    @ToolbarContentBuilder
    private func toolbar(_ catalog: TopicCatalog) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                store.scope = .all
                store.showsArchive = false
                store.selection = []
            } label: {
                BrandMark().frame(width: 26, height: 26)
            }
            .accessibilityLabel("Home")
        }
        .sharedBackgroundVisibility(.visible)
        if !catalog.live.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsActive = true } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Palette.muted.opacity(0.7)).frame(width: 6, height: 6)
                        Text("\(catalog.live.count)").monospacedDigit()
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 4)
                }
                .accessibilityLabel("Active topics: \(catalog.live.count)")
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("New topic", systemImage: "square.and.pencil") {
                Task { await workspace.newChat() }
            }
            .disabled(!workspace.isConnected || workspace.isCreatingChat)
            Menu("More", systemImage: "ellipsis") {
                Button("Search", systemImage: "magnifyingglass") {
                    isSearching = true
                    searchFocused = true
                }
                Divider()
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
                Button("Switch host", systemImage: "laptopcomputer") { confirmsSignOut = true }
            }
        }
    }

    // MARK: Empty states

    @ViewBuilder
    private func emptyState(_ catalog: TopicCatalog) -> some View {
        switch store.phase {
        case .loading where store.sessions.isEmpty:
            ProgressView()
        case .failed(let reason):
            ContentUnavailableView {
                Label("Couldn't load topics", systemImage: "wifi.exclamationmark")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
                    .buttonStyle(.glass)
            }
        case .loaded where store.showsArchive:
            if catalog.archived(in: store.scope, matching: store.query).isEmpty {
                QuietEmpty(text: store.query.isEmpty ? "No archived sessions" : "No matches")
            }
        case .loaded where catalog.open.isEmpty:
            VStack(spacing: 14) {
                QuietEmpty(text: "No active sessions")
                Button {
                    Task { await workspace.newChat() }
                } label: {
                    Label("New topic", systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glass)
                .disabled(!workspace.isConnected)
            }
        case .loaded where catalog.sections(in: store.scope, matching: store.query).isEmpty
            && (store.scope != .all || catalog.live(matching: store.query).isEmpty):
            QuietEmpty(text: "No matches")
        default:
            EmptyView()
        }
    }
}

// MARK: - Rows

/// One topic on a single 44-point line: status or selection, title with its marks, then age and actions.
struct TopicRow<Actions: View>: View {
    let topic: Topic
    let isSelected: Bool
    let isSelecting: Bool
    let toggleSelection: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            leading
            HStack(spacing: 6) {
                Text(topic.title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink.opacity(0.9))
                    .lineLimit(1)
                if topic.pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(Palette.muted.opacity(0.55))
                        .accessibilityLabel("Pinned")
                }
                if topic.automationCount > 0 {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(Palette.muted.opacity(0.7))
                        .accessibilityLabel(topic.automationCount == 1 ? "1 automation" : "\(topic.automationCount) automations")
                }
            }
            Spacer(minLength: 6)
            // The age never wraps; the title truncates instead.
            trailingText
                .lineLimit(1)
                .fixedSize()
            if !isSelecting {
                Menu {
                    actions()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.muted.opacity(0.7))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Topic actions for \(topic.title)")
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        // While picking, a tap anywhere on the row picks it instead of opening the topic.
        .gesture(TapGesture().onEnded(toggleSelection), isEnabled: isSelecting)
    }

    @ViewBuilder
    private var leading: some View {
        Group {
            if topic.isLive && !isSelecting {
                StatusDot(attention: topic.attention)
            } else {
                Button(action: toggleSelection) {
                    SelectionCircle(isSelected: isSelected)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Select: \(topic.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(width: 18, height: 18)
    }

    @ViewBuilder
    private var trailingText: some View {
        switch topic.attention {
        case .running:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(TopicAge.elapsed(since: topic.session.runStartedAt, now: context.date))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Palette.muted.opacity(0.65))
        case .recovery:
            HStack(spacing: 5) {
                Text("Waiting").fontWeight(.medium)
                Text(TopicAge.text(since: topic.session.lastActivity))
            }
            .font(.caption)
            .foregroundStyle(Palette.waiting)
        case .idle:
            Text(TopicAge.text(since: topic.session.lastActivity))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.muted.opacity(0.6))
        }
    }
}

/// The WebUI's single point of light: amber while waiting, a quiet ring while running.
struct StatusDot: View {
    let attention: TopicAttention
    @State private var breathing = false

    var body: some View {
        switch attention {
        case .recovery:
            ZStack {
                Circle().fill(Palette.waiting.opacity(0.25)).frame(width: 12, height: 12)
                    .scaleEffect(breathing ? 1.15 : 0.85)
                Circle().fill(Palette.waiting).frame(width: 7, height: 7)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathing = true }
            }
            .accessibilityLabel("Waiting")
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(Palette.ink.opacity(0.7))
                .accessibilityLabel("Running")
        case .idle:
            EmptyView()
        }
    }
}

struct SelectionCircle: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isSelected ? Palette.ink : Palette.ink.opacity(0.25), lineWidth: 1)
                .background(Circle().fill(isSelected ? Palette.ink : .clear))
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Palette.canvas)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 15, height: 15)
        .animation(.snappy(duration: 0.18), value: isSelected)
    }
}

/// The row menu: Select, Rename, Pin, Archive, then Delete.
struct TopicActions: View {
    let topic: Topic
    let workspace: Workspace
    @Binding var renaming: Topic?
    @Binding var pendingDelete: [Topic]
    let toggleSelection: () -> Void

    var body: some View {
        let selected = workspace.sessions.selection.contains(topic.key)
        Button(selected ? "Deselect" : "Select", systemImage: selected ? "circle" : "checkmark.circle", action: toggleSelection)
        Button("Rename", systemImage: "pencil") { renaming = topic }
        Button(topic.pinned ? "Unpin" : "Pin", systemImage: topic.pinned ? "pin.slash" : "pin") {
            Task { await workspace.setPinned(topic, !topic.pinned) }
        }
        Button("Archive", systemImage: "archivebox") {
            Task { await workspace.setArchived([topic], archived: true) }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = [topic] }
    }
}

// MARK: - Archive

/// The WebUI's archive: newest first, each restorable or deletable.
struct ArchiveRows: View {
    let workspace: Workspace
    let catalog: TopicCatalog
    @Binding var pendingDelete: [Topic]

    private var store: SessionsStore { workspace.sessions }

    var body: some View {
        let topics = catalog.archived(in: store.scope, matching: store.query)
        Section {
            ForEach(topics) { topic in
                HStack(spacing: 12) {
                    Text(topic.title)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink.opacity(0.75))
                        .lineLimit(1)
                    if store.scope == .all {
                        Text(topic.project.name)
                            .font(.caption)
                            .foregroundStyle(Palette.muted.opacity(0.55))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(TopicAge.text(since: topic.session.lastActivity))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.muted.opacity(0.6))
                    Button("Restore \(topic.title)", systemImage: "arrow.uturn.backward") {
                        Task { await workspace.setArchived([topic], archived: false) }
                    }
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.muted)
                    .buttonStyle(.borderless)
                    Button("Delete", systemImage: "trash") { pendingDelete = [topic] }
                        .labelStyle(.iconOnly)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.danger.opacity(0.8))
                        .buttonStyle(.borderless)
                }
                .frame(minHeight: 44)
                .tag(topic.id)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 14))
                .listRowBackground(Palette.canvas)
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Task { await workspace.delete(topic.session) }
                    }
                    Button("Restore", systemImage: "arrow.uturn.backward") {
                        Task { await workspace.setArchived([topic], archived: false) }
                    }
                    .tint(Palette.brand)
                }
            }
        } header: {
            TopicSectionHeader(title: "Archived") {
                if topics.count > 1 {
                    Button("Restore all", systemImage: "arrow.uturn.backward") {
                        Task { await workspace.setArchived(topics, archived: false) }
                    }
                }
            }
        }
    }
}

// MARK: - Pieces

/// The quiet project header: small muted name over a hairline, with its actions on the right.
struct TopicSectionHeader<Actions: View>: View {
    let title: String
    @ViewBuilder let actions: () -> Actions

    init(title: String, @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }) {
        self.title = title
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .tracking(0.2)
                    .foregroundStyle(Palette.muted.opacity(0.8))
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 2) { actions() }
                    .labelStyle(.iconOnly)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted.opacity(0.7))
                    .buttonStyle(.borderless)
            }
            .frame(height: 30)
            Rectangle().fill(Palette.hairline.opacity(0.6)).frame(height: 0.5)
        }
        .padding(.top, 14)
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
        .listRowInsets(EdgeInsets())
        .background(Palette.canvas)
    }
}

/// All, then a tab per project, underlined like the WebUI's rail, with the list menu at the end.
struct TopicTabs<Trailing: View>: View {
    let tabs: [TopicProject]
    @Binding var scope: TopicScope
    @ViewBuilder let trailing: () -> Trailing
    @Namespace private var underline

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 20) {
                        tab("All", .all)
                        ForEach(tabs) { project in tab(project.name, .project(project.id)) }
                    }
                }
                .scrollIndicators(.hidden)
                trailing()
                    .labelStyle(.iconOnly)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted.opacity(0.7))
                    .frame(width: 32, height: 32)
                    .padding(.bottom, 4)
            }
            Rectangle().fill(Palette.hairline.opacity(0.4)).frame(height: 0.5)
        }
    }

    private func tab(_ title: String, _ value: TopicScope) -> some View {
        let selected = scope == value
        return Button {
            withAnimation(.snappy) { scope = value }
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .medium : .regular))
                .foregroundStyle(selected ? Palette.ink : Palette.muted.opacity(0.65))
                .lineLimit(1)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(Palette.ink).frame(height: 1.5)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Batch actions for the picked topics, as the WebUI's selection bar.
struct SelectionBar: View {
    let workspace: Workspace
    let catalog: TopicCatalog
    @Binding var pendingDelete: [Topic]

    private var store: SessionsStore { workspace.sessions }

    var body: some View {
        let picked = catalog.open.filter { store.selection.contains($0.key) }
        let selectable = catalog.sections(in: store.scope, matching: store.query).flatMap(\.topics)
            + (store.scope == .all ? catalog.live(matching: store.query) : [])
        let allPicked = !selectable.isEmpty && selectable.allSatisfy { store.selection.contains($0.key) }
        GlassEffectContainer {
            HStack(spacing: 4) {
                Text("\(store.selection.count) selected")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .padding(.leading, 8)
                Button(allPicked ? "Clear" : "Select all") {
                    store.selection = allPicked ? [] : Set(selectable.map(\.key))
                }
                .font(.subheadline)
                .padding(.horizontal, 6)
                Spacer(minLength: 4)
                Button("Archive", systemImage: "archivebox") {
                    Task { await workspace.setArchived(picked, archived: true) }
                }
                Button("Delete", systemImage: "trash") { pendingDelete = picked }
                    .foregroundStyle(Palette.danger)
                Button("Clear selection", systemImage: "xmark") { store.selection = [] }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(Palette.ink)
            .frame(minHeight: 44)
            .padding(.horizontal, 10)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct SearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                TextField("Search topics", text: $text)
                    .focused(focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Palette.inset, in: .capsule)
            Button("Cancel", action: cancel)
                .font(.subheadline)
                .foregroundStyle(Palette.ink)
        }
    }
}

struct QuietEmpty: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Palette.muted.opacity(0.8))
    }
}

/// Running and waiting topics, as the WebUI's active panel.
struct ActiveTopicsSheet: View {
    let topics: [Topic]
    let open: (Topic) -> Void

    var body: some View {
        NavigationStack {
            List(topics) { topic in
                Button { open(topic) } label: {
                    HStack(spacing: 12) {
                        StatusDot(attention: topic.attention).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(topic.title).font(.subheadline).foregroundStyle(Palette.ink).lineLimit(1)
                            if !topic.session.handle.isEmpty {
                                Text("@\(topic.session.handle)").font(.caption).foregroundStyle(Palette.brandDeep)
                            }
                        }
                    }
                }
                .listRowBackground(Palette.canvas)
            }
            .listStyle(.plain)
            .navigationTitle("Active topics")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Asks before deleting from a menu; a swipe deletes at once.
    func deleteConfirmation(_ topics: Binding<[Topic]>, delete: @escaping ([Topic]) -> Void) -> some View {
        confirmationDialog(
            topics.wrappedValue.count > 1 ? "Delete \(topics.wrappedValue.count) topics?" : "Delete this topic?",
            isPresented: .init(get: { !topics.wrappedValue.isEmpty }, set: { if !$0 { topics.wrappedValue = [] } }),
            titleVisibility: .visible, presenting: topics.wrappedValue
        ) { picked in
            Button(picked.count > 1 ? "Delete \(picked.count) Topics" : "Delete Topic", role: .destructive) { delete(picked) }
        } message: { picked in
            if picked.count == 1, let topic = picked.first {
                Text("“\(topic.title)” will be deleted from the gateway for every device.")
            } else {
                Text("They will be deleted from the gateway for every device.")
            }
        }
    }

    func renameAlert(_ topic: Binding<Topic?>, save: @escaping (Topic, String) -> Void) -> some View {
        modifier(RenameAlert(topic: topic, save: save))
    }
}

private struct RenameAlert: ViewModifier {
    @Binding var topic: Topic?
    let save: (Topic, String) -> Void
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .alert("Rename topic", isPresented: .init(get: { topic != nil }, set: { if !$0 { topic = nil } }), presenting: topic) { topic in
                TextField("Title", text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") { save(topic, title) }
            } message: { _ in
                Text("The new name shows on every device.")
            }
            .onChange(of: topic) { _, topic in title = topic?.title ?? "" }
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
