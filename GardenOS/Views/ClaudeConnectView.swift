import SwiftUI

/// Settings → Claude, and the Claude step of guided setup (`compact`).
struct ClaudeConnectView: View {
    var compact = false
    @Environment(ClaudeBridge.self) private var bridge
    @State private var confirmNewKey = false

    private var projectPath: String { (NSHomeDirectory() as NSString).appendingPathComponent("GardenOS") }

    var body: some View {
        @Bindable var bridge = bridge
        VStack(alignment: .leading, spacing: 14) {
            Text("Message Claude from your phone while you're in the yard. Ask “what needs water?”, or say “picked 3 lb of okra” or “spent $40 on mulch”, and Claude reads and updates Garden OS for you.")
                .fixedSize(horizontal: false, vertical: true)
            Card("1. On This Mac: Let Claude In", symbol: "desktopcomputer") {
                Toggle("Allow Claude to Use Garden OS", isOn: $bridge.enabled)
                Label(bridge.isRunning ? "On. Only programs on this Mac that hold the access key can reach it." : "Off. Claude can't read or change the garden.",
                      systemImage: bridge.isRunning ? "checkmark.circle.fill" : "pause.circle.fill")
                    .foregroundStyle(bridge.isRunning ? Color.green : Color.secondary)
                    .font(.callout)
                if let e = bridge.lastError {
                    Label(e, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red)
                }
                if let r = bridge.lastRequest {
                    Text("Claude's last request: \(r) (\(bridge.requestCount) so far)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Card("2. On This Mac: Start Phone Access", symbol: "terminal") {
                Text("Open the Terminal app, paste this line and press Return. Do it each time you want to use Claude from your phone; it keeps the Mac awake while it runs.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                CopyableLine(text: "\(projectPath)/garden-remote.sh")
                Text("It opens Garden OS and starts Claude Code's Remote Control, the feature that lets the Claude app on your phone talk to Claude on this Mac.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Card("3. On Your Phone", symbol: "iphone") {
                Bullets(items: [
                    "Open the Claude app, go to the Code tab and pick this Mac's “Garden OS” session. (Or press Space in the Terminal window to show a QR code and scan it.)",
                    "Message it like a gardening helper: “status”, “what should I plant this week?”, “I watered Side bed 1 half an inch”, “log 2 lb tomatoes from Back bed 1”.",
                    "The Mac has to stay on and online with Garden OS and the Terminal window open. Remote Control needs a Claude Pro or Max plan.",
                ])
            }
            if !compact {
                Card("Privacy and Safety", symbol: "lock.shield") {
                    Bullets(items: [
                        "Garden OS only answers programs running on this Mac, and only if they hold a private access key. Web pages can't reach it.",
                        "Claude is allowed to use the garden tools without asking each time, but only inside the GardenOS folder.",
                        "Switch the toggle above off to cut Claude off at once.",
                    ])
                    Button("Replace Access Key…") { confirmNewKey = true }
                        .help("Makes a new private key. Use this if you think another program got hold of the old one.")
                }
            }
        }
        .confirmationDialog("Replace the access key?", isPresented: $confirmNewKey) {
            Button("Replace Key") { bridge.regenerateToken() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Anything using the old key is cut off right away. Claude on this Mac picks up the new key by itself the next time it's used; you don't need to copy it anywhere.")
        }
    }
}
