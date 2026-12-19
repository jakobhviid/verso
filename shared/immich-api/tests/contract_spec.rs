//! The crate's endpoint table against the server's own OpenAPI document (`/api/spec.json`): every endpoint the
//! crate calls must exist on the server, with the permission the table (and the method's documentation) names.
//! Run it against each supported version (`IMMICH_VERSION=v3.2.0 lab/immich-server/up.sh`, and the current one);
//! it is how a renamed or removed endpoint shows up before a user meets it. See `tests/common/mod.rs` to run.
//! Before v4 the spec leaves out the PATCH of an update, which the server takes all the same; its PUT is checked
//! instead. An endpoint newer than the server (the table's `since`) is not looked for.

mod common;

use common::env;

#[tokio::test]
#[ignore = "needs the lab server; see tests/common/mod.rs"]
async fn every_endpoint_exists_with_its_permission() {
    let url = format!("{}/api/spec.json", env("IMMICH_URL").trim_end_matches('/'));
    let spec: serde_json::Value = reqwest::get(url).await.unwrap().json().await.unwrap();
    let version = spec["info"]["version"].as_str().unwrap_or("?").to_owned();
    let mut problems = Vec::new();
    let mut deprecated = Vec::new();
    let server = parse_version(&version);
    let before_v4 = server < Some((4, 0, 0));
    let mut later = Vec::new();
    for endpoint in immich_api::endpoints() {
        if endpoint.since.is_some_and(|since| server < parse_version(since)) {
            // Newer than this server: the crate calls it only where the server has it.
            later.push(format!("{} {} (from {})", endpoint.method, endpoint.path, endpoint.since.unwrap_or("?")));
            continue;
        }
        let mut operation = &spec["paths"][endpoint.path][endpoint.method.to_ascii_lowercase()];
        let undocumented_twin = operation.is_null() && endpoint.method == "PATCH" && before_v4;
        if undocumented_twin {
            // Before v4 an update's PATCH is the undocumented twin of its documented PUT (ARCHITECTURE.md, "Version
            // policy"): the PUT's entry stands for it, and the contract tests that call it show that it answers.
            operation = &spec["paths"][endpoint.path]["put"];
        }
        if operation.is_null() {
            problems.push(format!("{} {} is missing", endpoint.method, endpoint.path));
            continue;
        }
        let permission = operation["x-immich-permission"].as_str();
        if permission != endpoint.permission {
            problems.push(format!(
                "{} {} needs {permission:?}, the table says {:?}",
                endpoint.method, endpoint.path, endpoint.permission
            ));
        }
        // The PUT that stands for a PATCH is deprecated in its place, not the PATCH this crate sends.
        if operation["deprecated"].as_bool() == Some(true) && !undocumented_twin {
            deprecated.push(format!("{} {}", endpoint.method, endpoint.path));
        }
    }
    println!("server spec {version}: {} endpoints checked", immich_api::endpoints().len());
    println!("deprecated on this server, still used: {}", deprecated.join(", "));
    println!("newer than this server, not checked: {}", later.join(", "));
    assert!(problems.is_empty(), "against {version}:\n{}", problems.join("\n"));
}

/// `v3.2.1` or `3.2.1` as numbers; `None` for what is not a version.
fn parse_version(text: &str) -> Option<(u32, u32, u32)> {
    let mut parts = text.trim_start_matches('v').splitn(3, '.').map(|part| part.split('-').next().unwrap_or(part).parse::<u32>().ok());
    Some((parts.next()??, parts.next()??, parts.next().flatten().unwrap_or(0)))
}
