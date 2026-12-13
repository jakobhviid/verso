//! HEIC, HEIF and AVIF photos made JPEG files: for photos dragged out with Shift held, and Download as JPEG…
//! (ARCHITECTURE.md, "Through the drive"). The window decodes the picture with the system's own decoder, which turns
//! it upright; this keeps what the original says of itself: its Exif (when and where it was taken, the camera), with
//! the Orientation set to upright, and its colour profile. Every other format is left as it is.

use image::ImageEncoder;

/// The JPEG's quality, as Photos exports at High.
const QUALITY: u8 = 92;
/// An Exif block a JPEG segment holds, less the segment's own header: a larger one (a big preview inside) is left out.
const EXIF_MOST: usize = 65_000;

/// Whether a file of this name is made JPEG: HEIC, HEIF (and Canon's HIF) and AVIF.
pub fn converts(name: &str) -> bool {
    let extension = std::path::Path::new(name).extension().map(|extension| extension.to_string_lossy().to_ascii_lowercase());
    matches!(extension.as_deref(), Some("heic" | "heif" | "hif" | "avif"))
}

/// The JPEG's name for a file named `name`: its stem, with `.jpg`.
pub fn jpeg_name(name: &str) -> String {
    let path = std::path::Path::new(name);
    let stem = path.file_stem().map(|stem| stem.to_string_lossy().into_owned()).filter(|stem| !stem.is_empty());
    format!("{}.jpg", stem.unwrap_or_else(|| "photo".to_owned()))
}

/// What a HEIF file says of its picture (HEIC and AVIF are HEIF files).
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct Metadata {
    /// The Exif block, from its TIFF header on (`II*\0` or `MM\0*`), as a JPEG carries it after `Exif\0\0`.
    pub exif: Option<Vec<u8>>,
    /// The ICC colour profile of the primary picture.
    pub icc: Option<Vec<u8>>,
}

/// The Exif block and colour profile of a HEIF file's primary picture; nothing for a file that is not HEIF, says
/// neither, or is cut short.
pub fn heif_metadata(bytes: &[u8]) -> Metadata {
    let mut metadata = Metadata::default();
    let Some(meta) = atoms(bytes).find(|atom| &atom.kind == b"meta") else { return metadata };
    let Some(children) = meta.body.get(4..) else { return metadata };
    let mut primary = None;
    let mut exif_items = Vec::new();
    let mut locations = Vec::new();
    let mut idat: &[u8] = &[];
    let mut properties = Vec::new();
    let mut associations = Vec::new();
    for atom in atoms(children) {
        match &atom.kind {
            b"pitm" => primary = primary_item(atom.body),
            b"iinf" => exif_items = exif_item_ids(atom.body),
            b"iloc" => locations = item_locations(atom.body).unwrap_or_default(),
            b"idat" => idat = atom.body,
            b"iprp" => {
                for part in atoms(atom.body) {
                    match &part.kind {
                        b"ipco" => properties = atoms(part.body).collect(),
                        b"ipma" => associations = property_associations(part.body).unwrap_or_default(),
                        _ => {}
                    }
                }
            }
            _ => {}
        }
    }
    metadata.exif = exif_items.iter().find_map(|id| {
        let location = locations.iter().find(|location| location.item == *id)?;
        let data = location.read(bytes, idat)?;
        tiff_of_exif_item(&data)
    });
    // The primary picture's own profile; else the first the file has (a grid's tiles share their picture's).
    let profile_of = |atom: &Atom| match atom.body.get(..4) {
        Some(b"prof" | b"rICC") => atom.body.get(4..).filter(|icc| !icc.is_empty()).map(<[u8]>::to_vec),
        _ => None,
    };
    let primary_profile = primary.and_then(|primary| {
        let (_, indexes) = associations.iter().find(|(item, _)| *item == primary)?;
        indexes.iter().filter_map(|index| properties.get(index.checked_sub(1)?)).filter(|atom| &atom.kind == b"colr").find_map(profile_of)
    });
    metadata.icc = primary_profile.or_else(|| properties.iter().filter(|atom| &atom.kind == b"colr").find_map(profile_of));
    metadata
}

