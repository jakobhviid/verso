//! HDR photos from a gain map: a JPEG whose second picture says how much brighter each part of the first is in the
//! HDR rendition (ISO 21496-1, the gain map Immich 4.0 writes into an HDR photo's preview). The first picture is the
//! SDR photo every viewer shows; [`decode`] applies the gain map to it, for a screen in HDR (ARCHITECTURE.md, "HDR
//! photos on Linux").
//!
//! The picture is made for the full HDR rendition, as bright as the photo's own headroom: the compositor fits it to the
//! screen. Its pixels are linear light in BT.2020's primaries, 1.0 the SDR photo's white, as half floats: the
//! `rec2100-linear` colour state.

/// An HDR picture: RGBA half floats, row by row, eight bytes a pixel in the machine's byte order.
#[derive(Clone, PartialEq, Eq)]
pub struct HdrPicture {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

impl std::fmt::Debug for HdrPicture {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "HdrPicture({}x{})", self.width, self.height)
    }
}

/// How the gain map's values become brightness, per channel (one, or red, green and blue), in stops (log2).
#[derive(Debug, Clone, PartialEq)]
pub struct Metadata {
    /// The headroom the SDR picture is made for (0: SDR) and the HDR rendition's, in stops.
    pub base_headroom: f32,
    pub alternate_headroom: f32,
    pub gain_min: [f32; 3],
    pub gain_max: [f32; 3],
    pub gamma: [f32; 3],
    pub base_offset: [f32; 3],
    pub alternate_offset: [f32; 3],
    /// The first picture is the HDR one and the gain map dims it: not applied here.
    pub backward: bool,
}

/// The identifier of ISO 21496-1's metadata, at the start of an APP2 segment.
const ISO_NAME: &[u8] = b"urn:iso:std:iso:ts:21496:-1\0";

/// The HDR picture of a JPEG with a gain map; `None` when it has none, or one this cannot apply.
pub fn decode(bytes: &[u8]) -> Option<HdrPicture> {
    let (metadata, gain_map) = find(bytes)?;
    if metadata.backward || metadata.alternate_headroom <= metadata.base_headroom {
        return None;
    }
    let base = image::load_from_memory_with_format(bytes, image::ImageFormat::Jpeg).ok()?.into_rgb8();
    let gain = image::load_from_memory_with_format(gain_map, image::ImageFormat::Jpeg).ok()?;
    let gain = if gain.color().channel_count() >= 3 { Gain::Rgb(gain.into_rgb8()) } else { Gain::Luma(gain.into_luma8()) };
    Some(apply(&base, &gain, &metadata))
}

/// The gain map's metadata and its JPEG, found through the first picture's MPF index (CIPA DC-007), or else as the
/// JPEG after the first that carries the metadata.
pub fn find(bytes: &[u8]) -> Option<(Metadata, &[u8])> {
    if !bytes.starts_with(&[0xFF, 0xD8]) {
        return None;
    }
    let mut candidates: Vec<usize> = mpf_offsets(bytes);
    candidates.extend(bytes.windows(3).enumerate().skip(2).filter(|(_, window)| *window == [0xFF, 0xD8, 0xFF]).map(|(offset, _)| offset));
    candidates.into_iter().filter(|offset| *offset > 0 && *offset < bytes.len()).find_map(|offset| {
        let gain_map = &bytes[offset..];
        let metadata = segments(gain_map).find_map(|(marker, payload)| (marker == 0xE2).then(|| payload.strip_prefix(ISO_NAME)).flatten().and_then(parse))?;
        Some((metadata, gain_map))
    })
}

/// The APPn and other segments before a JPEG's picture data, as (marker, payload).
fn segments(jpeg: &[u8]) -> impl Iterator<Item = (u8, &[u8])> {
    let mut position = 2;
    std::iter::from_fn(move || {
        let marker = *jpeg.get(position + 1)?;
        if jpeg[position] != 0xFF || marker == 0xDA || marker == 0xD9 {
            return None;
        }
        let length = usize::from(u16::from_be_bytes([*jpeg.get(position + 2)?, *jpeg.get(position + 3)?]));
        let payload = jpeg.get(position + 4..position + 2 + length)?;
        position += 2 + length;
        Some((marker, payload))
    })
}

