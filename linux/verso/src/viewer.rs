//! The viewer: one photo or video at a time on the window's colour, in place of the page it opened from, its photo
//! zooming out of its grid square and back (`motion`). The thumbnail shows at once and
//! the 1440 pixel preview replaces it; videos play the server's playback file. Zoom with Ctrl+scroll, a pinch, the
//! keys or a double click, and drag to pan. The info pane beside it shows the photo's details and edits its
//! description and rating.

use std::cell::{Cell, RefCell};
use std::path::PathBuf;
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gdk, gio, glib};
use immich_api::asset_info::AssetDetails;
use verso_desktop::actions;
use verso_desktop::images::Kind as ImageKind;
use verso_desktop::library::Tile;
use verso_desktop::{presentation, settings, text};
use verso_linux::i18n::{tr, tr_in};

use crate::grid::Grid;
use verso_desktop::photo_menu::Offers;
use crate::pages::Kind;
use crate::window::Window;

const MAX_ZOOM: f64 = 8.0;

/// Where the photo flies from as the viewer opens: its square's picture and place in the window's content, and a still
/// of the page it leaves, to fade (`motion`).
pub struct Opening {
    pub thumbnail: gdk::Paintable,
    pub from: gtk::graphene::Rect,
    pub backdrop: Option<gdk::Paintable>,
}

/// What the viewer lets go of as it starts hiding, for the window to fly back into its square if the grid shows next:
/// the photo and where it was (none when zoomed in, or a video), and a still of the viewer without it.
pub struct Closing {
    pub id: String,
    pub lifted: Option<(gdk::Paintable, gtk::graphene::Rect)>,
    pub backdrop: Option<gdk::Paintable>,
}

thread_local! {
    /// The viewer pages made, each with its state, for what Verso's MCP server says of them (`photo_shown`).
    static SHOWN: RefCell<Vec<(glib::WeakRef<adw::NavigationPage>, std::rc::Weak<State>)>> = RefCell::default();
}

/// The photo the viewer page `page` shows, and where it shows in `within`'s points, for Verso's MCP server (`mcp`).
pub(crate) fn photo_shown(page: &adw::NavigationPage, within: &impl IsA<gtk::Widget>) -> Option<(String, Option<gtk::graphene::Rect>)> {
    let state = SHOWN.with(|shown| shown.borrow().iter().find(|(shown, _)| shown.upgrade().as_ref() == Some(page)).and_then(|(_, state)| state.upgrade()))?;
    let tile = state.tile()?;
    let place = state.scrolled.compute_bounds(within).map(|area| {
        let ratio = state.picture.paintable().as_ref().and_then(crate::motion::ratio_of).unwrap_or(tile.ratio);
        crate::motion::contain(ratio, &area)
    });
    Some((tile.id, place))
}

pub(crate) struct State {
    pub(crate) window: glib::WeakRef<Window>,
    pub(crate) grid: Option<Grid>,
    pub(crate) kind: Kind,
    pub(crate) tiles: RefCell<Vec<Tile>>,
    pub(crate) index: Cell<usize>,
    /// The texture shown, for its pixel size when zooming.
    pub(crate) texture: RefCell<Option<gdk::Texture>>,
    /// 0 fits the photo to the stage; otherwise screen pixels per photo pixel.
    pub(crate) zoom: Cell<f64>,
    pub(crate) zoom_at_gesture_start: Cell<f64>,
    pub(crate) picture: gtk::Picture,
    pub(crate) scrolled: gtk::ScrolledWindow,
    pub(crate) video: gtk::Video,
    pub(crate) stack: gtk::Stack,
    pub(crate) spinner: adw::Spinner,
    pub(crate) title: adw::WindowTitle,
    pub(crate) favorite: gtk::ToggleButton,
    /// The page scrolls from the photo down to its details, as the Mac gallery's inspector shows them.
    pub(crate) page_scroller: gtk::ScrolledWindow,
    pub(crate) details_box: gtk::Box,
    pub(crate) details_clamp: adw::Clamp,
    pub(crate) details: RefCell<Option<AssetDetails>>,
    pub(crate) previous: gtk::Button,
    pub(crate) next: gtk::Button,
    pub(crate) live: gtk::Button,
    /// The stack the photo heads, when it heads one: opens its photos.
    pub(crate) stack_button: gtk::Button,
    /// A hint that the photo's details are a scroll down: shown while the page is at the photo, a click scrolls there.
    details_hint: gtk::Button,
    /// Bumps with every photo shown, so late answers for an earlier one are dropped.
    pub(crate) shown: Cell<u64>,
    pub(crate) updating_favorite: Cell<bool>,
    /// A rotation is on its way: another waits for it, so two quick turns are never one.
    pub(crate) rotating: Cell<bool>,
    pub(crate) stage: gtk::Overlay,
    pub(crate) toolbar: adw::ToolbarView,
    /// Face Names: the photo's faces, drawn over it while the button is on.
    pub(crate) faces_layer: crate::faces::FaceLayer,
    pub(crate) faces: RefCell<Vec<immich_api::Face>>,
    pub(crate) faces_button: gtk::ToggleButton,
    /// Rotate View Temporarily: quarter turns clockwise, for this photo and only on screen.
    pub(crate) view_turns: Cell<i32>,
    /// Full Screen or the slideshow, while on.
    pub(crate) presentation: RefCell<Option<Rc<crate::slideshow::Presentation>>>,
    /// Where one photo slides out and the next in, over the stage (`motion`).
    pub(crate) slide: crate::motion::SlideLayer,
    /// A touchpad's sideways swipe, while the fingers are down.
    swipe: RefCell<Option<Swipe>>,
    /// The More menu's button, given a menu for each photo shown (`refresh_offers`).
    more: gtk::MenuButton,
    /// The viewer's actions, enabled by what applies to the photo shown.
    actions: RefCell<Option<gio::SimpleActionGroup>>,
}

/// A sideways swipe on the stage: how far the photo has moved with the fingers, how fast they left it, the photo and
/// its place as the swipe began, and the photos either side as far as they are read (previous, next).
struct Swipe {
    offset: f64,
    velocity: f64,
    outgoing: (gdk::Paintable, gtk::graphene::Rect),
    neighbours: [Option<gdk::Paintable>; 2],
}

