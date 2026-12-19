//! What the server is and what the credential may do: version, features, public config, API key permissions.
//!
//! `/server/version`, `/public/config`, `/server/features` and `/server/config` answer without authentication, so
//! the sign-in screen can read them before there is a credential (ARCHITECTURE.md, "Signing in"). Sign-in reads
//! `/public/config`, which v5 keeps: `/server/features` and `/server/config` are deprecated since v3.2 in its favour,
//! though it holds only the sign-in settings, so the rest still comes from them.
//! `/api-keys/me` needs no permission, which makes it the connection probe for API keys; a session gets 403
//! there ("Not authenticated with an API Key").

use serde::Deserialize;

use crate::client::Client;
use crate::error::ApiError;
use crate::version::ServerVersion;

/// The sign-in and capability switches from `/server/features`. A switch the server does not send reads as off.
#[derive(Debug, Clone, Default, PartialEq, Eq, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct ServerFeatures {
    /// Browser sign-in (OIDC) is configured.
    pub oauth: bool,
    /// The server wants OIDC sign-in started without asking.
    pub oauth_auto_launch: bool,
    /// Email and password sign-in is allowed.
    pub password_login: bool,
    /// The trash is on; when off, deletes are permanent.
    pub trash: bool,
    /// Places (country and city) are filled in from GPS.
    pub reverse_geocoding: bool,
    /// Search by what a photo shows (machine learning's CLIP).
    pub smart_search: bool,
    /// Faces are found and grouped into people (machine learning).
    pub facial_recognition: bool,
    /// Near-duplicate photos are found (machine learning).
    pub duplicate_detection: bool,
    /// Text in photos is read and searchable (machine learning).
    pub ocr: bool,
    /// The map is on.
    pub map: bool,
}