/// RGB pixels (three bytes a pixel, row after row) encoded as a JPEG carrying `metadata`: the Exif with its
/// Orientation upright, as the pixels are; the colour profile when `with_profile`, for pixels still in the original's
/// colours rather than turned into sRGB by the decoder.
pub fn encode(rgb: &[u8], width: u32, height: u32, metadata: &Metadata, with_profile: bool) -> Result<Vec<u8>, String> {
    let mut jpeg = Vec::new();
    let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, QUALITY);
    if let Some(exif) = metadata.exif.as_ref().filter(|exif| exif.len() <= EXIF_MOST) {
        let mut exif = exif.clone();
        set_upright(&mut exif);
        encoder.set_exif_metadata(exif).map_err(|error| error.to_string())?;
    }
    if let Some(icc) = metadata.icc.as_ref().filter(|_| with_profile) {
        encoder.set_icc_profile(icc.clone()).map_err(|error| error.to_string())?;
    }
    encoder.write_image(rgb, width, height, image::ExtendedColorType::Rgb8).map_err(|error| error.to_string())?;
    Ok(jpeg)
}

/// Set an Exif block's Orientation (tag 0x0112, in its first directory) to 1, upright, where it has one.
pub fn set_upright(tiff: &mut [u8]) {
    let little = match tiff.get(..2) {
        Some(b"II") => true,
        Some(b"MM") => false,
        _ => return,
    };
    let read16 = |bytes: &[u8], at: usize| bytes.get(at..at + 2).map(|pair| if little { u16::from_le_bytes([pair[0], pair[1]]) } else { u16::from_be_bytes([pair[0], pair[1]]) });
    let read32 = |bytes: &[u8], at: usize| {
        bytes.get(at..at + 4).map(|four| {
            let four = [four[0], four[1], four[2], four[3]];
            if little { u32::from_le_bytes(four) } else { u32::from_be_bytes(four) }
        })
    };
    let Some(directory) = read32(tiff, 4).map(|offset| offset as usize) else { return };
    let Some(count) = read16(tiff, directory) else { return };
    for index in 0..usize::from(count) {
        let entry = directory + 2 + index * 12;
        if read16(tiff, entry) != Some(0x0112) {
            continue;
        }
        // A SHORT, one of it, kept in the entry's own value field.
        if read16(tiff, entry + 2) == Some(3) && read32(tiff, entry + 4) == Some(1) {
            let upright = if little { 1u16.to_le_bytes() } else { 1u16.to_be_bytes() };
            if let Some(value) = tiff.get_mut(entry + 8..entry + 10) {
                value.copy_from_slice(&upright);
            }
        }
        return;
    }
}

/// One ISO base media box: its four-letter kind and what it holds.
struct Atom<'a> {
    kind: [u8; 4],
    body: &'a [u8],
}

/// The boxes laid one after another in `bytes`, up to the first that is cut short.
fn atoms(bytes: &[u8]) -> impl Iterator<Item = Atom<'_>> {
    let mut rest = bytes;
    std::iter::from_fn(move || {
        let mut reader = Reader(rest);
        let size = reader.u32()? as usize;
        let kind: [u8; 4] = reader.take(4)?.try_into().ok()?;
        let (header, size) = match size {
            0 => (8, rest.len()),
            1 => (16, usize::try_from(reader.u64()?).ok()?),
            size => (8, size),
        };
        let body = rest.get(header..size)?;
        rest = &rest[size..];
        Some(Atom { kind, body })
    })
}

/// The primary item's id (`pitm`).
fn primary_item(body: &[u8]) -> Option<u32> {
    let mut reader = Reader(body);
    let version = reader.u8()?;
    reader.take(3)?;
    if version == 0 { reader.u16().map(u32::from) } else { reader.u32() }
}

