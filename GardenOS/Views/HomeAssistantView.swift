import SwiftUI
import AppKit

struct HomeAssistantView: View {
    @Environment(HASync.self) private var sync
    @State private var tokenField = ""
    @State private var tokenSaved = HASync.token() != nil
    @State private var testResult = ""
    @State private var confirmReplace = false

    var body: some View {
        @Bindable var sync = sync
        Form {
            Section("Home Assistant") {
                TextField("Server URL", text: $sync.url, prompt: Text("https://….ui.nabu.casa"))
                HStack {
                    SecureField(tokenSaved ? "Token saved in Keychain (paste to replace)" : "Long-lived access token", text: $tokenField)
                    Button("Save") {
                        tokenSaved = HASync.saveToken(tokenField.trimmingCharacters(in: .whitespacesAndNewlines))
                        tokenField = ""
                    }
                    .disabled(tokenField.isEmpty)
                }
                Toggle("Sync this Mac with Home Assistant", isOn: $sync.enabled)
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle().fill(color).frame(width: 9)
                        Text(sync.state.label).multilineTextAlignment(.trailing)
                    }
                }
                if let t = sync.lastSync { LabeledContent("Last sync", value: t.formatted(date: .omitted, time: .standard)) }
                LabeledContent("Data revision", value: "\(sync.revision)")
            }
            if sync.state == .needsUpload {
                Section("Move your garden into Home Assistant") {
                    Text("Home Assistant's Garden OS has no beds, plantings, seeds or expenses yet. Upload everything on this Mac once. After that, Home Assistant is the main copy, and this Mac syncs to it. A backup of this Mac's data is saved first.")
                    Button("Upload this Mac's garden to Home Assistant") { Task { await sync.uploadThisMac() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            if sync.state == .connected {
                Section("Check") {
                    Button("Test: ask Home Assistant for today's status") {
                        Task {
                            do {
                                let r = try await sync.call("status") as? [String: Any]
                                testResult = "OK. \(r?["open_action_count"] ?? 0) open actions, sources: \(r?["weather_sources"] ?? "")"
                            } catch { testResult = error.localizedDescription }
                        }
                    }
                    if !testResult.isEmpty { Text(testResult).font(.caption).textSelection(.enabled) }
                    Button("Replace Home Assistant's data with this Mac's…", role: .destructive) { confirmReplace = true }
                }
            }
            Section {
                Text("Your garden data lives in Home Assistant (included in HA backups), and this Mac keeps a full offline copy. Changes on either side sync within seconds. Claude can reach the same data from your phone through Home Assistant's MCP server.")
                Button("Show local backups in Finder") { NSWorkspace.shared.open(HASync.backupsFolder) }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .confirmationDialog("Overwrite all Garden OS data in Home Assistant with this Mac's copy?", isPresented: $confirmReplace) {
            Button("Replace Home Assistant data", role: .destructive) { Task { await sync.uploadThisMac(replace: true) } }
        }
    }

    private var color: Color {
        switch sync.state {
        case .connected: .green
        case .connecting, .needsUpload: .orange
        case .off: .gray
        case .error: .red
        }
    }
}