/// Where the pictures after the first begin, from the MPF index in the first picture's APP2.
fn mpf_offsets(bytes: &[u8]) -> Vec<usize> {
    let mut position = 2;
    while let (Some(&0xFF), Some(&marker)) = (bytes.get(position), bytes.get(position + 1)) {
        if marker == 0xDA || marker == 0xD9 {
            break;
        }
        let Some(length) = bytes.get(position + 2..position + 4).map(|length| usize::from(u16::from_be_bytes([length[0], length[1]]))) else { break };
        let Some(payload) = bytes.get(position + 4..position + 2 + length) else { break };
        if marker == 0xE2 && payload.starts_with(b"MPF\0") {
            // Offsets count from the MPF header's start, just after "MPF\0".
            let header = position + 8;
            return mpf_entries(&payload[4..]).into_iter().filter(|offset| *offset > 0).map(|offset| header + offset).collect();
        }
        position += 2 + length;
    }
    Vec::new()
}

/// The data offsets of an MPF index: a TIFF header, an IFD, and its MP Entry tag (0xB002) of 16 bytes a picture.
fn mpf_entries(tiff: &[u8]) -> Vec<usize> {
    let big = match tiff.get(..2) {
        Some(b"MM") => true,
        Some(b"II") => false,
        _ => return Vec::new(),
    };
    let u16_at = |at: usize| tiff.get(at..at + 2).map(|bytes| if big { u16::from_be_bytes([bytes[0], bytes[1]]) } else { u16::from_le_bytes([bytes[0], bytes[1]]) });
    let u32_at = |at: usize| tiff.get(at..at + 4).map(|bytes| {
        let bytes = [bytes[0], bytes[1], bytes[2], bytes[3]];
        if big { u32::from_be_bytes(bytes) } else { u32::from_le_bytes(bytes) }
    });
    let Some(ifd) = u32_at(4).map(|ifd| ifd as usize) else { return Vec::new() };
    let Some(count) = u16_at(ifd) else { return Vec::new() };
    for index in 0..usize::from(count) {
        let entry = ifd + 2 + index * 12;
        if u16_at(entry) != Some(0xB002) {
            continue;
        }
        let (Some(size), Some(at)) = (u32_at(entry + 4), u32_at(entry + 8)) else { return Vec::new() };
        return (0..size as usize / 16).filter_map(|picture| u32_at(at as usize + picture * 16 + 8).map(|offset| offset as usize)).collect();
    }
    Vec::new()
}

/// ISO 21496-1's metadata, after its identifier: versions, flags, then fractions, big-endian.
fn parse(data: &[u8]) -> Option<Metadata> {
    let mut reader = Reader { data, position: 0 };
    if reader.u16()? != 0 {
        return None;
    }
    let _writer_version = reader.u16()?;
    let flags = reader.u8()?;
    let channels = if flags & 0x80 != 0 { 3 } else { 1 };
    let backward = flags & 0x04 != 0;
    let common = if flags & 0x08 != 0 { Some(reader.u32()?).filter(|denominator| *denominator != 0)? } else { 0 };
    let unsigned = |reader: &mut Reader| -> Option<f32> {
        let numerator = reader.u32()?;
        let denominator = if common != 0 { common } else { reader.u32()? };
        (denominator != 0).then(|| numerator as f32 / denominator as f32)
    };
    let signed = |reader: &mut Reader| -> Option<f32> {
        let numerator = reader.u32()? as i32;
        let denominator = if common != 0 { common } else { reader.u32()? };
        (denominator != 0).then(|| numerator as f32 / denominator as f32)
    };
    let base_headroom = unsigned(&mut reader)?;
    let alternate_headroom = unsigned(&mut reader)?;
    let mut metadata =
        Metadata { base_headroom, alternate_headroom, gain_min: [0.0; 3], gain_max: [0.0; 3], gamma: [1.0; 3], base_offset: [0.0; 3], alternate_offset: [0.0; 3], backward };
    for channel in 0..channels {
        metadata.gain_min[channel] = signed(&mut reader)?;
        metadata.gain_max[channel] = signed(&mut reader)?;
        metadata.gamma[channel] = unsigned(&mut reader)?;
        metadata.base_offset[channel] = signed(&mut reader)?;
        metadata.alternate_offset[channel] = signed(&mut reader)?;
    }
    for channel in channels..3 {
        metadata.gain_min[channel] = metadata.gain_min[0];
        metadata.gain_max[channel] = metadata.gain_max[0];
        metadata.gamma[channel] = metadata.gamma[0];
        metadata.base_offset[channel] = metadata.base_offset[0];
        metadata.alternate_offset[channel] = metadata.alternate_offset[0];
    }
    metadata.gamma.iter().all(|gamma| *gamma > 0.0).then_some(metadata)
}

