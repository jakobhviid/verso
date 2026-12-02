//! How the gallery writes dates, lengths, sizes and counts, in the person's language (ARCHITECTURE.md,
//! "Translations"). A date's order and words are a text translated with the others (`{day} {month} {year}`), and the
//! names of the months and days are the locale's own, from the C library's locale data in pure Rust
//! (`pure-rust-locales`), for the language the texts are in: a month as it stands alone in a heading ("Март 2024") and
//! as it reads in a date ("17 марта 2018") where the language tells them apart.

use std::sync::OnceLock;

use chrono::{DateTime, Datelike, Local, NaiveDate, NaiveDateTime, Utc};
use immich_api::timeline::YearMonth;
use pure_rust_locales::{locale_match, Locale};
use verso_linux::i18n::{to_translate, tr, tr_n};

/// Each language's locale when the system's does not name one of its regions: the region its catalog is written for.
const LOCALES: &[(&str, Locale)] = &[
    ("ar", Locale::ar_EG),
    ("bn", Locale::bn_BD),
    ("da", Locale::da_DK),
    ("de", Locale::de_DE),
    ("en", Locale::en_GB),
    ("es", Locale::es_ES),
    ("fr", Locale::fr_FR),
    ("hi", Locale::hi_IN),
    ("id", Locale::id_ID),
    ("it", Locale::it_IT),
    ("ja", Locale::ja_JP),
    ("ko", Locale::ko_KR),
    ("mr", Locale::mr_IN),
    ("pt", Locale::pt_BR),
    ("ru", Locale::ru_RU),
    ("ta", Locale::ta_IN),
    ("te", Locale::te_IN),
    ("tr", Locale::tr_TR),
    ("ur", Locale::ur_PK),
    ("vi", Locale::vi_VN),
    ("zh_CN", Locale::zh_CN),
];

/// The locale whose names the dates take: the language the texts are in (`i18n::language`, English without a
/// catalog), in the region the system's locale names where it is the same language (`pt_PT`, `en_US`), else in the
/// region its catalog is written for.
fn locale() -> Locale {
    static LOCALE: OnceLock<Locale> = OnceLock::new();
    *LOCALE.get_or_init(|| {
        let regional = ["LC_ALL", "LC_TIME", "LANG"].iter().find_map(|name| std::env::var(name).ok().filter(|value| !value.is_empty()));
        locale_for(verso_linux::i18n::language().unwrap_or("en"), regional.as_deref())
    })
}

/// [`locale`] for the language `language` (a catalog's name: `da`, `zh_CN`) and the system's locale `regional`
/// (`da_DK.UTF-8`).
fn locale_for(language: &str, regional: Option<&str>) -> Locale {
    let base = |name: &str| name.split(['_', '.', '@']).next().unwrap_or_default().to_owned();
    let region = regional.map(|regional| regional.split(['.', '@']).next().unwrap_or_default()).filter(|regional| base(regional) == base(language));
    region
        .and_then(|region| Locale::try_from(region).ok())
        .or_else(|| LOCALES.iter().find(|(name, _)| *name == language).map(|(_, locale)| *locale))
        .or_else(|| LOCALES.iter().find(|(name, _)| base(name) == base(language)).map(|(_, locale)| *locale))
        .unwrap_or(Locale::en_GB)
}

/// The words a date is written with: the locale's names, and the texts that order them.
struct Words {
    locale: Locale,
    /// Looks a text up: `tr`, or a test's catalog.
    text: fn(&'static str) -> &'static str,
}

impl Words {
    /// The month as a date reads it ("17 November 2018"), January being 1.
    fn month(&self, month: u32) -> &'static str {
        let names: &[&str] = locale_match!(self.locale => LC_TIME::MON);
        names.get(month.saturating_sub(1) as usize).copied().unwrap_or_default()
    }