/// The ids of the items of kind `Exif` (`iinf`, its `infe` entries of version 2 or 3).
fn exif_item_ids(body: &[u8]) -> Vec<u32> {
    let mut reader = Reader(body);
    let Some(version) = reader.u8() else { return Vec::new() };
    let counted = reader.take(3).and_then(|_| if version == 0 { reader.u16().map(u32::from) } else { reader.u32() });
    if counted.is_none() {
        return Vec::new();
    }
    atoms(reader.0)
        .filter(|atom| &atom.kind == b"infe")
        .filter_map(|atom| {
            let mut entry = Reader(atom.body);
            let version = entry.u8()?;
            entry.take(3)?;
            let id = match version {
                2 => u32::from(entry.u16()?),
                3 => entry.u32()?,
                _ => return None,
            };
            entry.u16()?;
            (entry.take(4)? == b"Exif").then_some(id)
        })
        .collect()
}

/// Where an item's bytes are: in the file, or in the `idat` box.
struct Location {
    item: u32,
    in_idat: bool,
    extents: Vec<(u64, u64)>,
}

impl Location {
    fn read(&self, file: &[u8], idat: &[u8]) -> Option<Vec<u8>> {
        let source = if self.in_idat { idat } else { file };
        let mut data = Vec::new();
        for (offset, length) in &self.extents {
            let start = usize::try_from(*offset).ok()?;
            // A length of 0 runs to the end of its source.
            let end = if *length == 0 { source.len() } else { start.checked_add(usize::try_from(*length).ok()?)? };
            data.extend_from_slice(source.get(start..end)?);
        }
        Some(data)
    }
}

/// Every item's place (`iloc`, versions 0 to 2).
fn item_locations(body: &[u8]) -> Option<Vec<Location>> {
    let mut reader = Reader(body);
    let version = reader.u8()?;
    reader.take(3)?;
    let sizes = reader.u8()?;
    let (offset_size, length_size) = (sizes >> 4, sizes & 15);
    let more = reader.u8()?;
    let base_size = more >> 4;
    let index_size = if version == 1 || version == 2 { more & 15 } else { 0 };
    let count = if version < 2 { u32::from(reader.u16()?) } else { reader.u32()? };
    let mut locations = Vec::new();
    for _ in 0..count {
        let item = if version < 2 { u32::from(reader.u16()?) } else { reader.u32()? };
        let method = if version == 1 || version == 2 { reader.u16()? & 15 } else { 0 };
        reader.u16()?;
        let base = reader.sized(base_size)?;
        let extent_count = reader.u16()?;
        let mut extents = Vec::new();
        for _ in 0..extent_count {
            reader.sized(index_size)?;
            let offset = reader.sized(offset_size)?;
            let length = reader.sized(length_size)?;
            extents.push((base.checked_add(offset)?, length));
        }
        // Method 2 points into another item, which no Exif block of a camera's needs.
        if method < 2 {
            locations.push(Location { item, in_idat: method == 1, extents });
        }
    }
    Some(locations)
}

/// Each item's properties (`ipma`), as one-based indexes into `ipco`.
fn property_associations(body: &[u8]) -> Option<Vec<(u32, Vec<usize>)>> {
    let mut reader = Reader(body);
    let version = reader.u8()?;
    let flags = reader.take(3)?;
    let wide = flags[2] & 1 == 1;
    let count = reader.u32()?;
    let mut items = Vec::new();
    for _ in 0..count {
        let item = if version < 1 { u32::from(reader.u16()?) } else { reader.u32()? };
        let associated = reader.u8()?;
        let mut indexes = Vec::new();
        for _ in 0..associated {
            let index = if wide { usize::from(reader.u16()? & 0x7fff) } else { usize::from(reader.u8()? & 0x7f) };
            indexes.push(index);
        }
        items.push((item, indexes));
    }
    Some(items)
}

/// The TIFF bytes of a HEIF Exif item: after its four-byte offset to them, which skips `Exif\0\0` or nothing.
fn tiff_of_exif_item(data: &[u8]) -> Option<Vec<u8>> {
    let mut reader = Reader(data);
    let skip = usize::try_from(reader.u32()?).ok()?;
    let tiff = reader.0.get(skip..)?;
    // Some writers count the offset wrong: the TIFF header is what says where the block starts.
    let tiff = if matches!(tiff.get(..2), Some(b"II" | b"MM")) {
        tiff
    } else {
        let found = reader.0.windows(4).position(|four| four == b"II*\0" || four == b"MM\0*")?;
        &reader.0[found..]
    };
    Some(tiff.to_vec())
}

