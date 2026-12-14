//! What the photo menu offers for the photos selected, where they are: the iPhone's rule (`GridActions.context` in
//! ios/Verso/Grid), which the Mac's menu follows too (SPEC.md, "The photo menu"). A menu, the selection's bar, the
//! viewer's menus and its keys all ask it, so an action is offered only where it applies to every photo selected:
//! changes to the account's own photos alone (a partner's or a shared album member's are theirs), Archive or Unarchive
//! by the photos rather than the page, Show in All Photos or Show in Archive for one photo where it is not shown
//! already, and an album's items by the account's part in it.

use crate::library::Tile;

/// The page the photos are on, as far as the menu goes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Page {
    /// All Photos.
    Library,
    Album,
    Archive,
    /// Recently Deleted.
    Trash,
    Locked,
    /// A partner's photos, theirs.
    Partner,
    /// A public link's chosen photos.
    Link,
    Folder,
    /// Any other: Favorites, Videos, a person, a place, a search, a memory, a tag.
    Other,
}

/// The account's part in the album whose page it is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AlbumRole {
    Owner,
    Editor,
    Viewer,
}

/// Where the photos are, and who is looking.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Context {
    pub page: Page,
    /// On an album's page: the account's part in it, where known (an album not listed yet counts as the account's).
    pub album_role: Option<AlbumRole>,
    /// The account.
    pub user_id: Option<String>,
    /// The partners who share their photos with the account: theirs may be added to its albums.
    pub partners: Vec<String>,
    /// Whether this sign-in may open the Locked Folder: a password or single sign-on, not an API key.
    pub locked_folder: bool,
}

/// What the menu offers. Open, Show In and Copy Immich Link (for one photo), and the downloads are for any photo.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Offers {
    pub favorite: bool,
    pub add_to_album: bool,
    /// A public link (Create Public Link…, Add to Public Link…).
    pub share_link: bool,
    pub stack: bool,
    /// Adjust Date and Time…, Set the Place….
    pub date_and_place: bool,
    /// Rotate Left, Rotate Right, Crop…: one still photo of the account's.
    pub rotate_and_crop: bool,
    pub tags: bool,
    pub archive: bool,
    pub unarchive: bool,
    pub lock: bool,
    pub unlock: bool,
    pub trash: bool,
    pub restore: bool,
    pub delete_forever: bool,
    pub show_in_library: bool,
    pub show_in_archive: bool,
    pub album_cover: bool,
    pub remove_from_album: bool,
    pub folder_cover: bool,
    pub remove_from_link: bool,
    /// Show In and Copy Immich Link, which name one photo.
    pub one_photo_links: bool,
}

/// What the menu offers for `tiles` (the photos selected, or the one open) in `context`.
pub fn offers(tiles: &[Tile], context: &Context) -> Offers {
    let mut offers = Offers::default();
    if tiles.is_empty() {
        return offers;
    }
    let one = tiles.len() == 1;
    offers.one_photo_links = one;
    let user = context.user_id.as_deref();
    // A photo whose owner the server left out counts as the account's, as it was read from the account's own pages.
    let own = |tile: &Tile| tile.owner_id.as_deref().is_none_or(|owner| Some(owner) == user);
    let owned = context.page != Page::Partner && tiles.iter().all(own);
    let archived = tiles.iter().filter(|tile| tile.is_archived).count();
    if context.page == Page::Trash {
        offers.restore = owned;
        offers.delete_forever = owned;
        return offers;
    }
    let locked = context.page == Page::Locked;
    let partners = |tile: &Tile| own(tile) || tile.owner_id.as_ref().is_some_and(|owner| context.partners.contains(owner));
    offers.favorite = owned;
    offers.add_to_album = !locked && (owned || context.page == Page::Partner || tiles.iter().all(partners));
    offers.share_link = owned && !locked;
    offers.stack = owned && !locked && tiles.len() >= 2;
    offers.date_and_place = owned;
    offers.rotate_and_crop = owned && one && tiles.iter().all(|tile| !tile.is_video && !tile.is_live);
    offers.tags = owned && !locked;
    offers.archive = owned && !locked && archived < tiles.len();
    offers.unarchive = owned && !locked && archived > 0;
    offers.lock = owned && !locked && context.locked_folder;
    offers.unlock = owned && locked;
    // A link's photos are the library's: taken out of the link, never trashed from it.
    offers.trash = owned && context.page != Page::Link;
    offers.show_in_library = owned && one && archived == 0 && !matches!(context.page, Page::Library | Page::Locked);
    offers.show_in_archive = owned && one && archived == 1 && !matches!(context.page, Page::Archive | Page::Locked);
    if context.page == Page::Album {
        // An album not listed yet is left to the server, as the account's own.
        let role = context.album_role.unwrap_or(AlbumRole::Owner);
        offers.album_cover = one && role == AlbumRole::Owner;
        offers.remove_from_album = role != AlbumRole::Viewer;
    }
    offers.folder_cover = one && context.page == Page::Folder;
    offers.remove_from_link = context.page == Page::Link;
    offers
}

