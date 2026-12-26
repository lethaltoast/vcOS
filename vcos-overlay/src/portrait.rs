//! The only source DC is the foreground game client. This does not use a
//! desktop DC, CAPTUREBLT, files, the clipboard, or an external consumer.
use super::*;
use windows::Win32::Graphics::Gdi::{GetDC, ReleaseDC, StretchBlt, HDC, SRCCOPY};

fn crop(st: &HudState, w: i32, h: i32) -> Option<(i32, i32, i32)> {
    if !st.is_ped
        || !st.has_target
        || !st.active
        || !st.enabled
        || !st.in_game
        || !(0.003..=0.75).contains(&st.head_span)
        || !(0.0..=1.0).contains(&st.head_sx)
        || !(0.0..=1.0).contains(&st.head_sy)
        || w < 320
        || h < 240
    {
        return None;
    }
    let side = (st.head_span * h as f32).round().clamp(16.0, 320.0) as i32;
    let x = (st.head_sx * w as f32).round() as i32 - side / 2;
    let y = (st.head_sy * h as f32).round() as i32 - side / 2;
    (x >= 0 && y >= 0 && x + side <= w && y + side <= h).then_some((x, y, side))
}

/// The destination is the overlay DIB for this frame. Never cache a stale
/// portrait between targets or substitute pixels from elsewhere on failure.
#[allow(clippy::too_many_arguments)]
pub(super) unsafe fn draw(
    game: HWND,
    dc: HDC,
    bits: *mut u32,
    w: i32,
    h: i32,
    x: i32,
    y: i32,
    side: i32,
    st: &HudState,
) {
    let Some((sx, sy, src)) = crop(st, w, h) else {
        return;
    };
    if x < 0
        || y < 0
        || side < 16
        || x + side > w
        || y + side > h
        || game.0.is_null()
        || GetForegroundWindow() != game
        || IsIconic(game).as_bool()
    {
        return;
    }
    let mut pid = 0;
    GetWindowThreadProcessId(game, Some(&mut pid));
    if pid != GetCurrentProcessId() {
        return;
    }
    let client = GetDC(Some(game));
    if client.0.is_null() {
        return;
    }
    let copied = StretchBlt(
        dc,
        x,
        y,
        side,
        side,
        Some(client),
        sx,
        sy,
        src,
        src,
        SRCCOPY,
    )
    .as_bool();
    ReleaseDC(Some(game), client);
    let _ = GdiFlush();
    if !copied {
        return;
    }
    // Some exclusive/DXGI surfaces return an all-black success. Leave the
    // normal profiler card intact, with no thumbnail, on these runners.
    let mut signal = false;
    for row in y..y + side {
        let line = bits.add((row * w + x) as usize);
        if (0..side).any(|i| *line.add(i as usize) & 0x00f8f8f8 != 0) {
            signal = true;
            break;
        }
    }
    if !signal || GetForegroundWindow() != game {
        for row in y..y + side {
            std::ptr::write_bytes(bits.add((row * w + x) as usize), 0, side as usize);
        }
        return;
    }
    fix_alpha_rect(bits, w, h, x, y, side, side, 255);
    fill_rect_rgb(dc, x, y + side - 2, side, 2, CARD_ACCENT_COLOR);
    let _ = GdiFlush();
    fix_alpha_rect(bits, w, h, x, y + side - 2, side, 2, 255);
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn no_opt_in_no_crop_and_no_edge_or_stale_capture() {
        let mut st = HudState {
            is_ped: true,
            has_target: true,
            active: true,
            enabled: true,
            in_game: true,
            head_sx: 0.5,
            head_sy: 0.5,
            ..Default::default()
        };
        assert_eq!(crop(&st, 1920, 1080), None);
        st.head_span = 0.1;
        assert_eq!(crop(&st, 1920, 1080), Some((906, 486, 108)));
        for bad in [f32::NAN, -1.0, 0.001, 0.999, 2.0] {
            st.head_sx = bad;
            assert_eq!(crop(&st, 1920, 1080), None);
        }
        st.head_sx = 0.5;
        st.is_ped = false;
        assert_eq!(crop(&st, 1920, 1080), None);
        st.is_ped = true;
        st.active = false;
        assert_eq!(crop(&st, 1920, 1080), None);
    }
}
