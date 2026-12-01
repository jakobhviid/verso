//! The portable core of Verso.
//!
//! Holds every piece of logic that a platform adapter needs: the identifier-based library model, naming and
//! clashes, membership from Immich, the metadata store and change journal, the content cache, upload logic, the
//! settings table, and how the gallery arranges what it shows (`overview`, `map`, `duplicates`, `shared_links`,
//! `people`, `places`, `albums`, the server's `folders`, a photo page's `grid_options`, the date scroller's `rail` and the `sidebar`, names in
//! the order the platform gives, `names`), how far an album or a link reaches (`sharing`), and what the apps keep for
//! each account (the `recent_searches`, the `smart_albums`, Verso's own `notifications`, the `tagged` photos the grids mark) (ARCHITECTURE.md, "Crates"). No FUSE, D-Bus, GTK or OS-specific code lives here; platform services
//! come in through traits.

pub mod albums;
pub mod content;
pub mod duplicates;
pub mod folder_uploads;
pub mod folders;
pub mod grid_options;
pub mod immich;
pub mod layout;
pub mod links;
pub mod map;
pub mod mcp;
pub mod model;
pub mod names;
pub mod naming;
pub mod notifications;
pub mod overview;
pub mod people;
pub mod places;
pub mod product;
pub mod rail;
pub mod recent_searches;
pub mod settings;
pub mod shared_links;
pub mod sharing;
pub mod sidebar;
pub mod sign_in;
pub mod smart_albums;
pub mod source;
pub mod store;
pub mod tagged;
pub mod tree;
pub mod uploads;
pub mod welcome;
