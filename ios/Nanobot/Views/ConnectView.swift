import SwiftUI

struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("my-mac.tailnet.ts.net", text: $server)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("WebUI password", text: $password)
                        .textContentType(.password)
                        .onSubmit(connect)
                } header: {
                    Text("Gateway")
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(.red)
                    } else {
                        Text("The address you open the WebUI at, and its password.")
                    }
                }
                Section {
                    Button(action: connect) {
                        HStack {
                            Text("Connect")
                            Spacer()
                            if isConnecting { ProgressView() }
                        }
                    }
                    .disabled(server.isEmpty || password.isEmpty || isConnecting)
                }
            }
            .navigationTitle("nanobot")
            .onAppear {
                if server.isEmpty { server = model.savedServer }
            }
        }
    }

    private func connect() {
        guard !server.isEmpty, !password.isEmpty, !isConnecting else { return }
        isConnecting = true
        error = nil
        Task {
            defer { isConnecting = false }
            do {
                try await model.signIn(server: server, password: password)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
