//! Boot splash: draws a PPM (P6) picture in the middle of the framebuffer and exits.
//! The screen around it is filled with the picture's top-left colour, so one small picture
//! fits every resolution. Usage: ruztpi-splash picture.ppm

use std::fs::{self, File, OpenOptions};
use std::io::{Seek, SeekFrom, Write};
use std::os::fd::AsRawFd;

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

/// The kernel's `fb_var_screeninfo`, up to and including the colour channels.
const VAR_WORDS: usize = 40;
const FBIOGET_VSCREENINFO: i32 = 0x4600;

extern "C" {
    // The request is `int` in musl and `unsigned long` in glibc; both are read as this value.
    fn ioctl(fd: i32, request: i32, ...) -> i32;
}

/// Size and pixel layout of the screen. Red and blue swap places between displays, so the
/// position of each channel has to come from the kernel.
#[derive(Clone, Copy)]
struct Screen {
    w: usize,
    h: usize,
    bytes: usize,
    /// Offset and length in bits of red, green and blue.
    rgb: [(u32, u32); 3],
}

fn screen(fb: &File) -> Option<Screen> {
    let mut v = [0u32; VAR_WORDS];
    // SAFETY: the descriptor is open and the kernel writes 160 bytes, the size of `v`.
    if unsafe { ioctl(fb.as_raw_fd(), FBIOGET_VSCREENINFO, v.as_mut_ptr()) } != 0 {
        return None;
    }
    let s = Screen {
        w: v[0] as usize,
        h: v[1] as usize,
        bytes: v[6] as usize / 8,
        rgb: [(v[8], v[9]), (v[11], v[12]), (v[14], v[15])],
    };
    let sane = s.rgb.iter().all(|&(at, len)| len <= 8 && at + len <= v[6]);
    ((s.bytes == 2 || s.bytes == 4) && sane).then_some(s)
}

/// One pixel in the framebuffer's own format.
fn pixel(c: &[u8], s: &Screen) -> [u8; 4] {
    let v = c.iter().zip(s.rgb).fold(0, |v, (&c, (at, len))| v | (u32::from(c) >> (8 - len)) << at);
    v.to_le_bytes()
}

/// Screen row `y` of the picture in the middle of the screen.
fn row(p: &Picture, s: &Screen, y: usize) -> Vec<u8> {
    let left = (s.w as isize - p.w as isize) / 2;
    let top = (s.h as isize - p.h as isize) / 2;
    let py = y as isize - top;
    let mut out = Vec::with_capacity(s.w * s.bytes);
    for x in 0..s.w {
        let px = x as isize - left;
        let inside = px >= 0 && py >= 0 && (px as usize) < p.w && (py as usize) < p.h;
        let at = if inside { (py as usize * p.w + px as usize) * 3 } else { 0 };
        out.extend_from_slice(&pixel(&p.rgb[at..at + 3], s)[..s.bytes]);
    }
    out
}

fn draw(path: &str) -> Option<()> {
    let picture = parse_ppm(&fs::read(path).ok()?)?;
    let mut fb = OpenOptions::new().write(true).open("/dev/fb0").ok()?;
    let s = screen(&fb)?;
    let stride: u64 = fs::read_to_string("/sys/class/graphics/fb0/stride").ok()?.trim().parse().ok()?;
    for y in 0..s.h {
        fb.seek(SeekFrom::Start(y as u64 * stride)).ok()?;
        fb.write_all(&row(&picture, &s, y)).ok()?;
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

    const RGB565: Screen = Screen { w: 4, h: 1, bytes: 2, rgb: [(11, 5), (5, 6), (0, 5)] };
    const XBGR: Screen = Screen { w: 2, h: 3, bytes: 4, rgb: [(0, 8), (8, 8), (16, 8)] };

    #[test]
    fn centres_and_fills_with_corner_colour() {
        let p = parse_ppm(b"P6\n# c\n2 1\n255\n\xff\x00\x00\x00\xff\x00").unwrap();
        assert_eq!(row(&p, &RGB565, 0), [0, 0xf8, 0, 0xf8, 0xe0, 0x07, 0, 0xf8]);
        assert_eq!(row(&p, &XBGR, 1), [255, 0, 0, 0, 0, 255, 0, 0]);
    }

    #[test]
    fn rejects_short_file() {
        assert!(parse_ppm(b"P6 2 2 255\n\x00").is_none());
    }
}
