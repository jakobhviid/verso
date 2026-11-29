//! Verso's MCP server (ARCHITECTURE.md, "Verso for AI agents"): the Model Context Protocol, by which an AI agent the
//! person runs (Claude Code, say) uses Verso as the person does, to look at the window, go to a page, open a photo and
//! take a picture of what shows. The app serves it on a socket of its own while Settings, AI, has it on, and
//! `verso --mcp` (on the Mac, the app's binary with `--mcp`) is the stdio server an agent starts, passing each line
//! between the two. This module is the protocol and the tools, the same on Linux and the Mac: each line from the agent
//! is answered here, or handed to the app as a tool to run, whose result is written back here.
//!
//! The tools look and move; none changes the library. A picture of a window and a change of Verso's settings each wait
//! for a switch of their own under AI (`Allowed`), and an agent is not offered a tool its switch keeps from it.

use base64::Engine;
use serde_json::{json, Value};

/// The protocol's versions Verso speaks, the newest first: an agent asking for one of them gets it, any other the
/// newest.
pub const PROTOCOL_VERSIONS: &[&str] = &["2025-06-18", "2025-03-26", "2024-11-05"];

/// What a tool needs, besides AI's own switch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Needs {
    /// Nothing more: it looks at Verso or moves about in it.
    Nothing,
    /// Allow Pictures of Verso's Windows.
    Pictures,
    /// Allow Changing Verso's Settings.
    Settings,
}

/// A tool: its name, title and what it does, as the agent reads them, the JSON schema of its arguments, and what it
/// needs.
#[derive(Debug, Clone, Copy)]
pub struct Tool {
    pub name: &'static str,
    pub title: &'static str,
    pub description: &'static str,
    pub arguments: &'static str,
    pub needs: Needs,
}

const NO_ARGUMENTS: &str = r#"{"type":"object","properties":{},"additionalProperties":false}"#;

/// Every tool, in the order an agent is told of them. Each platform runs each; one that means nothing there answers so.
pub const TOOLS: &[Tool] = &[
    Tool {
        name: "get_state",
        title: "What Verso Shows",
        description: "Verso's version and platform, the account (server and name, never a key), the page shown, the photo open in the viewer if any, how many items are selected, the grid's zoom level, and Verso's windows with their sizes. Start here.",
        arguments: NO_ARGUMENTS,
        needs: Needs::Nothing,
    },
    Tool {
        name: "navigate",
        title: "Go to a Page",
        description: "Shows a page in Verso's main window, as a click in its sidebar does. `page` is one of: library, favorites, videos, albums, people, places, map, memories, tags, folders, archive, trash, shared-links, partners, search; or album or person, with the id from list_items in `id`.",
        arguments: r#"{"type":"object","properties":{"page":{"type":"string","description":"The page."},"id":{"type":"string","description":"The album's or person's id, for album and person."}},"required":["page"],"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "list_items",
        title: "What the Page Lists",
        description: "The items the page shown lists, in its order: photos with their id and date, and whether each is a video and a favorite; albums with their id, name and how many items they hold; on Linux people with their id and name. At most `limit` (50 unless said), from `offset`.",
        arguments: r#"{"type":"object","properties":{"limit":{"type":"integer","minimum":1,"maximum":500},"offset":{"type":"integer","minimum":0}},"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "open_photo",
        title: "Open a Photo",
        description: "Opens a photo of the page shown in the viewer, as a double click on it does, with the same motion: by its id, or by its place in list_items (`index`, from 0). Answers where its square was (`squareFrame`: on Linux in the window's points from its top left, on the Mac in the page's content), and on Linux where the photo shows once open (`photoFrame`).",
        arguments: r#"{"type":"object","properties":{"id":{"type":"string"},"index":{"type":"integer","minimum":0}},"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "close_photo",
        title: "Close the Photo",
        description: "Closes the viewer, back to the page it was opened from.",
        arguments: NO_ARGUMENTS,
        needs: Needs::Nothing,
    },
    Tool {
        name: "zoom_grid",
        title: "Zoom the Grid",
        description: "Zooms the photo grid in (`step` 1: larger squares) or out (-1: more, smaller squares) by one level, with the motion of the zoom keys, about the middle of the view.",
        arguments: r#"{"type":"object","properties":{"step":{"type":"integer","enum":[-1,1]}},"required":["step"],"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "open_settings",
        title: "Open Settings",
        description: "Opens Verso's settings (Preferences on Linux) on a page: general, appearance, account, immich-features, verso-drive, other-apps or ai.",
        arguments: r#"{"type":"object","properties":{"page":{"type":"string"}},"required":["page"],"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "get_settings",
        title: "Verso's Settings",
        description: "Verso's own settings on this computer, each with its key and value, and whether set_setting may change it.",
        arguments: NO_ARGUMENTS,
        needs: Needs::Nothing,
    },
    Tool {
        name: "get_log",
        title: "Verso's Log",
        description: "What Verso has logged in this run, the newest last: at most `lines` lines (100 unless said).",
        arguments: r#"{"type":"object","properties":{"lines":{"type":"integer","minimum":1,"maximum":2000}},"additionalProperties":false}"#,
        needs: Needs::Nothing,
    },
    Tool {
        name: "screenshot",
        title: "Picture of a Window",
        description: "A picture of one of Verso's windows as it shows now: `window` main (the default) or settings. Verso draws it itself; nothing else on the screen is in it.",
        arguments: r#"{"type":"object","properties":{"window":{"type":"string","enum":["main","settings"]}},"additionalProperties":false}"#,
        needs: Needs::Pictures,
    },
    Tool {
        name: "set_setting",
        title: "Change a Setting",
        description: "Changes one of Verso's own settings on this computer, as its switch in Settings does: `key` and `value` as get_settings lists them. The AI page's own settings are not among them.",
        arguments: r#"{"type":"object","properties":{"key":{"type":"string"},"value":{"type":"string"}},"required":["key","value"],"additionalProperties":false}"#,
        needs: Needs::Settings,
    },
];

