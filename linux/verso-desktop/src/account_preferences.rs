//! The account's preferences in Immich, as the Mac gallery's Preferences pane lists them: each feature on or off and
//! in the web app's sidebar, the memory duration, the albums' default order, downloads, email notifications and the
//! rest. Read from the server's whole answer, so a row shows only where the server has its value; a change is sent as a
//! patch of that value alone, which the server merges into the rest.

use serde_json::{Map, Value};
use verso_linux::i18n::to_translate;
use verso_linux::to_translate_in;

/// How a preference is changed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Control {
    Switch,
    /// A whole number in a range, with its unit.
    Number { min: u32, max: u32 },
    /// One of the values, each with its label.
    Choice(&'static [(&'static str, &'static str)]),
    /// Bytes, shown and chosen in gibibytes.
    GibiBytes,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Row {
    pub title: &'static str,
    pub path: &'static [&'static str],
    pub control: Control,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Group {
    pub title: &'static str,
    pub rows: &'static [Row],
}

const fn switch(title: &'static str, path: &'static [&'static str]) -> Row {
    Row { title, path, control: Control::Switch }
}

/// The groups, in the Mac gallery's order. Their texts are translated where Preferences, Immich Features, shows them.
pub const GROUPS: &[Group] = &[
    Group {
        // Translators: A heading on the Immich Features page of Preferences: Immich's memories ("On this day").
        title: to_translate("Memories"),
        rows: &[
            // Translators: A switch under each heading of the Immich Features page of Preferences: whether the
            // account has that Immich feature at all.
            switch(to_translate("Enabled"), &["memories", "enabled"]),
            // Translators: A switch under a heading of the Immich Features page of Preferences: whether Immich's web
            // app lists that feature in its sidebar.
            switch(to_translate("Show in Web Sidebar"), &["memories", "sidebarWeb"]),
            // Translators: A row under Memories on the Immich Features page of Preferences: how many seconds each
            // photo of a memory shows before the next.
            Row { title: to_translate("Seconds per Photo"), path: &["memories", "duration"], control: Control::Number { min: 1, max: 60 } },
        ],
    },
    // Translators: A heading on the Immich Features page of Preferences: Immich's star ratings of photos.
    Group { title: to_translate("Ratings"), rows: &[switch("Enabled", &["ratings", "enabled"])] },
    // Translators: A heading on the Immich Features page of Preferences: Immich's Folders view, the library by the
    // folders its files are in on the server.
    Group { title: to_translate("Folders"), rows: &[switch("Enabled", &["folders", "enabled"]), switch("Show in Web Sidebar", &["folders", "sidebarWeb"])] },
    // Translators: A heading on the Immich Features page of Preferences: Immich's tags on photos.
    Group { title: to_translate("Tags"), rows: &[switch("Enabled", &["tags", "enabled"]), switch("Show in Web Sidebar", &["tags", "sidebarWeb"])] },
    Group {
        // Translators: A heading on the Immich Features page of Preferences: Immich's People, the faces it recognises
        // in the photos.
        title: to_translate_in!("page", "People"),
        rows: &[
            switch("Enabled", &["people", "enabled"]),
            switch("Show in Web Sidebar", &["people", "sidebarWeb"]),
            // Translators: A row under People on the Immich Features page of Preferences: how many faces a person
            // needs before Immich shows them among the people.
            Row { title: to_translate("Minimum Faces"), path: &["people", "minimumFaces"], control: Control::Number { min: 1, max: 1000 } },
            Row {
                // Translators: A row under People on the Immich Features page of Preferences: what a change to one
                // person (a name, a birthday) updates, that person alone or everyone, a choice of two.
                title: to_translate("People Update Strategy"),
                path: &["people", "updateStrategy"],
                control: Control::Choice(&[
                    // Translators: A choice of People Update Strategy in Preferences, Immich Features.
                    ("self", to_translate("Only This Person")),
                    // Translators: A choice of People Update Strategy in Preferences, Immich Features.
                    ("everyone", to_translate("Everyone")),
                ]),
            },
        ],
    },
    // Translators: A heading on the Immich Features page of Preferences: Immich's shared links, addresses anyone can
    // open to see photos.
    Group { title: to_translate("Shared Links"), rows: &[switch("Enabled", &["sharedLinks", "enabled"]), switch("Show in Web Sidebar", &["sharedLinks", "sidebarWeb"])] },
    Group {
        // Translators: A heading on the Immich Features page of Preferences: Immich's albums.
        title: to_translate_in!("page", "Albums"),
        rows: &[Row {
            // Translators: A row under Albums on the Immich Features page of Preferences: the order an album's photos
            // are in when it opens, a choice of two.
            title: to_translate("Default Album Order"),
            path: &["albums", "defaultAssetOrder"],
            control: Control::Choice(&[
                // Translators: A choice of Default Album Order in Preferences, Immich Features: the newest photo first.
                ("desc", to_translate("Newest First")),
                // Translators: A choice of Default Album Order in Preferences, Immich Features: the oldest photo first.
                ("asc", to_translate("Oldest First")),
            ]),
        }],
    },
    Group {
        // Translators: A heading on the Immich Features page of Preferences: how Immich's web app downloads several
        // photos at once, as zip archives.
        title: to_translate("Downloads"),
        rows: &[
            // Translators: A row under Downloads on the Immich Features page of Preferences: the largest zip archive
            // a download of several photos makes, in gibibytes (GiB), before it starts another.
            Row { title: to_translate("Archive Size (GiB)"), path: &["download", "archiveSize"], control: Control::GibiBytes },
            // Translators: A switch under Downloads on the Immich Features page of Preferences: whether a download
            // includes the short videos some phones embed in a photo (motion photos).
            switch(to_translate("Include Embedded Videos"), &["download", "includeEmbeddedVideos"]),
        ],
    },
    Group {
        // Translators: A heading on the Immich Features page of Preferences: the emails the Immich server sends.
        title: to_translate("Email Notifications"),
        rows: &[
            // Translators: A switch under Email Notifications in Preferences, Immich Features: whether the server
            // sends the account emails at all.
            switch(to_translate("Enable Email Notifications"), &["emailNotifications", "enabled"]),
            // Translators: A switch under Email Notifications in Preferences, Immich Features: an email when someone
            // invites the account to an album.
            switch(to_translate("Album Invitations"), &["emailNotifications", "albumInvite"]),
            // Translators: A switch under Email Notifications in Preferences, Immich Features: an email when an album
            // shared with the account gets new photos.
            switch(to_translate("Album Updates"), &["emailNotifications", "albumUpdate"]),
        ],
    },
    Group {
        // Translators: The last heading on the Immich Features page of Preferences, over what fits no other.
        title: to_translate("Other"),
        rows: &[
            // Translators: A switch under Other in Preferences, Immich Features: Immich's web app casting to a
            // Google Cast device (a TV); Google Cast is a name.
            switch(to_translate("Google Cast"), &["cast", "gCastEnabled"]),
            // Translators: A switch under Other in Preferences, Immich Features: whether Immich's web app lists the
            // photos added lately in its sidebar.
            switch(to_translate("Recently Added in Web Sidebar"), &["recentlyAdded", "sidebarWeb"]),
            // Translators: A switch under Other in Preferences, Immich Features: whether Immich's web app shows the
            // badge of an account that bought Immich's support license.
            switch(to_translate("Show Support Badge"), &["purchase", "showSupportBadge"]),
        ],
    },
];

pub const GIBIBYTE: u64 = 1 << 30;

/// The value at `path` in the server's answer, if it has one.
pub fn value<'a>(raw: &'a Value, path: &[&str]) -> Option<&'a Value> {
    path.iter().try_fold(raw, |value, key| value.get(key)).filter(|value| !value.is_null())
}

