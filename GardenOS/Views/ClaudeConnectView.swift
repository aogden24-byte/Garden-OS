import SwiftUI
import AppKit

struct ClaudeConnectView: View {
    var compact = false
    @Environment(ClaudeBridge.self) private var bridge

    private var projectPath: String { (NSHomeDirectory() as NSString).appendingPathComponent("GardenOS") }

    var body: some View {
        @Bindable var bridge = bridge
        VStack(alignment: .leading, spacing: 14) {
            Text("Message Claude from your phone while you're in the yard. Ask \"what needs water?\", say \"picked 3 lb of okra\" or \"spent $40 on mulch\", and Claude reads and updates Garden OS directly.")
            Card("1 · Garden OS side", symbol: "desktopcomputer") {
                Toggle("Allow Claude to use Garden OS", isOn: $bridge.enabled)
                HStack(spacing: 6) {
                    Circle().fill(bridge.isRunning ? .green : .red).frame(width: 9)
                    Text(bridge.isRunning ? "Bridge running on this Mac only (127.0.0.1:\(bridge.port), token-protected)" : "Bridge off")
                        .font(.callout)
                }
                if let e = bridge.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                if let r = bridge.lastRequest { Text("Last request: \(r) · \(bridge.requestCount) total").font(.caption).foregroundStyle(.secondary) }
                if !compact {
                    Button("Regenerate token") { bridge.regenerateToken() }
                        .help("Disconnects anything using the old token. The MCP server reads the new one automatically.")
                }
            }
            Card("2 · On the Mac: start Remote Control", symbol: "terminal") {
                Text("In Terminal, run this once each time you want phone access. It keeps the Mac awake while it runs:").font(.callout)
                command("\(projectPath)/garden-remote.sh")
                Text("It opens Garden OS and starts a Claude Code Remote Control server in the Garden OS folder. The Garden OS tools are already configured and pre-approved there (.mcp.json and .claude/settings.json).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Card("3 · On your phone", symbol: "iphone") {
                Bullets(items: [
                    "Open the Claude app, go to **Code**, and pick this Mac's \"Garden OS\" session (or scan the QR code the Mac shows: press space).",
                    "Message it like a gardening assistant: \"status\", \"what should I plant this week?\", \"I watered Side bed 1 half an inch\", \"log 2 lb tomatoes from Back bed 1\", \"mark the frost-cover task done\".",
                    "The Mac must stay on and online, with Garden OS and the terminal window open. Remote Control needs a Pro or Max plan, signed in with /login.",
                ])
            }
            if !compact {
                Card("Security", symbol: "lock.shield") {
                    Bullets(items: [
                        "The bridge only listens on 127.0.0.1 (this Mac), needs a random token, and rejects web-browser requests.",
                        "The Garden OS tools are pre-approved only inside the GardenOS folder. To be asked before every write, remove the allow line from ~/GardenOS/.claude/settings.json.",
                        "Turn the toggle off to disconnect Claude instantly.",
                    ])
                }
            }
        }
    }

    private func command(_ s: String) -> some View {
        HStack {
            Text(s).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help("Copy")
        }
        .padding(8)
        .background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
    }
}