/// What AI's switches allow beyond looking and moving about.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Allowed {
    pub pictures: bool,
    pub settings: bool,
}

impl Allowed {
    fn allows(self, needs: Needs) -> bool {
        match needs {
            Needs::Nothing => true,
            Needs::Pictures => self.pictures,
            Needs::Settings => self.settings,
        }
    }
}

/// What to do with a line from the agent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Handled {
    /// Write this line back.
    Reply(String),
    /// Run this tool with these arguments (a JSON object), and write back its result for this request id (JSON).
    Call { id: String, tool: String, arguments: String },
    /// Nothing to write: a notification.
    Nothing,
}

/// What Verso tells an agent as it starts, beside the tools.
const INSTRUCTIONS: &str = "Verso for Immich, a gallery for an Immich photo library, running on this computer. The tools use its window as a person does: get_state says what shows, navigate goes to a page, list_items lists what the page shows, open_photo and close_photo open and close the viewer, zoom_grid zooms the grid, open_settings opens the settings, screenshot (where allowed) shows a window. Nothing here deletes or changes photos or albums. Wait for a motion to end before a screenshot: each tool answers once its motion is done.";

/// The answer to a line from the agent: the protocol's own requests answered here, a tool's call handed to the app.
/// `version` is Verso's, for the agent's records.
pub fn handle(line: &str, allowed: Allowed, version: &str) -> Handled {
    let Ok(message) = serde_json::from_str::<Value>(line) else {
        return Handled::Reply(error(&Value::Null, -32700, "The line is not JSON."));
    };
    if message.is_array() {
        return Handled::Reply(error(&Value::Null, -32600, "Verso takes one request a line, not a batch."));
    }
    let Some(method) = message.get("method").and_then(Value::as_str) else {
        // An answer to a request of ours: Verso sends none.
        return Handled::Nothing;
    };
    let Some(id) = message.get("id").filter(|id| !id.is_null()) else {
        // A notification (initialized, cancelled): nothing to answer.
        return Handled::Nothing;
    };
    let params = message.get("params").cloned().unwrap_or(Value::Null);
    match method {
        "initialize" => {
            let asked = params.get("protocolVersion").and_then(Value::as_str).unwrap_or_default();
            let protocol = PROTOCOL_VERSIONS.iter().find(|known| **known == asked).unwrap_or(&PROTOCOL_VERSIONS[0]);
            Handled::Reply(result(id, json!({
                "protocolVersion": protocol,
                "capabilities": { "tools": { "listChanged": false } },
                "serverInfo": { "name": "verso", "title": "Verso", "version": version },
                "instructions": INSTRUCTIONS,
            })))
        }
        "ping" => Handled::Reply(result(id, json!({}))),
        "tools/list" => {
            let tools: Vec<Value> = TOOLS
                .iter()
                .filter(|tool| allowed.allows(tool.needs))
                .map(|tool| {
                    json!({
                        "name": tool.name,
                        "title": tool.title,
                        "description": tool.description,
                        "inputSchema": serde_json::from_str::<Value>(tool.arguments).unwrap_or_else(|_| json!({"type": "object"})),
                    })
                })
                .collect();
            Handled::Reply(result(id, json!({ "tools": tools })))
        }
        "tools/call" => {
            let name = params.get("name").and_then(Value::as_str).unwrap_or_default();
            let arguments = params.get("arguments").filter(|arguments| arguments.is_object()).cloned().unwrap_or_else(|| json!({}));
            match TOOLS.iter().find(|tool| tool.name == name) {
                None => Handled::Reply(tool_result(id, vec![text(&format!("Verso has no tool {name}."))], true)),
                Some(tool) if !allowed.allows(tool.needs) => Handled::Reply(tool_result(id, vec![text(refused(tool.needs))], true)),
                Some(tool) => Handled::Call { id: id.to_string(), tool: tool.name.to_owned(), arguments: arguments.to_string() },
            }
        }
        _ => Handled::Reply(error(id, -32601, &format!("Verso does not answer {method}."))),
    }
}

