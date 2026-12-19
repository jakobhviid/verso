//! What a person reads when something did not work, in their language. The core and Immich's client say what went
//! wrong as kinds (`ApiError`, `SignInError`, `SettingError`), with English texts for logs and the command line; the
//! window words each kind here, through its own translation, and quotes only the server's or the system's own words
//! inside its sentence: the server's reason when it turned a request down (a 400 or a 409, `ApiError::refusal`) as
//! "Immich says: …", never the raw HTTP answer, and a system's reason (a connection refused) as it came.
//!
//! A [`Failure`] keeps its kind with its words, so the window shows an unreachable server as its banner and asks about
//! a refused certificate by the kind, whatever the sentence it was put in.

use immich_api::ApiError;
use verso_core::settings::SettingError;
use verso_core::sign_in::SignInError;
use verso_linux::credentials::CredentialFileError;
use verso_linux::i18n::tr;
use verso_linux::keyring::KeyringError;

/// What kind of failure the window acts on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailureKind {
    /// The server could not be reached: the window's banner says so, rather than a toast for each failure.
    Unreachable,
    /// The server's certificate is not trusted, or not the one trusted for it: the window asks the person about it.
    Certificate,
    /// Anything else, which the window shows as it is.
    Other,
}

/// A failure as a person reads it: Verso's sentence in their language, and its kind.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    text: String,
    kind: FailureKind,
}

impl Failure {
    fn of(kind: FailureKind, text: impl Into<String>) -> Failure {
        Failure { text: text.into(), kind }
    }

    pub fn text(&self) -> &str {
        &self.text
    }

    pub fn kind(&self) -> FailureKind {
        self.kind
    }

    /// The failure as the `{error}` of a sentence of the window's ("Adding to the album failed: {error}"), keeping its
    /// kind.
    pub fn within(self, sentence: &str) -> Failure {
        Failure { text: sentence.replace("{error}", &self.text), kind: self.kind }
    }
}

impl std::fmt::Display for Failure {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(&self.text)
    }
}

impl From<String> for Failure {
    fn from(text: String) -> Failure {
        Failure::of(FailureKind::Other, text)
    }
}

impl From<&String> for Failure {
    fn from(text: &String) -> Failure {
        Failure::of(FailureKind::Other, text.as_str())
    }
}

impl From<&str> for Failure {
    fn from(text: &str) -> Failure {
        Failure::of(FailureKind::Other, text)
    }
}

impl From<&&str> for Failure {
    fn from(text: &&str) -> Failure {
        Failure::of(FailureKind::Other, *text)
    }
}

impl From<&Failure> for Failure {
    fn from(failure: &Failure) -> Failure {
        failure.clone()
    }
}

impl From<ApiError> for Failure {
    fn from(error: ApiError) -> Failure {
        said(&error)
    }
}

/// The error as a person reads it, without a trailing full stop, so it can follow "Adding to the album failed: ".
pub fn said(error: &ApiError) -> Failure {
    match error {
        ApiError::Offline(reason) => {
            // Translators: Why something failed, shown after a message such as "Adding to the album failed: ", so it
            // starts in lower case and has no full stop: the server did not answer. {reason} is the system's own
            // explanation, in English, as "connection refused".
            Failure::of(FailureKind::Unreachable, tr("the Immich server cannot be reached ({reason})").replace("{reason}", reason))
        }
        // Translators: Why something failed, shown after a message such as "Adding to the album failed: ", so it starts
        // in lower case and has no full stop: the server's certificate (what proves it is the server) is not one this
        // computer trusts; Verso then asks whether to trust it.
        ApiError::UntrustedCertificate(_) => Failure::of(FailureKind::Certificate, tr("the server's certificate is not trusted")),
        // Translators: Why something failed, shown after a message such as "Adding to the album failed: ", so it starts
        // in lower case and has no full stop: the server's certificate is another than the one trusted for it before;
        // Verso then asks whether to trust the new one.
        ApiError::CertificateChanged(_) => Failure::of(FailureKind::Certificate, tr("the server's certificate is not the one trusted for it")),
        other => Failure::from(said_text(other)),
    }
}

