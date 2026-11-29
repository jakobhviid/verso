//! The photos that carry one or more tags, for the tag mark on the grids' tiles (ARCHITECTURE.md, "The tag mark").
//!
//! A timeline month says whether each photo is a favorite, but nothing of its tags, so the apps gather the tagged
//! photos once, as a set of ids, while the mark is switched on, and look each tile up in it. One metadata search
//! finds them all (`filter.hasTags`), paged at the server's largest page and read for the ids alone: it needs
//! `asset.read`, never `tag.read`, and its cost follows the photos tagged, not the tags. It finds what every search
//! finds: the account's own photos in the timeline and the archive, never the trash, the Locked Folder or a partner's.

use std::collections::HashSet;

use immich_api::search::MAX_PAGE_SIZE;
use immich_api::{ApiError, AssetQuery, Client};

/// The search for the photos that carry a tag.
pub fn query() -> AssetQuery {
    AssetQuery { has_tags: Some(true), ..AssetQuery::default() }
}

/// The ids of the account's photos that carry one or more tags: one search request for each thousand of them.
pub async fn tagged_photos(client: &Client) -> Result<HashSet<String>, ApiError> {
    client.search_all_ids(&query(), MAX_PAGE_SIZE).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_search_finds_every_tagged_photo_of_the_timeline_and_the_archive() {
        let query = query();
        assert_eq!(query.has_tags, Some(true));
        assert_eq!(query.visibility, None, "the archive's photos are marked too");
        assert_eq!(query, AssetQuery { has_tags: Some(true), ..AssetQuery::default() }, "no other condition narrows it");
    }
}