/// Why a tool is refused: the switch under AI that allows it.
fn refused(needs: Needs) -> &'static str {
    match needs {
        Needs::Pictures => "Pictures of Verso's windows are off: Allow Pictures of Verso's Windows, in Verso's settings, AI, turns them on.",
        Needs::Settings => "Changing Verso's settings is off: Allow Changing Verso's Settings, in Verso's settings, AI, turns it on.",
        Needs::Nothing => "",
    }
}

/// A tool's result in words, for the request `id` (as `Handled::Call` gave it); `failed` where it could not do it.
pub fn text_result(id: &str, words: &str, failed: bool) -> String {
    tool_result(&request_id(id), vec![text(words)], failed)
}

/// A tool's result as a PNG picture with a line about it, for the request `id`.
pub fn picture_result(id: &str, png: &[u8], words: &str) -> String {
    let picture = json!({ "type": "image", "data": base64::engine::general_purpose::STANDARD.encode(png), "mimeType": "image/png" });
    tool_result(&request_id(id), vec![picture, text(words)], false)
}

fn request_id(id: &str) -> Value {
    serde_json::from_str(id).unwrap_or(Value::Null)
}

fn text(words: &str) -> Value {
    json!({ "type": "text", "text": words })
}

fn tool_result(id: &Value, content: Vec<Value>, failed: bool) -> String {
    result(id, json!({ "content": content, "isError": failed }))
}

fn result(id: &Value, result: Value) -> String {
    json!({ "jsonrpc": "2.0", "id": id, "result": result }).to_string()
}

