//! The tag mark on the grids' tiles (ARCHITECTURE.md, "The tag mark"): while `grid.tags` is on, the session gathers the
//! account's tagged photos through the core (`verso_core::tagged`), once, and every grid looks its tiles up in them.
//! They are gathered again as the window refreshes and as tags leave photos; photos Verso tags are marked at once.
//! Off, nothing is asked of the server and the set is let go.

use std::cell::{Cell, RefCell};
use std::collections::HashSet;
use std::rc::Rc;

use immich_api::Client;
use verso_core::settings::Config;

pub struct TagMarks {
    client: Client,
    /// The photos that have tags, once gathered; none while the mark is off, or before the first answer.
    tagged: RefCell<Option<HashSet<String>>>,
    /// Counts the gatherings, so an earlier one's late answer gives way to the latest.
    generation: Cell<u64>,
}

impl TagMarks {
    pub fn new(client: Client) -> Rc<TagMarks> {
        Rc::new(TagMarks { client, tagged: RefCell::default(), generation: Cell::new(0) })
    }

    /// Whether the mark is switched on (`grid.tags`), read as it is asked for, so a change in Preferences counts at once.
    pub fn switched_on() -> bool {
        let paths = verso_linux::paths::Paths::from_environment();
        Config::from_toml(&std::fs::read_to_string(paths.config_file()).unwrap_or_default()).is_ok_and(|config| config.grid_tags)
    }

    /// Whether the photo's tile wears the mark.
    pub fn marks(&self, id: &str) -> bool {
        self.tagged.borrow().as_ref().is_some_and(|tagged| tagged.contains(id))
    }

    /// Gather the tagged photos again while the mark is on, then `then` to draw them; off, let them go and draw the
    /// tiles without it. A gathering that fails keeps the photos gathered before: the window tells of a server it
    /// cannot reach in its own way.
    pub fn gather(self: &Rc<Self>, then: impl FnOnce() + 'static) {
        let generation = self.generation.get() + 1;
        self.generation.set(generation);
        if !TagMarks::switched_on() {
            if self.tagged.take().is_some() {
                then();
            }
            return;
        }
        let (client, marks) = (self.client.clone(), Rc::downgrade(self));
        crate::tasks::run(async move { verso_core::tagged::tagged_photos(&client).await }, move |outcome| {
            let Some(marks) = marks.upgrade() else { return };
            if marks.generation.get() != generation {
                return;
            }
            if let Ok(tagged) = outcome {
                marks.tagged.replace(Some(tagged));
                then();
            }
        });
    }

    /// Photos Verso just tagged: marked at once, without asking the server again.
    pub fn add(&self, ids: &[String]) {
        if let Some(tagged) = self.tagged.borrow_mut().as_mut() {
            tagged.extend(ids.iter().cloned());
        }
    }
}