struct Reader<'a> {
    data: &'a [u8],
    position: usize,
}

impl Reader<'_> {
    fn take<const N: usize>(&mut self) -> Option<[u8; N]> {
        let bytes = self.data.get(self.position..self.position + N)?.try_into().ok()?;
        self.position += N;
        Some(bytes)
    }

    fn u8(&mut self) -> Option<u8> {
        self.take::<1>().map(|bytes| bytes[0])
    }

    fn u16(&mut self) -> Option<u16> {
        self.take().map(u16::from_be_bytes)
    }

    fn u32(&mut self) -> Option<u32> {
        self.take().map(u32::from_be_bytes)
    }
}

/// The gain map's pixels: one value for all three channels, or one each.
pub enum Gain {
    Luma(image::GrayImage),
    Rgb(image::RgbImage),
}

impl Gain {
    fn size(&self) -> (u32, u32) {
        match self {
            Gain::Luma(image) => image.dimensions(),
            Gain::Rgb(image) => image.dimensions(),
        }
    }

    fn value(&self, x: u32, y: u32, channel: usize) -> f32 {
        f32::from(match self {
            Gain::Luma(image) => image.get_pixel(x, y)[0],
            Gain::Rgb(image) => image.get_pixel(x, y)[channel],
        })
    }

    /// The gain map's value at a point of the photo, 0 to 255, between its pixels where it is smaller.
    fn sample(&self, x: f32, y: f32, channel: usize) -> f32 {
        let (width, height) = self.size();
        let x = x.clamp(0.0, (width - 1) as f32);
        let y = y.clamp(0.0, (height - 1) as f32);
        let (left, top) = (x.floor() as u32, y.floor() as u32);
        let (right, bottom) = ((left + 1).min(width - 1), (top + 1).min(height - 1));
        let (across, down) = (x - left as f32, y - top as f32);
        let upper = self.value(left, top, channel) * (1.0 - across) + self.value(right, top, channel) * across;
        let lower = self.value(left, bottom, channel) * (1.0 - across) + self.value(right, bottom, channel) * across;
        upper * (1.0 - down) + lower * down
    }
}

/// Steps of the gain map's values the boost is computed at, between which it is looked up.
const STEPS: usize = 1024;

