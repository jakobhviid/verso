//! What the service's notifications say when the library could not be read or a file was not uploaded: the core's
//! kinds (`SourceError`, `UploadError`) worded in the person's language. The core's own texts are English, for the log
//! and the command line; only the server's or the system's own words are quoted here, inside a sentence of Verso's.

use verso_core::source::SourceError;
use verso_core::uploads::UploadError;

use crate::i18n::tr;

/// Why the library could not be read or changed, as a sentence for a notification's body.
pub fn source(error: &SourceError) -> String {
    match error {
        // Translators: The body of a desktop notification when Immich could not be reached. {reason} is the system's
        // own explanation, in English, as "connection refused".
        SourceError::Offline(reason) => tr("The Immich server cannot be reached ({reason}).").replace("{reason}", reason),
        // Translators: The body of a desktop notification when the server's certificate (what proves it is the server)
        // is not one this computer trusts, or not the one trusted for it; Verso's window asks about it.
        SourceError::CertificateRefused(_) => tr("The server's certificate is not trusted. Open Verso to decide about it.").to_owned(),
        // Translators: The body of a desktop notification when Immich no longer accepts Verso's sign-in.
        SourceError::SignedOut => tr("Immich no longer accepts this sign-in. Sign in again in Verso.").to_owned(),
        SourceError::MissingPermission(Some(permission)) => {
            // Translators: The body of a desktop notification when the sign-in lacks a permission. {permission} is
            // Immich's name for it, as album.create, and stays as it is.
            tr("This sign-in may not do that in Immich (it needs the permission {permission}).").replace("{permission}", permission)
        }
        // Translators: The body of a desktop notification when the sign-in lacks a permission Immich did not name.
        SourceError::MissingPermission(None) => tr("This sign-in may not do that in Immich.").to_owned(),
        // Translators: The body of a desktop notification when something is gone from Immich, or this sign-in cannot
        // see it.
        SourceError::NotFound => tr("Immich no longer has it, or this sign-in cannot see it.").to_owned(),
        // Translators: The body of a desktop notification when the Immich server is busy.
        SourceError::Busy => tr("The Immich server is busy; it is tried again in a moment.").to_owned(),
        // Translators: The body of a desktop notification when something unexpected went wrong. {detail} is a technical
        // detail, in English, as Immich or the system gave it.
        SourceError::Protocol(detail) => tr("Something went wrong ({detail}).").replace("{detail}", detail),
        // Translators: The body of a desktop notification when a photo's file changed on the server while it was read.
        SourceError::Changed => tr("The photo changed on the server; it is read again.").to_owned(),
    }
}

/// Why a file was not uploaded, as the start of a notification's body (without a full stop, which the body adds).
pub fn upload(error: &UploadError) -> String {
    match error {
        UploadError::Source(error) => source(error).trim_end_matches('.').to_owned(),
        // Translators: Why a file copied into Verso Drive was not uploaded, at the start of a notification's body that
        // goes on ". The file is kept in …": Immich has the same file in its trash, and this sign-in may not take it
        // back out. asset.delete is Immich's name for the permission, and stays as it is.
        UploadError::TrashedDuplicate => tr("Immich has this file in its trash, and this sign-in may not restore it (asset.delete); restore it in Immich").to_owned(),
        // Translators: Why a file copied into Verso Drive was not uploaded, at the start of a notification's body that
        // goes on ". The file is kept in …". {reason} is the server's own word for why, in English, as
        // unsupported-format.
        UploadError::Rejected(reason) => tr("Immich refused the file ({reason})").replace("{reason}", reason),
        // Translators: Why a file copied into Verso Drive was not uploaded, at the start of a notification's body that
        // goes on ". The file is kept in …". {reason} is the system's own explanation, in English.
        UploadError::LocalFile(reason) => tr("The copy could not be read ({reason})").replace("{reason}", reason),
    }
}