/// The words for the kinds that are neither an unreachable server nor a refused certificate.
fn said_text(error: &ApiError) -> String {
    match error {
        // Translators: Why a change in Immich failed, shown after a message such as "Adding to the album failed: "
        // or on its own in a toast, so it has no full stop at the end: the server refuses the stored sign-in.
        ApiError::Unauthorized => tr("Immich no longer accepts this sign-in").to_owned(),
        ApiError::Forbidden { missing_permission: Some(permission) } => {
            // Translators: Why a change in Immich failed, shown after a message such as "Adding to the album failed: ",
            // so it starts in lower case and has no full stop. {permission} is Immich's name for the permission the
            // sign-in (an API key) lacks, as asset.update, and stays as it is.
            tr("this sign-in may not do that in Immich (it needs the permission {permission})").replace("{permission}", permission)
        }
        // Translators: Why a change in Immich failed, shown after a message such as "Adding to the album failed: ", so
        // it starts in lower case and has no full stop: the sign-in lacks a permission.
        ApiError::Forbidden { missing_permission: None } => tr("this sign-in may not do that in Immich").to_owned(),
        // Translators: Why a change in Immich failed, shown after a message such as "Adding to the album failed: " or
        // on its own, with no full stop: the photo or album is gone from the server, or this account cannot see it.
        ApiError::NotFound => tr("Immich no longer has it, or this sign-in cannot see it").to_owned(),
        // Translators: Why a change in Immich failed, shown after a message such as "Adding to the album failed: ", so
        // it starts in lower case and has no full stop at the end.
        ApiError::Transient { .. } => tr("the Immich server is busy; try again in a moment").to_owned(),
        // Translators: Why reading a photo failed, shown after a message such as "Saving failed: ", so it starts in
        // lower case and has no full stop: the photo's file on the server changed while Verso read it.
        ApiError::RangeNotSatisfiable => tr("the photo changed on the server; try again").to_owned(),
        // Translators: Why something failed, shown after a message such as "Saving failed: ", so it starts in lower case
        // and has no full stop: a file on this computer could not be read or written. {reason} is the system's own
        // explanation, in English, as "No space left on device".
        ApiError::LocalFile(reason) => tr("a file on this computer could not be used ({reason})").replace("{reason}", reason),
        ApiError::Protocol(detail) => match error.refusal() {
            Some((_, reason)) if !reason.trim().is_empty() => {
                // Translators: Why a change in Immich failed, shown after a message such as "Cropping failed: " or on
                // its own, with no full stop. {reason} is the server's own reason, in English, as "Crop action must
                // be the first edit action".
                tr("Immich says: {reason}").replace("{reason}", reason.trim().trim_end_matches('.'))
            }
            // Translators: Why a change in Immich failed, shown after a message such as "Cropping failed: " or on its
            // own, with no full stop: the server refused the request without a reason. {status} is the HTTP status
            // code, as 409.
            Some((status, _)) => tr("Immich turned it down (HTTP {status})").replace("{status}", &status.to_string()),
            // Translators: Why a change in Immich failed, shown after a message such as "Cropping failed: " or on its
            // own, with no full stop: the server's answer made no sense to Verso. {detail} is a technical detail in
            // English, as "invalid JSON at line 1".
            None => tr("Immich's answer could not be read ({detail})").replace("{detail}", detail),
        },
        ApiError::Offline(_) | ApiError::UntrustedCertificate(_) | ApiError::CertificateChanged(_) => said(error).text,
    }
}