    /// The month alone, as a heading names it ("March 2024"): the locale's standalone name where it has one.
    fn month_alone(&self, month: u32) -> &'static str {
        let names: Option<&[&str]> = locale_match!(self.locale => LC_TIME::ALT_MON);
        names.and_then(|names| names.get(month.saturating_sub(1) as usize).copied()).unwrap_or_else(|| self.month(month))
    }

    /// The month abbreviated, as tables have it ("Nov").
    fn month_short(&self, month: u32) -> &'static str {
        let names: &[&str] = locale_match!(self.locale => LC_TIME::ABMON);
        names.get(month.saturating_sub(1) as usize).map_or("", |name| name.trim())
    }

    fn weekday(&self, date: NaiveDate) -> &'static str {
        let names: &[&str] = locale_match!(self.locale => LC_TIME::DAY);
        names.get(date.weekday().num_days_from_sunday() as usize).copied().unwrap_or_default()
    }

    fn month_title(&self, month: YearMonth) -> String {
        // Translators: A month as the heading over its photos in the photo grid, its scroller and the welcome
        // ("March 2024"). {month} is the month's name as it stands alone, {year} the year. Order them, and add words,
        // as your language writes a month of a year.
        (self.text)(to_translate("{month} {year}")).replace("{month}", self.month_alone(month.month)).replace("{year}", &month.year.to_string())
    }

    fn date(&self, date: NaiveDate) -> String {
        // Translators: A date written out ("17 November 2018"), as the photo grid's subtitle, a photo's details and
        // a memory show it. {day} is the day of the month, {month} the month's name as a date reads it, {year} the
        // year. Order them, and add words or marks, as your language writes a date.
        (self.text)(to_translate("{day} {month} {year}")).replace("{day}", &date.day().to_string()).replace("{month}", self.month(date.month())).replace("{year}", &date.year().to_string())
    }

    fn day(&self, date: NaiveDate) -> String {
        // Translators: A date with its day of the week ("Saturday, 17 November 2018"), as the date buttons of a
        // shared link's expiry and of Similar Photos show it. {weekday} is the day's name, {day} the day of the
        // month, {month} the month's name, {year} the year.
        (self.text)(to_translate("{weekday}, {day} {month} {year}"))
            .replace("{weekday}", self.weekday(date))
            .replace("{day}", &date.day().to_string())
            .replace("{month}", self.month(date.month()))
            .replace("{year}", &date.year().to_string())
    }

    fn days(&self, first: NaiveDate, last: NaiveDate) -> String {
        let (first, last) = (first.min(last), first.max(last));
        if first == last {
            self.date(first)
        } else if (first.year(), first.month()) == (last.year(), last.month()) {
            // Translators: The days of one month that the photos in view were taken on, as the photo grid's subtitle
            // shows them ("15–19 November 2026"). {first_day} and {last_day} are the first and last day of the
            // month, {month} the month's name, {year} the year.
            (self.text)(to_translate("{first_day}–{last_day} {month} {year}"))
                .replace("{first_day}", &first.day().to_string())
                .replace("{last_day}", &last.day().to_string())
                .replace("{month}", self.month(last.month()))
                .replace("{year}", &last.year().to_string())
        } else if first.year() == last.year() {
            // Translators: The days, across two months of one year, that the photos in view were taken on, as the
            // photo grid's subtitle shows them ("30 October – 2 November 2026"). {first_day} and {first_month} are
            // the first day and its month, {last_day} and {last_month} the last, {year} the year.
            (self.text)(to_translate("{first_day} {first_month} – {last_day} {last_month} {year}"))
                .replace("{first_day}", &first.day().to_string())
                .replace("{first_month}", self.month(first.month()))
                .replace("{last_day}", &last.day().to_string())
                .replace("{last_month}", self.month(last.month()))
                .replace("{year}", &last.year().to_string())
        } else {
            // Translators: Two dates in different years, the first and the last day the photos in view were taken
            // on, as the photo grid's subtitle shows them ("28 December 2025 – 3 January 2026"). {first} and {last}
            // are each a whole date.
            (self.text)(to_translate("{first} – {last}")).replace("{first}", &self.date(first)).replace("{last}", &self.date(last))
        }
    }

    fn short_day(&self, date: NaiveDate) -> String {
        // Translators: A date with the month abbreviated ("17 Nov 2018"), in lists and tables: an album's dates, a
        // person's birthday, a time long enough ago. {day} is the day of the month, {short_month} the month's
        // abbreviated name, {year} the year.
        (self.text)(to_translate("{day} {short_month} {year}")).replace("{day}", &date.day().to_string()).replace("{short_month}", self.month_short(date.month())).replace("{year}", &date.year().to_string())
    }

    fn taken(&self, moment: NaiveDateTime) -> String {
        // Translators: When a photo was taken ("17 November 2018 13:04"), as the photo's details and Similar Photos
        // show it. {date} is the whole date, {time} the time of day on a 24-hour clock.
        (self.text)(to_translate("{date} {time}")).replace("{date}", &self.date(moment.date())).replace("{time}", &moment.format("%H:%M").to_string())
    }
}