#[cfg(test)]
mod tests {
    use super::*;

    const ME: &str = "me";
    const PARTNER: &str = "partner";
    const MEMBER: &str = "member";

    fn tile(owner: &str) -> Tile {
        Tile {
            id: format!("{owner}-photo"),
            ratio: 1.0,
            thumbhash: None,
            is_video: false,
            duration_ms: None,
            is_favorite: false,
            is_live: false,
            stack: None,
            is_trashed: false,
            taken: chrono::NaiveDate::from_ymd_opt(2025, 8, 1).unwrap().and_hms_opt(10, 0, 0).unwrap(),
            located: None,
            city: None,
            owner_id: Some(owner.to_owned()),
            is_archived: false,
        }
    }

    fn archived(owner: &str) -> Tile {
        Tile { is_archived: true, ..tile(owner) }
    }

    fn on(page: Page) -> Context {
        Context { page, album_role: None, user_id: Some(ME.to_owned()), partners: vec![PARTNER.to_owned()], locked_folder: true }
    }

    fn in_album(role: AlbumRole) -> Context {
        Context { album_role: Some(role), ..on(Page::Album) }
    }

    #[test]
    fn nothing_selected_offers_nothing() {
        assert_eq!(offers(&[], &on(Page::Library)), Offers::default());
    }

    #[test]
    fn ones_own_photo_in_all_photos_offers_every_change_but_show_in_all_photos() {
        let offered = offers(&[tile(ME)], &on(Page::Library));
        assert!(offered.favorite && offered.add_to_album && offered.share_link && offered.date_and_place);
        assert!(offered.rotate_and_crop && offered.tags && offered.archive && offered.lock && offered.trash);
        assert!(!offered.unarchive && !offered.unlock && !offered.stack, "nothing to unarchive, unlock or stack with");
        assert!(!offered.show_in_library && !offered.show_in_archive, "it is in All Photos already");
        assert!(offered.one_photo_links);
    }

    #[test]
    fn show_in_all_photos_is_for_one_own_unarchived_photo_away_from_all_photos() {
        assert!(offers(&[tile(ME)], &on(Page::Other)).show_in_library);
        assert!(offers(&[tile(ME)], &in_album(AlbumRole::Owner)).show_in_library);
        assert!(!offers(&[tile(ME), tile(ME)], &on(Page::Other)).show_in_library, "one photo");
        assert!(!offers(&[tile(PARTNER)], &on(Page::Other)).show_in_library, "a partner's is not in All Photos");
        assert!(!offers(&[tile(ME)], &on(Page::Locked)).show_in_library);
        assert!(!offers(&[tile(ME)], &on(Page::Trash)).show_in_library);
        assert!(!offers(&[archived(ME)], &on(Page::Other)).show_in_library, "an archived photo is in the Archive");
    }

    #[test]
    fn show_in_archive_is_for_one_own_archived_photo_away_from_the_archive() {
        assert!(offers(&[archived(ME)], &in_album(AlbumRole::Owner)).show_in_archive);
        assert!(offers(&[archived(ME)], &on(Page::Other)).show_in_archive);
        assert!(!offers(&[archived(ME)], &on(Page::Archive)).show_in_archive, "it is in the Archive already");
        assert!(!offers(&[archived(ME), archived(ME)], &on(Page::Other)).show_in_archive);
        assert!(!offers(&[tile(ME)], &on(Page::Other)).show_in_archive);
    }

