//! HEIC, HEIF and AVIF photos made JPEG files on this computer, for a drag out with Shift held and Download as JPEG…
//! (`verso_desktop::jpeg` keeps their Exif). The picture is decoded by the system's own loader, GTK's (glycin's, on
//! GNOME 49 and later), whose HEVC decoder some distributions leave out: Fedora has it from RPM Fusion. A HEIC of
//! Verso's own, `probe/probe.heic`, tells at start whether this computer decodes HEIC, and whether its decoder turns
//! colours into sRGB: it is pure red in a colour profile with red and blue swapped, so blue comes back from a decoder
//! that applies profiles (glycin's) and red from one that ignores them, whose pixels keep the original's colours and so
//! need its profile in the JPEG.

use std::cell::{Cell, RefCell};
use std::path::Path;

use adw::prelude::*;
use gtk::{gdk, glib};
use verso_desktop::preferences::{current_value, setting};
use verso_linux::i18n::tr;

/// Verso's probe: 16 by 16 pixels of red in a profile with red and blue swapped (`probe/make-probe.py`).
const PROBE: &[u8] = include_bytes!("../probe/probe.heic");
/// Whether photos dragged out with Shift held become JPEG files (Preferences, General), where this computer decodes
/// HEIC.
pub const SHIFT_DRAG_KEY: &str = "drag.shift_jpeg";

/// What this computer does with a HEIC photo.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Decoder {
    /// Not asked yet, or still answering.
    Unknown,
    /// It cannot decode one: no HEVC decoder for GTK's loader.
    Missing,
    /// It decodes one, into sRGB (`converts`) or in the photo's own colours.
    Present { converts: bool },
}

/// Who waits for the answer.
type Waiting = Vec<Box<dyn FnOnce(Decoder)>>;

thread_local! {
    static DECODER: Cell<Decoder> = const { Cell::new(Decoder::Unknown) };
    static WAITING: RefCell<Waiting> = RefCell::default();
}

/// Ask once, off the main loop, whether this computer decodes HEIC; those waiting (`when_known`) hear the answer.
pub fn probe() {
    if DECODER.with(Cell::get) != Decoder::Unknown || WAITING.with(|waiting| !waiting.borrow().is_empty()) {
        return;
    }
    // Something to wait on, so a second call does not ask again.
    WAITING.with(|waiting| waiting.borrow_mut().push(Box::new(|_| {})));
    crate::tasks::run(
        async { tokio::task::spawn_blocking(decode_probe).await.unwrap_or(Decoder::Missing) },
        |decoder| {
            DECODER.with(|known| known.set(decoder));
            for waiting in WAITING.with(|waiting| std::mem::take(&mut *waiting.borrow_mut())) {
                waiting(decoder);
            }
        },
    );
}

fn decode_probe() -> Decoder {
    let Ok(texture) = gdk::Texture::from_bytes(&glib::Bytes::from_static(PROBE)) else { return Decoder::Missing };
    let (pixels, _) = rgb_of(&texture);
    match pixels.get(..3) {
        Some([red, _, blue]) => Decoder::Present { converts: blue > red },
        _ => Decoder::Missing,
    }
}

/// What is known so far.
pub fn decoder() -> Decoder {
    DECODER.with(Cell::get)
}

/// Run `then` with the answer, at once when known.
pub fn when_known(then: impl FnOnce(Decoder) + 'static) {
    match decoder() {
        Decoder::Unknown => {
            WAITING.with(|waiting| waiting.borrow_mut().push(Box::new(then)));
            probe();
        }
        known => then(known),
    }
}

/// Whether Shift held as photos are dragged out makes them JPEG files: on unless turned off, where HEIC decodes.
pub fn shift_drag() -> bool {
    matches!(decoder(), Decoder::Present { .. }) && current_value(setting(SHIFT_DRAG_KEY)) != "false"
}

