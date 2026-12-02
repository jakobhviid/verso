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
                    Text(tr("Let AI Agents Use Verso", comment: "A switch in Settings, AI: lets AI agents the person runs on this Mac use Verso. Off by default."))
                    Text(tr("An AI agent you run on this Mac, Claude Code for one, can then use Verso as you do: see what it shows, go to a page, open a photo. It cannot delete or change your photos or albums.", comment: "The line under Let AI Agents Use Verso in Settings, AI. Claude Code is the name of a program."))
                }
            }
            if enabled {
                Section(tr("Connect an Agent", comment: "In Settings, AI: the heading of the box that says how to connect an AI agent to Verso.")) {
                    LabeledContent {
                        Button(copied ? tr("Copied", comment: "The Copy button in Settings, AI, once it has copied the command to the clipboard.") : tr("Copy", comment: "A button that copies the text beside it to the clipboard.")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                            copied = true
                        }
                    } label: {
                        Text(tr("Command", comment: "In Settings, AI: the label of the command that adds Verso to an AI agent, shown under it."))
                        Text(command).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Text(tr("Any agent that takes MCP servers starts Verso the same way: the program, with --mcp.", comment: "In Settings, AI, under the command that connects an agent. MCP is the Model Context Protocol; keep --mcp as it is."))
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledContent(tr("Status", comment: "In Settings: the label of a row that says the state of something, here whether an AI agent is connected.")) {
                        if let failure = server.failure {
                            Text(failure).foregroundStyle(.red)
                        } else if server.connections == 0 {
                            Text(tr("No agent connected", comment: "In Settings, AI, the status while no AI agent uses Verso."))
                        } else {
                            Text(tr(one: "{count} agent connected", other: "{count} agents connected", count: server.connections, comment: "In Settings, AI, the status while AI agents use Verso. {count} is how many."))
                        }
                    }
                }
                Section(tr("Allow", comment: "In Settings, AI: the heading of the box of what an AI agent may do beyond looking and moving about. A verb.")) {
                    Toggle(isOn: $pictures) {
                        Text(tr("Allow Pictures of Verso's Windows", comment: "A switch in Settings, AI: lets a connected AI agent take pictures of Verso's windows."))
                        Text(tr("The agent sees what Verso's windows show, your photos too.", comment: "The line under Allow Pictures of Verso's Windows in Settings, AI."))
                    }
                    Toggle(isOn: $settings) {
                        Text(tr("Allow Changing Verso's Settings", comment: "A switch in Settings, AI: lets a connected AI agent change Verso's own settings."))
                        Text(tr("Verso's own settings on this Mac, as their switches change them; never this page's.", comment: "The line under Allow Changing Verso's Settings in Settings, AI. This page is the AI page of Settings."))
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
