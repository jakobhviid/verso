//! The secrets of one browser sign-in (SPEC.md, "Signing in and credentials").
//!
//! The Immich server is the OIDC client. We give it a PKCE challenge (S256) and a state, the user signs in in their
//! own browser, and the provider sends the browser to Immich's mobile redirect address with a code. Handing that
//! address back with the verifier proves it was our request.
//!
//! A passkey signs in the same way on Immich v4, through the server's own web page: it is opened with our PKCE
//! challenge, asks the browser for the passkey, and sends the browser to `app.immich:///passkey-callback` with a
//! one-time code, which only our verifier exchanges for a session. That address carries no state, so a passkey
//! attempt is one at a time, as the window has it.

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use immich_api::Client;
use sha2::{Digest, Sha256};

/// Where the identity provider sends the browser: the address Immich's mobile app registers, which providers set up
/// for Immich already allow.
pub const REDIRECT_URI: &str = "app.immich:///oauth-callback";

/// Where Immich's passkey page sends the browser with its one-time code, or its error; the address is the server's.
pub const PASSKEY_REDIRECT: &str = "app.immich:///passkey-callback";

/// The state of a passkey attempt, which its redirect does not carry: it only marks the attempt as one.
const PASSKEY_STATE: &str = "passkey";

/// The code of a passkey attempt's refusal (`ProviderRefusal::error`) when the person cancelled the passkey, and when
/// the page failed, saying why in the description: codes no identity provider sends (RFC 6749 names its own).
pub const PASSKEY_CANCELLED: &str = "passkey_cancelled";
pub const PASSKEY_FAILED: &str = "passkey_failed";

/// A server address as typed, with `https://` added when no scheme was given; every edition's sign-in uses it.
pub fn normalised_address(typed: &str) -> String {
    let trimmed = typed.trim().trim_end_matches('/');
    if trimmed.contains("://") {
        trimmed.to_owned()
    } else {
        format!("https://{trimmed}")
    }
}

/// What a server offers, read before anyone signs in.
#[derive(Debug, Clone)]
pub struct ServerOffer {
    pub url: String,
    pub version: String,
    /// The text of the server's single sign-on button, when it offers single sign-on: empty when the server names it no
    /// other way, and the app then says its own ("Sign in with SSO", in the person's language).
    pub browser_button: Option<String>,
    pub password: bool,
    /// Signing in with a passkey on the server's page: Immich v4 with passkeys on, over https, as passkeys need.
    pub passkey: bool,
}

/// A session from a password or browser sign-in: its token, and the account's email.
pub struct Session {
    pub token: String,
    pub account: String,
}

/// Why signing in did not go on, in kinds each app words in the person's language; the core holds no translation.
/// Where the server or the system said why, its own words are in the `ApiError` a kind carries. The English texts
/// (`Display`) are for logs and the command line.
#[derive(Debug, Clone)]
pub enum SignInError {
    /// The server's certificate is not one the system trusts, or not the one trusted for the server: the person may
    /// trust it, and the client made trusting it (`Client::trusting`) asks again (ARCHITECTURE.md, "A certificate of
    /// the server's own"). `refusal.changed()` when another one was trusted.
    Certificate(Box<immich_api::CertificateRefusal>),
    /// The address cannot be used at all, as typed.
    Address(immich_api::ApiError),
    /// No Immich server answered at the address.
    Unreachable(immich_api::ApiError),
    /// The server runs an Immich older than the oldest Verso works with (`immich_api::version::MINIMUM_SUPPORTED`).
    TooOld { version: String },
    /// The server did not start single sign-on.
    BrowserNotStarted(immich_api::ApiError),
    /// The address the browser came back with belongs to another sign-in attempt.
    OtherAttempt,
    /// The identity provider turned the sign-in down, or the person cancelled it there.
    ProviderRefused(ProviderRefusal),
    /// The email or the password is wrong.
    WrongPassword,
    /// The server takes no passwords (Immich's password login switched off): only single sign-on or an API key.
    NoPasswords,
    /// The server does not take the API key.
    KeyRefused,
    /// Anything else, as the server or the connection said it.
    Failed(immich_api::ApiError),
}

