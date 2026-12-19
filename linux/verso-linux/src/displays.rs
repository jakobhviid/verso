//! Which screens are in HDR, as GNOME's compositor, Mutter, says: each monitor's colour mode in its display
//! configuration (`org.gnome.Mutter.DisplayConfig`, `GetCurrentState`), BT.2100 while Settings, Displays, has HDR on
//! for it. The window shows HDR photos on those (ARCHITECTURE.md, "HDR photos on Linux"). Elsewhere (another desktop,
//! a Flatpak's sandbox) nothing answers, and every screen is taken for SDR.

use std::collections::HashMap;

use futures_util::StreamExt;
use zbus::zvariant::OwnedValue;

const MUTTER: &str = "org.gnome.Mutter.DisplayConfig";
const MUTTER_PATH: &str = "/org/gnome/Mutter/DisplayConfig";

/// Mutter's colour mode for HDR: BT.2100's PQ signal.
const BT2100: u32 = 1;

/// A monitor as `GetCurrentState` lists it: (connector, vendor, product, serial), its modes, its properties.
type Monitor = ((String, String, String, String), Vec<(String, i32, i32, f64, f64, Vec<f64>, HashMap<String, OwnedValue>)>, HashMap<String, OwnedValue>);
type LogicalMonitor = (i32, i32, f64, u32, bool, Vec<(String, String, String, String)>, HashMap<String, OwnedValue>);
type State = (u32, Vec<Monitor>, Vec<LogicalMonitor>, HashMap<String, OwnedValue>);

/// The connectors (`DP-1`, `eDP-1`) of the monitors in HDR now; `None` where Mutter does not say.
pub async fn in_hdr_now() -> Option<Vec<String>> {
    hdr_connectors(&zbus::Connection::session().await.ok()?).await
}

async fn hdr_connectors(connection: &zbus::Connection) -> Option<Vec<String>> {
    let reply = connection.call_method(Some(MUTTER), MUTTER_PATH, Some(MUTTER), "GetCurrentState", &()).await.ok()?;
    let (_, monitors, _, _): State = reply.body().deserialize().ok()?;
    Some(in_hdr(monitors.into_iter().map(|((connector, ..), _, properties)| (connector, properties))))
}

/// The connectors of the monitors whose colour mode is BT.2100.
fn in_hdr(monitors: impl Iterator<Item = (String, HashMap<String, OwnedValue>)>) -> Vec<String> {
    monitors.filter(|(_, properties)| properties.get("color-mode").and_then(|mode| mode.downcast_ref::<u32>().ok()) == Some(BT2100)).map(|(connector, _)| connector).collect()
}

/// Call `changed` with the monitors in HDR each time Mutter's monitors change (one turned to HDR in Settings, one
/// plugged in), until the session ends.
pub async fn follow(changed: impl Fn(Vec<String>)) {
    let Ok(connection) = zbus::Connection::session().await else { return };
    let built = async {
        zbus::proxy::Builder::<zbus::Proxy>::new(&connection)
            .destination(MUTTER)?
            .path(MUTTER_PATH)?
            .interface(MUTTER)?
            .cache_properties(zbus::proxy::CacheProperties::No)
            .build()
            .await
    };
    let Ok(proxy) = built.await else { return };
    let Ok(mut changes) = proxy.receive_signal("MonitorsChanged").await else { return };
    while changes.next().await.is_some() {
        changed(hdr_connectors(&connection).await.unwrap_or_default());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_monitors_in_bt2100_are_in_hdr() {
        let monitor = |connector: &str, mode: Option<u32>| {
            let mut properties = HashMap::new();
            if let Some(mode) = mode {
                properties.insert("color-mode".to_owned(), OwnedValue::from(mode));
            }
            properties.insert("display-name".to_owned(), OwnedValue::try_from(zbus::zvariant::Value::from("Screen")).unwrap());
            (connector.to_owned(), properties)
        };
        let monitors = vec![monitor("eDP-1", Some(0)), monitor("DP-1", Some(1)), monitor("DP-2", None), monitor("HDMI-1", Some(2))];
        assert_eq!(in_hdr(monitors.into_iter()), ["DP-1"]);
    }
}