/// Why signing in did not go on, as the sign-in page says it in a toast.
pub fn signing_in(error: &SignInError) -> Failure {
    match error {
        // Translators: A toast on the sign-in page when the server's certificate (what proves it is the server) is not
        // one this computer trusts, or not the one trusted for it before; Verso asks about it in a question of its own.
        SignInError::Certificate(_) => Failure::of(FailureKind::Certificate, tr("The server's certificate is not trusted")),
        SignInError::Address(error) => {
            // Translators: A message on the sign-in page, or as the window starts, when the server address cannot be
            // used at all. {error} is why, in English from the network library, as "invalid URL".
            Failure::from(tr("That address cannot be used: {error}").replace("{error}", &detail(error)))
        }
        SignInError::Unreachable(ApiError::Offline(reason)) => {
            // Translators: A toast on the sign-in page when no server answered at the address typed. {reason} is the
            // system's own explanation, in English, as "dns error: failed to lookup address information".
            Failure::of(FailureKind::Unreachable, tr("The server could not be reached: {reason}").replace("{reason}", reason))
        }
        // Translators: A toast on the sign-in page when something answered at the address typed, but not as an Immich
        // server does.
        SignInError::Unreachable(ApiError::NotFound | ApiError::Protocol(_)) => Failure::from(tr("No Immich server answers at this address")),
        // Translators: A toast on the sign-in page when the server at the address typed could not be checked. {error}
        // is why, as "the Immich server is busy; try again in a moment".
        SignInError::Unreachable(error) => said(error).within(tr("The server could not be checked: {error}")),
        SignInError::TooOld { version } => {
            // Translators: A toast on the sign-in page when the server runs an Immich too old for Verso. {version} is
            // the server's version, as v1.140.0; {minimum} is the oldest Verso works with, as v3.2.0; {app} is Verso's
            // name.
            let text = tr("This server runs Immich {version}; {app} needs {minimum} or later");
            Failure::from(
                text.replace("{version}", version)
                    .replace("{app}", verso_core::product::current().name)
                    .replace("{minimum}", &immich_api::version::MINIMUM_SUPPORTED.to_string()),
            )
        }
        // Translators: A toast on the sign-in page when the server did not start signing in through its own sign-in
        // page (single sign-on) in the web browser. {error} is why, as "Immich says: OAuth is not enabled".
        SignInError::BrowserNotStarted(error) => said(error).within(tr("The server could not start single sign-on: {error}")),
        // Translators: A toast when the web browser comes back with a sign-in that is not the one Verso is waiting for
        // (one started before the latest).
        SignInError::OtherAttempt => Failure::from(tr("This sign-in belongs to an earlier attempt. Finish the latest one, or sign in again.")),
        SignInError::ProviderRefused(refusal) if refusal.error == verso_core::sign_in::PASSKEY_CANCELLED => {
            // Translators: A toast when signing in with a passkey was cancelled in the web browser, on the Immich
            // server's own page.
            Failure::from(tr("Signing in with a passkey was cancelled"))
        }
        SignInError::ProviderRefused(refusal) if refusal.error == verso_core::sign_in::PASSKEY_FAILED => Failure::from(
            // Translators: A toast when signing in with a passkey failed in the web browser, on the Immich server's own
            // page. {reason} is what the page said, in English, as "NotAllowedError: The operation either timed out".
            tr("Signing in with a passkey failed: {reason}").replace("{reason}", refusal.description.as_deref().unwrap_or_default()),
        ),
        SignInError::ProviderRefused(refusal) => Failure::from(match &refusal.description {
            // Translators: A toast when the sign-in page in the web browser (the server's identity provider) turned the
            // sign-in down, or it was cancelled there. {description} is the provider's own explanation and {code} its
            // code, as access_denied, both as it gave them.
            Some(description) => tr("The sign-in was refused: {description} ({code})").replace("{description}", description).replace("{code}", &refusal.error),
            // Translators: A toast when the sign-in page in the web browser (the server's identity provider) turned the
            // sign-in down, or it was cancelled there, without saying why. {code} is the provider's code, as
            // access_denied.
            None => tr("The sign-in was refused ({code})").replace("{code}", &refusal.error),
        }),
        // Translators: A toast on the sign-in page when the server turned the email and password down.
        SignInError::WrongPassword => Failure::from(tr("Wrong email or password")),
        // Translators: A toast on the sign-in page when the server takes no passwords at all (its password sign-in is
        // switched off), only its own sign-in page (single sign-on) or an API key.
        SignInError::NoPasswords => Failure::from(tr("This server does not allow signing in with a password")),
        // Translators: A toast on the sign-in page when the server turned the API key down.
        SignInError::KeyRefused => Failure::from(tr("The server did not accept this API key")),
        // Translators: A toast on the sign-in page when signing in failed for another reason. {error} is why, as "the
        // Immich server is busy; try again in a moment".
        SignInError::Failed(error) => said(error).within(tr("Signing in failed: {error}")),
    }
}