impl SignInError {
    /// An error of the client's: a refused certificate, which the person decides on, or `kind` with it.
    fn from_api(error: immich_api::ApiError, kind: fn(immich_api::ApiError) -> SignInError) -> SignInError {
        match error.certificate_refusal() {
            Some(refusal) => SignInError::Certificate(Box::new(refusal.clone())),
            None => kind(error),
        }
    }
}

impl std::fmt::Display for SignInError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SignInError::Certificate(refusal) if refusal.changed() => write!(formatter, "The server's certificate is not the one trusted for it ({}).", refusal.certificate.sha256),
            SignInError::Certificate(refusal) => write!(formatter, "The server's certificate is not trusted by this system ({}; {}).", refusal.why(), refusal.certificate.sha256),
            SignInError::Address(error) => write!(formatter, "That address cannot be used: {error}"),
            SignInError::Unreachable(error) => write!(formatter, "Could not reach the server: {error}"),
            SignInError::TooOld { version } => write!(
                formatter,
                "This server runs Immich {version}. {} needs {} or later.",
                crate::product::current().name,
                immich_api::version::MINIMUM_SUPPORTED
            ),
            SignInError::BrowserNotStarted(error) => write!(formatter, "The server could not start single sign-on: {error}"),
            SignInError::OtherAttempt => formatter.write_str("That sign-in belongs to another attempt. Please sign in again."),
            SignInError::ProviderRefused(refusal) => write!(formatter, "{refusal}"),
            SignInError::WrongPassword => formatter.write_str("Wrong email or password."),
            SignInError::NoPasswords => formatter.write_str("This server does not allow signing in with a password."),
            SignInError::KeyRefused => formatter.write_str("The server did not accept this API key."),
            SignInError::Failed(error) => write!(formatter, "Signing in failed: {error}"),
        }
    }
}

impl std::error::Error for SignInError {}

/// The identity provider's refusal in a redirect (RFC 6749 4.1.2.1), in its own words: its error code (`access_denied`)
/// and, when it gave one, its description.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderRefusal {
    pub error: String,
    pub description: Option<String>,
}

impl std::fmt::Display for ProviderRefusal {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match &self.description {
            Some(description) => write!(formatter, "the sign-in was refused: {description} ({})", self.error),
            None => write!(formatter, "the sign-in was refused ({})", self.error),
        }
    }
}

// Every edition's sign-in, over a client it made with its own user agent (`anonymous` has no credential).

/// Check the server at `url` and what sign-in methods it offers. Needs no credential.
pub async fn probe(anonymous: &Client, url: &str) -> Result<ServerOffer, SignInError> {
    let version = anonymous.server_version().await.map_err(|error| SignInError::from_api(error, SignInError::Unreachable))?;
    if !version.is_supported() {
        return Err(SignInError::TooOld { version: version.to_string() });
    }
    let options = anonymous.sign_in_options().await.map_err(|error| SignInError::from_api(error, SignInError::Failed))?;
    let browser_button = options.oauth.then(|| options.oauth_button_text.trim().to_owned());
    let passkey = version.major >= 4 && options.passkey && url.starts_with("https://");
    Ok(ServerOffer { url: url.to_owned(), version: version.to_string(), browser_button, password: options.password, passkey })
}

/// The server's page that signs in with a passkey and sends the browser back with a code for this attempt: the web
/// app's `/auth/passkey` at the server's origin, the address the passkeys were made for.
pub fn passkey_page(server_url: &str, attempt: &BrowserSignIn) -> String {
    let after_scheme = server_url.find("://").map_or(0, |at| at + 3);
    let origin = server_url[after_scheme..].find('/').map_or(server_url, |at| &server_url[..after_scheme + at]);
    format!("{origin}/auth/passkey#codeChallenge={}", attempt.code_challenge)
}

