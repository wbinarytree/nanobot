import NanobotDesign
import NanobotModel
import SwiftUI

/// The glass message bar. Its button sends, or stops the running turn when there is no draft.
struct Composer: View {
    @Bindable var store: ChatStore
    let isConnected: Bool
    @FocusState private var focused: Bool

    private var showsStop: Bool { store.transcript.isWorking && !store.hasDraft }

    var body: some View {
        VStack(spacing: 8) {
            let suggestions = store.suggestions
            if !suggestions.isEmpty {
                CommandSuggestions(commands: suggestions) { command in
                    store.draft = command.command + (command.acceptsArguments ? " " : "")
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message nanobot", text: $store.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .accessibilityIdentifier("composer")
                    .padding(.leading, 16)
                    .padding(.vertical, 11)
                Button(showsStop ? "Stop" : "Send", systemImage: showsStop ? "stop.fill" : "arrow.up") {
                    showsStop ? store.stop() : store.send()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: showsStop ? 14 : 17, weight: .bold))
                .frame(width: 22, height: 22)
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(showsStop ? Color.primary : Palette.brand)
                .disabled(!isConnected || (!showsStop && !store.hasDraft))
                .padding(5)
            }
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: 760)
        .animation(.snappy, value: store.suggestions.map(\.command))
        .animation(.snappy, value: showsStop)
    }
}

struct CommandSuggestions: View {
    let commands: [SlashCommand]
    let choose: (SlashCommand) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(commands) { command in
                    Button {
                        choose(command)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(command.command)
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .foregroundStyle(Palette.brandDeep)
                            if !command.argumentHint.isEmpty {
                                Text(command.argumentHint)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Text(command.description.isEmpty ? command.title : command.description)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 220)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
    }
}
