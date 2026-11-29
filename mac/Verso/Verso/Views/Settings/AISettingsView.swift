import AppKit
import SwiftUI

/// Settings, AI: whether AI agents the person runs may use Verso (AgentServer), off by default, and once on, how to
/// connect one, whether one is, and what it may do beyond looking and moving about.
struct AISettingsView: View {
    @AppStorage(AgentServer.enabledKey) private var enabled = false
    @AppStorage(AgentServer.picturesKey) private var pictures = true
    @AppStorage(AgentServer.settingsKey) private var settings = false
    @State private var copied = false
    private let server = AgentServer.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("Let AI Agents Use Verso")
                    Text("An AI agent you run on this Mac, Claude Code for one, can then use Verso as you do: see what it shows, go to a page, open a photo. It cannot delete or change your photos or albums.")
                }
            }
            if enabled {
                Section("Connect an Agent") {
                    LabeledContent {
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                            copied = true
                        }
                    } label: {
                        Text("Command")
                        Text(command).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Text("Any agent that takes MCP servers starts Verso the same way: the program, with --mcp.")
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Status") {
                        if let failure = server.failure {
                            Text(failure).foregroundStyle(.red)
                        } else if server.connections == 0 {
                            Text("No agent connected")
                        } else {
                            Text("^[\(server.connections) agent](inflect: true) connected")
                        }
                    }
                }
                Section("Allow") {
                    Toggle(isOn: $pictures) {
                        Text("Allow Pictures of Verso's Windows")
                        Text("The agent sees what Verso's windows show, your photos too.")
                    }
                    Toggle(isOn: $settings) {
                        Text("Allow Changing Verso's Settings")
                        Text("Verso's own settings on this Mac, as their switches change them; never this page's.")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity)
    }

    /// The command that adds Verso to Claude Code: the app's own binary, with --mcp.
    private var command: String {
        let program = Bundle.main.executableURL?.path ?? "/Applications/Verso.app/Contents/MacOS/Verso"
        return "claude mcp add verso -- '\(program)' --mcp"
    }
}