/// A patch that changes the value at `path` alone.
pub fn patch(path: &[&str], value: Value) -> Value {
    path.iter().rev().fold(value, |inner, key| {
        let mut object = Map::new();
        object.insert((*key).to_owned(), inner);
        Value::Object(object)
    })
}

/// The groups and rows the server has values for.
pub fn shown(raw: &Value) -> Vec<(&'static Group, Vec<&'static Row>)> {
    GROUPS
        .iter()
        .filter_map(|group| {
            let rows: Vec<&Row> = group.rows.iter().filter(|row| value(raw, row.path).is_some()).collect();
            (!rows.is_empty()).then_some((group, rows))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_what_the_server_has_shows_and_a_change_is_sent_alone() {
        let raw = json!({ "memories": { "enabled": true, "duration": 5 }, "people": { "enabled": false, "sidebarWeb": null }, "download": { "archiveSize": 4294967296u64 } });
        assert_eq!(value(&raw, &["memories", "duration"]), Some(&json!(5)));
        assert_eq!(value(&raw, &["people", "sidebarWeb"]), None, "a null is no value");
        let groups: Vec<(&str, Vec<&str>)> = shown(&raw).into_iter().map(|(group, rows)| (verso_linux::i18n::tr(group.title), rows.iter().map(|row| row.title).collect())).collect();
        assert_eq!(groups, [("Memories", vec!["Enabled", "Seconds per Photo"]), ("People", vec!["Enabled"]), ("Downloads", vec!["Archive Size (GiB)"])]);
        assert_eq!(patch(&["memories", "duration"], json!(8)), json!({ "memories": { "duration": 8 } }));
    }
}