pub fn viewer_page(window: &Window, tiles: Vec<Tile>, index: usize, kind: Kind, grid: Option<Grid>, opening: Option<Opening>) -> adw::NavigationPage {
    let picture = gtk::Picture::builder().content_fit(gtk::ContentFit::Contain).can_shrink(true).hexpand(true).vexpand(true).build();
    let scrolled = gtk::ScrolledWindow::builder().child(&picture).hscrollbar_policy(gtk::PolicyType::Never).vscrollbar_policy(gtk::PolicyType::Never).focusable(true).build();
    let video = gtk::Video::builder().autoplay(true).hexpand(true).vexpand(true).build();
    let spinner = adw::Spinner::builder().halign(gtk::Align::Center).valign(gtk::Align::Center).width_request(48).height_request(48).visible(false).build();
    let stack = gtk::Stack::builder().transition_type(gtk::StackTransitionType::None).build();
    stack.add_named(&scrolled, Some("photo"));
    stack.add_named(&video, Some("video"));

    // Translators: The tooltip of the arrow button that goes back to the previous photo, in the photo viewer, a
    // slideshow and Memories.
    let previous = gtk::Button::builder().icon_name("go-previous-symbolic").tooltip_text(tr("Previous")).halign(gtk::Align::Start).valign(gtk::Align::Center).css_classes(["circular", "osd", "gallery-osd-button"]).build();
    // Translators: The tooltip of the arrow button that goes on to the next photo, in the photo viewer, a slideshow
    // and Memories.
    let next = gtk::Button::builder().icon_name("go-next-symbolic").tooltip_text(tr("Next")).halign(gtk::Align::End).valign(gtk::Align::Center).css_classes(["circular", "osd", "gallery-osd-button"]).build();
    let live = gtk::Button::builder()
        // Translators: The label of a small button over a Live Photo (a photo with a short video) in the photo viewer;
        // a click plays its video. Keep it short, as Apple's "Live" is.
        .child(&adw::ButtonContent::builder().icon_name("verso-live-symbolic").label(tr("Live")).build())
        // Translators: The tooltip of the Live button over a Live Photo in the photo viewer.
        .tooltip_text(tr("Play the Live Photo"))
        .halign(gtk::Align::Start)
        .valign(gtk::Align::Start)
        .css_classes(["osd", "pill", "gallery-osd-button"])
        .visible(false)
        .build();
    // Translators: The tooltip of the button over a stacked photo in the photo viewer, which opens a page of the
    // photos stacked with it (a burst, or a RAW and its JPEG).
    let stack_button = gtk::Button::builder().tooltip_text(tr("Show the Stack's Photos")).halign(gtk::Align::End).valign(gtk::Align::Start).css_classes(["osd", "pill", "gallery-osd-button"]).visible(false).build();
    let stage = gtk::Overlay::builder().child(&stack).css_classes(["gallery-stage"]).build();
    let slide = crate::motion::SlideLayer::default();
    stage.add_overlay(&slide);
    let faces_layer = crate::faces::FaceLayer::new();
    stage.add_overlay(&faces_layer);
    stage.add_overlay(&spinner);
    stage.add_overlay(&previous);
    stage.add_overlay(&next);
    stage.add_overlay(&live);
    stage.add_overlay(&stack_button);
    let details_hint = gtk::Button::builder()
        .icon_name("pan-down-symbolic")
        // Translators: The tooltip of the arrow at the foot of a photo in the photo viewer, which scrolls down to its
        // details (date, place, camera, people).
        .tooltip_text(tr("Details"))
        .halign(gtk::Align::Center)
        .valign(gtk::Align::End)
        .css_classes(["circular", "osd", "gallery-osd-button", "verso-details-hint"])
        .build();
    stage.add_overlay(&details_hint);

    // The photo fills the view; its details are below it, a scroll away.
    let details_box = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(24).margin_top(24).margin_bottom(36).margin_start(12).margin_end(12).build();
    let details_clamp = adw::Clamp::builder().maximum_size(720).child(&details_box).build();
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
    column.append(&stage);
    column.append(&details_clamp);
    let page_scroller = gtk::ScrolledWindow::builder().child(&column).hscrollbar_policy(gtk::PolicyType::Never).vexpand(true).build();
    let weak_stage = stage.downgrade();
    page_scroller.vadjustment().connect_page_size_notify(move |adjustment| {
        if let Some(stage) = weak_stage.upgrade() {
            stage.set_size_request(-1, adjustment.page_size() as i32);
        }
    });

    let title = adw::WindowTitle::new("", "");
    let header = adw::HeaderBar::builder().title_widget(&title).build();
    let favorite = gtk::ToggleButton::builder().icon_name("verso-heart-outline-symbolic").tooltip_text(tr("Favorite")).build();
    let info_button = gtk::Button::builder().icon_name("help-about-symbolic").tooltip_text(tr("Info")).build();
    let delete = gtk::Button::builder().icon_name(if kind == Kind::Trash { "edit-undo-symbolic" } else { "user-trash-symbolic" }).build();
    delete.set_tooltip_text(Some(if kind == Kind::Trash { tr("Restore") } else { tr("Move to Trash") }));
    delete.set_action_name(Some(if kind == Kind::Trash { "viewer.restore" } else { "viewer.trash" }));
    // Translators: The tooltip of a toggle button in the photo viewer's header bar that shows or hides the names of
    // the people over their faces in the photo.
    let faces_button = gtk::ToggleButton::builder().icon_name("avatar-default-symbolic").tooltip_text(tr("Face Names")).active(settings::shared().get("viewer.showFaces").as_deref() == Some("true")).build();
    // The More menu, made again for each photo shown by what applies to it (`refresh_offers`, `more_menu`).
    let menu_button = gtk::MenuButton::builder().icon_name("view-more-symbolic").tooltip_text(tr("More")).build();
    header.pack_end(&menu_button);
    header.pack_end(&info_button);
    header.pack_end(&faces_button);
    header.pack_end(&delete);
    header.pack_end(&favorite);
    delete.set_visible(kind != Kind::Partner);
    favorite.set_visible(kind != Kind::Partner);

    let toolbar = adw::ToolbarView::builder().top_bar_style(adw::ToolbarStyle::Raised).build();
    toolbar.add_top_bar(&header);
    toolbar.set_content(Some(&page_scroller));
    // Translators: The photo viewer page's title, which screen readers and the window's history use (a video shows in it
    // too); the header bar shows the photo's date.
    let page = adw::NavigationPage::builder().title(tr("Photo")).child(&toolbar).tag("viewer").build();

    let state = Rc::new(State {
        window: window.downgrade(),
        grid,
        kind,
        tiles: RefCell::new(tiles),
        index: Cell::new(index),
        texture: RefCell::default(),
        zoom: Cell::new(0.0),
        zoom_at_gesture_start: Cell::new(1.0),
        picture,
        scrolled,
        video,
        stack,
        spinner,
        title,
        favorite,
        page_scroller,
        details_box,
        details_clamp,
        details: RefCell::default(),
        previous,
        next,
        live,
        stack_button,
        details_hint,
        shown: Cell::new(0),
        updating_favorite: Cell::new(false),
        rotating: Cell::new(false),
        stage,
        toolbar,
        faces_layer,
        faces: RefCell::default(),
        faces_button,
        view_turns: Cell::new(0),
        presentation: RefCell::default(),
        slide,
        swipe: RefCell::default(),
        more: menu_button.clone(),
        actions: RefCell::default(),
    });
    SHOWN.with(|shown| {
        let mut shown = shown.borrow_mut();
        shown.retain(|(page, state)| page.upgrade().is_some() && state.strong_count() > 0);
        shown.push((page.downgrade(), Rc::downgrade(&state)));
    });
    // The details' hint goes once the page scrolls to them, and comes back at the photo; a click scrolls there.
    let weak = Rc::downgrade(&state);
    state.page_scroller.vadjustment().connect_value_changed(move |_| {
        if let Some(state) = weak.upgrade() {
            state.refresh_details_hint();
        }
    });
    let weak = Rc::downgrade(&state);
    state.details_hint.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.toggle_details();
        }
    });
    // The boxes fall on the photo as it shows: fitted, or zoomed and scrolled.
    let weak = Rc::downgrade(&state);
    state.faces_layer.set_boxes(Box::new(move |layer| {
        let Some(state) = weak.upgrade() else { return Vec::new() };
        let showing_photo = state.stack.visible_child_name().as_deref() == Some("photo");
        if !state.faces_button.is_active() || state.view_turns.get() != 0 || !showing_photo || state.faces.borrow().is_empty() {
            return Vec::new();
        }
        let Some(bounds) = state.picture.compute_bounds(layer) else { return Vec::new() };
        let frame = (f64::from(bounds.x()), f64::from(bounds.y()), f64::from(bounds.width()), f64::from(bounds.height()));
        let shown = match state.texture.borrow().as_ref() {
            // Where the photo is drawn in the picture, fitted and zoomed alike: zoomed, it may sit centred in a larger one.
            Some(texture) => presentation::fitted(f64::from(texture.width()), f64::from(texture.height()), frame),
            _ => frame,
        };
        let faces = state.faces.borrow().clone();
        crate::faces::boxes_on(&faces, shown)
    }));
    for adjustment in [state.scrolled.hadjustment(), state.scrolled.vadjustment()] {
        let layer = state.faces_layer.downgrade();
        adjustment.connect_value_changed(move |_| {
            if let Some(layer) = layer.upgrade() {
                layer.queue_draw();
            }
        });
    }
    let weak = Rc::downgrade(&state);
    state.faces_button.connect_toggled(move |button| {
        settings::shared().set("viewer.showFaces", button.is_active().then_some("true"));
        if let Some(state) = weak.upgrade() {
            if button.is_active() {
                state.load_faces();
            }
            state.faces_layer.queue_draw();
        }
    });

    let weak = Rc::downgrade(&state);
    state.previous.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.step(-1);
        }
    });
    let weak = Rc::downgrade(&state);
    state.next.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.step(1);
        }
    });
    let weak = Rc::downgrade(&state);
    state.live.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.play_live();
        }
    });
    let weak = Rc::downgrade(&state);
    state.stack_button.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.open_stack();
        }
    });
    let weak = Rc::downgrade(&state);
    state.favorite.connect_toggled(move |button| {
        if let Some(state) = weak.upgrade() {
            if !state.updating_favorite.get() {
                state.set_favorite(button.is_active());
            }
        }
    });
    let weak = Rc::downgrade(&state);
    info_button.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.toggle_details();
        }
    });
    install_actions(&page, &state);
    install_gestures(&state);
    // An HDR photo in HDR while the window is on a screen in HDR, from when the viewer shows (`hdr`).
    let weak = Rc::downgrade(&state);
    crate::hdr::on_monitor_change(&state.picture, move || {
        if let Some(state) = weak.upgrade() {
            state.refresh_hdr();
        }
    });

    // Keys: arrows step, Escape goes back, + - 0 zoom, period favorites, Ctrl+I info, Delete trashes, Space plays a
    // video and otherwise goes back.
    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let weak = Rc::downgrade(&state);
    keys.connect_key_pressed(move |_, key, _, modifiers| {
        let Some(state) = weak.upgrade() else { return glib::Propagation::Proceed };
        let Some(window) = state.window.upgrade() else { return glib::Propagation::Proceed };
        if gtk::prelude::RootExt::focus(&window).is_some_and(|focus| focus.is::<gtk::Text>() || focus.ancestor(gtk::Editable::static_type()).is_some()) {
            return glib::Propagation::Proceed;
        }
        let control = modifiers.contains(gdk::ModifierType::CONTROL_MASK);
        match key {
            gdk::Key::Left | gdk::Key::Page_Up => crate::slideshow::step(&state, -1),
            gdk::Key::Right | gdk::Key::Page_Down => crate::slideshow::step(&state, 1),
            // Down to the photo's details and on through them, Up back through them to the photo, so a photo is read
            // from the keys alone; zoomed in, they pan, and Full Screen and the slideshow keep them.
            gdk::Key::Down if state.zoom.get() <= 0.0 && !crate::slideshow::is_on(&state) => state.scroll_page(1),
            gdk::Key::Up if state.zoom.get() <= 0.0 && !crate::slideshow::is_on(&state) => state.scroll_page(-1),
            gdk::Key::Escape => {
                if crate::slideshow::is_on(&state) {
                    crate::slideshow::stop(&state);
                } else if state.zoom.get() > 0.0 {
                    state.set_zoom(0.0);
                } else {
                    window.close_viewer();
                }
            }
            gdk::Key::plus | gdk::Key::equal | gdk::Key::KP_Add => state.zoom_by(1.5),
            gdk::Key::minus | gdk::Key::KP_Subtract => state.zoom_by(1.0 / 1.5),
            gdk::Key::_0 | gdk::Key::KP_0 => state.set_zoom(0.0),
            gdk::Key::period if state.favorite.is_sensitive() && state.favorite.is_visible() => state.favorite.set_active(!state.favorite.is_active()),
            // Archive or Unarchive, whichever the photo's menu offers, as the grid's Ctrl+L.
            gdk::Key::l | gdk::Key::L if control => {
                let offered = state.actions.borrow().as_ref().and_then(|actions| {
                    ["archive", "unarchive"].into_iter().find(|name| actions.lookup_action(name).is_some_and(|action| action.is_enabled()))
                });
                let Some(name) = offered else { return glib::Propagation::Proceed };
                let _ = WidgetExt::activate_action(&state.stack, &format!("viewer.{name}"), None);
            }
            gdk::Key::i if control && !crate::slideshow::is_on(&state) => state.toggle_details(),
            gdk::Key::c if control => state.copy_image(),
            gdk::Key::F5 => crate::slideshow::start(&state, true),
            gdk::Key::F11 if crate::slideshow::is_on(&state) => crate::slideshow::stop(&state),
            gdk::Key::F11 => crate::slideshow::start(&state, false),
            // In the trash, Delete does nothing here: Restore and Delete Forever are buttons and menu items, so one
            // key never does two different things in one place.
            gdk::Key::Delete | gdk::Key::KP_Delete if !matches!(state.kind, Kind::Trash | Kind::Partner) => {
                let _ = WidgetExt::activate_action(&state.stack, "viewer.trash", None);
            }
            gdk::Key::space => {
                if let Some(stream) = state.video.media_stream().filter(|_| state.stack.visible_child_name().as_deref() == Some("video")) {
                    stream.set_playing(!stream.is_playing());
                } else if crate::slideshow::is_slideshow(&state) {
                    crate::slideshow::toggle_pause(&state);
                } else if !crate::slideshow::is_on(&state) {
                    // Space opened the photo from the grid, as a quick look; Space again goes back to it.
                    window.close_viewer();
                } else {
                    return glib::Propagation::Proceed;
                }
            }
            _ => return glib::Propagation::Proceed,
        }
        glib::Propagation::Stop
    });
    page.add_controller(keys);
    // The stage takes the keys, so the arrows and Escape work at once.
    let weak = Rc::downgrade(&state);
    page.connect_shown(move |_| {
        if let Some(state) = weak.upgrade() {
            state.scrolled.grab_focus();
        }
    });
    let weak = Rc::downgrade(&state);
    page.connect_hiding(move |page| {
        if let Some(state) = weak.upgrade() {
            state.leaving(page);
        }
    });
    let weak = Rc::downgrade(&state);
    page.connect_hidden(move |_| {
        if let Some(state) = weak.upgrade() {
            crate::slideshow::stop(&state);
            if let Some(stream) = state.video.media_stream() {
                stream.set_playing(false);
            }
        }
    });
    // The page owns the viewer's state; everything else holds it weakly, so it goes when the page does.
    let owned = state.clone();
    page.connect_destroy(move |_| {
        let _ = &owned;
    });
    state.show();
    if let Some(opening) = opening {
        state.zoom_in(opening);
    }
    page
}