/// Shift-Drag as JPEG on Verso's General page of Preferences. Where this computer cannot decode HEIC, its switch shows
/// off and cannot be turned, the setting kept as it is, and the line under it says what to install, with a button that
/// copies the command.
pub fn preferences_row(title: &str, subtitle: String, on: bool, context: crate::drive_preferences::Context) -> adw::SwitchRow {
    let row = adw::SwitchRow::builder().title(title).subtitle(&subtitle).active(on).build();
    let held = std::rc::Rc::new(Cell::new(false));
    let holding = held.clone();
    row.connect_active_notify(move |row| {
        if !holding.get() {
            context.outcome(verso_desktop::preferences::change(SHIFT_DRAG_KEY, if row.is_active() { "true" } else { "false" }));
        }
    });
    let weak = row.downgrade();
    when_known(move |decoder| {
        let Some(row) = weak.upgrade() else { return };
        if decoder != Decoder::Missing {
            return;
        }
        held.set(true);
        row.set_active(false);
        row.set_activatable(false);
        if let Some(switch) = row.activatable_widget() {
            switch.set_sensitive(false);
        }
        let command = install_command();
        let why = match command {
            // Translators: Under Shift-Drag as JPEG in Preferences, on a computer that cannot read HEIC photos, before
            // the command that adds what is missing. "Restart Verso" means quit it and open it again.
            Some((_, false)) => tr("This computer cannot read HEIC photos yet. To add it, run this in a terminal, then restart Verso:"),
            // Translators: Under Shift-Drag as JPEG in Preferences, on an image-based system (Silverblue, Bazzite) that
            // cannot read HEIC photos, before the command that adds what is missing.
            Some((_, true)) => tr("This computer cannot read HEIC photos yet. To add it, run this in a terminal, then restart the computer:"),
            // Translators: Under Shift-Drag as JPEG in Preferences, on a computer that cannot read HEIC photos where
            // Verso knows no command for it. libheif and libde265 are names of software packages.
            None => tr("This computer cannot read HEIC photos yet. Your system's packages add it: libheif with its HEVC decoder, libde265."),
        };
        let line = match command {
            Some((command, _)) => format!("{}\n<tt>{}</tt>", glib::markup_escape_text(why), glib::markup_escape_text(command)),
            None => glib::markup_escape_text(why).to_string(),
        };
        row.set_subtitle(&line);
        row.set_subtitle_selectable(true);
        if let Some((command, _)) = command {
            // Translators: The tooltip of a button under Shift-Drag as JPEG in Preferences that copies to the clipboard
            // the command which adds HEIC support.
            let copy = gtk::Button::builder().icon_name("edit-copy-symbolic").valign(gtk::Align::Center).tooltip_text(tr("Copy the Command")).css_classes(["flat"]).build();
            copy.connect_clicked(move |button| button.clipboard().set_text(command));
            row.add_suffix(&copy);
        }
    });
    row
}

/// Whether the JPEG should carry the original's colour profile: where the decoder leaves the photo's own colours.
pub fn keeps_profile() -> bool {
    decoder() == Decoder::Present { converts: false }
}

/// Make the HEIC, HEIF or AVIF file `original` a JPEG file at `target`, with its Exif (upright) and, when
/// `with_profile`, its colour profile. Blocking: run it off the main loop.
pub fn convert(original: &Path, target: &Path, with_profile: bool) -> Result<(), String> {
    let bytes = std::fs::read(original).map_err(|error| error.to_string())?;
    let texture = gdk::Texture::from_bytes(&glib::Bytes::from_owned(bytes.clone())).map_err(|error| error.to_string())?;
    let (pixels, (width, height)) = rgb_of(&texture);
    let metadata = verso_desktop::jpeg::heif_metadata(&bytes);
    let jpeg = verso_desktop::jpeg::encode(&pixels, width, height, &metadata, with_profile)?;
    std::fs::write(target, jpeg).map_err(|error| error.to_string())
}

/// A texture's pixels as RGB, three bytes a pixel, row after row, and its size.
fn rgb_of(texture: &gdk::Texture) -> (Vec<u8>, (u32, u32)) {
    let (width, height) = (texture.width().max(0) as usize, texture.height().max(0) as usize);
    let mut downloader = gdk::TextureDownloader::new(texture);
    downloader.set_format(gdk::MemoryFormat::R8g8b8);
    let (bytes, stride) = downloader.download_bytes();
    let row = width * 3;
    let mut pixels = Vec::with_capacity(row * height);
    for line in 0..height {
        if let Some(part) = bytes.get(line * stride..line * stride + row) {
            pixels.extend_from_slice(part);
        }
    }
    (pixels, (width as u32, height as u32))
}

/// How to add HEIC to this system, where Verso knows: a command, and whether the computer then restarts (an
/// image-based system, which layers packages with rpm-ostree) or Verso alone. By the distribution, as the decoder is
/// the system's whichever way Verso came (rpm, deb, Homebrew or the tarball); none in the Flatpak, whose runtime has
/// its own.
pub fn install_command() -> Option<(&'static str, bool)> {
    if verso_core::product::current().sandboxed {
        return None;
    }
    let release = std::fs::read_to_string("/etc/os-release").unwrap_or_default();
    let field = |name: &str| {
        release
            .lines()
            .find_map(|line| line.strip_prefix(name)?.strip_prefix('='))
            .map(|value| value.trim_matches('"').to_ascii_lowercase())
            .unwrap_or_default()
    };
    let (id, like) = (field("ID"), field("ID_LIKE"));
    let family = |name: &str| id == name || like.split_whitespace().any(|kind| kind == name);
    if family("fedora") && Path::new("/run/ostree-booted").exists() {
        // RPM Fusion's repository is there already on Bazzite; elsewhere its release package is layered first.
        Some(("sudo rpm-ostree install libheif-freeworld", true))
    } else if family("fedora") {
        Some(("sudo dnf install https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm && sudo dnf install libheif-freeworld", false))
    } else if family("debian") || family("ubuntu") {
        Some(("sudo apt install libheif-plugin-libde265", false))
    } else {
        None
    }
}