/// Big-endian numbers read off the front of a slice.
struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn take(&mut self, count: usize) -> Option<&'a [u8]> {
        let taken = self.0.get(..count)?;
        self.0 = &self.0[count..];
        Some(taken)
    }

    fn sized(&mut self, size: u8) -> Option<u64> {
        let bytes = self.take(usize::from(size))?;
        Some(bytes.iter().fold(0u64, |value, byte| value << 8 | u64::from(*byte)))
    }

    fn u8(&mut self) -> Option<u8> {
        self.sized(1).map(|value| value as u8)
    }

    fn u16(&mut self) -> Option<u16> {
        self.sized(2).map(|value| value as u16)
    }

    fn u32(&mut self) -> Option<u32> {
        self.sized(4).map(|value| value as u32)
    }

    fn u64(&mut self) -> Option<u64> {
        self.sized(8)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn atom(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
        let mut bytes = ((body.len() + 8) as u32).to_be_bytes().to_vec();
        bytes.extend_from_slice(kind);
        bytes.extend_from_slice(body);
        bytes
    }

    fn full(version: u8, flags: u32, body: &[u8]) -> Vec<u8> {
        let mut bytes = vec![version];
        bytes.extend_from_slice(&flags.to_be_bytes()[1..]);
        bytes.extend_from_slice(body);
        bytes
    }

    /// A little-endian Exif block whose only entry is an Orientation of 6 (turned a quarter right).
    fn exif_turned() -> Vec<u8> {
        let mut tiff = b"II*\0".to_vec();
        tiff.extend_from_slice(&8u32.to_le_bytes());
        tiff.extend_from_slice(&1u16.to_le_bytes());
        tiff.extend_from_slice(&0x0112u16.to_le_bytes());
        tiff.extend_from_slice(&3u16.to_le_bytes());
        tiff.extend_from_slice(&1u32.to_le_bytes());
        tiff.extend_from_slice(&[6, 0, 0, 0]);
        tiff.extend_from_slice(&0u32.to_le_bytes());
        tiff
    }

    /// A HEIF file as a phone writes one: the primary picture (item 1), its Exif (item 2, in `mdat`), and two colour
    /// properties, the primary's profile second, so the association is what picks it.
    fn heif(exif: &[u8], in_idat: bool) -> Vec<u8> {
        let mut item = 6u32.to_be_bytes().to_vec();
        item.extend_from_slice(b"Exif\0\0");
        item.extend_from_slice(exif);
        let ftyp = atom(b"ftyp", b"heic\0\0\0\0mif1heic");
        let hdlr = atom(b"hdlr", &full(0, 0, b"\0\0\0\0pict\0\0\0\0\0\0\0\0\0\0\0\0\0"));
        let pitm = atom(b"pitm", &full(0, 0, &1u16.to_be_bytes()));
        let mut entries = 2u16.to_be_bytes().to_vec();
        entries.extend(atom(b"infe", &full(2, 0, b"\0\x01\0\0hvc1\0")));
        entries.extend(atom(b"infe", &full(2, 0, b"\0\x02\0\0Exif\0")));
        let iinf = atom(b"iinf", &full(0, 0, &entries));
        let other = atom(b"colr", b"profOTHER");
        let own = atom(b"colr", b"profDISPLAY-P3");
        let ipco = atom(b"ipco", &[other, own].concat());
        let mut map = 1u32.to_be_bytes().to_vec();
        map.extend_from_slice(&1u16.to_be_bytes());
        map.extend_from_slice(&[1, 0x82]);
        let ipma = atom(b"ipma", &full(0, 0, &map));
        let iprp = atom(b"iprp", &[ipco, ipma].concat());
        // iloc version 1: four-byte offsets and lengths, no base, no index; the Exif's offset is filled in below.
        let location = |offset: u32| {
            let mut body = vec![0x44, 0x00];
            body.extend_from_slice(&1u16.to_be_bytes());
            body.extend_from_slice(&2u16.to_be_bytes());
            body.extend_from_slice(&(if in_idat { 1u16 } else { 0 }).to_be_bytes());
            body.extend_from_slice(&0u16.to_be_bytes());
            body.extend_from_slice(&1u16.to_be_bytes());
            body.extend_from_slice(&offset.to_be_bytes());
            body.extend_from_slice(&(item.len() as u32).to_be_bytes());
            atom(b"iloc", &full(1, 0, &body))
        };
        let idat = if in_idat { atom(b"idat", &item) } else { Vec::new() };
        let meta_with = |offset| atom(b"meta", &full(0, 0, &[hdlr.clone(), pitm.clone(), iinf.clone(), location(offset), iprp.clone(), idat.clone()].concat()));
        let offset = if in_idat { 0 } else { (ftyp.len() + meta_with(0).len() + 8) as u32 };
        let mut file = ftyp.clone();
        file.extend(meta_with(offset));
        if !in_idat {
            file.extend(atom(b"mdat", &item));
        }
        file
    }

    #[test]
    fn names() {
        assert!(converts("IMG_0001.HEIC") && converts("a.heif") && converts("R5_0001.HIF") && converts("x.avif"));
        assert!(!converts("IMG_0001.JPG") && !converts("clip.MOV") && !converts("raw.DNG") && !converts("heic"));
        assert_eq!(jpeg_name("IMG_0001.HEIC"), "IMG_0001.jpg");
        assert_eq!(jpeg_name("holiday.photo.avif"), "holiday.photo.jpg");
    }

    #[test]
    fn the_exif_and_the_primary_pictures_profile_are_found() {
        for in_idat in [false, true] {
            let metadata = heif_metadata(&heif(&exif_turned(), in_idat));
            assert_eq!(metadata.exif.as_deref(), Some(exif_turned().as_slice()), "in idat: {in_idat}");
            assert_eq!(metadata.icc.as_deref(), Some(b"DISPLAY-P3".as_slice()));
        }
    }

    #[test]
    fn what_is_not_heif_or_is_cut_short_says_nothing_and_never_panics() {
        assert_eq!(heif_metadata(b"\xff\xd8\xff\xe0 a JPEG"), Metadata::default());
        let file = heif(&exif_turned(), false);
        for end in 0..file.len() {
            let _ = heif_metadata(&file[..end]);
        }
    }

    #[test]
    fn the_jpeg_carries_the_exif_upright_and_the_profile() {
        let metadata = Metadata { exif: Some(exif_turned()), icc: Some(b"DISPLAY-P3".to_vec()) };
        let jpeg = encode(&[200; 4 * 2 * 3], 4, 2, &metadata, true).unwrap();
        let decoded = image::load_from_memory(&jpeg).unwrap();
        assert_eq!((decoded.width(), decoded.height()), (4, 2));
        let mut upright = exif_turned();
        upright[8 + 2 + 8] = 1;
        let mut segment = b"Exif\0\0".to_vec();
        segment.extend_from_slice(&upright);
        assert!(jpeg.windows(segment.len()).any(|window| window == segment), "the Exif, turned upright");
        assert!(jpeg.windows(10).any(|window| window == b"DISPLAY-P3"), "the profile");
        let without = encode(&[200; 4 * 2 * 3], 4, 2, &metadata, false).unwrap();
        assert!(!without.windows(10).any(|window| window == b"DISPLAY-P3"), "no profile when the pixels are sRGB");
    }

    #[test]
    fn big_endian_exif_is_turned_upright_too() {
        let mut tiff = b"MM\0*".to_vec();
        tiff.extend_from_slice(&8u32.to_be_bytes());
        tiff.extend_from_slice(&1u16.to_be_bytes());
        tiff.extend_from_slice(&0x0112u16.to_be_bytes());
        tiff.extend_from_slice(&3u16.to_be_bytes());
        tiff.extend_from_slice(&1u32.to_be_bytes());
        tiff.extend_from_slice(&[0, 8, 0, 0]);
        set_upright(&mut tiff);
        assert_eq!(&tiff[18..20], &[0, 1]);
    }
}
