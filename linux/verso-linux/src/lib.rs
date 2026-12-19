//! Verso on Linux: what the service and the window share there.
//!
//! Presents the core through FUSE (the inode table, kernel invalidation, staging and upload on close), and provides
//! the freedesktop services: thumbnail seeding, the Secret Service, notifications, translations and the daemon's D-Bus
//! interface (ARCHITECTURE.md, "Crates").

pub mod app_icon;
pub mod autostart;
pub mod caller;
pub mod clipboard;
pub mod crosslink_apps;
pub mod credentials;
pub mod daemon;
pub mod dbus;
pub mod displays;
pub mod drive;
pub mod doctor;
pub mod errors;
pub mod feed;
pub mod folders;
pub mod keyring;
pub mod fuse;
pub mod gnome;
pub mod i18n;
pub mod installed;
pub mod mounts;
pub mod notify;
pub mod participants;
pub mod paths;
pub mod programs;
pub mod seeding;
pub mod service;
pub mod staging;
pub mod thumbnails;
pub mod tray;
pub mod updates;