/// Start a browser sign-in: the identity provider's address to open.
pub async fn begin_browser(anonymous: &Client, state: &str, code_challenge: &str) -> Result<String, SignInError> {
    anonymous
        .oauth_authorize(REDIRECT_URI, state, code_challenge)
        .await
        .map_err(|error| SignInError::from_api(error, SignInError::BrowserNotStarted))
}

/// Finish a browser sign-in with the address the browser was sent to.
pub async fn finish_browser(anonymous: &Client, redirect: &str, attempt: &BrowserSignIn) -> Result<Session, SignInError> {
    if let Some(refusal) = provider_error(redirect, &attempt.state) {
        return Err(SignInError::ProviderRefused(refusal));
    }
    if !is_redirect_for(redirect, &attempt.state) {
        return Err(SignInError::OtherAttempt);
    }
    if attempt.is_passkey() {
        let code = query_value(redirect, "code").unwrap_or_default();
        let answer = anonymous
            .exchange_auth_code(&code, &attempt.code_verifier)
            .await
            .map_err(|error| SignInError::from_api(error, SignInError::Failed))?;
        return Ok(Session { token: answer.access_token, account: answer.user_email });
    }
    let answer = anonymous
        .oauth_callback(redirect, &attempt.state, &attempt.code_verifier)
        .await
        .map_err(|error| SignInError::from_api(error, SignInError::Failed))?;
    Ok(Session { token: answer.access_token, account: answer.user_email })
}

pub async fn password_session(anonymous: &Client, email: &str, password: &str) -> Result<Session, SignInError> {
    match anonymous.login_password(email, password).await {
        Ok(answer) => Ok(Session { token: answer.access_token, account: answer.user_email }),
        // Immich answers a server that takes no passwords (password login switched off) as it answers a wrong one:
        // its switches tell the two apart, so nobody is told a password is wrong that was never asked for.
        Err(immich_api::ApiError::Unauthorized) => match anonymous.sign_in_options().await {
            Ok(options) if !options.password => Err(SignInError::NoPasswords),
            _ => Err(SignInError::WrongPassword),
        },
        Err(other) => Err(SignInError::from_api(other, SignInError::Failed)),
    }
}

/// Check that the server takes the API key `with_key` carries.
pub async fn check_api_key(with_key: &Client) -> Result<(), SignInError> {
    with_key.api_key_permissions().await.map(|_| ()).map_err(|error| match error {
        immich_api::ApiError::Unauthorized => SignInError::KeyRefused,
        other => SignInError::from_api(other, SignInError::Failed),
    })
}

/// One sign-in attempt's state and PKCE pair. Never logged.
#[derive(Clone)]
pub struct BrowserSignIn {
    pub state: String,
    pub code_verifier: String,
    pub code_challenge: String,
}

impl BrowserSignIn {
    /// Fresh random secrets: a 256-bit verifier and a 128-bit state.
    pub fn new() -> Result<BrowserSignIn, getrandom::Error> {
        let code_verifier = random_text(32)?;
        Ok(BrowserSignIn { state: random_text(16)?, code_challenge: challenge_for(&code_verifier), code_verifier })
    }

    /// A passkey sign-in's secrets (`passkey_page`): a 256-bit verifier; its redirect carries no state.
    pub fn passkey() -> Result<BrowserSignIn, getrandom::Error> {
        let code_verifier = random_text(32)?;
        Ok(BrowserSignIn { state: PASSKEY_STATE.to_owned(), code_challenge: challenge_for(&code_verifier), code_verifier })
    }

    pub fn is_passkey(&self) -> bool {
        self.state == PASSKEY_STATE
    }
}

fn random_text(byte_count: usize) -> Result<String, getrandom::Error> {
    let mut bytes = vec![0u8; byte_count];
    getrandom::fill(&mut bytes)?;
    Ok(URL_SAFE_NO_PAD.encode(bytes))
}