/// An error's own detail, where it has one in the system's or the server's words; else Verso's words for its kind.
fn detail(error: &ApiError) -> String {
    match error {
        ApiError::Offline(detail) | ApiError::Protocol(detail) | ApiError::LocalFile(detail) => detail.clone(),
        other => said(other).text,
    }
}

/// Why a setting could not be read or changed.
pub fn setting(error: &SettingError) -> String {
    match error {
        // Translators: A message when Verso was asked to change a setting it does not have. {key} is the setting's name
        // in Verso's settings file, as mount.path, and stays as it is.
        SettingError::UnknownKey(key) => tr("Verso has no setting {key}").replace("{key}", key),
        SettingError::InvalidValue { key, given, .. } => {
            // Translators: A message when a setting was given a value it cannot take. {key} is the setting's name in
            // Verso's settings file, as mount.path, and {value} the value given; both stay as they are.
            tr("The setting {key} cannot be “{value}”").replace("{key}", key).replace("{value}", given)
        }
        SettingError::Unparsable(detail) => {
            // Translators: A message when Verso's settings file (config.toml) is not written as Verso writes it, so it
            // cannot be read. {detail} is where and why, in English from the file's reader.
            tr("Verso's settings file cannot be read: {detail}").replace("{detail}", detail)
        }
    }
}

/// Why Verso's settings file could not be read.
pub fn settings_not_read(error: &std::io::Error) -> String {
    // Translators: A message when Verso's settings file could not be read. {error} is the system's own explanation, in
    // English, as "Permission denied (os error 13)".
    tr("Verso's settings could not be read: {error}").replace("{error}", &error.to_string())
}

/// Why Verso's settings file could not be written.
pub fn settings_not_saved(error: &std::io::Error) -> String {
    // Translators: A message when a change to Verso's settings could not be saved. {error} is the system's own
    // explanation, in English, as "No space left on device (os error 28)".
    tr("Verso's settings could not be saved: {error}").replace("{error}", &error.to_string())
}

/// Why the desktop's keyring (its store of passwords) did not keep or give the sign-in.
pub fn keyring(error: &KeyringError) -> String {
    match error {
        // Translators: A message when the desktop's keyring (its store of passwords) cannot be reached. {reason} is
        // why, in English from the system.
        KeyringError::Unavailable(reason) => tr("No keyring is available ({reason})").replace("{reason}", reason),
        // Translators: A message when the desktop's keyring (its store of passwords) was not unlocked: its unlock prompt
        // was dismissed.
        KeyringError::Dismissed => tr("The keyring stayed locked").to_owned(),
        // Translators: A message when the desktop's keyring (its store of passwords) failed. {reason} is why, in
        // English from the system.
        KeyringError::Failed(reason) => tr("The keyring failed: {reason}").replace("{reason}", reason),
    }
}