    #[test]
    fn archive_and_unarchive_follow_the_photos_not_the_page() {
        let album = in_album(AlbumRole::Owner);
        let plain = offers(&[tile(ME)], &album);
        assert!(plain.archive && !plain.unarchive);
        let kept = offers(&[archived(ME)], &album);
        assert!(!kept.archive && kept.unarchive, "an archived photo in an album comes out of the Archive");
        let mixed = offers(&[tile(ME), archived(ME)], &album);
        assert!(mixed.archive && mixed.unarchive, "some of each: both");
        let page = offers(&[archived(ME)], &on(Page::Archive));
        assert!(!page.archive && page.unarchive);
    }

    #[test]
    fn someone_elses_photos_are_looked_at_not_changed() {
        for owner in [PARTNER, MEMBER] {
            let offered = offers(&[tile(owner)], &on(Page::Other));
            assert!(!offered.favorite && !offered.share_link && !offered.date_and_place && !offered.rotate_and_crop);
            assert!(!offered.tags && !offered.archive && !offered.lock && !offered.trash && !offered.show_in_library);
            assert!(offered.one_photo_links);
        }
        assert!(offers(&[tile(PARTNER)], &on(Page::Library)).add_to_album, "a partner's photo joins one's albums");
        assert!(!offers(&[tile(MEMBER)], &on(Page::Other)).add_to_album, "another member's does not");
        assert!(offers(&[tile(PARTNER)], &on(Page::Partner)).add_to_album);
        assert!(!offers(&[tile(PARTNER)], &on(Page::Partner)).favorite, "a partner's page is theirs");
        let mixed = offers(&[tile(ME), tile(MEMBER)], &on(Page::Other));
        assert!(!mixed.favorite && !mixed.trash, "a change goes to every photo selected or to none");
    }

    #[test]
    fn a_photo_the_server_named_no_owner_of_counts_as_ones_own() {
        let unknown = Tile { owner_id: None, ..tile(ME) };
        assert!(offers(&[unknown], &on(Page::Other)).trash);
    }

    #[test]
    fn rotate_and_crop_are_for_one_still() {
        assert!(!offers(&[Tile { is_video: true, ..tile(ME) }], &on(Page::Other)).rotate_and_crop);
        assert!(!offers(&[Tile { is_live: true, ..tile(ME) }], &on(Page::Other)).rotate_and_crop);
        assert!(!offers(&[tile(ME), tile(ME)], &on(Page::Other)).rotate_and_crop);
    }

    #[test]
    fn stacks_take_two_or_more_of_ones_own() {
        assert!(offers(&[tile(ME), tile(ME)], &on(Page::Library)).stack);
        assert!(!offers(&[tile(ME), tile(PARTNER)], &on(Page::Library)).stack);
        assert!(!offers(&[tile(ME), tile(ME)], &on(Page::Locked)).stack);
    }

    #[test]
    fn an_albums_items_follow_the_accounts_part_in_it() {
        let owner = offers(&[tile(ME)], &in_album(AlbumRole::Owner));
        assert!(owner.album_cover && owner.remove_from_album);
        let editor = offers(&[tile(MEMBER)], &in_album(AlbumRole::Editor));
        assert!(!editor.album_cover && editor.remove_from_album);
        let viewer = offers(&[tile(MEMBER)], &in_album(AlbumRole::Viewer));
        assert!(!viewer.album_cover && !viewer.remove_from_album);
        assert!(!offers(&[tile(ME), tile(ME)], &in_album(AlbumRole::Owner)).album_cover, "one photo");
        assert!(offers(&[tile(ME)], &on(Page::Album)).album_cover, "an album not listed yet counts as one's own");
    }

    #[test]
    fn the_locked_folder_and_the_trash() {
        let locked = offers(&[tile(ME)], &on(Page::Locked));
        assert!(locked.unlock && locked.trash && locked.favorite && !locked.lock && !locked.archive && !locked.tags);
        assert!(!locked.add_to_album && !locked.share_link);
        let key = Context { locked_folder: false, ..on(Page::Other) };
        assert!(!offers(&[tile(ME)], &key).lock, "an API key cannot open the Locked Folder");
        let trash = offers(&[tile(ME)], &on(Page::Trash));
        assert!(trash.restore && trash.delete_forever && !trash.trash && !trash.favorite && !trash.show_in_library);
        assert!(!offers(&[tile(MEMBER)], &on(Page::Trash)).restore);
    }

    #[test]
    fn a_links_photos_leave_the_link_never_go_to_the_trash() {
        let link = offers(&[tile(ME)], &on(Page::Link));
        assert!(link.remove_from_link && !link.trash);
    }
}