/// The S256 challenge for a verifier (RFC 7636, section 4.2).
fn challenge_for(code_verifier: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(code_verifier.as_bytes()))
}

/// Whether a pasted address looks like the end of a browser sign-in: it carries a code and our state, or for a
/// passkey attempt, it is the passkey page's redirect with a code.
pub fn is_redirect_for(address: &str, state: &str) -> bool {
    if state == PASSKEY_STATE {
        return address.starts_with(PASSKEY_REDIRECT) && query_value(address, "code").is_some_and(|code| !code.is_empty());
    }
    let Some((_, query)) = address.split_once('?') else {
        return false;
    };
    let mut has_code = false;
    let mut has_state = false;
    for pair in query.split(['&', '#']) {
        match pair.split_once('=') {
            Some(("code", value)) => has_code = !value.is_empty(),
            Some(("state", value)) => has_state = value == state,
            _ => {}
        }
    }
    has_code && has_state
}

/// The identity provider's refusal in a redirect for `state` (RFC 6749 4.1.2.1: `error`, and `error_description`
/// when given), such as a sign-in the user cancelled. `None` when the redirect is for another attempt or is no error.
pub fn provider_error(address: &str, state: &str) -> Option<ProviderRefusal> {
    if state == PASSKEY_STATE {
        return passkey_error(address);
    }
    let (_, query) = address.split_once('?')?;
    let (mut error, mut description, mut ours) = (None, None, false);
    for pair in query.split(['&', '#']) {
        match pair.split_once('=') {
            Some(("error", value)) => error = Some(decoded(value)),
            Some(("error_description", value)) => description = Some(decoded(value)),
            Some(("state", value)) => ours = value == state,
            _ => {}
        }
    }
    let error = error.filter(|_| ours)?;
    Some(ProviderRefusal { error, description: description.filter(|description| !description.is_empty()) })
}

/// The passkey page's redirect without a code: the person cancelled the passkey (`PASSKEY_CANCELLED`), or the page
/// failed and says why (`PASSKEY_FAILED`, with its words as the description).
fn passkey_error(address: &str) -> Option<ProviderRefusal> {
    if !address.starts_with(PASSKEY_REDIRECT) || query_value(address, "code").is_some_and(|code| !code.is_empty()) {
        return None;
    }
    Some(match query_value(address, "error").filter(|error| !error.is_empty()) {
        Some(error) => ProviderRefusal { error: PASSKEY_FAILED.to_owned(), description: Some(error) },
        None => ProviderRefusal { error: PASSKEY_CANCELLED.to_owned(), description: None },
    })
}

/// One value of an address's query, decoded.
fn query_value(address: &str, name: &str) -> Option<String> {
    let (_, query) = address.split_once('?')?;
    query.split(['&', '#']).find_map(|pair| pair.split_once('=').filter(|(key, _)| *key == name).map(|(_, value)| decoded(value)))
}