/// How the server takes sign-ins, from `/public/config`. A switch the server does not send reads as off.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SignInOptions {
    /// Email and password sign-in is allowed.
    pub password: bool,
    /// Browser sign-in (OIDC) is configured.
    pub oauth: bool,
    /// The server wants OIDC sign-in started without asking.
    pub oauth_auto_launch: bool,
    /// The label of the server's OIDC button ("Login with OAuth" by default).
    pub oauth_button_text: String,
    /// Passkeys are allowed (v3.4 and later; off on older servers).
    pub passkey: bool,
    /// The message the server's sign-in page shows; empty when there is none.
    pub login_page_message: String,
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct PublicConfigWire {
    oauth: PublicOAuthWire,
    password_login: SwitchWire,
    passkey: SwitchWire,
    server: PublicServerWire,
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct PublicOAuthWire {
    enabled: bool,
    auto_launch: bool,
    button_text: String,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct SwitchWire {
    enabled: bool,
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct PublicServerWire {
    login_page_message: String,
}

/// The public settings from `/server/config` that Verso uses.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct ServerConfig {
    /// The label of the server's OIDC button ("Login with OAuth" by default).
    pub oauth_button_text: String,
    /// Days before trashed Assets are deleted for good. Immich's default, 30, when the server does not say.
    pub trash_days: u32,
    /// The map's style in the light, a MapLibre style's address (Immich's own,
    /// `https://tiles.immich.cloud/v1/style/light.json`, unless the admin chose another); empty when the server
    /// names none.
    pub map_light_style_url: String,
    /// The map's style in the dark, as `map_light_style_url`.
    pub map_dark_style_url: String,
}

impl Default for ServerConfig {
    fn default() -> Self {
        ServerConfig {
            oauth_button_text: String::new(),
            trash_days: 30,
            map_light_style_url: String::new(),
            map_dark_style_url: String::new(),
        }
    }
}

#[derive(Deserialize)]
struct VersionWire {
    major: u32,
    minor: u32,
    #[serde(default)]
    patch: u32,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct ApiKeyWire {
    permissions: Vec<String>,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct MediaTypesWire {
    image: Vec<String>,
    video: Vec<String>,
}

pub(crate) const ENDPOINTS: &[crate::wire::Endpoint] = crate::wire::endpoints![
    GET "/server/version" -,
    GET "/public/config" -,
    GET "/server/features" -,
    GET "/server/config" -,
    GET "/server/media-types" -,
    GET "/api-keys/me" -,
];

impl Client {
    /// The server's version (`GET /server/version`). Needs no credential.
    pub async fn server_version(&self) -> Result<ServerVersion, ApiError> {
        let wire: VersionWire = self.get_json(&["server", "version"], &[]).await?;
        Ok(ServerVersion {
            major: wire.major,
            minor: wire.minor,
            patch: wire.patch,
        })
    }

    /// How the server takes sign-ins (`GET /public/config`). Needs no credential.
    pub async fn sign_in_options(&self) -> Result<SignInOptions, ApiError> {
        let wire: PublicConfigWire = self.get_json(&["public", "config"], &[]).await?;
        Ok(SignInOptions {
            password: wire.password_login.enabled,
            oauth: wire.oauth.enabled,
            oauth_auto_launch: wire.oauth.auto_launch,
            oauth_button_text: wire.oauth.button_text,
            passkey: wire.passkey.enabled,
            login_page_message: wire.server.login_page_message,
        })
    }

    /// Which sign-in methods and features the server offers (`GET /server/features`). Needs no credential.
    pub async fn server_features(&self) -> Result<ServerFeatures, ApiError> {
        self.get_json(&["server", "features"], &[]).await
    }

    /// The server's public settings (`GET /server/config`). Needs no credential.
    pub async fn server_config(&self) -> Result<ServerConfig, ApiError> {
        self.get_json(&["server", "config"], &[]).await
    }

    /// The file extensions the server accepts (`GET /server/media-types`), as `.jpg` and the like, lower case.
    /// Images and videos only; sidecars are left out, because the mount does not upload them.
    /// Needs no credential.
    pub async fn server_media_types(&self) -> Result<Vec<String>, ApiError> {
        let wire: MediaTypesWire = self.get_json(&["server", "media-types"], &[]).await?;
        Ok(wire.image.into_iter().chain(wire.video).map(|extension| extension.to_ascii_lowercase()).collect())
    }

    /// The permissions of the API key in use (`GET /api-keys/me`), such as `["all"]` or `["asset.read", ...]`.
    ///
    /// Works for API keys only; a session gets [`ApiError::Forbidden`].
    /// Needs an API key; a session is refused.
    pub async fn api_key_permissions(&self) -> Result<Vec<String>, ApiError> {
        let wire: ApiKeyWire = self.get_json(&["api-keys", "me"], &[]).await?;
        Ok(wire.permissions)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn media_types_join_images_and_videos_in_lower_case() {
        let wire: MediaTypesWire =
            serde_json::from_str(r#"{"image":[".JPG",".heic"],"video":[".mp4"],"sidecar":[".xmp"]}"#).unwrap();
        let extensions: Vec<String> = wire.image.into_iter().chain(wire.video).map(|extension| extension.to_ascii_lowercase()).collect();
        assert_eq!(extensions, [".jpg", ".heic", ".mp4"]);
    }

    #[tokio::test]
    async fn sign_in_options_come_from_the_public_config() {
        use crate::test_server::{CannedResponse, FakeServer};
        let answer = r#"{"oauth":{"enabled":true,"autoLaunch":false,"buttonText":"Company login"},
            "passwordLogin":{"enabled":false},"passkey":{"enabled":true},"server":{"loginPageMessage":"Hi"},
            "map":{"enabled":true}}"#;
        let server = FakeServer::start(vec![CannedResponse::json(200, answer)]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let options = client.sign_in_options().await.unwrap();
        assert_eq!(server.requests()[0].target, "/api/public/config");
        assert_eq!(
            options,
            SignInOptions {
                password: false,
                oauth: true,
                oauth_auto_launch: false,
                oauth_button_text: "Company login".to_owned(),
                passkey: true,
                login_page_message: "Hi".to_owned(),
            }
        );
    }

    #[test]
    fn features_decode_and_ignore_unknown_switches() {
        let body = r#"{"smartSearch":false,"facialRecognition":false,"duplicateDetection":false,"map":true,
            "reverseGeocoding":true,"importFaces":false,"sidecar":true,"search":true,"trash":true,"oauth":false,
            "oauthAutoLaunch":false,"ocr":false,"passwordLogin":true,"configFile":false,"email":false,
            "realtimeTranscoding":false,"someFutureSwitch":true}"#;
        let features: ServerFeatures = serde_json::from_str(body).unwrap();
        assert_eq!(
            features,
            ServerFeatures {
                oauth: false,
                oauth_auto_launch: false,
                password_login: true,
                trash: true,
                reverse_geocoding: true,
                smart_search: false,
                facial_recognition: false,
                duplicate_detection: false,
                ocr: false,
                map: true,
            }
        );
    }

    #[test]
    fn missing_feature_switches_read_as_off() {
        let features: ServerFeatures = serde_json::from_str(r#"{"oauth":true}"#).unwrap();
        assert!(features.oauth);
        assert!(!features.password_login);
    }

    #[test]
    fn config_decodes_the_fields_we_use() {
        let body = r#"{"loginPageMessage":"","trashDays":30,"userDeleteDelay":7,"oauthButtonText":"Login with OAuth",
            "oauthAccountManagementUrl":"","isInitialized":true,"isOnboarded":false,"externalDomain":"",
            "publicUsers":true,"maintenanceMode":false,"minFaces":3,
            "mapDarkStyleUrl":"https://tiles.immich.cloud/v1/style/dark.json",
            "mapLightStyleUrl":"https://tiles.immich.cloud/v1/style/light.json"}"#;
        let config: ServerConfig = serde_json::from_str(body).unwrap();
        assert_eq!(config.oauth_button_text, "Login with OAuth");
        assert_eq!(config.trash_days, 30);
        assert_eq!(config.map_light_style_url, "https://tiles.immich.cloud/v1/style/light.json");
        assert_eq!(config.map_dark_style_url, "https://tiles.immich.cloud/v1/style/dark.json");
    }

    #[test]
    fn config_defaults_when_fields_are_missing() {
        let config: ServerConfig = serde_json::from_str("{}").unwrap();
        assert_eq!(config, ServerConfig::default());
    }

    #[test]
    fn version_tolerates_prerelease_and_new_fields() {
        let wire: VersionWire =
            serde_json::from_str(r#"{"major":3,"minor":3,"patch":5,"prerelease":null,"build":"x"}"#).unwrap();
        assert_eq!((wire.major, wire.minor, wire.patch), (3, 3, 5));
    }

    #[test]
    fn api_key_permissions_decode() {
        let body = r#"{"id":"k","name":"lab-readonly","createdAt":"2026-11-01T21:01:49.000Z",
            "updatedAt":"2026-11-01T21:01:49.000Z","permissions":["album.read","asset.read","asset.view",
            "asset.download","person.read"]}"#;
        let wire: ApiKeyWire = serde_json::from_str(body).unwrap();
        assert_eq!(wire.permissions.len(), 5);
        assert_eq!(wire.permissions[0], "album.read");
    }
}