impl State {
    /// The zoom out of the grid square as the viewer opens: the photo on the stage stays hidden until it has landed.
    fn zoom_in(&self, opening: Opening) {
        let Some(window) = self.window.upgrade() else { return };
        let (layer, overlay) = window.flight_layer();
        let ratio = self.tile().map_or(1.0, |tile| tile.ratio);
        let (picture, scrolled, thumbnail) = (self.picture.downgrade(), self.scrolled.downgrade(), opening.thumbnail);
        let shown = picture.clone();
        // The sharper of the square's thumbnail and what the stage shows, which may at first be only the photo's
        // blurred placeholder (on GNOME 50), and later its preview.
        let photo = Box::new(move || match shown.upgrade().and_then(|picture| picture.paintable()) {
            Some(paintable) if paintable.intrinsic_width() > thumbnail.intrinsic_width() => Some(paintable),
            _ => Some(thumbnail.clone()),
        });
        let to = Box::new(move || {
            let scrolled = scrolled.upgrade().filter(|scrolled| scrolled.is_mapped() && scrolled.width() > 1)?;
            let area = scrolled.compute_bounds(&overlay)?;
            let ratio = picture.upgrade().and_then(|picture| picture.paintable()).and_then(|paintable| crate::motion::ratio_of(&paintable)).unwrap_or(ratio);
            Some(crate::motion::contain(ratio, &area))
        });
        self.stack.set_opacity(0.0);
        let stack = self.stack.downgrade();
        let done = Box::new(move || {
            if let Some(stack) = stack.upgrade() {
                stack.set_opacity(1.0);
            }
        });
        layer.fly(crate::motion::Flight { backdrop: opening.backdrop, photo, from: opening.from, to, done });
    }

    /// As the viewer starts hiding: let go of the photo, and a still of the viewer without it (`Closing`).
    fn leaving(&self, page: &adw::NavigationPage) {
        let (Some(window), Some(tile)) = (self.window.upgrade(), self.tile()) else { return };
        let (_, overlay) = window.flight_layer();
        let as_photo = self.stack.visible_child_name().is_some_and(|name| name == "photo") && self.zoom.get() <= 0.0;
        let lifted = as_photo
            .then(|| {
                let paintable = self.picture.paintable()?;
                let area = self.scrolled.compute_bounds(&overlay)?;
                let place = crate::motion::contain(crate::motion::ratio_of(&paintable).unwrap_or(tile.ratio), &area);
                Some((paintable, place))
            })
            .flatten();
        if lifted.is_some() {
            self.stack.set_opacity(0.0);
        }
        let backdrop = crate::motion::still(page);
        self.stack.set_opacity(1.0);
        window.viewer_leaving(Closing { id: tile.id, lifted, backdrop });
    }

    pub(crate) fn tile(&self) -> Option<Tile> {
        self.tiles.borrow().get(self.index.get()).cloned()
    }

    pub(crate) fn step(self: &Rc<Self>, by: i32) {
        let count = self.tiles.borrow().len() as i32;
        let index = self.index.get() as i32 + by;
        if (0..count).contains(&index) {
            // A slide still running lands first; the photo shown then slides out, the next in.
            self.slide.end();
            let outgoing = self.placed_photo();
            self.index.set(index as usize);
            self.show();
            if let Some(outgoing) = outgoing {
                self.slide_in(outgoing, by.signum() as f32);
            }
        }
    }

    /// The photo on the stage and its place over it, when it can slide: a photo, fitted, outside Full Screen and the
    /// slideshow (which fade).
    fn placed_photo(&self) -> Option<(gdk::Paintable, gtk::graphene::Rect)> {
        let as_photo = self.stack.visible_child_name().is_some_and(|name| name == "photo");
        if !as_photo || self.zoom.get() > 0.0 || self.view_turns.get() != 0 || self.presentation.borrow().is_some() || !self.stage.is_mapped() {
            return None;
        }
        let paintable = self.picture.paintable()?;
        // In the stage's own space, which the slide layer covers whole (it is hidden, and unplaced, between slides).
        let area = self.scrolled.compute_bounds(&self.stage)?;
        let place = crate::motion::contain(crate::motion::ratio_of(&paintable)?, &area);
        Some((paintable, place))
    }

    /// Hide the stage's photo while the slide layer shows `slide` at `progress`; it shows again when the slide ends.
    fn hold_slide(&self, slide: crate::motion::Slide, progress: f64) {
        self.stack.set_opacity(0.0);
        let stack = self.stack.downgrade();
        self.slide.hold(
            slide,
            progress,
            Box::new(move || {
                if let Some(stack) = stack.upgrade() {
                    stack.set_opacity(1.0);
                }
            }),
        );
    }

    /// Slide `outgoing` out and the photo now shown in, from the right going forward (`direction` 1).
    fn slide_in(&self, outgoing: (gdk::Paintable, gtk::graphene::Rect), direction: f32) {
        let (picture, scrolled, stage) = (self.picture.downgrade(), self.scrolled.downgrade(), self.stage.downgrade());
        let incoming = Box::new(move || {
            let paintable = picture.upgrade()?.paintable()?;
            let area = scrolled.upgrade()?.compute_bounds(&stage.upgrade()?)?;
            let place = crate::motion::contain(crate::motion::ratio_of(&paintable)?, &area);
            Some((paintable, place))
        });
        self.hold_slide(crate::motion::Slide { outgoing: Some(outgoing), incoming, direction }, 0.0);
        self.slide.run(1.0, crate::motion::SLIDE_MS);
    }

    /// A touchpad swipe starts: the photo and the ones either side, as far as they are read.
    fn swipe_begin(&self) {
        self.slide.end();
        let Some(outgoing) = self.placed_photo() else {
            self.swipe.replace(None);
            return;
        };
        let session = self.window.upgrade().and_then(|window| window.session());
        let tiles = self.tiles.borrow();
        let neighbour = |index: Option<usize>| -> Option<gdk::Paintable> {
            let tile = tiles.get(index?)?;
            let textures = &session.as_ref()?.textures;
            let hash = tile.thumbhash.as_deref();
            let texture = textures.cached(ImageKind::Preview, &tile.id, hash).or_else(|| textures.cached(ImageKind::Thumbnail, &tile.id, hash)).or_else(|| hash.and_then(|hash| textures.placeholder(hash)))?;
            Some(texture.upcast())
        };
        let index = self.index.get();
        let neighbours = [neighbour(index.checked_sub(1)), neighbour(Some(index + 1))];
        drop(tiles);
        self.swipe.replace(Some(Swipe { offset: 0.0, velocity: 0.0, outgoing, neighbours }));
    }

    /// The fingers moved by `dx`: the photo follows them, the next or previous coming in beside it; past the first or
    /// the last photo, it gives a little. Whether the swipe took the move.
    fn swipe_by(&self, dx: f64) -> bool {
        let mut swipe = self.swipe.borrow_mut();
        let Some(swipe) = swipe.as_mut() else { return false };
        if dx == 0.0 {
            return self.slide.is_sliding();
        }
        swipe.offset -= dx;
        let width = f64::from(self.stage.width().max(1));
        let direction: f32 = if swipe.offset < 0.0 { 1.0 } else { -1.0 };
        let neighbour = swipe.neighbours[usize::from(direction > 0.0)].clone();
        let reach = if neighbour.is_some() { 1.0 } else { 0.2 };
        let progress = (swipe.offset.abs() / width).min(1.0) * reach;
        let (scrolled, stage) = (self.scrolled.downgrade(), self.stage.downgrade());
        let incoming = Box::new(move || {
            let paintable = neighbour.clone()?;
            let area = scrolled.upgrade()?.compute_bounds(&stage.upgrade()?)?;
            let place = crate::motion::contain(crate::motion::ratio_of(&paintable)?, &area);
            Some((paintable, place))
        });
        self.hold_slide(crate::motion::Slide { outgoing: Some(swipe.outgoing.clone()), incoming, direction }, progress);
        true
    }

    /// The fingers left: on to the next or previous photo when the swipe went far or fast enough, else back.
    fn swipe_end(self: &Rc<Self>) {
        let Some(swipe) = self.swipe.take() else { return };
        if !self.slide.is_sliding() {
            return;
        }
        let width = f64::from(self.stage.width().max(1));
        let forward = swipe.offset < 0.0;
        let has_neighbour = swipe.neighbours[usize::from(forward)].is_some();
        // The photo moves against the scroll; flung its own way fast, it goes on even from a short swipe.
        let flung = -swipe.velocity * swipe.offset.signum() > 600.0;
        let progress = self.slide.progress();
        if has_neighbour && (swipe.offset.abs() > width * 0.25 || flung) {
            self.index.set(if forward { self.index.get() + 1 } else { self.index.get() - 1 });
            self.show();
            self.slide.run(1.0, ((1.0 - progress) * f64::from(crate::motion::SWIPE_MS)).max(150.0) as u32);
        } else {
            self.slide.run(0.0, (progress * f64::from(crate::motion::SWIPE_MS)).max(150.0) as u32);
        }
    }

    pub(crate) fn show(self: &Rc<Self>) {
        let Some(tile) = self.tile() else { return };
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        self.shown.set(self.shown.get() + 1);
        let shown = self.shown.get();
        self.details.replace(None);
        let count = self.tiles.borrow().len();
        self.title.set_title(&text::taken(tile.taken));
        // Translators: The photo viewer's subtitle, under the photo's date: where the photo is among those it can step
        // through. {index} is its place, {count} how many there are ("3 of 120").
        self.title.set_subtitle(&tr("{index} of {count}").replace("{index}", &(self.index.get() + 1).to_string()).replace("{count}", &count.to_string()));
        self.refresh_steps();
        self.live.set_visible(tile.is_live);
        self.view_turns.set(0);
        self.stack_button.set_visible(tile.stack.is_some());
        if let Some((_, count)) = &tile.stack {
            // Translators: The label of a button over a stacked photo in the photo viewer, which opens the stack's
            // photos. {count} is how many photos the stack holds, always 2 or more ("Stack of 3").
            self.stack_button.set_label(&tr("Stack of {count}").replace("{count}", &count.to_string()));
        }
        self.updating_favorite.set(true);
        self.favorite.set_active(tile.is_favorite);
        self.favorite.set_icon_name(if tile.is_favorite { "verso-heart-symbolic" } else { "verso-heart-outline-symbolic" });
        self.updating_favorite.set(false);
        self.refresh_offers();
        if let Some(stream) = self.video.media_stream() {
            stream.set_playing(false);
        }
        self.video.set_media_stream(gtk::MediaStream::NONE);
        self.set_zoom(0.0);
        self.stack.set_visible_child_name("photo");
        // The thumbnail (or its placeholder) at once, the preview when it comes.
        let quick = session.textures.cached(ImageKind::Thumbnail, &tile.id, tile.thumbhash.as_deref()).or_else(|| tile.thumbhash.as_deref().and_then(|hash| session.textures.placeholder(hash)));
        self.set_texture(quick);
        self.spinner.set_visible(true);
        if self.picture.is_mapped() {
            session.textures.set_hdr(crate::hdr::shows_hdr(&self.picture));
        }
        let weak = Rc::downgrade(self);
        session.textures.get(ImageKind::Preview, &tile.id, tile.thumbhash.as_deref(), move |texture| {
            let Some(state) = weak.upgrade() else { return };
            if state.shown.get() != shown {
                return;
            }
            if texture.is_some() {
                state.set_texture(texture);
            }
            if !video_waits(&state) && (!state.stack.visible_child_name().is_some_and(|name| name == "video") || texture_is_none(&state)) {
                state.spinner.set_visible(false);
            }
        });
        if tile.is_video {
            self.play_video(&tile.id, shown);
        }
        // Read the neighbours' previews ahead, so stepping is instant.
        for neighbour in [self.index.get() + 1, self.index.get().wrapping_sub(1)] {
            if let Some(next) = self.tiles.borrow().get(neighbour) {
                session.textures.get(ImageKind::Preview, &next.id, next.thumbhash.as_deref(), |_| {});
            }
        }
        // The details below, once the photo has shown a moment: stepping fast reads none on the way.
        let weak = Rc::downgrade(self);
        glib::timeout_add_local_once(std::time::Duration::from_millis(250), move || {
            if let Some(state) = weak.upgrade().filter(|state| state.shown.get() == shown) {
                state.load_details();
            }
        });
        self.faces.borrow_mut().clear();
        if self.faces_button.is_active() {
            self.load_faces();
        }
        self.faces_layer.queue_draw();
        crate::slideshow::shown(self);
    }