/// A query value with its `%XX` escapes and `+` spaces undone; anything malformed is kept as it is.
fn decoded(value: &str) -> String {
    let bytes = value.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        match bytes[index] {
            b'+' => out.push(b' '),
            b'%' if index + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[index + 1..index + 3]).ok();
                match hex.and_then(|hex| u8::from_str_radix(hex, 16).ok()) {
                    Some(byte) => {
                        out.push(byte);
                        index += 2;
                    }
                    None => out.push(b'%'),
                }
            }
            other => out.push(other),
        }
        index += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bare_host_becomes_an_https_address() {
        assert_eq!(normalised_address(" photos.example.org/ "), "https://photos.example.org");
        assert_eq!(normalised_address("http://192.168.1.20:2283"), "http://192.168.1.20:2283");
    }

    #[test]
    fn the_challenge_matches_the_rfc_example() {
        assert_eq!(challenge_for("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
    }

    #[test]
    fn every_attempt_gets_new_secrets_of_the_right_length() {
        let first = BrowserSignIn::new().unwrap();
        let second = BrowserSignIn::new().unwrap();
        assert_ne!(first.code_verifier, second.code_verifier);
        assert_ne!(first.state, second.state);
        assert_eq!(first.code_verifier.len(), 43, "RFC 7636 wants 43 to 128 characters");
        assert_eq!(first.code_challenge, challenge_for(&first.code_verifier));
    }

    #[test]
    fn a_passkey_attempt_opens_the_servers_page_and_takes_its_code() {
        let attempt = BrowserSignIn::passkey().unwrap();
        assert!(attempt.is_passkey() && !BrowserSignIn::new().unwrap().is_passkey());
        assert_eq!(attempt.code_challenge, challenge_for(&attempt.code_verifier));
        let page = format!("https://photos.example.org:8443/auth/passkey#codeChallenge={}", attempt.code_challenge);
        assert_eq!(passkey_page("https://photos.example.org:8443", &attempt), page);
        assert_eq!(passkey_page("https://photos.example.org:8443/api", &attempt), page, "the web app is at the origin");
        assert!(is_redirect_for("app.immich:///passkey-callback?code=abc", &attempt.state));
        assert!(!is_redirect_for("app.immich:///passkey-callback", &attempt.state));
        assert!(!is_redirect_for("app.immich:///oauth-callback?code=abc&state=passkey", &attempt.state), "an OIDC redirect");
        assert!(!is_redirect_for("app.immich:///passkey-callback?code=abc", "s1"), "an OIDC attempt takes no passkey code");
        assert_eq!(provider_error("app.immich:///passkey-callback?code=abc", &attempt.state), None);
        let cancelled = provider_error("app.immich:///passkey-callback", &attempt.state).unwrap();
        assert_eq!((cancelled.error.as_str(), cancelled.description), (PASSKEY_CANCELLED, None));
        let failed = provider_error("app.immich:///passkey-callback?error=Error%3A+no+passkey", &attempt.state).unwrap();
        assert_eq!((failed.error.as_str(), failed.description.as_deref()), (PASSKEY_FAILED, Some("Error: no passkey")));
        assert_eq!(provider_error("app.immich:///passkey-callback?error=x", "s1"), None, "not an OIDC attempt's");
    }

    #[test]
    fn only_a_redirect_with_a_code_and_our_state_is_accepted() {
        assert!(is_redirect_for("app.immich:///oauth-callback?code=abc&state=s1", "s1"));
        assert!(is_redirect_for("https://photos.example.org/api/oauth/mobile-redirect?state=s1&code=abc", "s1"));
        assert!(!is_redirect_for("app.immich:///oauth-callback?code=abc&state=other", "s1"));
        assert!(!is_redirect_for("app.immich:///oauth-callback?error=access_denied&state=s1", "s1"));
        assert!(!is_redirect_for("not a url", "s1"));
    }

    #[test]
    fn a_refusal_for_our_attempt_is_read_and_decoded() {
        let refusal = provider_error("app.immich:///oauth-callback?error=access_denied&error_description=User+cancelled%21&state=s1", "s1").unwrap();
        assert_eq!(refusal, ProviderRefusal { error: "access_denied".to_owned(), description: Some("User cancelled!".to_owned()) });
        assert_eq!(refusal.to_string(), "the sign-in was refused: User cancelled! (access_denied)");
        let bare = provider_error("app.immich:///oauth-callback?error=access_denied&error_description=&state=s1", "s1").unwrap();
        assert_eq!(bare.to_string(), "the sign-in was refused (access_denied)");
        assert_eq!(provider_error("app.immich:///oauth-callback?error=access_denied&state=other", "s1"), None);
        assert_eq!(provider_error("app.immich:///oauth-callback?code=abc&state=s1", "s1"), None);
        assert_eq!(decoded("100%"), "100%");
        assert_eq!(decoded("%zzé%41"), "%zzéA");
    }
}
