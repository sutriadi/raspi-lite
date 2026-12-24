//! Boot splash: draws a PPM (P6) picture in the middle of the framebuffer and exits.
//! The screen around it is filled with the picture's top-left colour, so one small picture
//! fits every resolution. Usage: ruztpi-splash picture.ppm

use std::fs::{self, OpenOptions};
use std::io::{Seek, SeekFrom, Write};

struct Picture {
    w: usize,
    h: usize,
    rgb: Vec<u8>,
}

fn parse_ppm(d: &[u8]) -> Option<Picture> {
    let mut pos = 0;
    let mut fields = Vec::new();
    while fields.len() < 4 {
        while d.get(pos)?.is_ascii_whitespace() {
            pos += 1;
        }
        if d[pos] == b'#' {
            while *d.get(pos)? != b'\n' {
                pos += 1;
            }
            continue;
        }
        let start = pos;
        while !d.get(pos)?.is_ascii_whitespace() {
            pos += 1;
        }
        fields.push(std::str::from_utf8(&d[start..pos]).ok()?);
    }
    let (w, h): (usize, usize) = (fields[1].parse().ok()?, fields[2].parse().ok()?);
    if fields[0] != "P6" || fields[3] != "255" || w == 0 || h == 0 || w > 4096 || h > 4096 {
        return None;
    }
    let rgb = d.get(pos + 1..pos + 1 + w * h * 3)?.to_vec();
    Some(Picture { w, h, rgb })
}

/// One pixel in the framebuffer's format: RGB565 at 16 bits, XRGB8888 at 32.
fn pixel(c: &[u8], bytes: usize) -> [u8; 4] {
    let (r, g, b) = (c[0], c[1], c[2]);
    if bytes == 2 {
        let v = (u16::from(r >> 3) << 11) | (u16::from(g >> 2) << 5) | u16::from(b >> 3);
        let v = v.to_le_bytes();
        [v[0], v[1], 0, 0]
    } else {
        [b, g, r, 0xff]
    }
}

/// Screen row `y` of the picture centred on a screen of `sw` x `sh` pixels.
fn row(p: &Picture, sw: usize, sh: usize, y: usize, bytes: usize) -> Vec<u8> {
    let left = (sw as isize - p.w as isize) / 2;
    let top = (sh as isize - p.h as isize) / 2;
    let py = y as isize - top;
    let mut out = Vec::with_capacity(sw * bytes);
    for x in 0..sw {
        let px = x as isize - left;
        let inside = px >= 0 && py >= 0 && (px as usize) < p.w && (py as usize) < p.h;
        let at = if inside { (py as usize * p.w + px as usize) * 3 } else { 0 };
        out.extend_from_slice(&pixel(&p.rgb[at..at + 3], bytes)[..bytes]);
    }
    out
}

fn number(name: &str) -> Option<Vec<usize>> {
    let s = fs::read_to_string(format!("/sys/class/graphics/fb0/{name}")).ok()?;
    s.trim().split(',').map(|n| n.parse().ok()).collect()
}

fn draw(path: &str) -> Option<()> {
    let picture = parse_ppm(&fs::read(path).ok()?)?;
    let size = number("virtual_size")?;
    let (sw, sh) = (*size.first()?, *size.get(1)?);
    let bytes = *number("bits_per_pixel")?.first()? / 8;
    let stride = *number("stride")?.first()?;
    if !(bytes == 2 || bytes == 4) {
        return None;
    }
    let mut fb = OpenOptions::new().write(true).open("/dev/fb0").ok()?;
    for y in 0..sh {
        fb.seek(SeekFrom::Start((y * stride) as u64)).ok()?;
        fb.write_all(&row(&picture, sw, sh, y, bytes)).ok()?;
    }
    Some(())
}

fn main() {
    let path = std::env::args().nth(1).unwrap_or_default();
    // A splash that cannot be drawn must never hold up the boot.
    let _ = draw(&path);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn centres_and_fills_with_corner_colour() {
        let p = parse_ppm(b"P6\n# c\n2 1\n255\n\xff\x00\x00\x00\xff\x00").unwrap();
        assert_eq!(row(&p, 4, 1, 0, 2), [0, 0xf8, 0, 0xf8, 0xe0, 0x07, 0, 0xf8]);
        assert_eq!(row(&p, 2, 3, 1, 4), [0, 0, 255, 255, 0, 255, 0, 255]);
    }

    #[test]
    fn rejects_short_file() {
        assert!(parse_ppm(b"P6 2 2 255\n\x00").is_none());
    }
}