/// The words in the person's language.
fn words() -> Words {
    Words { locale: locale(), text: tr }
}

/// A month's name as a date reads it, January being 1.
pub fn month_name(month: u32) -> &'static str {
    words().month(month)
}

/// A section's heading: "March 2024".
pub fn month_title(month: YearMonth) -> String {
    words().month_title(month)
}

/// A date written out: "17 November 2018".
pub fn date(date: NaiveDate) -> String {
    words().date(date)
}

/// A day: "Saturday, 17 November 2018".
pub fn day(date: NaiveDate) -> String {
    words().day(date)
}

/// The days from `first` to `last`, as the grid's subtitle says those of the photos in view: "17 November 2018",
/// "15–19 November 2026", "30 October – 2 November 2026", "28 December 2025 – 3 January 2026".
pub fn days(first: NaiveDate, last: NaiveDate) -> String {
    words().days(first, last)
}

/// A day, short, for tables: "17 Nov 2018".
pub fn short_day(date: NaiveDate) -> String {
    words().short_day(date)
}

/// When a photo was taken: "17 November 2018 13:04".
pub fn taken(moment: NaiveDateTime) -> String {
    words().taken(moment)
}

/// When something happened, from `now`: "Just now", "5 minutes ago", "2 hours ago", "Yesterday", "3 days ago", then
/// the day.
pub fn ago(then: DateTime<Utc>, now: DateTime<Utc>) -> String {
    let minutes = (now - then).num_minutes().max(0);
    let (hours, days) = (minutes / 60, minutes / (60 * 24));
    if minutes < 1 {
        // Translators: When something happened less than a minute ago, as an activity, a notification or a shared
        // link's last use says it.
        tr("Just now").to_owned()
    } else if hours < 1 {
        // Translators: When something happened, in minutes before now, as an activity, a notification or a shared
        // link's last use says it. {count} is the number of minutes.
        tr_n("{count} minute ago", "{count} minutes ago", minutes as u64).replace("{count}", &minutes.to_string())
    } else if days < 1 {
        // Translators: When something happened, in hours before now, as "{count} minutes ago" says minutes. {count}
        // is the number of hours.
        tr_n("{count} hour ago", "{count} hours ago", hours as u64).replace("{count}", &hours.to_string())
    } else if days == 1 {
        // Translators: When something happened, the day before today, as "{count} minutes ago" says minutes.
        tr("Yesterday").to_owned()
    } else if days < 7 {
        // Translators: When something happened, in days before now (two to six), as "{count} minutes ago" says
        // minutes. {count} is the number of days.
        tr_n("{count} day ago", "{count} days ago", days as u64).replace("{count}", &days.to_string())
    } else {
        short_day(then.with_timezone(&Local).date_naive())
    }
}

/// A video's length: "0:07", "12:30", "1:02:03".
pub fn duration(milliseconds: u64) -> String {
    let seconds = (milliseconds + 500) / 1000;
    let (hours, minutes, seconds) = (seconds / 3600, (seconds / 60) % 60, seconds % 60);
    if hours > 0 {
        format!("{hours}:{minutes:02}:{seconds:02}")
    } else {
        format!("{minutes}:{seconds:02}")
    }
}

/// A file's size in decimal units, as Files writes them.
pub fn size(bytes: u64) -> String {
    crate::preferences::format_size(bytes)
}

