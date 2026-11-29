//! Verso's MCP server for the Mac's app (`verso_core::mcp`): the app hands each line from the agent over and gets back
//! a line to write, or a tool to run, whose result it hands back to be written.

use verso_core::mcp::{self, Allowed, Handled};

/// What to do with a line from the agent: `reply` to write back, or a tool to run (`tool`, its `arguments` as a JSON
/// object, and the request `id` its result goes back to); neither for a notification.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct McpHandled {
    pub reply: Option<String>,
    pub id: Option<String>,
    pub tool: Option<String>,
    pub arguments: Option<String>,
}

/// The answer to a line from the agent; `pictures` and `settings` are AI's two switches beyond its own.
#[uniffi::export]
pub fn mcp_handle(line: String, pictures: bool, settings: bool, version: String) -> McpHandled {
    match mcp::handle(&line, Allowed { pictures, settings }, &version) {
        Handled::Reply(reply) => McpHandled { reply: Some(reply), id: None, tool: None, arguments: None },
        Handled::Call { id, tool, arguments } => McpHandled { reply: None, id: Some(id), tool: Some(tool), arguments: Some(arguments) },
        Handled::Nothing => McpHandled { reply: None, id: None, tool: None, arguments: None },
    }
}

/// A tool's result in words for the request `id`; `failed` where it could not do it.
#[uniffi::export]
pub fn mcp_text_result(id: String, words: String, failed: bool) -> String {
    mcp::text_result(&id, &words, failed)
}

/// A tool's result as a PNG picture with a line about it, for the request `id`.
#[uniffi::export]
pub fn mcp_picture_result(id: String, png: Vec<u8>, words: String) -> String {
    mcp::picture_result(&id, &png, &words)
}
