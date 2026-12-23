import SwiftUI
import AppKit

/// Settings → Home Assistant.
struct HomeAssistantView: View {
    @Environment(HASync.self) private var sync
    @State private var tokenField = ""
    @State private var tokenSaved = HASync.token() != nil
    @State private var tokenProblem = false
    @State private var checking = false
    @State private var checkResult: (ok: Bool, text: String)?
    @State private var confirmReplace = false

    var body: some View {
        @Bindable var sync = sync
        Form {
            Section {
                TextField("Server Address", text: $sync.url, prompt: Text("https://example.ui.nabu.casa"))
                    .autocorrectionDisabled()
                    .onSubmit { sync.reconnect() }
                LabeledContent("Access Token") {
                    HStack {
                        SecureField("Access Token", text: $tokenField, prompt: Text(tokenSaved ? "Saved. Paste a new one to replace it." : "Paste the token here"))
                            .labelsHidden()
                            .onSubmit(saveToken)
                        Button("Save Token", action: saveToken)
                            .disabled(tokenField.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if tokenProblem {
                    Label("The token couldn't be saved to your Mac's Keychain (its password store). Try again, or restart the Mac if it keeps happening.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.red)
                }
            } header: {
                Text("Connection")
            } footer: {
                Text("The token is a long password that lets this Mac sign in to Home Assistant. To make one, open Home Assistant, click your name at the bottom left, choose Security, then Create Token under “Long-lived access tokens”. It's stored in your Keychain, never in a file.")
            }

            Section {
                Toggle("Keep This Mac in Sync with Home Assistant", isOn: $sync.enabled)
                LabeledContent("Status") {
                    Label(sync.state.label, systemImage: statusSymbol)
                        .foregroundStyle(statusColor)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let t = sync.lastSync {
                    LabeledContent("Last Synced", value: t.formatted(date: .abbreviated, time: .shortened))
                }
                if sync.needsIntegrationUpdate {
                    Label("Home Assistant is running an older Garden OS add-on. Beds, plantings and watering sync as usual, but trees and shrubs, the care log and water lines stay on this Mac until you update Garden OS inside Home Assistant and restart it.",
                          systemImage: "arrow.down.circle")
                        .font(.callout).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if sync.state == .connected {
                    HStack {
                        Button("Check the Connection") { Task { await check() } }.disabled(checking)
                        if checking { ProgressView().controlSize(.small) }
                        if let r = checkResult {
                            Label(r.text, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(r.ok ? Color.secondary : Color.red)
                        }
                    }
                }
            } footer: {
                Text("When this is on, your garden lives in Home Assistant and is included in its backups. This Mac keeps a full copy, so everything still works when Home Assistant can't be reached, and changes made on either side show up on the other within seconds.")
            }

            if sync.state == .needsUpload {
                Section {
                    Button("Upload This Mac's Garden") { Task { await sync.uploadThisMac() } }
                        .buttonStyle(.borderedProminent)
                } header: {
                    Text("Move Your Garden into Home Assistant")
                } footer: {
                    Text("Home Assistant's Garden OS is empty. Upload everything on this Mac once; after that the two stay in step by themselves. A backup of this Mac's garden is saved first.")
                }
            }

            Section {
                Button("Show Backups in Finder") { NSWorkspace.shared.open(HASync.backupsFolder) }
                if sync.state == .connected {
                    Button("Replace Home Assistant's Copy…", role: .destructive) { confirmReplace = true }
                }
            } header: {
                Text("Backups")
            } footer: {
                Text("Garden OS saves a copy of this Mac's garden before any sync that would remove something, and keeps the newest 20.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Replace Home Assistant's copy of the garden with this Mac's?", isPresented: $confirmReplace) {
            Button("Replace", role: .destructive) { Task { await sync.uploadThisMac(replace: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything Garden OS has stored in Home Assistant is erased and replaced with what's on this Mac. Anything entered only on the Home Assistant side, such as tasks ticked off on a dashboard, is lost. This can't be undone.")
        }
    }

    private func saveToken() {
        let token = tokenField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        let saved = HASync.saveToken(token)
        tokenProblem = !saved
        if saved {
            tokenSaved = true
            tokenField = ""
            // Pick the new token up straight away instead of waiting for the next retry.
            sync.reconnect()
        }
    }

    private func check() async {
        checking = true; checkResult = nil
        defer { checking = false }
        do {
            let r = try await sync.call("status") as? [String: Any]
            let open = (r?["open_action_count"] as? NSNumber)?.intValue ?? 0
            checkResult = (true, "Home Assistant answered: \(open) open task\(open == 1 ? "" : "s").")
        } catch {
            checkResult = (false, "Home Assistant didn't answer: \(error.localizedDescription)")
        }
    }

    private var statusSymbol: String {
        switch sync.state {
        case .connected: "checkmark.circle.fill"
        case .connecting: "arrow.triangle.2.circlepath"
        case .needsUpload: "arrow.up.circle.fill"
        case .off: "pause.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch sync.state {
        case .connected: .green
        case .connecting, .needsUpload: .orange
        case .off: .secondary
        case .error: .red
        }
    }
}