/// Why a file that keeps a sign-in could not be used.
pub fn credential_file(error: &CredentialFileError) -> String {
    match error {
        // Translators: A message when the file Verso keeps its sign-in in is missing. {file} is its path, as
        // /home/ana/.config/verso/credential.
        CredentialFileError::Missing(file) => tr("No sign-in is kept in {file}").replace("{file}", file),
        CredentialFileError::TooOpen { path, .. } => {
            // Translators: A message when the file Verso keeps its sign-in in can be read by other people on this
            // computer, so Verso does not use it. {file} is its path; 0600 is the permission it must have, and stays
            // as it is.
            tr("{file} can be read by others; it must be readable by you alone (0600)").replace("{file}", path)
        }
        // Translators: A message when a file named as the one Verso keeps its sign-in in is not one Verso wrote. {file}
        // is its path.
        CredentialFileError::Malformed(file) => tr("{file} is not a sign-in kept by Verso").replace("{file}", file),
        CredentialFileError::Io { path, message } => {
            // Translators: A message when the file Verso keeps its sign-in in could not be read. {file} is its path;
            // {error} is the system's own explanation, in English.
            tr("{file} could not be read: {error}").replace("{file}", path).replace("{error}", message)
        }
    }
}

/// Why the sign-in could not be written to the file it is kept in.
pub fn credential_not_kept(file: &std::path::Path, error: &impl std::fmt::Display) -> String {
    // Translators: A message after signing in when the sign-in could not be written to the file Verso keeps it in.
    // {file} is its path, as /home/ana/.config/verso/credential; {error} is the system's own explanation, in English.
    tr("The sign-in could not be kept in {file}: {error}").replace("{file}", &file.display().to_string()).replace("{error}", &error.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_refusal_says_the_servers_own_reason() {
        let refused = ApiError::Protocol("HTTP 400: Crop action must be the first edit action".to_owned());
        assert_eq!(said(&refused).text(), "Immich says: Crop action must be the first edit action");
        let bare = ApiError::Protocol("HTTP 409: ".to_owned());
        assert_eq!(said(&bare).text(), "Immich turned it down (HTTP 409)");
    }

    #[test]
    fn an_answer_that_cannot_be_read_says_so() {
        let garbled = ApiError::Protocol("invalid JSON at line 1".to_owned());
        assert_eq!(said(&garbled).text(), "Immich's answer could not be read (invalid JSON at line 1)");
    }

    #[test]
    fn an_unreachable_server_keeps_its_kind_in_any_sentence() {
        let offline = said(&ApiError::Offline("connection refused".to_owned()));
        assert_eq!(offline.kind(), FailureKind::Unreachable);
        assert_eq!(offline.text(), "the Immich server cannot be reached (connection refused)");
        let within = offline.within("Adding to the album failed: {error}");
        assert_eq!(within.kind(), FailureKind::Unreachable);
        assert_eq!(within.text(), "Adding to the album failed: the Immich server cannot be reached (connection refused)");
        assert_eq!(said(&ApiError::NotFound).kind(), FailureKind::Other);
        assert_eq!(Failure::from("Enter an API key").kind(), FailureKind::Other);
    }

    #[test]
    fn a_missing_permission_is_named() {
        let forbidden = ApiError::Forbidden { missing_permission: Some("asset.update".to_owned()) };
        assert_eq!(said(&forbidden).text(), "this sign-in may not do that in Immich (it needs the permission asset.update)");
    }

    #[test]
    fn a_refused_sign_in_is_worded_by_its_kind() {
        assert_eq!(signing_in(&SignInError::WrongPassword).text(), "Wrong email or password");
        assert_eq!(signing_in(&SignInError::NoPasswords).text(), "This server does not allow signing in with a password");
        let refusal = verso_core::sign_in::ProviderRefusal { error: "access_denied".to_owned(), description: Some("User cancelled".to_owned()) };
        assert_eq!(signing_in(&SignInError::ProviderRefused(refusal)).text(), "The sign-in was refused: User cancelled (access_denied)");
        let busy = signing_in(&SignInError::Failed(ApiError::Transient { retry_after: None }));
        assert_eq!(busy.text(), "Signing in failed: the Immich server is busy; try again in a moment");
    }
}