/// The SDR picture with the gain map applied in full: `(sdr + base offset) * 2^boost - alternate offset`, the boost
/// between the map's least and most by the gain map's value raised to 1/gamma.
pub fn apply(base: &image::RgbImage, gain: &Gain, metadata: &Metadata) -> HdrPicture {
    let (width, height) = base.dimensions();
    let (gain_width, gain_height) = gain.size();
    // sRGB's curve to linear light, for each 8-bit value.
    let linear: Vec<f32> = (0..256).map(|value| srgb_to_linear(value as f32 / 255.0)).collect();
    // The factor for each step of each channel's gain value.
    let factors: Vec<Vec<f32>> = (0..3)
        .map(|channel| {
            (0..=STEPS)
                .map(|step| {
                    let value = (step as f32 / STEPS as f32).powf(1.0 / metadata.gamma[channel]);
                    (metadata.gain_min[channel] + (metadata.gain_max[channel] - metadata.gain_min[channel]) * value).exp2()
                })
                .collect()
        })
        .collect();
    let mut rgba = Vec::with_capacity(width as usize * height as usize * 8);
    let (scale_x, scale_y) = (gain_width as f32 / width as f32, gain_height as f32 / height as f32);
    for y in 0..height {
        let gain_y = (y as f32 + 0.5) * scale_y - 0.5;
        for x in 0..width {
            let gain_x = (x as f32 + 0.5) * scale_x - 0.5;
            let pixel = base.get_pixel(x, y);
            let mut light = [0.0f32; 3];
            for channel in 0..3 {
                let step = (gain.sample(gain_x, gain_y, channel) / 255.0 * STEPS as f32).round() as usize;
                let factor = factors[channel][step.min(STEPS)];
                light[channel] = (linear[usize::from(pixel[channel])] + metadata.base_offset[channel]) * factor - metadata.alternate_offset[channel];
            }
            for value in to_bt2020(light) {
                rgba.extend_from_slice(&half(value.max(0.0)).to_ne_bytes());
            }
            rgba.extend_from_slice(&half(1.0).to_ne_bytes());
        }
    }
    HdrPicture { width, height, rgba }
}

fn srgb_to_linear(value: f32) -> f32 {
    if value <= 0.04045 {
        value / 12.92
    } else {
        ((value + 0.055) / 1.055).powf(2.4)
    }
}

/// Linear sRGB (BT.709 primaries) to BT.2020's (ITU-R BT.2087).
fn to_bt2020([red, green, blue]: [f32; 3]) -> [f32; 3] {
    [
        0.627_404 * red + 0.329_283 * green + 0.043_313 * blue,
        0.069_097 * red + 0.919_540 * green + 0.011_362 * blue,
        0.016_391 * red + 0.088_013 * green + 0.895_595 * blue,
    ]
}