/// "1 item", "12 items": a count of photos and videos.
pub fn items(count: u64) -> String {
    // Translators: A count of photos and videos together, under an album, a shared link, a map's cluster or a group
    // of similar photos, and inside sentences such as "Added {items} to the album". {count} is the number.
    tr_n("{count} item", "{count} items", count).replace("{count}", &count.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn english() -> Words {
        Words { locale: Locale::en_GB, text: |text| text }
    }

    /// Danish, with its catalog's orders for a date (as `po/da.po` would have them).
    fn danish() -> Words {
        let text = |text| match text {
            "{weekday}, {day} {month} {year}" => "{weekday} d. {day}. {month} {year}",
            "{day} {month} {year}" => "{day}. {month} {year}",
            "{day} {short_month} {year}" => "{day}. {short_month} {year}",
            "{first_day}–{last_day} {month} {year}" => "{first_day}.–{last_day}. {month} {year}",
            "{date} {time}" => "{date} kl. {time}",
            other => other,
        };
        Words { locale: Locale::da_DK, text }
    }

    fn day(year: i32, month: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(year, month, day).unwrap()
    }

    #[test]
    fn days_in_view_read_as_one_day_or_a_range() {
        let english = english();
        assert_eq!(english.days(day(2018, 11, 17), day(2018, 11, 17)), "17 November 2018");
        assert_eq!(english.days(day(2026, 11, 19), day(2026, 11, 15)), "15–19 November 2026", "in either order");
        assert_eq!(english.days(day(2026, 10, 30), day(2026, 11, 2)), "30 October – 2 November 2026");
        assert_eq!(english.days(day(2025, 12, 28), day(2026, 1, 3)), "28 December 2025 – 3 January 2026");
    }

    #[test]
    fn lengths_read_as_players_show_them() {
        assert_eq!(duration(7_400), "0:07");
        assert_eq!(duration(750_000), "12:30");
        assert_eq!(duration(3_723_000), "1:02:03");
    }

    #[test]
    fn times_read_from_now() {
        let now = Utc::now();
        let ago = |minutes: i64| super::ago(now - chrono::Duration::minutes(minutes), now);
        assert_eq!([ago(0), ago(1), ago(5), ago(60), ago(150), ago(60 * 30), ago(60 * 24 * 3)], ["Just now", "1 minute ago", "5 minutes ago", "1 hour ago", "2 hours ago", "Yesterday", "3 days ago"]);
    }

    #[test]
    fn months_and_days_are_written_out() {
        let english = english();
        assert_eq!(english.month_title(YearMonth::new(2024, 3).unwrap()), "March 2024");
        assert_eq!(english.day(day(2018, 11, 17)), "Saturday, 17 November 2018");
        assert_eq!(english.short_day(day(2018, 11, 17)), "17 Nov 2018");
        assert_eq!(english.taken(day(2018, 11, 17).and_hms_opt(13, 4, 0).unwrap()), "17 November 2018 13:04");
    }

    #[test]
    fn danish_dates_take_the_locales_names_in_the_catalogs_order() {
        let danish = danish();
        assert_eq!(danish.month_title(YearMonth::new(2024, 3).unwrap()), "marts 2024");
        assert_eq!(danish.day(day(2018, 11, 17)), "lørdag d. 17. november 2018");
        assert_eq!(danish.short_day(day(2018, 5, 17)), "17. maj 2018");
        assert_eq!(danish.days(day(2026, 11, 15), day(2026, 11, 19)), "15.–19. november 2026");
        assert_eq!(danish.taken(day(2018, 11, 17).and_hms_opt(13, 4, 0).unwrap()), "17. november 2018 kl. 13:04");
    }

    #[test]
    fn a_heading_names_the_month_as_it_stands_alone() {
        let russian = Words { locale: Locale::ru_RU, text: |text| text };
        assert_eq!(russian.month_title(YearMonth::new(2024, 3).unwrap()), "Март 2024");
        assert_eq!(russian.date(day(2018, 3, 17)), "17 марта 2018");
    }

    #[test]
    fn the_locale_is_the_texts_language_in_the_systems_region() {
        assert_eq!(locale_for("pt", Some("pt_PT.UTF-8")), Locale::pt_PT);
        assert_eq!(locale_for("pt", Some("en_US.UTF-8")), Locale::pt_BR);
        assert_eq!(locale_for("en", Some("en_US.UTF-8")), Locale::en_US);
        assert_eq!(locale_for("en", Some("da_DK.UTF-8")), Locale::en_GB, "Danish dates with English texts would mix languages");
        assert_eq!(locale_for("zh_CN", Some("zh_TW.UTF-8")), Locale::zh_TW);
        assert_eq!(locale_for("da", None), Locale::da_DK);
    }
}