fn error(id: &Value, code: i64, message: &str) -> String {
    json!({ "jsonrpc": "2.0", "id": id, "error": { "code": code, "message": message } }).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reply(handled: Handled) -> Value {
        match handled {
            Handled::Reply(line) => serde_json::from_str(&line).unwrap(),
            other => panic!("no reply: {other:?}"),
        }
    }

    #[test]
    fn an_agent_starts_with_the_version_it_asks_for_where_verso_speaks_it() {
        let answer = reply(handle(r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#, Allowed::default(), "0.81.0"));
        assert_eq!(answer["id"], 1);
        assert_eq!(answer["result"]["protocolVersion"], "2025-03-26");
        assert_eq!(answer["result"]["serverInfo"]["version"], "0.81.0");
        assert!(answer["result"]["capabilities"]["tools"].is_object());
        let newer = reply(handle(r#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#, Allowed::default(), "0"));
        assert_eq!((newer["id"].as_str(), newer["result"]["protocolVersion"].as_str()), (Some("a"), Some(PROTOCOL_VERSIONS[0])));
        assert_eq!(handle(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, Allowed::default(), "0"), Handled::Nothing);
        assert_eq!(reply(handle(r#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#, Allowed::default(), "0"))["result"], json!({}));
    }

    #[test]
    fn an_agent_is_offered_only_the_tools_its_switches_allow() {
        let names = |allowed| {
            let answer = reply(handle(r#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#, allowed, "0"));
            answer["result"]["tools"].as_array().unwrap().iter().map(|tool| tool["name"].as_str().unwrap().to_owned()).collect::<Vec<_>>()
        };
        let looking = names(Allowed::default());
        assert!(looking.contains(&"get_state".to_owned()) && looking.contains(&"open_photo".to_owned()));
        assert!(!looking.contains(&"screenshot".to_owned()) && !looking.contains(&"set_setting".to_owned()));
        assert_eq!(names(Allowed { pictures: true, settings: true }).len(), TOOLS.len());
        // Every schema is JSON an agent can read, an object of arguments.
        for tool in TOOLS {
            let schema: Value = serde_json::from_str(tool.arguments).unwrap_or_else(|_| panic!("{}'s schema", tool.name));
            assert_eq!(schema["type"], "object", "{}", tool.name);
        }
    }

    #[test]
    fn a_tool_runs_in_the_app_and_its_result_goes_back_to_the_request() {
        let call = handle(r#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"navigate","arguments":{"page":"albums"}}}"#, Allowed::default(), "0");
        let Handled::Call { id, tool, arguments } = call else { panic!("not a call: {call:?}") };
        assert_eq!((id.as_str(), tool.as_str()), ("7", "navigate"));
        assert_eq!(serde_json::from_str::<Value>(&arguments).unwrap()["page"], "albums");
        let done: Value = serde_json::from_str(&text_result(&id, "Albums shows.", false)).unwrap();
        assert_eq!((done["id"].clone(), done["result"]["content"][0]["text"].clone(), done["result"]["isError"].clone()), (json!(7), json!("Albums shows."), json!(false)));
        let picture: Value = serde_json::from_str(&picture_result("\"x\"", &[137, 80, 78, 71], "The main window.")).unwrap();
        assert_eq!((picture["id"].as_str(), picture["result"]["content"][0]["mimeType"].as_str(), picture["result"]["content"][0]["data"].as_str()), (Some("x"), Some("image/png"), Some("iVBORw==")));
        // No arguments are an empty object.
        let Handled::Call { arguments, .. } = handle(r#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"get_state"}}"#, Allowed::default(), "0") else { panic!() };
        assert_eq!(arguments, "{}");
    }

    #[test]
    fn what_is_refused_or_unknown_is_answered_with_why() {
        let refused = reply(handle(r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"screenshot","arguments":{}}}"#, Allowed::default(), "0"));
        assert_eq!(refused["result"]["isError"], true);
        assert!(refused["result"]["content"][0]["text"].as_str().unwrap().contains("Allow Pictures"));
        let changing = reply(handle(r#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"set_setting","arguments":{"key":"a","value":"b"}}}"#, Allowed { pictures: true, settings: false }, "0"));
        assert!(changing["result"]["content"][0]["text"].as_str().unwrap().contains("Allow Changing"));
        let unknown = reply(handle(r#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"delete_everything"}}"#, Allowed { pictures: true, settings: true }, "0"));
        assert_eq!(unknown["result"]["isError"], true);
        assert_eq!(reply(handle(r#"{"jsonrpc":"2.0","id":9,"method":"resources/list"}"#, Allowed::default(), "0"))["error"]["code"], -32601);
        assert_eq!(reply(handle("not json", Allowed::default(), "0"))["error"]["code"], -32700);
        assert_eq!(reply(handle(r#"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#, Allowed::default(), "0"))["error"]["code"], -32600);
        assert_eq!(handle(r#"{"jsonrpc":"2.0","id":1,"result":{}}"#, Allowed::default(), "0"), Handled::Nothing);
    }
}