    /// The photo again, in HDR or not, when the window has moved onto a screen that draws the other.
    fn refresh_hdr(self: &Rc<Self>) {
        let (Some(tile), Some(session)) = (self.tile(), self.window.upgrade().and_then(|window| window.session())) else { return };
        let hdr = crate::hdr::shows_hdr(&self.picture);
        if session.textures.hdr() == hdr {
            return;
        }
        session.textures.set_hdr(hdr);
        if tile.is_video {
            return;
        }
        let shown = self.shown.get();
        let weak = Rc::downgrade(self);
        session.textures.get(ImageKind::Preview, &tile.id, tile.thumbhash.as_deref(), move |texture| {
            if let Some(state) = weak.upgrade().filter(|state| state.shown.get() == shown && texture.is_some()) {
                state.set_texture(texture);
            }
        });
    }

    /// Previous and Next beside the photo, where there is one (the presentation has its own).
    pub(crate) fn refresh_steps(&self) {
        let presenting = self.presentation.borrow().is_some();
        let count = self.tiles.borrow().len();
        self.previous.set_visible(!presenting && self.index.get() > 0);
        self.next.set_visible(!presenting && self.index.get() + 1 < count);
        self.refresh_details_hint();
    }

    /// The details' hint, while the page shows the photo and not Full Screen or the slideshow.
    fn refresh_details_hint(&self) {
        let at_photo = self.page_scroller.vadjustment().value() < 1.0;
        self.details_hint.set_visible(at_photo && self.presentation.borrow().is_none());
    }

    /// The photo's faces, for Face Names. Immich measures them on the unedited photo, so an edited one shows none.
    fn load_faces(self: &Rc<Self>) {
        let Some(tile) = self.tile().filter(|tile| !tile.is_video) else { return };
        let Some(session) = self.window.upgrade().and_then(|window| window.session()) else { return };
        let (client, id, shown, weak) = (session.connection.client.clone(), tile.id.clone(), self.shown.get(), Rc::downgrade(self));
        crate::tasks::run(
            async move {
                if client.asset_details(&id).await.map_err(|error| verso_desktop::errors::said(&error))?.is_edited {
                    return Ok(Vec::new());
                }
                client.faces(&id).await.map_err(|error| verso_desktop::errors::said(&error))
            },
            move |outcome| {
                let Some(state) = weak.upgrade().filter(|state| state.shown.get() == shown) else { return };
                match outcome {
                    Ok(faces) => {
                        state.faces.replace(faces);
                        state.faces_layer.queue_draw();
                    }
                    Err(message) => {
                        if let Some(window) = state.window.upgrade() {
                            window.toast(&message);
                        }
                    }
                }
            },
        );
    }

    /// Rotate View Temporarily: the picture turns on screen, until another photo shows.
    fn turn_view(&self, by: i32) {
        if self.tile().is_none_or(|tile| tile.is_video) {
            return;
        }
        self.view_turns.set((self.view_turns.get() + by).rem_euclid(4));
        let Some(texture) = self.texture.borrow().clone() else { return };
        let turned = turned(&texture, by);
        self.picture.set_paintable(Some(&turned));
        self.texture.replace(Some(turned));
        self.set_zoom(0.0);
        self.faces_layer.queue_draw();
    }

    /// Copy Image: the picture shown, as a picture.
    fn copy_image(&self) {
        let (Some(window), Some(tile)) = (self.window.upgrade(), self.tile()) else { return };
        if tile.is_video {
            return;
        }
        let Some(texture) = self.texture.borrow().clone() else { return };
        if !crate::textures::is_hdr(&texture) {
            window.clipboard().set_texture(&texture);
            // Translators: A toast after Copy Image in the photo viewer put the picture on the clipboard.
            window.toast(tr("Image copied"));
            return;
        }
        // The SDR photo, which any app pastes as it looks, rather than the HDR one shown.
        let Some(session) = window.session() else { return };
        let cache = session.textures.cache().clone();
        let turns = self.view_turns.get();
        let weak = self.window.clone();
        crate::tasks::run(async move { cache.picture(ImageKind::Preview, &tile.id, tile.thumbhash.as_deref(), None).await }, move |outcome| {
            let (Some(window), Ok(picture)) = (weak.upgrade(), outcome) else { return };
            let texture = crate::textures::texture(picture);
            let texture = if turns != 0 { turned(&texture, turns) } else { texture };
            window.clipboard().set_texture(&texture);
            window.toast(tr("Image copied"));
        });
    }

    /// Copy Original Image or Copy as File: the original, downloaded into the cache's clipboard folder (the last
    /// copied only), then copied as a picture or as the file itself.
    fn copy_original(&self, as_file: bool) {
        let (Some(window), Some(tile)) = (self.window.upgrade(), self.tile()) else { return };
        if !as_file && tile.is_video {
            return;
        }
        let Some(session) = window.session() else { return };
        let clipboard = session.connection.cache_directory().join("clipboard");
        let (client, id) = (session.connection.client.clone(), tile.id.clone());
        // Translators: A toast while the photo's original downloads, after Copy Original Image or Copy as File in the
        // photo viewer.
        window.toast(tr("Copying the original…"));
        crate::tasks::run(
            async move {
                if let Ok(mut entries) = tokio::fs::read_dir(&clipboard).await {
                    while let Ok(Some(entry)) = entries.next_entry().await {
                        if entry.file_name().to_string_lossy() != id {
                            let _ = tokio::fs::remove_dir_all(entry.path()).await;
                        }
                    }
                }
                let details = client.asset_details(&id).await.map_err(|error| verso_desktop::errors::said(&error))?;
                let name = std::path::Path::new(&details.original_file_name).file_name().map_or_else(|| id.clone(), |name| name.to_string_lossy().into_owned());
                let folder = clipboard.join(&id);
                tokio::fs::create_dir_all(&folder).await.map_err(|error| error.to_string())?;
                let path = folder.join(name);
                if !path.exists() {
                    let partial = verso_desktop::images::partial_path(&path);
                    if let Err(error) = client.download_original(&id, &partial).await {
                        let _ = tokio::fs::remove_file(&partial).await;
                        return Err(error.into());
                    }
                    verso_desktop::images::settle(&partial, &path).map_err(|error| error.to_string())?;
                }
                Ok::<PathBuf, verso_desktop::errors::Failure>(path)
            },
            move |outcome| match outcome {
                Ok(path) if as_file => {
                    let files = gdk::FileList::from_array(&[gio::File::for_path(&path)]);
                    if let Err(error) = window.clipboard().set_content(Some(&gdk::ContentProvider::for_value(&files.to_value()))) {
                        return window.toast(error.to_string());
                    }
                    // Translators: A toast after Copy as File in the photo viewer put the photo's original on the
                    // clipboard as a file.
                    window.toast(tr("Copied as a file"));
                }
                Ok(path) => match gdk::Texture::from_filename(&path) {
                    Ok(texture) => {
                        window.clipboard().set_texture(&texture);
                        // Translators: A toast after Copy Original Image in the photo viewer put the full-size
                        // original on the clipboard as a picture.
                        window.toast(tr("Original copied"));
                    }
                    // Translators: A toast after Copy Original Image when the original is in a format this computer
                    // cannot show as a picture (a RAW file, say). Copy as File is another item in the same menu.
                    Err(_) => window.toast(tr("This original cannot be read as a picture here; Copy as File copies it whole.")),
                },
                Err(message) => window.toast(&message),
            },
        );
    }

    fn set_texture(&self, texture: Option<gdk::Texture>) {
        let texture = match texture {
            Some(texture) if self.view_turns.get() != 0 => Some(turned(&texture, self.view_turns.get())),
            other => other,
        };
        // Zoom counts the texture's pixels: when a sharper one replaces it, scale the zoom so the photo stays put.
        if let (Some(old), Some(new)) = (self.texture.borrow().as_ref(), texture.as_ref()) {
            if self.zoom.get() > 0.0 && new.width() > 0 {
                self.zoom.set((self.zoom.get() * f64::from(old.width()) / f64::from(new.width())).clamp(0.01, MAX_ZOOM));
            }
        }
        self.picture.set_paintable(texture.as_ref());
        self.texture.replace(texture);
        if self.zoom.get() > 0.0 {
            self.apply_zoom();
        }
        self.faces_layer.queue_draw();
    }

    /// Play a video as it streams in, range by range, through the window's client (`video_stream`). The still stays,
    /// with the spinner, until the video is ready to show.
    fn play_video(self: &Rc<Self>, id: &str, shown: u64) {
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let media = match crate::video_stream::media_file(&session.connection.client, id) {
            Ok(media) => media,
            // Translators: A toast in the photo viewer when a video could not be opened. {error} is the reason, as the
            // system or the server gives it, often in English.
            Err(message) => return window.toast(tr("The video could not be played: {error}").replace("{error}", &message)),
        };
        self.spinner.set_visible(true);
        media.set_loop(settings::shared().get("viewer.videoLoop").as_deref() == Some("true") && !crate::slideshow::is_on(self));
        let weak = Rc::downgrade(self);
        media.connect_prepared_notify(move |media| {
            let Some(state) = weak.upgrade() else { return };
            if state.shown.get() != shown || !media.is_prepared() {
                return;
            }
            state.spinner.set_visible(false);
            state.stack.set_visible_child_name("video");
        });
        // Without the codec (GStreamer's H.264 decoder, say) the video stays black: show the still instead, and say how
        // else to play it.
        let weak = Rc::downgrade(self);
        media.connect_error_notify(move |media| {
            let (Some(state), Some(error)) = (weak.upgrade(), media.error()) else { return };
            if state.shown.get() != shown {
                return;
            }
            state.spinner.set_visible(false);
            state.stack.set_visible_child_name("photo");
            if let Some(window) = state.window.upgrade() {
                // Translators: A toast in the photo viewer when this computer lacks what a video needs to play (a
                // codec). {error} is the player's own message, often in English. Open With is an item in the viewer's
                // menu.
                window.toast(tr("This video cannot be played here ({error}). Open With plays it in another app.").replace("{error}", error.message()));
            }
        });
        self.video.set_media_stream(Some(&media));
        media.play();
    }