/// A float as IEEE 754 half precision, rounded to nearest; past the largest half, infinity.
pub fn half(value: f32) -> u16 {
    if value.is_nan() {
        return 0x7E00;
    }
    let bits = value.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exponent = ((bits >> 23) & 0xFF) as i32 - 127 + 15;
    let mantissa = bits & 0x7F_FFFF;
    if exponent >= 31 {
        return sign | 0x7C00;
    }
    if exponent <= 0 {
        if exponent < -10 {
            return sign;
        }
        let mantissa = mantissa | 0x80_0000;
        let shift = (14 - exponent) as u32;
        let rounded = (mantissa >> shift) + ((mantissa >> (shift - 1)) & 1);
        return sign | rounded as u16;
    }
    let rounded = ((exponent as u32) << 10 | (mantissa >> 13)) + ((mantissa >> 12) & 1);
    // A carry out of the mantissa raises the exponent, as it should; past the largest it is infinity.
    sign | rounded.min(0x7C00) as u16
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Immich 4.0's preview of an HDR photo: an SDR JPEG with an ISO 21496-1 gain map, found through MPF.
    const PREVIEW: &[u8] = include_bytes!("../../../mac/Verso/Tests/Fixtures/hdr-preview.jpg");

    fn from_half(bits: u16) -> f32 {
        let sign = if bits & 0x8000 != 0 { -1.0 } else { 1.0 };
        let exponent = i32::from((bits >> 10) & 0x1F);
        let mantissa = f32::from(bits & 0x3FF);
        sign * match exponent {
            0 => mantissa * 2f32.powi(-24),
            31 => f32::INFINITY,
            _ => (1.0 + mantissa / 1024.0) * 2f32.powi(exponent - 15),
        }
    }

    #[test]
    fn halves_round_to_the_nearest_and_overflow_to_infinity() {
        assert_eq!(half(0.0), 0);
        assert_eq!(half(1.0), 0x3C00);
        assert_eq!(half(0.5), 0x3800);
        assert_eq!(half(-2.0), 0xC000);
        assert_eq!(half(65504.0), 0x7BFF);
        assert_eq!(half(1.0e6), 0x7C00);
        assert_eq!(half(6.0e-8), 0x0001, "the smallest subnormal");
        assert_eq!(half(1.0e-9), 0);
        for value in [0.001f32, 0.18, 0.7, 1.0 / 3.0, 3.7, 12.5, 203.0] {
            let back = from_half(half(value));
            assert!((back - value).abs() <= value * 0.0005, "{value} came back as {back}");
        }
    }

    #[test]
    fn immichs_preview_has_its_gain_map_and_headroom() {
        let (metadata, gain_map) = find(PREVIEW).expect("a gain map");
        assert!(gain_map.starts_with(&[0xFF, 0xD8, 0xFF]));
        assert_eq!(metadata.base_headroom, 0.0, "an SDR photo first");
        assert!(metadata.alternate_headroom > 1.0, "{metadata:?}");
        assert!(metadata.gain_max[0] > metadata.gain_min[0], "{metadata:?}");
        assert!(!metadata.backward);
    }

    #[test]
    fn the_hdr_picture_is_brighter_than_sdr_white_where_the_map_says() {
        let picture = decode(PREVIEW).expect("an HDR picture");
        let base = image::load_from_memory(PREVIEW).unwrap();
        assert_eq!((picture.width, picture.height), (base.width(), base.height()));
        assert_eq!(picture.rgba.len(), picture.width as usize * picture.height as usize * 8);
        let brightest = picture.rgba.as_chunks::<2>().0.iter().map(|bits| from_half(u16::from_ne_bytes(*bits))).fold(0.0f32, f32::max);
        assert!(brightest > 1.5, "its highlights go past SDR white: {brightest}");
        assert!(brightest.is_finite());
    }

    #[test]
    fn a_photo_without_a_gain_map_has_no_hdr_picture() {
        let mut jpeg = Vec::new();
        image::RgbImage::from_pixel(8, 8, image::Rgb([200, 100, 50])).write_to(&mut std::io::Cursor::new(&mut jpeg), image::ImageFormat::Jpeg).unwrap();
        assert!(find(&jpeg).is_none());
        assert!(decode(&jpeg).is_none());
        assert!(decode(b"not a picture").is_none());
        // Cut short anywhere, it is never read past its end.
        for length in [3, 40, 600, 900, 17_100, 17_200] {
            let _ = find(&PREVIEW[..length.min(PREVIEW.len())]);
        }
    }

    #[test]
    fn sdr_white_with_no_boost_stays_white_in_bt2020() {
        let base = image::RgbImage::from_pixel(2, 2, image::Rgb([255, 255, 255]));
        let gain = Gain::Luma(image::GrayImage::from_pixel(1, 1, image::Luma([0])));
        let metadata = Metadata {
            base_headroom: 0.0,
            alternate_headroom: 2.0,
            gain_min: [0.0; 3],
            gain_max: [2.0; 3],
            gamma: [1.0; 3],
            base_offset: [0.0; 3],
            alternate_offset: [0.0; 3],
            backward: false,
        };
        let white = apply(&base, &gain, &metadata);
        let first: Vec<f32> = white.rgba[..8].as_chunks::<2>().0.iter().map(|bits| from_half(u16::from_ne_bytes(*bits))).collect();
        for value in &first[..3] {
            assert!((value - 1.0).abs() < 0.002, "{first:?}");
        }
        let full = apply(&base, &Gain::Luma(image::GrayImage::from_pixel(1, 1, image::Luma([255]))), &metadata);
        let bright = from_half(u16::from_ne_bytes([full.rgba[0], full.rgba[1]]));
        assert!((bright - 4.0).abs() < 0.01, "two stops brighter: {bright}");
    }
}