    /// The stack's photos, in a page of their own.
    fn open_stack(self: &Rc<Self>) {
        let Some((stack_id, _)) = self.tile().and_then(|tile| tile.stack) else { return };
        let Some(window) = self.window.upgrade() else { return };
        window.close_viewer();
        crate::stacks::show_stack(&window, &stack_id);
    }

    /// Play a Live Photo's video once, then show the still again.
    fn play_live(self: &Rc<Self>) {
        let Some(tile) = self.tile() else { return };
        let Some(session) = self.window.upgrade().and_then(|window| window.session()) else { return };
        let client = session.connection.client.clone();
        let shown = self.shown.get();
        let weak = Rc::downgrade(self);
        self.spinner.set_visible(true);
        let id = tile.id.clone();
        crate::tasks::run(async move { client.asset_details(&id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
            let Some(state) = weak.upgrade() else { return };
            state.spinner.set_visible(false);
            let Some(video_id) = outcome.ok().and_then(|details| details.live_photo_video_id) else { return };
            state.play_video(&video_id, shown);
            let weak = Rc::downgrade(&state);
            glib::timeout_add_local(std::time::Duration::from_millis(250), move || {
                let Some(state) = weak.upgrade() else { return glib::ControlFlow::Break };
                if state.shown.get() != shown {
                    return glib::ControlFlow::Break;
                }
                match state.video.media_stream() {
                    Some(stream) if stream.is_ended() => {
                        state.stack.set_visible_child_name("photo");
                        glib::ControlFlow::Break
                    }
                    _ => glib::ControlFlow::Continue,
                }
            });
        });
    }

    fn set_favorite(self: &Rc<Self>, favorite: bool) {
        let Some(tile) = self.tile() else { return };
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        self.favorite.set_icon_name(if favorite { "verso-heart-symbolic" } else { "verso-heart-outline-symbolic" });
        let client = session.connection.client.clone();
        let id = tile.id.clone();
        let weak = Rc::downgrade(self);
        crate::tasks::run(async move { actions::set_favorite(&client, vec![id], favorite).await }, move |outcome| {
            let Some(state) = weak.upgrade() else { return };
            match outcome {
                Ok(()) => {
                    if let Some(changed) = state.tiles.borrow_mut().iter_mut().find(|candidate| candidate.id == tile.id) {
                        changed.is_favorite = favorite;
                    }
                    if let Some(grid) = &state.grid {
                        grid.update(std::slice::from_ref(&tile.id), |changed| changed.is_favorite = favorite);
                    }
                }
                Err(message) => {
                    if let Some(window) = state.window.upgrade() {
                        window.toast(&message);
                    }
                    state.updating_favorite.set(true);
                    state.favorite.set_active(!favorite);
                    state.updating_favorite.set(false);
                }
            }
        });
    }

    /// The photo left this view (deleted, archived, restored): show the next, or go back when none is left.
    /// A photo left this view (deleted, archived, restored): take out that one, by id, whichever is shown by the
    /// time Immich answers; show the next when it was the one shown, or go back when none is left.
    /// The photo `id` archived or unarchived where it stays shown: marked so here and in the grid, and the menus made
    /// again for it (`refresh_offers`).
    fn mark_archived(self: &Rc<Self>, id: &str, archived: bool) {
        if let Some(grid) = &self.grid {
            grid.update(&[id.to_owned()], |tile| tile.is_archived = archived);
        }
        if let Some(tile) = self.tiles.borrow_mut().iter_mut().find(|tile| tile.id == id) {
            tile.is_archived = archived;
        }
        self.refresh_offers();
    }

    fn drop_photo(self: &Rc<Self>, id: &str) {
        if let Some(grid) = &self.grid {
            grid.remove(&[id.to_owned()]);
        }
        let mut tiles = self.tiles.borrow_mut();
        let Some(position) = tiles.iter().position(|tile| tile.id == id) else { return };
        tiles.remove(position);
        let index = self.index.get();
        let was_shown = position == index;
        if position < index || index >= tiles.len() {
            self.index.set(index.saturating_sub(1).min(tiles.len().saturating_sub(1)));
        }
        let empty = tiles.is_empty();
        drop(tiles);
        if empty {
            if let Some(window) = self.window.upgrade() {
                window.close_viewer();
            }
        } else if was_shown {
            self.show();
        } else {
            self.refresh_title();
        }
    }

    fn refresh_title(&self) {
        let count = self.tiles.borrow().len();
        // Translators: The photo viewer's subtitle, under the photo's date: where the photo is among those it can step
        // through. {index} is its place, {count} how many there are ("3 of 120").
        self.title.set_subtitle(&tr("{index} of {count}").replace("{index}", &(self.index.get() + 1).to_string()).replace("{count}", &count.to_string()));
        self.previous.set_visible(self.index.get() > 0);
        self.next.set_visible(self.index.get() + 1 < count);
    }

    /// Turn the photo shown, then show it again once Immich has made its pictures anew.
    fn rotate(self: &Rc<Self>, quarter_turns: i32) {
        let Some(tile) = self.tile() else { return };
        if self.rotating.replace(true) {
            return;
        }
        let Some(session) = self.window.upgrade().and_then(|window| window.session()) else { return };
        let (client, id) = (session.connection.client.clone(), tile.id.clone());
        let weak = Rc::downgrade(self);
        crate::tasks::run(async move { verso_desktop::actions::rotate(&client, id, quarter_turns).await }, move |outcome| {
            let Some(state) = weak.upgrade() else { return };
            state.rotating.set(false);
            let Some(window) = state.window.upgrade() else { return };
            if let Err(message) = outcome {
                return window.toast(&message);
            }
            // The turned thumbnail and preview come a few seconds later: forget the old ones, then read again.
            let Some(session) = window.session() else { return };
            let forget = |session: &crate::window::Session, id: &str| {
                session.textures.forget(id);
                session.textures.cache().forget_pictures(&[id.to_owned()]);
            };
            forget(&session, &tile.id);
            if let Some(changed) = state.tiles.borrow_mut().iter_mut().find(|candidate| candidate.id == tile.id) {
                if quarter_turns % 2 != 0 {
                    changed.ratio = 1.0 / changed.ratio.max(0.01);
                }
            }
            let (weak, id) = (Rc::downgrade(&state), tile.id.clone());
            glib::timeout_add_local_once(std::time::Duration::from_secs(3), move || {
                let Some(state) = weak.upgrade() else { return };
                if let Some(session) = state.window.upgrade().and_then(|window| window.session()) {
                    forget(&session, &id);
                }
                if let Some(grid) = &state.grid {
                    grid.turned(&id, quarter_turns);
                }
                if state.tile().is_some_and(|shown| shown.id == id) {
                    state.show();
                }
            });
        });
    }

    /// After a crop: forget the photo's pictures, and once Immich has made them anew, show it again; the crop changes
    /// its shape, so the grids read it again too.
    fn cropped(self: &Rc<Self>, id: String) {
        let forget = |window: &crate::window::Window, id: &str| {
            if let Some(session) = window.session() {
                session.textures.forget(id);
                session.textures.cache().forget_pictures(&[id.to_owned()]);
            }
        };
        let Some(window) = self.window.upgrade() else { return };
        forget(&window, &id);
        let weak = Rc::downgrade(self);
        glib::timeout_add_local_once(std::time::Duration::from_secs(3), move || {
            let Some(state) = weak.upgrade() else { return };
            let Some(window) = state.window.upgrade() else { return };
            forget(&window, &id);
            window.reload_grids();
            if state.tile().is_some_and(|shown| shown.id == id) {
                state.show();
            }
        });
    }

    fn zoom_by(&self, factor: f64) {
        let current = if self.zoom.get() > 0.0 { self.zoom.get() } else { self.fit_zoom() };
        self.set_zoom((current * factor).clamp(0.05, MAX_ZOOM));
    }

    /// The zoom at which the photo fits the stage.
    fn fit_zoom(&self) -> f64 {
        let Some(texture) = self.texture.borrow().clone() else { return 1.0 };
        let (width, height) = (self.scrolled.width().max(1) as f64, self.scrolled.height().max(1) as f64);
        (width / texture.width().max(1) as f64).min(height / texture.height().max(1) as f64)
    }

    fn set_zoom(&self, zoom: f64) {
        let zoom = if zoom > 0.0 && zoom <= self.fit_zoom() * 1.001 { 0.0 } else { zoom };
        self.zoom.set(zoom);
        self.apply_zoom();
    }

    fn apply_zoom(&self) {
        self.faces_layer.queue_draw();
        let zoom = self.zoom.get();
        if zoom <= 0.0 {
            self.scrolled.set_policy(gtk::PolicyType::Never, gtk::PolicyType::Never);
            self.picture.set_size_request(-1, -1);
            self.picture.set_content_fit(gtk::ContentFit::Contain);
            return;
        }
        let Some(texture) = self.texture.borrow().clone() else { return };
        let (h_adjustment, v_adjustment) = (self.scrolled.hadjustment(), self.scrolled.vadjustment());
        // Keep the middle of what is on screen in the middle.
        let centre = |adjustment: &gtk::Adjustment| {
            let upper = adjustment.upper().max(1.0);
            (adjustment.value() + adjustment.page_size() / 2.0) / upper
        };
        let (centre_x, centre_y) = if self.scrolled.hscrollbar_policy() == gtk::PolicyType::Never { (0.5, 0.5) } else { (centre(&h_adjustment), centre(&v_adjustment)) };
        self.scrolled.set_policy(gtk::PolicyType::Automatic, gtk::PolicyType::Automatic);
        // Contain, not Fill: the picture expands to the stage wherever the zoomed photo is still smaller than it, and
        // filling that stretched the photo (issue #5); contained, it keeps its proportions, centred there.
        self.picture.set_content_fit(gtk::ContentFit::Contain);
        let (width, height) = ((texture.width() as f64 * zoom) as i32, (texture.height() as f64 * zoom) as i32);
        self.picture.set_size_request(width, height);
        let (h_adjustment, v_adjustment) = (h_adjustment.clone(), v_adjustment.clone());
        glib::idle_add_local_once(move || {
            h_adjustment.set_value(centre_x * h_adjustment.upper() - h_adjustment.page_size() / 2.0);
            v_adjustment.set_value(centre_y * v_adjustment.upper() - v_adjustment.page_size() / 2.0);
        });
    }

    /// What applies to the photo shown, by the photo menu's rule (`verso_desktop::photo_menu`): the More menu made for
    /// it, the viewer's actions enabled by it, and with them the keys and the header's trash, the heart, and the
    /// presentation's Show in All Photos or Show in Archive.
    pub(crate) fn refresh_offers(self: &Rc<Self>) {
        let (Some(window), Some(tile)) = (self.window.upgrade(), self.tile()) else { return };
        let offers = verso_desktop::photo_menu::offers(std::slice::from_ref(&tile), &window.menu_context(&self.kind));
        self.more.set_menu_model(Some(&more_menu(&self.kind, &offers)));
        self.favorite.set_sensitive(offers.favorite);
        if let Some(actions) = self.actions.borrow().as_ref() {
            let rule = [
                ("favorited", offers.favorite),
                ("add-to-album", offers.add_to_album),
                ("share-link", offers.share_link),
                ("add-to-link", offers.share_link),
                ("date", offers.date_and_place),
                ("place", offers.date_and_place),
                ("faces", offers.date_and_place),
                ("rotate-left", offers.rotate_and_crop),
                ("rotate-right", offers.rotate_and_crop),
                ("crop", offers.rotate_and_crop),
                ("add-tag", offers.tags),
                ("remove-tag", offers.tags),
                ("archive", offers.archive),
                ("unarchive", offers.unarchive),
                ("lock", offers.lock),
                ("unlock", offers.unlock),
                ("trash", offers.trash),
                ("restore", offers.restore),
                ("delete-forever", offers.delete_forever),
                ("show-in-library", offers.show_in_library),
                ("show-in-archive", offers.show_in_archive),
                ("cover", offers.album_cover),
                ("folder-cover", offers.folder_cover),
                ("remove-from-album", offers.remove_from_album),
                ("remove-from-link", offers.remove_from_link),
            ];
            for (name, enabled) in rule {
                if let Some(action) = actions.lookup_action(name).and_downcast::<gio::SimpleAction>() {
                    action.set_enabled(enabled);
                }
            }
        }
        crate::slideshow::offer_show_in(self, &offers);
    }

    /// The right-click menu at `x`, `y` on the stage (`photo_menu`), its Favorite ticked as the header's heart is. It
    /// hangs from the stage, an overlay, which lays its popovers out: from the photo's scrolled window, which does not,
    /// GTK kept it shorter than its items and scrolled them.
    fn show_menu(self: &Rc<Self>, x: f64, y: f64) {
        let (Some(window), Some(tile)) = (self.window.upgrade(), self.tile()) else { return };
        let offers = verso_desktop::photo_menu::offers(std::slice::from_ref(&tile), &window.menu_context(&self.kind));
        crate::pages::popup_menu(&self.stage, photo_menu(&self.kind, tile.is_video, &offers).upcast_ref(), x, y);
    }

    /// Read the details again after a change, and show them.
    fn reload_details(self: &Rc<Self>) {
        self.details.replace(None);
        self.load_details();
        // Immich writes a new date or place a moment after it answers, and names the place then: read it again.
        let weak = Rc::downgrade(self);
        glib::timeout_add_local_once(std::time::Duration::from_millis(2500), move || {
            if let Some(state) = weak.upgrade() {
                state.details.replace(None);
                state.load_details();
            }
        });
    }

    fn load_details(self: &Rc<Self>) {
        let Some(tile) = self.tile() else { return };
        if self.details.borrow().as_ref().is_some_and(|details| details.id == tile.id) {
            return;
        }
        let Some(session) = self.window.upgrade().and_then(|window| window.session()) else { return };
        let client = session.connection.client.clone();
        let shown = self.shown.get();
        let weak = Rc::downgrade(self);
        let id = tile.id.clone();
        crate::tasks::run(
            async move {
                let details = client.asset_details(&id).await.map_err(|error| verso_desktop::errors::said(&error))?;
                let filter = immich_api::AlbumFilter { containing_asset: Some(id.clone()), ..immich_api::AlbumFilter::default() };
                let albums = client.albums_where(&filter).await.unwrap_or_default();
                Ok::<_, verso_desktop::errors::Failure>((details, albums))
            },
            move |outcome| {
                let Some(state) = weak.upgrade() else { return };
                if state.shown.get() != shown {
                    return;
                }
                match outcome {
                    Ok((details, albums)) => {
                        while let Some(child) = state.details_box.first_child() {
                            state.details_box.remove(&child);
                        }
                        for group in state.info(&details, &albums) {
                            state.details_box.append(&group);
                        }
                        state.details.replace(Some(details));
                    }
                    Err(message) => {
                        if let Some(window) = state.window.upgrade() {
                            window.toast(&message);
                        }
                    }
                }
            },
        );
    }

    /// Down to the details below the photo, or back up to the photo.
    pub(crate) fn toggle_details(&self) {
        let adjustment = self.page_scroller.vadjustment();
        let photo_height = adjustment.page_size();
        let target = if adjustment.value() < photo_height / 2.0 { photo_height.min(adjustment.upper() - adjustment.page_size()) } else { 0.0 };
        self.scroll_page_to(target);
    }

    /// Down (1) from the photo to its details' top, then on through them a part of a page at a time; Up (-1) back
    /// through them to their top, then to the photo.
    fn scroll_page(&self, by: i32) {
        let adjustment = self.page_scroller.vadjustment();
        let (now, photo_height) = (adjustment.value(), adjustment.page_size());
        let last = (adjustment.upper() - adjustment.page_size()).max(0.0);
        let step = photo_height * 0.4;
        let target = match by {
            1 if now < photo_height - 1.0 => photo_height,
            1 => now + step,
            _ if now > photo_height + 1.0 => (now - step).max(photo_height),
            _ => 0.0,
        };
        self.scroll_page_to(target.clamp(0.0, last));
    }

    fn scroll_page_to(&self, target: f64) {
        let adjustment = self.page_scroller.vadjustment();
        let animation = adw::TimedAnimation::builder().widget(&self.page_scroller).value_from(adjustment.value()).value_to(target).duration(300).target(&adw::PropertyAnimationTarget::new(&adjustment, "value")).build();
        animation.play();
    }

    /// The details of a photo read whole, as groups.
    fn info(self: &Rc<Self>, details: &AssetDetails, albums: &[immich_api::Album]) -> Vec<adw::PreferencesGroup> {
        let Some(window) = self.window.upgrade() else { return Vec::new() };
        let weak = Rc::downgrade(self);
        crate::info::info_groups(&window, details, albums, true, Rc::new(move || {
            if let Some(state) = weak.upgrade() {
                state.reload_details();
            }
        }))
    }
}

/// The picture turned by quarter turns clockwise, for the view alone.
fn turned(texture: &gdk::Texture, quarter_turns: i32) -> gdk::Texture {
    // An HDR picture keeps its half floats and its colour state.
    let (format, pixel) = if crate::textures::is_hdr(texture) { (gdk::MemoryFormat::R16g16b16a16Float, 8) } else { (gdk::MemoryFormat::R8g8b8a8, 4) };
    let mut downloader = gdk::TextureDownloader::new(texture);
    downloader.set_format(format);
    downloader.set_color_state(&texture.color_state());
    let (bytes, stride) = downloader.download_bytes();
    let (width, height) = (texture.width() as usize, texture.height() as usize);
    let (pixels, new_width, new_height) = presentation::rotate_pixels(&bytes, width, height, stride, pixel, quarter_turns);
    gdk::MemoryTextureBuilder::new()
        .set_width(new_width as i32)
        .set_height(new_height as i32)
        .set_format(format)
        .set_stride(new_width * pixel)
        .set_color_state(&texture.color_state())
        .set_bytes(Some(&glib::Bytes::from_owned(pixels)))
        .build()
}

fn texture_is_none(state: &State) -> bool {
    state.texture.borrow().is_none()
}

/// Whether a video is on its way, its spinner showing until it is ready or fails.
fn video_waits(state: &State) -> bool {
    state.video.media_stream().is_some_and(|stream| !stream.is_prepared() && stream.error().is_none())
}

/// Move the photo `id` out of this view (`name`: trash, restore, delete-forever, archive, lock, unlock), asking first
/// where that cannot be undone at once, then take that photo out of the view.
fn leave(state: &Rc<State>, window: &Window, id: String, name: &'static str) {
    let Some(session) = window.session() else { return };
    let client = session.connection.client.clone();
    let weak = Rc::downgrade(state);
    // A photo archived or unarchived stays on a page that shows both (an album, Favorites, a search), marked so.
    let stays = matches!(name, "archive" | "unarchive") && !crate::pages::archived_leave(&state.kind);
    let (album, link) = (state.kind.album_id().map(str::to_owned), state.kind.link_id().map(str::to_owned));
    let run = move || {
        let (client, id, weak, album, link) = (client.clone(), id.clone(), weak.clone(), album.clone(), link.clone());
        let acted_on = id.clone();
        crate::tasks::run(
            async move {
                match name {
                    "remove-from-album" => match album {
                        // Translators: A toast in the photo viewer after the photo shown was taken out of the album it
                        // was opened from (it stays in the library).
                        Some(album) => actions::remove_from_album(&client, album, vec![id]).await.map(|()| tr("Removed from the album").to_owned()),
                        None => Ok(String::new()),
                    },
                    "remove-from-link" => match link {
                        // Translators: A toast in the photo viewer after the photo shown was taken out of the public
                        // link it was opened from (it stays in the library).
                        Some(link) => client.remove_assets_from_shared_link(&link, &[id]).await.map(|_| tr("Removed from the link").to_owned()).map_err(|error| verso_desktop::errors::said(&error)),
                        None => Ok(String::new()),
                    },
                    // Translators: A toast in the photo viewer after the photo shown was moved to Recently Deleted.
                    "trash" => actions::trash(&client, vec![id]).await.map(|()| tr("Moved to the trash").to_owned()),
                    // Translators: A toast in the photo viewer after a photo in Recently Deleted was restored to the
                    // library.
                    "restore" => actions::restore(&client, vec![id]).await.map(|_| tr("Restored").to_owned()),
                    // Translators: A toast in the photo viewer after a photo in Recently Deleted was deleted for good.
                    "delete-forever" => actions::delete_forever(&client, vec![id]).await.map(|()| tr("Deleted for good").to_owned()),
                    "archive" => actions::set_archived(&client, vec![id], true).await.map(|()| tr("Archived").to_owned()),
                    // Translators: A toast in the photo viewer after a photo was moved out of the Archive, back into
                    // the library's timeline.
                    "unarchive" => actions::set_archived(&client, vec![id], false).await.map(|()| tr("Unarchived").to_owned()),
                    // Translators: A toast in the photo viewer after a photo was moved out of the Locked Folder, back
                    // into the library.
                    "unlock" => actions::set_locked(&client, vec![id], false).await.map(|()| tr("Moved out of the Locked Folder").to_owned()),
                    // Translators: A toast in the photo viewer after a photo was moved into the Locked Folder (hidden
                    // photos, opened with a PIN code).
                    _ => actions::set_locked(&client, vec![id], true).await.map(|()| tr("Moved to the Locked Folder").to_owned()),
                }
            },
            move |outcome| {
                let Some(state) = weak.upgrade() else { return };
                let Some(window) = state.window.upgrade() else { return };
                match outcome {
                    Ok(message) => {
                        window.toast(&message);
                        if stays {
                            state.mark_archived(&acted_on, name == "archive");
                        } else {
                            state.drop_photo(&acted_on);
                        }
                    }
                    Err(message) => window.toast(&message),
                }
            },
        );
    };
    match name {
        "trash" => crate::dialogs::confirm(
            window,
            tr("Move to Trash?"),
            // Translators: The body of the dialog that asks before the photo shown in the photo viewer goes to the
            // trash (Recently Deleted).
            tr("It goes to Recently Deleted, where it can be restored until the trash is emptied."),
            tr("Move to Trash"),
            true,
            run,
        ),
        "delete-forever" => crate::dialogs::confirm(
            window,
            tr("Delete Forever?"),
            // Translators: The body of the dialog that asks before a photo in Recently Deleted, shown in the photo
            // viewer, is deleted for good.
            tr("It is deleted from Immich for good. This cannot be undone."),
            tr("Delete Forever"),
            true,
            run,
        ),
        "lock" => crate::dialogs::confirm(
            window,
            tr("Move to the Locked Folder?"),
            // Translators: The body of the dialog that asks before the photo shown in the photo viewer moves into the
            // Locked Folder, where it is hidden from everything else.
            tr("It leaves the library, albums and searches, and shows only in the Locked Folder, opened with your PIN code."),
            tr("Move"),
            false,
            run,
        ),
        _ => run(),
    }
}

fn install_gestures(state: &Rc<State>) {
    // Ctrl+scroll zooms; a plain scroll pans when zoomed.
    // A touchpad's sideways swipe moves the photo with the fingers, onto the next or back (`motion`); not zoomed in,
    // where it pans.
    let swipe = gtk::EventControllerScroll::new(gtk::EventControllerScrollFlags::HORIZONTAL | gtk::EventControllerScrollFlags::KINETIC);
    let weak = Rc::downgrade(state);
    swipe.connect_scroll_begin(move |_| {
        if let Some(state) = weak.upgrade() {
            state.swipe_begin();
        }
    });
    let weak = Rc::downgrade(state);
    swipe.connect_scroll(move |controller, dx, _| {
        let fingers = controller.unit() == gdk::ScrollUnit::Surface;
        match weak.upgrade() {
            Some(state) if fingers && state.swipe_by(dx) => glib::Propagation::Stop,
            _ => glib::Propagation::Proceed,
        }
    });
    let weak = Rc::downgrade(state);
    swipe.connect_decelerate(move |_, velocity, _| {
        if let Some(state) = weak.upgrade() {
            if let Some(swipe) = state.swipe.borrow_mut().as_mut() {
                swipe.velocity = velocity;
            }
        }
    });
    // Decided once the fingers' speed is in: GTK reports it next to the swipe's end.
    let weak = Rc::downgrade(state);
    swipe.connect_scroll_end(move |_| {
        let weak = weak.clone();
        glib::idle_add_local_once(move || {
            if let Some(state) = weak.upgrade() {
                state.swipe_end();
            }
        });
    });
    state.scrolled.add_controller(swipe);
    let scroll = gtk::EventControllerScroll::new(gtk::EventControllerScrollFlags::VERTICAL);
    let weak = Rc::downgrade(state);
    scroll.connect_scroll(move |controller, _, delta_y| {
        let Some(state) = weak.upgrade() else { return glib::Propagation::Proceed };
        if controller.current_event_state().contains(gdk::ModifierType::CONTROL_MASK) {
            state.zoom_by(if delta_y < 0.0 { 1.25 } else { 0.8 });
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    });
    state.scrolled.add_controller(scroll);
    let pinch = gtk::GestureZoom::new();
    let weak = Rc::downgrade(state);
    pinch.connect_begin(move |_, _| {
        if let Some(state) = weak.upgrade() {
            state.zoom_at_gesture_start.set(if state.zoom.get() > 0.0 { state.zoom.get() } else { state.fit_zoom() });
        }
    });
    let weak = Rc::downgrade(state);
    pinch.connect_scale_changed(move |_, scale| {
        if let Some(state) = weak.upgrade() {
            state.set_zoom((state.zoom_at_gesture_start.get() * scale).clamp(0.05, MAX_ZOOM));
        }
    });
    state.scrolled.add_controller(pinch);
    // A double click zooms to the photo's own pixels, or back to fit.
    let double = gtk::GestureClick::new();
    let weak = Rc::downgrade(state);
    double.connect_pressed(move |_, presses, _, _| {
        if presses == 2 {
            if let Some(state) = weak.upgrade() {
                if state.zoom.get() > 0.0 {
                    state.set_zoom(0.0);
                } else {
                    state.set_zoom((state.fit_zoom() * 2.5).clamp(1.0, MAX_ZOOM));
                }
            }
        }
    });
    state.scrolled.add_controller(double);
    // Drag to pan a zoomed photo.
    let drag = gtk::GestureDrag::new();
    let start: Rc<Cell<(f64, f64)>> = Rc::default();
    let (weak, origin) = (Rc::downgrade(state), start.clone());
    drag.connect_drag_begin(move |_, _, _| {
        if let Some(state) = weak.upgrade() {
            origin.set((state.scrolled.hadjustment().value(), state.scrolled.vadjustment().value()));
        }
    });
    let weak = Rc::downgrade(state);
    drag.connect_drag_update(move |_, offset_x, offset_y| {
        if let Some(state) = weak.upgrade() {
            if state.zoom.get() > 0.0 {
                let (x, y) = start.get();
                state.scrolled.hadjustment().set_value(x - offset_x);
                state.scrolled.vadjustment().set_value(y - offset_y);
            }
        }
    });
    state.scrolled.add_controller(drag);
    // A right click on the photo or video: copying it and opening it elsewhere, then the grid's photo menu for it, as on
    // the Mac.
    let menu_click = gtk::GestureClick::builder().button(gdk::BUTTON_SECONDARY).build();
    let weak = Rc::downgrade(state);
    menu_click.connect_pressed(move |gesture, _, x, y| {
        let Some(state) = weak.upgrade() else { return };
        gesture.set_state(gtk::EventSequenceState::Claimed);
        state.show_menu(x, y);
    });
    state.stage.add_controller(menu_click);
    // Dragging the photo out, as from the grid (`drag`), while it fits the stage; zoomed in, a drag pans it.
    let drag_out = gtk::DragSource::builder().actions(gdk::DragAction::COPY).build();
    let weak = Rc::downgrade(state);
    drag_out.connect_prepare(move |source, _, _| {
        let state = weak.upgrade()?;
        if state.zoom.get() > 0.0 {
            return None;
        }
        let (window, tile) = (state.window.upgrade()?, state.tile()?);
        let resolver = window.resolver(state.kind.within())?;
        if let Some(icon) = window.session().and_then(|session| session.textures.cached(ImageKind::Thumbnail, &tile.id, tile.thumbhash.as_deref())) {
            source.set_icon(Some(&icon), 32, 32);
        }
        let shift = source.current_event_state().contains(gdk::ModifierType::SHIFT_MASK);
        Some(crate::drag::PhotoFiles::new(vec![tile.id], resolver, shift, &window).upcast())
    });
    state.scrolled.add_controller(drag_out);
}

/// The viewer's right-click menu: Copy Image (a still), Copy as File (not in the Locked Folder, whose originals stay
/// off the disk) and Open With…, then the grid's photo menu for the photo shown (`pages::photo_menu`), by what applies
/// to it (`offers`).
fn photo_menu(kind: &Kind, is_video: bool, offers: &Offers) -> gio::Menu {
    let menu = gio::Menu::new();
    let copying = gio::Menu::new();
    if !is_video {
        copying.append(Some(tr("Copy Image")), Some("viewer.copy"));
    }
    if *kind != Kind::Locked {
        copying.append(Some(tr("Copy as File")), Some("viewer.copy-file"));
    }
    copying.append(Some(tr("Open With…")), Some("viewer.open-with"));
    menu.append_section(None, &copying);
    let shared = crate::pages::photo_menu(kind, "viewer", true, offers);
    for index in 0..shared.n_items() {
        menu.append_item(&gio::MenuItem::from_model(&shared, index));
    }
    menu
}

/// The viewer's More menu for the photo shown: copying it, downloading it and opening it elsewhere, the links, what
/// shows it (a slideshow, full screen, turning the view, Show in All Photos or Show in Archive, faces, looping), then
/// what changes it, each where it applies to the photo (`offers`, the photo menu's rule): the trash's photos only go
/// for good, the Locked Folder's leave it, and a partner's or another album member's are looked at.
fn more_menu(kind: &Kind, offers: &Offers) -> gio::Menu {
    let menu = gio::Menu::new();
    let copying = gio::Menu::new();
    // Translators: An item in the photo viewer's menu that copies the picture shown to the clipboard, as a picture.
    copying.append(Some(tr("Copy Image")), Some("viewer.copy"));
    // The Locked Folder's originals stay off the disk.
    if *kind != Kind::Locked {
        // Translators: An item in the photo viewer's menu that downloads the photo's original, at full size, and
        // copies it to the clipboard as a picture.
        copying.append(Some(tr("Copy Original Image")), Some("viewer.copy-original"));
        // Translators: An item in the photo viewer's menu that downloads the original and copies it to the clipboard
        // as a file, to paste in a file manager or attach to a message.
        copying.append(Some(tr("Copy as File")), Some("viewer.copy-file"));
    }
    menu.append_section(None, &copying);
    let files = gio::Menu::new();
    // Translators: An item in the photo viewer's menu that saves the photo's original file where the user chooses.
    files.append(Some(tr("Download Original…")), Some("viewer.download"));
    // Translators: An item in the photo viewer's menu that opens the photo in another app, chosen from a list.
    files.append(Some(tr("Open With…")), Some("viewer.open-with"));
    menu.append_section(None, &files);
    let immich = gio::Menu::new();
    crate::crosslink::append(&immich, "asset", "viewer");
    menu.append_section(None, &immich);
    let viewing = gio::Menu::new();
    // Translators: An item in the photo viewer's menu that starts a slideshow from the photo shown.
    viewing.append(Some(tr("Start Slideshow")), Some("viewer.slideshow"));
    // Translators: An item in the photo viewer's menu that shows the photo on the whole screen.
    viewing.append(Some(tr("Full Screen")), Some("viewer.full-screen"));
    // Translators: An item in the photo viewer's menu that turns the photo a quarter to the left on the screen only,
    // until another photo shows; the photo itself is not changed.
    viewing.append(Some(tr("Rotate View Temporarily Left")), Some("viewer.view-left"));
    // Translators: An item in the photo viewer's menu that turns the photo a quarter to the right on the screen only,
    // until another photo shows; the photo itself is not changed.
    viewing.append(Some(tr("Rotate View Temporarily Right")), Some("viewer.view-right"));
    if offers.show_in_library {
        viewing.append(Some(tr("Show in All Photos")), Some("viewer.show-in-library"));
    }
    if offers.show_in_archive {
        viewing.append(Some(tr("Show in Archive")), Some("viewer.show-in-archive"));
    }
    // Faces are named on the account's own photos.
    if offers.date_and_place {
        // Translators: An item in the photo viewer's menu that opens a dialog to name, change or remove the faces found
        // in the photo.
        viewing.append(Some(tr("Manage Faces…")), Some("viewer.faces"));
    }
    // Translators: An on/off item in the photo viewer's menu: when on, a video plays again from the start when it ends.
    viewing.append(Some(tr("Loop Video")), Some("viewer.loop"));
    menu.append_section(None, &viewing);
    // Three sections, as the photo menu's (`pages::photo_menu`): what changes the photo, where it is put (the albums
    // and the Locked Folder), and what takes it out of sight, apart from the rest.
    let editing = gio::Menu::new();
    let placing = gio::Menu::new();
    let leaving = gio::Menu::new();
    let item = |section: &gio::Menu, offered: bool, label: &str, action: &str| {
        if offered {
            section.append(Some(label), Some(&format!("viewer.{action}")));
        }
    };
    item(&editing, offers.rotate_and_crop, tr("Rotate Left"), "rotate-left");
    item(&editing, offers.rotate_and_crop, tr("Rotate Right"), "rotate-right");
    item(&editing, offers.rotate_and_crop, tr("Crop…"), "crop");
    item(&placing, offers.add_to_album, tr("Add to Album…"), "add-to-album");
    item(&placing, offers.lock, tr("Move to the Locked Folder…"), "lock");
    item(&placing, offers.unlock, tr("Move Out of the Locked Folder"), "unlock");
    item(&placing, offers.album_cover, tr("Use as Album Cover"), "cover");
    if kind.album_id().is_some() {
        // Translators: An item in the photo viewer's menu, for a photo opened from a shared album, that opens the
        // comments and likes on the photo.
        item(&placing, true, tr("Comments and Likes…"), "activity");
    }
    item(&placing, offers.folder_cover, tr("Use as Folder Cover"), "folder-cover");
    // Translators: An item in the photo viewer's menu that moves the photo to the Archive (out of the library's
    // timeline); the verb, not the Archive page.
    item(&leaving, offers.archive, tr_in("verb", "Archive"), "archive");
    item(&leaving, offers.unarchive, tr("Unarchive"), "unarchive");
    item(&leaving, offers.trash, tr("Move to Trash…"), "trash");
    item(&leaving, offers.delete_forever, tr("Delete Forever…"), "delete-forever");
    for section in [editing, placing, leaving] {
        if section.n_items() > 0 {
            menu.append_section(None, &section);
        }
    }
    menu
}

fn install_actions(page: &adw::NavigationPage, state: &Rc<State>) {
    let group = gio::SimpleActionGroup::new();
    let add = |name: &str, run: fn(&Rc<State>, &Window, Tile)| {
        let action = gio::SimpleAction::new(name, None);
        let weak = Rc::downgrade(state);
        action.connect_activate(move |_, _| {
            let Some(state) = weak.upgrade() else { return };
            let (Some(window), Some(tile)) = (state.window.upgrade(), state.tile()) else { return };
            run(&state, &window, tile);
        });
        group.add_action(&action);
    };
    add("download", |_, window, tile| window.download(vec![tile.id]));
    add("copy", |state, _, _| state.copy_image());
    add("copy-original", |state, _, _| state.copy_original(false));
    add("copy-file", |state, _, _| state.copy_original(true));
    add("slideshow", |state, _, _| crate::slideshow::start(state, true));
    add("full-screen", |state, _, _| crate::slideshow::start(state, false));
    add("view-left", |state, _, _| state.turn_view(-1));
    add("view-right", |state, _, _| state.turn_view(1));
    add("show-in-library", |state, window, tile| {
        crate::slideshow::stop(state);
        window.close_viewer();
        window.show_in_library(&tile);
    });
    add("show-in-archive", |state, window, tile| {
        crate::slideshow::stop(state);
        window.close_viewer();
        window.show_in_archive(&tile);
    });
    add("faces", |state, window, tile| {
        let weak = Rc::downgrade(state);
        crate::faces::manage_faces(
            window,
            &tile.id,
            Rc::new(move || {
                if let Some(state) = weak.upgrade() {
                    state.load_faces();
                }
            }),
        );
    });
    let looping = gio::SimpleAction::new_stateful("loop", None, &(settings::shared().get("viewer.videoLoop").as_deref() == Some("true")).to_variant());
    let weak = Rc::downgrade(state);
    looping.connect_change_state(move |action, value| {
        let Some(on) = value.and_then(|value| value.get::<bool>()) else { return };
        action.set_state(&on.to_variant());
        settings::shared().set("viewer.videoLoop", on.then_some("true"));
        if let Some(stream) = weak.upgrade().and_then(|state| state.video.media_stream()) {
            stream.set_loop(on);
        }
    });
    group.add_action(&looping);
    add("open-with", |state, window, tile| window.open_with(&tile.id, state.kind.within()));
    // Show in *app*: the participant's id as the target.
    let show_in = gio::SimpleAction::new("show-in", Some(glib::VariantTy::STRING));
    let weak = Rc::downgrade(state);
    show_in.connect_activate(move |_, target| {
        let Some(state) = weak.upgrade() else { return };
        let (Some(window), Some(tile), Some(app)) = (state.window.upgrade(), state.tile(), target.and_then(|target| target.get::<String>())) else { return };
        window.show_in(&app, &tile.id, state.kind.within());
    });
    group.add_action(&show_in);
    add("open-in-immich", |state, window, tile| window.open_in_immich(&tile.id, state.kind.within()));
    add("copy-link", |state, window, tile| window.copy_link(&tile.id, state.kind.within()));
    add("add-to-album", |_, window, tile| crate::pages::add_to_album(window, vec![tile.id], None));
    add("activity", |state, window, tile| {
        if let Some(album_id) = state.kind.album_id() {
            crate::activity::activity_dialog(window, album_id, Some(tile.id));
        }
    });
    add("cover", |state, window, tile| {
        let Some(album_id) = state.kind.album_id().map(str::to_owned) else { return };
        let Some(session) = window.session() else { return };
        let client = session.connection.client.clone();
        let weak_window = window.downgrade();
        crate::tasks::run(async move { actions::set_album_cover(&client, album_id, tile.id).await }, move |outcome| {
            if let Some(window) = weak_window.upgrade() {
                window.toast(outcome.map(|()| verso_desktop::errors::Failure::from(tr("Album cover changed"))).unwrap_or_else(|message| message));
                window.refresh_albums();
            }
        });
    });
    add("folder-cover", |state, window, tile| {
        let (Some(path), Some(session)) = (state.kind.folder_path(), window.session()) else { return };
        session.folders.set_cover(path, Some(&tile.id));
        window.toast(tr("Folder cover changed"));
    });
    for (name, quarter_turns) in [("rotate-left", -1), ("rotate-right", 1)] {
        let action = gio::SimpleAction::new(name, None);
        let weak = Rc::downgrade(state);
        action.connect_activate(move |_, _| {
            if let Some(state) = weak.upgrade() {
                state.rotate(quarter_turns);
            }
        });
        group.add_action(&action);
    }
    let crop = gio::SimpleAction::new("crop", None);
    let weak = Rc::downgrade(state);
    crop.connect_activate(move |_, _| {
        let Some(state) = weak.upgrade() else { return };
        let (Some(window), Some(tile)) = (state.window.upgrade(), state.tile()) else { return };
        let (weak, id) = (Rc::downgrade(&state), tile.id.clone());
        crate::crop::crop_dialog(&window, &tile.id, move || {
            if let Some(state) = weak.upgrade() {
                state.cropped(id.clone());
            }
        });
    });
    group.add_action(&crop);
    for name in ["trash", "restore", "delete-forever", "archive", "unarchive", "lock", "unlock", "remove-from-album", "remove-from-link"] {
        let action = gio::SimpleAction::new(name, None);
        let weak = Rc::downgrade(state);
        action.connect_activate(move |_, _| {
            let Some(state) = weak.upgrade() else { return };
            let (Some(window), Some(tile)) = (state.window.upgrade(), state.tile()) else { return };
            if matches!(name, "lock" | "unlock") && window.session().is_some_and(|session| session.connection.with_api_key) {
                return window.toast(tr("The Locked Folder needs a sign-in with a password or single sign-on."));
            }
            leave(&state, &window, tile.id, name);
        });
        group.add_action(&action);
    }
    // The photo menu's items (`photo_menu`) that act on the photo shown as the grid's act on the selection.
    add("share-link", |_, window, tile| crate::links_page::link_editor(window, crate::links_page::LinkTarget::Assets(vec![tile.id]), None));
    add("add-to-link", |_, window, tile| crate::links_page::add_to_link(window, vec![tile.id]));
    add("add-tag", |_, window, tile| crate::menu_actions::tag(window, vec![tile.id], true));
    add("remove-tag", |_, window, tile| crate::menu_actions::tag(window, vec![tile.id], false));
    add("zip", |_, window, tile| crate::menu_actions::zip(window, vec![tile.id]));
    add("download-jpeg", |_, window, tile| window.download_as_jpeg(vec![tile.id]));
    add("date", |state, window, tile| {
        let weak = Rc::downgrade(state);
        crate::edit::adjust_dates(window, vec![tile.id], Some(tile.taken), move || {
            if let Some(state) = weak.upgrade() {
                state.reload_details();
            }
        });
    });
    add("place", |state, window, tile| {
        let weak = Rc::downgrade(state);
        crate::edit::edit_place(window, vec![tile.id], None, move || {
            if let Some(state) = weak.upgrade() {
                state.reload_details();
            }
        });
    });
    // Favorite as the menu's tick: the header's heart, which it follows and presses.
    let favorited = gio::SimpleAction::new_stateful("favorited", None, &state.favorite.is_active().to_variant());
    let weak = Rc::downgrade(state);
    favorited.connect_activate(move |_, _| {
        if let Some(state) = weak.upgrade() {
            state.favorite.set_active(!state.favorite.is_active());
        }
    });
    let followed = favorited.downgrade();
    state.favorite.connect_active_notify(move |button| {
        if let Some(action) = followed.upgrade() {
            action.set_state(&button.is_active().to_variant());
        }
    });
    group.add_action(&favorited);
    let jpeg = group.lookup_action("download-jpeg").and_downcast::<gio::SimpleAction>();
    crate::jpeg::when_known(move |decoder| {
        if let Some(action) = jpeg {
            action.set_enabled(matches!(decoder, crate::jpeg::Decoder::Present { .. }));
        }
    });
    state.actions.replace(Some(group.clone()));
    page.insert_action_group("viewer", Some(&group));
    state.refresh_offers();
}
