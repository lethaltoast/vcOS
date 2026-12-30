//! vcOS profiler for VISE 0.9.10 on Windows x64.
//!
//! A click-through layered window follows the focused game client. The HUD
//! does not attach to the swap chain. Live portrait crops are opt-in.

mod profile_db;
mod vise_settings;

use std::collections::HashMap;
use std::ffi::{c_char, c_void, OsStr};
use std::os::windows::ffi::OsStrExt;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows::core::PCWSTR;
use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM};
use windows::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, CreateFontW, CreatePen, CreateSolidBrush, DeleteDC,
    DeleteObject, DrawTextW, Ellipse, FillRect, GdiFlush, LineTo, MoveToEx,
    SelectObject, SetBkMode, SetTextColor, GetStockObject, SYSTEM_FONT,
    BITMAPINFO, BITMAPINFOHEADER, BI_RGB, BLENDFUNCTION, CLIP_DEFAULT_PRECIS, DEFAULT_CHARSET,
    DEFAULT_PITCH, DIB_RGB_COLORS, DT_CALCRECT, DT_CENTER, DT_LEFT, DT_NOPREFIX, DT_SINGLELINE,
    DT_VCENTER, DT_WORDBREAK, FONT_QUALITY, FW_BOLD, FW_NORMAL, FW_SEMIBOLD, HGDIOBJ,
    OUT_DEFAULT_PRECIS, PS_SOLID, TRANSPARENT,
};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::GetCurrentProcessId;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetClientRect,
    GetForegroundWindow, GetWindowThreadProcessId, IsIconic, IsWindowVisible, PeekMessageW, RegisterClassW,
    SetWindowPos, ShowWindow, TranslateMessage, UpdateLayeredWindow,
    HWND_TOPMOST, MSG, PM_REMOVE, SWP_NOACTIVATE, SWP_SHOWWINDOW, SW_HIDE, SW_SHOWNOACTIVATE,
    ULW_ALPHA, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST,
    WS_EX_TRANSPARENT, WS_POPUP,
};

const VISE_OK: i32 = 0;
const MAX_EVENT_BYTES: usize = 16 * 1024;

// Watch Dogs 1 Profiler Theme (Win32 COLORREF is 0x00BBGGRR)
const CARD_BODY_COLOR: u32 = 0x001E1B18;   // dark translucent slate RGB(24, 27, 30)
const CARD_BODY_ALPHA: u8 = 224;
const CARD_HEADER_COLOR: u32 = 0x0026221E; // dark charcoal header RGB(30, 34, 38)
const CARD_HEADER_ALPHA: u8 = 236;
const CARD_ACCENT_COLOR: u32 = 0x00F5D826; // cyan RGB(38, 216, 245)
const CARD_FACT_BG_COLOR: u32 = 0x00F4F4F4;// crisp WD1 white fact bar
const CARD_FACT_BG_ALPHA: u8 = 246;
const CARD_NAME_TEXT_COLOR: u32 = 0x00FFFFFF;
const CARD_FACT_TEXT_COLOR: u32 = 0x00161616;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct ViseStrView {
    pub data: *const c_char,
    pub len: usize,
}

impl ViseStrView {
    const fn from_static(s: &'static str) -> Self {
        Self {
            data: s.as_ptr() as *const c_char,
            len: s.len(),
        }
    }
    fn from_str(s: &str) -> Self {
        Self {
            data: s.as_ptr() as *const c_char,
            len: s.len(),
        }
    }
    unsafe fn as_str(&self) -> &str {
        if self.data.is_null() || self.len == 0 || self.len > MAX_EVENT_BYTES {
            return "";
        }
        let slice = std::slice::from_raw_parts(self.data as *const u8, self.len);
        std::str::from_utf8(slice).unwrap_or("")
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ViseHandle {
    pub id: u32,
    pub generation: u32,
}

#[repr(C)]
pub struct VisePluginInfoV1 {
    pub size: u32,
    pub abi_major: u16,
    pub abi_minor: u16,
    pub name: ViseStrView,
    pub version: ViseStrView,
    pub author: ViseStrView,
}

#[repr(C)]
pub struct VisePauseEntryDescV1 {
    pub size: u32,
    pub flags: u32,
    pub label: ViseStrView,
    pub on_select: Option<unsafe extern "C" fn(*mut c_void, ViseHandle) -> i32>,
    pub on_command: Option<unsafe extern "C" fn(*mut c_void, ViseHandle, *const c_void) -> i32>,
    pub user: *mut c_void,
}

#[repr(C)]
pub struct ViseHostApiV1 {
    pub size: u32,
    pub abi_major: u16,
    pub abi_minor: u16,
    pub ctx: *mut c_void,
    pub log: Option<unsafe extern "C" fn(*mut c_void, i32, ViseStrView)>,
    pub register_tick: Option<
        unsafe extern "C" fn(
            *mut c_void,
            unsafe extern "C" fn(*mut c_void, f64),
            *mut c_void,
            *mut ViseHandle,
        ) -> i32,
    >,
    pub unregister_tick: Option<unsafe extern "C" fn(*mut c_void, ViseHandle) -> i32>,
    pub query_capability: *const c_void,
    pub register_ui: *const c_void,
    pub unregister_ui: *const c_void,
    // ABI 1.1
    pub invoke_native: *const c_void,
    pub invoke_interface: *const c_void,
    pub resolve_native_name: *const c_void,
    // ABI 1.2
    pub is_menu_open: *const c_void,
    pub target_image: *const c_void,
    // ABI 1.3
    pub subscribe_event: Option<
        unsafe extern "C" fn(
            *mut c_void,
            ViseStrView,
            unsafe extern "C" fn(*mut c_void, ViseStrView, ViseStrView),
            *mut c_void,
            *mut ViseHandle,
        ) -> i32,
    >,
    pub unsubscribe_event: Option<unsafe extern "C" fn(*mut c_void, ViseHandle) -> i32>,
    pub emit_event: Option<unsafe extern "C" fn(*mut c_void, ViseStrView, ViseStrView, u32) -> i32>,
    // ABI 1.4
    pub register_script: *const c_void,
    pub unregister_script: *const c_void,
    pub script_wait: *const c_void,
    pub register_hud: *const c_void,
    pub unregister_hud: *const c_void,
    pub register_key: *const c_void,
    pub unregister_key: *const c_void,
    // ABI 1.5
    pub register_pause_entry: Option<
        unsafe extern "C" fn(*mut c_void, *const VisePauseEntryDescV1, *mut ViseHandle) -> i32,
    >,
    pub unregister_pause_entry: Option<unsafe extern "C" fn(*mut c_void, ViseHandle) -> i32>,
    pub set_pause_page_active: *const c_void,
    pub return_to_pause_entry: *const c_void,
}

#[derive(Clone, Default)]
struct HudState {
    active: bool,
    enabled: bool,
    lt_locked: bool,
    line_on: bool,
    phone_valid: bool,
    phone_sx: f32,
    phone_sy: f32,
    has_target: bool,
    tx: f32,
    ty: f32,
    head_sx: f32,
    head_sy: f32,
    head_span: f32,
    is_ped: bool,
    remote: bool,
    detail: String,
    target_id: String,
    name: String,
    initials: String,
    fact: String,
    job_line: String,
    age_line: String,
    prompts: String,
    toast: String,
    debug_line: String,
    debug_on: bool,
    cash_popup: String,
    peers: Vec<(f32, f32, char)>,
    crypto_pct: u8,
    ui_scale: u8,
    crypto_ring: Vec<(f32, f32)>,
    in_game: bool,
    profile_category: String,
    excluded_model_hex: Option<String>,
    state_seq: u64,
    updated_at: Option<Instant>,
}

static HUD_STATE: Mutex<HudState> = Mutex::new(HudState {
    active: false,
    enabled: true,
    lt_locked: false,
    line_on: true,
    phone_valid: false,
    phone_sx: 0.0,
    phone_sy: 0.0,
    has_target: false,
    tx: 0.5,
    ty: 0.5,
    head_sx: 0.5,
    head_sy: 0.5,
    head_span: 0.0,
    is_ped: false,
    remote: false,
    detail: String::new(),
    target_id: String::new(),
    name: String::new(),
    initials: String::new(),
    fact: String::new(),
    job_line: String::new(),
    age_line: String::new(),
    prompts: String::new(),
    toast: String::new(),
    debug_line: String::new(),
    debug_on: false,
    cash_popup: String::new(),
    peers: Vec::new(),
    crypto_pct: 0,
    ui_scale: 100,
    crypto_ring: Vec::new(),
    in_game: false,
    profile_category: String::new(),
    excluded_model_hex: None,
    state_seq: 0,
    updated_at: None,
});

static PAINTED: AtomicBool = AtomicBool::new(false);
static OVERLAY: Mutex<Option<std::thread::JoinHandle<()>>> = Mutex::new(None);
static SOUNDS: Mutex<Vec<std::thread::JoinHandle<()>>> = Mutex::new(Vec::new());
static RUNNING: AtomicBool = AtomicBool::new(false);
static SUB_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle {
    id: 0,
    generation: 0,
});
static HOST_PTR: Mutex<usize> = Mutex::new(0);

static PROFILE_DB: OnceLock<profile_db::ProfileDb> = OnceLock::new();

fn get_profile_db() -> &'static profile_db::ProfileDb {
    PROFILE_DB.get_or_init(|| {
        let db = profile_db::ProfileDb::load_default();
        vise_log_msg(&format!(
            "vcos-overlay: loaded ProfileDb (M={}, F={}, L={}, models={})",
            db.male_names.len(),
            db.female_names.len(),
            db.last_names.len(),
            db.models.len()
        ));
        db
    })
}

fn parse_finite_coord(s: &str) -> Option<f32> {
    // Luau permits a small overscan margin during target transitions.
    s.trim().parse::<f32>().ok().filter(|v| (-0.05..=1.05).contains(v))
}

fn compute_debug_bar_width(dbg_len: usize, w: i32) -> Option<i32> {
    if w < 60 {
        return None;
    }
    let max_dw = (w - 40).max(20);
    let min_dw = 320.min(max_dw);
    let raw = (dbg_len.min(i32::MAX as usize / 8) as i32)
        .saturating_mul(7)
        .saturating_add(28);
    Some(raw.clamp(min_dw, max_dw))
}

fn parse_hud_payload(raw: &str, st: &mut HudState) -> bool {
    // VISE ABI 1.3 JSON-serializes string payloads with surrounding quotes: "\"1~1~...\""
    let trimmed = raw.trim().trim_matches('"');
    if trimmed.is_empty() || raw.len() > MAX_EVENT_BYTES {
        return false;
    }
    let parts: Vec<&str> = trimmed.split('~').take(31).collect();
    if parts.len() < 22 {
        return false;
    }
    st.active = parts[0] == "1";
    st.enabled = parts[1] == "1";
    st.lt_locked = parts[2] == "1";
    st.line_on = parts[3] == "1";
    st.phone_valid = parts[4] == "1";
    let psx = parse_finite_coord(parts[5]);
    let psy = parse_finite_coord(parts[6]);
    if let (Some(x), Some(y)) = (psx, psy) {
        st.phone_sx = x;
        st.phone_sy = y;
    } else {
        st.phone_valid = false;
        st.phone_sx = psx.unwrap_or(0.0);
        st.phone_sy = psy.unwrap_or(0.0);
    }
    st.has_target = parts[7] == "1";
    let tx_opt = parse_finite_coord(parts[8]);
    let ty_opt = parse_finite_coord(parts[9]);
    if let (Some(x), Some(y)) = (tx_opt, ty_opt) {
        st.tx = x;
        st.ty = y;
    } else {
        st.has_target = false;
        st.tx = tx_opt.unwrap_or(0.5);
        st.ty = ty_opt.unwrap_or(0.5);
    }
    let head_x = parse_finite_coord(parts[10]);
    let head_y = parse_finite_coord(parts[11]);
    st.head_sx = head_x.unwrap_or(st.tx);
    st.head_sy = head_y.unwrap_or(st.ty);
    st.is_ped = parts[13].starts_with("PED:");
    st.head_span = if st.is_ped && head_x.is_some() && head_y.is_some() {
        parts.get(28).and_then(|s| parse_finite_coord(s)).unwrap_or(0.0)
    } else {
        0.0
    };
    st.detail = parts.get(29).unwrap_or(&"").chars().take(48).collect();
    st.remote = parts.get(30) == Some(&"1");
    if st.remote {
        st.line_on = false;
        st.lt_locked = false;
    }
    st.target_id.clear();
    st.target_id.push_str(parts[12]);

    st.excluded_model_hex = None;
    st.profile_category.clear();

    // If `parts[13]` starts with "PED:" (format "PED:<is_male>:<model_hex>:<dist_m>"),
    // resolve rich profile from the user's thousands of names/occupations/updates in Rust!
    if let Some(rest) = parts[13].strip_prefix("PED:") {
        let meta: Vec<&str> = rest.split(':').collect();
        let is_male = meta.first().map(|s| *s == "1").unwrap_or(true);
        let model_hex = meta.get(1).copied().unwrap_or("0");
        let dist_s = meta.get(2).copied().unwrap_or("0m");
        let model_u64 = u64::from_str_radix(model_hex.trim_start_matches("0x").trim_start_matches("0X"), 16).unwrap_or(0);
        let seed: u64 = parts[12].parse().unwrap_or(1);
        let db = get_profile_db();
        let prof = db.generate(seed, model_u64, is_male);
        st.profile_category = prof.category;
        if prof.excluded {
            st.has_target = false;
            st.name.clear();
            st.excluded_model_hex = Some(format!("{:016X}", model_u64));
        } else {
            st.name = prof.name;
            st.initials.clear();
            st.fact = prof.fact;
            st.job_line = prof.job_line;
            st.age_line = format!("{}  |  {}", prof.age_income, dist_s);
        }
    } else {
        st.name.clear();
        st.name.push_str(parts[13]);
        st.initials.clear();
        st.initials.push_str(parts[14]);
        st.fact.clear();
        st.fact.push_str(parts[15]);
        st.job_line.clear();
        st.job_line.push_str(parts[16]);
        st.age_line.clear();
        st.age_line.push_str(parts[17]);
        let name_upper = st.name.to_ascii_uppercase();
        st.profile_category = if name_upper.contains("VEHICLE") || name_upper.contains("TELEMETRY UNIT") {
            "Vehicle".to_string()
        } else if name_upper.starts_with("CCTV") {
            "CCTV".to_string()
        } else if name_upper.contains("ATM") {
            "ATM".to_string()
        } else {
            "Entity".to_string()
        };
    }

    st.prompts.clear();
    st.prompts.push_str(parts[18]);
    st.toast.clear();
    st.toast.push_str(parts[19]);
    st.debug_on = parts[20] == "1";
    st.debug_line.clear();
    st.debug_line.push_str(parts[21]);
    st.cash_popup.clear();
    if parts.len() >= 23 {
        st.cash_popup.push_str(parts[22]);
    }
    st.peers.clear();
    if let Some(peers_raw) = parts.get(23) {
        for entry in peers_raw.split(';') {
            if st.peers.len() >= 16 {
                break;
            }
            let entry = entry.trim();
            if entry.is_empty() {
                continue;
            }
            let mut cols = entry.split(',');
            let (Some(sx_s), Some(sy_s), Some(kind_s)) = (cols.next(), cols.next(), cols.next()) else {
                continue;
            };
            if cols.next().is_some() {
                continue;
            }
            let (Some(sx), Some(sy)) = (parse_finite_coord(sx_s), parse_finite_coord(sy_s)) else {
                continue;
            };
            let Some(kind) = kind_s.trim().chars().next() else {
                continue;
            };
            st.peers.push((sx, sy, kind));
        }
    }
    st.crypto_pct = parts.get(24).and_then(|s| s.parse::<u8>().ok()).unwrap_or(0).min(100);
    st.crypto_ring.clear();
    if let Some(ring_raw) = parts.get(25) {
        for entry in ring_raw.split(';') {
            if st.crypto_ring.len() >= 24 {
                break;
            }
            let entry = entry.trim();
            if entry.is_empty() {
                continue;
            }
            let mut cols = entry.split(',');
            let (Some(sx_s), Some(sy_s)) = (cols.next(), cols.next()) else { continue };
            if let (Some(sx), Some(sy)) = (parse_finite_coord(sx_s), parse_finite_coord(sy_s)) {
                st.crypto_ring.push((sx, sy));
            }
        }
    }
    st.in_game = parts.get(26).map(|s| *s == "1").unwrap_or(true);
    st.ui_scale = parts.get(27).and_then(|s| s.parse::<u8>().ok()).unwrap_or(100).clamp(70, 145);
    st.state_seq = st.state_seq.wrapping_add(1);
    st.updated_at = Some(Instant::now());
    true
}

static LOGGED_FIRST_EVENT: AtomicBool = AtomicBool::new(false);
static LOGGED_FIRST_ACTIVE: AtomicBool = AtomicBool::new(false);
static LOGGED_GAME_HWND: AtomicBool = AtomicBool::new(false);

struct DiagLogTracker {
    last_target_key: String,
    excluded_logged: HashMap<String, Instant>,
}

static DIAG_LOG_TRACKER: OnceLock<Mutex<DiagLogTracker>> = OnceLock::new();

fn diag_log_tracker() -> &'static Mutex<DiagLogTracker> {
    DIAG_LOG_TRACKER.get_or_init(|| {
        Mutex::new(DiagLogTracker {
            last_target_key: String::new(),
            excluded_logged: HashMap::new(),
        })
    })
}

fn log_hud_transitions(st: &HudState) {
    let Ok(mut tr) = diag_log_tracker().lock() else {
        return;
    };
    if let Some(ref hex) = st.excluded_model_hex {
        let now = Instant::now();
        let should_log = tr
            .excluded_logged
            .get(hex)
            .map(|&prev| now.duration_since(prev) >= Duration::from_secs(30))
            .unwrap_or(true);
        if should_log {
            if tr.excluded_logged.len() >= 64 {
                tr.excluded_logged.clear();
            }
            tr.excluded_logged.insert(hex.clone(), now);
            vise_log_msg(&format!("vcos-overlay: excluded model 0x{}", hex));
        }
    }
    if st.active && st.has_target {
        let key = format!("{}|{}|{}", st.target_id, st.name, st.profile_category);
        if key != tr.last_target_key {
            tr.last_target_key = key;
            let cat = if st.profile_category.is_empty() {
                "Default"
            } else {
                st.profile_category.as_str()
            };
            vise_log_msg(&format!("vcos-overlay: profile '{}' ({})", st.name, cat));
        }
    } else if !tr.last_target_key.is_empty() {
        tr.last_target_key.clear();
    }
}

fn vise_log_msg(msg: &str) {
    let ptr = *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner());
    if ptr != 0 {
        unsafe {
            let h = &*(ptr as *const ViseHostApiV1);
            if let Some(log) = h.log {
                log(h.ctx, 2, ViseStrView::from_str(msg));
            }
        }
    }
}

/// Tilde-delimited (~) ultra-fast payload from `vcos.luau` (23+ fields, JSON-quote safe)
unsafe extern "C" fn on_vcos_hud_event(
    _user: *mut c_void,
    _name: ViseStrView,
    payload: ViseStrView,
) {
    let raw = payload.as_str();
    let transition_snap = if let Ok(mut st) = HUD_STATE.lock() {
        if parse_hud_payload(raw, &mut st) {
            if !LOGGED_FIRST_EVENT.swap(true, Ordering::Relaxed) {
                vise_log_msg("vcos-overlay: received first vcos:hud payload from vcos.luau");
            }
            if st.active && !LOGGED_FIRST_ACTIVE.swap(true, Ordering::Relaxed) {
                vise_log_msg("vcos-overlay: HUD ACTIVE=true received");
            }
            Some(st.clone())
        } else {
            None
        }
    } else {
        None
    };
    if let Some(st) = transition_snap {
        log_hud_transitions(&st);
        // Confirm actual paints on the script thread. If the overlay stops,
        // Luau resumes its in-game fallback automatically after two seconds.
        if PAINTED.swap(false, Ordering::AcqRel) {
            let ptr = *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner());
            if ptr != 0 {
                let h = &*(ptr as *const ViseHostApiV1);
                if let Some(emit) = h.emit_event {
                    emit(h.ctx,ViseStrView::from_static("vcos:renderer"),ViseStrView::from_static("true"),0);
                }
            }
        }
    }
}

fn wide(s: &str) -> Vec<u16> {
    OsStr::new(s).encode_wide().chain(std::iter::once(0)).collect()
}

// Only the foreground game window qualifies. Avoid enumerating unrelated
// windows each frame or leaving a stale layer visible after a focus change.
fn find_game_window(overlay: HWND) -> Option<HWND> {
    unsafe {
        let hwnd = GetForegroundWindow();
        if hwnd.0.is_null() || hwnd == overlay || !IsWindowVisible(hwnd).as_bool()
            || IsIconic(hwnd).as_bool()
        {
            return None;
        }
        let mut pid = 0;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        if pid != GetCurrentProcessId() {
            return None;
        }
        let ex_style = windows::Win32::UI::WindowsAndMessaging::GetWindowLongW(
            hwnd, windows::Win32::UI::WindowsAndMessaging::GWL_EXSTYLE,
        ) as u32;
        (ex_style & (WS_EX_TRANSPARENT.0 | WS_EX_LAYERED.0) == 0).then_some(hwnd)
    }
}

// DIB offsets use i32 rows and columns. Reject impossible or oversized client
// rectangles before allocating a bitmap or computing its pixel count.
fn surface_len(w: i32, h: i32) -> Option<usize> {
    if !(640..=32768).contains(&w) || !(360..=16384).contains(&h) {
        return None;
    }
    let len = w.checked_mul(h)?;
    (len <= 64 * 1024 * 1024).then_some(len as usize)
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    DefWindowProcW(hwnd, msg, wparam, lparam)
}

fn draw_text_line(hdc: windows::Win32::Graphics::Gdi::HDC, x: i32, y: i32, w: i32, h: i32, text: &str, rgb: u32) {
    unsafe {
        SetTextColor(hdc, COLORREF(rgb));
        let mut r = RECT { left: x, top: y, right: x + w, bottom: y + h };
        let mut buf = wide(text);
        let n = buf.len().saturating_sub(1);
        DrawTextW(hdc, &mut buf[..n], &mut r, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
    }
}

/// Draws a single line of text with a soft 1px dark stroke for high contrast over any world background
fn draw_text_stroked(hdc: windows::Win32::Graphics::Gdi::HDC, x: i32, y: i32, w: i32, h: i32, text: &str, rgb: u32) {
    for (ox, oy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
        draw_text_line(hdc, x + ox, y + oy, w, h, text, 0x00101010);
    }
    draw_text_line(hdc, x, y, w, h, text, rgb);
}

/// Draw a radial cooldown greyout overlay directly onto the circular button glyph in `dib_bits`
/// (`frac` in 0..=1 = remaining cooldown fraction; sweeps clockwise from 12 o'clock).
unsafe fn draw_radial_cooldown_dib(
    dib_bits: *mut u32,
    w: i32,
    h: i32,
    cx: f32,
    cy: f32,
    rad: f32,
    frac: f32,
) {
    if dib_bits.is_null() || w <= 0 || h <= 0 || frac <= 0.005 {
        return;
    }
    let Some(len) = (w as usize).checked_mul(h as usize) else {
        return;
    };
    let slice = std::slice::from_raw_parts_mut(dib_bits, len);
    let sweep = frac.clamp(0.0, 1.0) * std::f32::consts::TAU;
    let x0 = (cx - rad - 1.5).floor().max(0.0) as i32;
    let y0 = (cy - rad - 1.5).floor().max(0.0) as i32;
    let x1 = (cx + rad + 1.5).ceil().min((w - 1) as f32) as i32;
    let y1 = (cy + rad + 1.5).ceil().min((h - 1) as f32) as i32;

    for py in y0..=y1 {
        let row_off = (py as usize) * (w as usize);
        let dy = (py as f32 + 0.5) - cy;
        for px in x0..=x1 {
            let dx = (px as f32 + 0.5) - cx;
            let dist = (dx * dx + dy * dy).sqrt();
            if dist > rad + 0.5 {
                continue;
            }
            // Clockwise angle from 12 o'clock (-PI/2): 0 at top, TAU full circle
            let mut ang = dy.atan2(dx) + std::f32::consts::FRAC_PI_2;
            if ang < 0.0 {
                ang += std::f32::consts::TAU;
            }
            let in_wedge = ang <= sweep;
            let cov = (rad + 0.5 - dist).clamp(0.0, 1.0);
            let idx = row_off + (px as usize);
            let dst = slice[idx];
            // Dark semi-opaque radial greyout on remaining wedge; subtle dim on recovered arc
            let ov = if in_wedge {
                RgbaPremul {
                    r: 32.0 * 0.72 * cov,
                    g: 34.0 * 0.72 * cov,
                    b: 38.0 * 0.72 * cov,
                    a: 0.72 * cov,
                }
            } else {
                RgbaPremul {
                    r: 90.0 * 0.25 * cov,
                    g: 94.0 * 0.25 * cov,
                    b: 100.0 * 0.25 * cov,
                    a: 0.25 * cov,
                }
            };
            slice[idx] = blend_premul_over_pixel(dst, ov);
        }
    }
}

/// GTA VI-style monochrome white-circle button glyph with dark outer stroke + stroked label
/// Supports optional radial cooldown greyout (`cd_rem > 0.05`) and greyed-out countdown text.
#[allow(clippy::too_many_arguments)]
fn draw_gamepad_badge(
    hdc: windows::Win32::Graphics::Gdi::HDC,
    dib_bits: *mut u32,
    w: i32,
    h: i32,
    x: i32,
    y: i32,
    letter: &str,
    _bg_rgb: u32,
    label: &str,
    scale: f32,
    cd_rem: f32,
    cd_tot: f32,
) -> i32 {
    unsafe {
        let sc = scale.clamp(0.5, 3.75);
        let d = (17.0 * sc).round() as i32;
        let top_off = (2.0 * sc).round() as i32;
        let on_cd = cd_rem > 0.05 && cd_tot > 0.0;
        let is_crypto = label.contains("Crypto");
        let is_mission = label.contains("Hack Credentials") || label.contains("Tap Signal") || label.contains("Hacking");
        let circle_rgb = if on_cd { 0x00A6A6A6 } else if is_mission { 0x00FFCC33 } else if is_crypto { 0x0028D0FF } else { 0x00F6F6F6 };
        let letter_rgb = if on_cd { 0x00303030 } else { 0x00141414 };
        let text_rgb = if on_cd { 0x00969696 } else if is_mission { 0x00FFCC33 } else if is_crypto { 0x0028D0FF } else { 0x00FFFFFF };

        let br = CreateSolidBrush(COLORREF(circle_rgb));
        let pen = CreatePen(PS_SOLID, (2.0 * sc).round().max(1.0) as i32, COLORREF(0x00181818));
        let old_b = SelectObject(hdc, HGDIOBJ(br.0));
        let old_p = SelectObject(hdc, HGDIOBJ(pen.0));
        let _ = Ellipse(hdc, x, y + top_off, x + d, y + top_off + d);
        SelectObject(hdc, old_b);
        SelectObject(hdc, old_p);
        let _ = DeleteObject(HGDIOBJ(br.0));
        let _ = DeleteObject(HGDIOBJ(pen.0));

        SetTextColor(hdc, COLORREF(letter_rgb));
        let mut r = RECT { left: x, top: y + top_off, right: x + d, bottom: y + top_off + d };
        let mut lbuf = wide(letter);
        let ln = lbuf.len().saturating_sub(1);
        DrawTextW(hdc, &mut lbuf[..ln], &mut r, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

        if on_cd {
            let _ = GdiFlush();
            let rad = (d as f32) * 0.5;
            let cx = x as f32 + rad;
            let cy = (y + top_off) as f32 + rad;
            draw_radial_cooldown_dib(dib_bits, w, h, cx, cy, rad, cd_rem / cd_tot);
        }

        let gap = (5.0 * sc).round() as i32;
        let lw = ((label.len() as f32 * 8.5 + 20.0) * sc).round().max(52.0 * sc) as i32;
        let lh = (21.0 * sc).round() as i32;
        draw_text_stroked(hdc, x + d + gap, y, lw, lh, label, text_rgb);
        x + d + gap + lw
    }
}

/// Draws up to 2 wrapped lines of text inside a fixed-height box, vertically centered if it fits on 1 line
fn draw_wrapped_centered(
    hdc: windows::Win32::Graphics::Gdi::HDC,
    x: i32,
    y: i32,
    w: i32,
    box_h: i32,
    text: &str,
    rgb: u32,
) {
    unsafe {
        SetTextColor(hdc, COLORREF(rgb));
        let mut buf = wide(text);
        let n = buf.len().saturating_sub(1);
        let mut calc = RECT { left: x, top: y, right: x + w, bottom: y + box_h };
        let measured_h = DrawTextW(hdc, &mut buf[..n], &mut calc, DT_LEFT | DT_WORDBREAK | DT_NOPREFIX | DT_CALCRECT);
        let draw_y = if measured_h < box_h {
            y + (box_h - measured_h) / 2
        } else {
            y
        };
        let mut r = RECT { left: x, top: draw_y, right: x + w, bottom: y + box_h };
        DrawTextW(hdc, &mut buf[..n], &mut r, DT_LEFT | DT_WORDBREAK | DT_NOPREFIX);
    }
}

fn fill_rect_rgb(hdc: windows::Win32::Graphics::Gdi::HDC, x: i32, y: i32, w: i32, h: i32, rgb: u32) {
    if w <= 0 || h <= 0 {
        return;
    }
    unsafe {
        let br = CreateSolidBrush(COLORREF(rgb));
        let r = RECT {
            left: x,
            top: y,
            right: x.saturating_add(w),
            bottom: y.saturating_add(h),
        };
        FillRect(hdc, &r, br);
        let _ = DeleteObject(HGDIOBJ(br.0));
    }
}

/// Set premultiplied alpha on every pixel inside a solid rectangle in the 32-bit DIB
#[allow(clippy::too_many_arguments)] // DIB geometry, affected rectangle and opacity.
unsafe fn fix_alpha_rect(bits: *mut u32, stride_w: i32, h: i32, rx: i32, ry: i32, rw: i32, rh: i32, alpha: u8) {
    if rw <= 0 || rh <= 0 || stride_w <= 0 || h <= 0 {
        return;
    }
    let x0 = rx.clamp(0, stride_w);
    let y0 = ry.clamp(0, h);
    let x1 = rx.saturating_add(rw).clamp(0, stride_w);
    let y1 = ry.saturating_add(rh).clamp(0, h);
    let a = alpha as u32;
    for y in y0..y1 {
        let row = bits.add((y * stride_w) as usize);
        for x in x0..x1 {
            let px = *row.add(x as usize);
            let r = ((px >> 16) & 0xFF) * a / 255;
            let g = ((px >> 8) & 0xFF) * a / 255;
            let b = (px & 0xFF) * a / 255;
            *row.add(x as usize) = (a << 24) | (r << 16) | (g << 8) | b;
        }
    }
}

unsafe fn fix_alpha_nonzero_rect(
    bits: *mut u32,
    stride_w: i32,
    h: i32,
    rx: i32,
    ry: i32,
    rw: i32,
    rh: i32,
) {
    if rw <= 0 || rh <= 0 || stride_w <= 0 || h <= 0 {
        return;
    }
    let x0 = rx.clamp(0, stride_w);
    let y0 = ry.clamp(0, h);
    let x1 = rx.saturating_add(rw).clamp(0, stride_w);
    let y1 = ry.saturating_add(rh).clamp(0, h);
    for y in y0..y1 {
        let row = bits.add((y * stride_w) as usize);
        for x in x0..x1 {
            let px = *row.add(x as usize);
            if (px & 0x00FFFFFF) != 0 && (px >> 24) == 0 {
                *row.add(x as usize) = 0xFF000000 | px;
            }
        }
    }
}

#[derive(Clone, Copy, Default)]
struct RgbaPremul {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

impl RgbaPremul {
    #[inline]
    fn from_rgb_u8(r: u8, g: u8, b: u8, a: f32) -> Self {
        let alpha = a.clamp(0.0, 1.0);
        Self {
            r: (r as f32 / 255.0) * alpha,
            g: (g as f32 / 255.0) * alpha,
            b: (b as f32 / 255.0) * alpha,
            a: alpha,
        }
    }

    #[inline]
    fn over(self, dst: Self) -> Self {
        let inv = 1.0 - self.a;
        Self {
            r: self.r + dst.r * inv,
            g: self.g + dst.g * inv,
            b: self.b + dst.b * inv,
            a: self.a + dst.a * inv,
        }
    }

    #[inline]
    fn add(self, other: Self) -> Self {
        Self {
            r: self.r + other.r,
            g: self.g + other.g,
            b: self.b + other.b,
            a: self.a + other.a,
        }
    }

    #[inline]
    fn scale(self, s: f32) -> Self {
        Self {
            r: self.r * s,
            g: self.g * s,
            b: self.b * s,
            a: self.a * s,
        }
    }
}

#[inline]
fn sdf_coverage(dist: f32, aa_width: f32) -> f32 {
    (0.5 - dist / aa_width).clamp(0.0, 1.0)
}

#[inline]
fn sdf_circle(px: f32, py: f32, cx: f32, cy: f32, r: f32) -> f32 {
    (px - cx).hypot(py - cy) - r
}

#[inline]
fn sdf_rounded_box(px: f32, py: f32, cx: f32, cy: f32, half_w: f32, half_h: f32, r: f32) -> f32 {
    let qx = (px - cx).abs() - (half_w - r);
    let qy = (py - cy).abs() - (half_h - r);
    qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - r
}

#[inline]
fn sdf_segment(px: f32, py: f32, ax: f32, ay: f32, bx: f32, by: f32) -> f32 {
    let pax = px - ax;
    let pay = py - ay;
    let bax = bx - ax;
    let bay = by - ay;
    let denom = bax * bax + bay * bay;
    let h = if denom > 1e-8 {
        ((pax * bax + pay * bay) / denom).clamp(0.0, 1.0)
    } else {
        0.0
    };
    (pax - bax * h).hypot(pay - bay * h)
}

#[inline]
fn sdf_arc(px: f32, py: f32, cx: f32, cy: f32, r: f32, mid_ang: f32, half_ap: f32) -> f32 {
    let dx = px - cx;
    let dy = py - cy;
    let ca = mid_ang.cos();
    let sa = mid_ang.sin();
    let lx = dx * ca + dy * sa;
    let ly = (-dx * sa + dy * ca).abs();
    let sc_x = half_ap.cos();
    let sc_y = half_ap.sin();
    if lx * sc_y > ly * sc_x {
        (lx.hypot(ly) - r).abs()
    } else {
        (lx - r * sc_x).hypot(ly - r * sc_y)
    }
}

#[inline]
fn blend_premul_over_pixel(dst_px: u32, src: RgbaPremul) -> u32 {
    if src.a <= 0.0 {
        return dst_px;
    }
    let da = ((dst_px >> 24) & 0xFF) as f32 / 255.0;
    let dr = ((dst_px >> 16) & 0xFF) as f32 / 255.0;
    let dg = ((dst_px >> 8) & 0xFF) as f32 / 255.0;
    let db = (dst_px & 0xFF) as f32 / 255.0;
    let inv = 1.0 - src.a.clamp(0.0, 1.0);
    let oa = (src.a + da * inv).clamp(0.0, 1.0);
    let or = (src.r + dr * inv).clamp(0.0, oa);
    let og = (src.g + dg * inv).clamp(0.0, oa);
    let ob = (src.b + db * inv).clamp(0.0, oa);
    let a_u8 = (oa * 255.0 + 0.5).clamp(0.0, 255.0) as u32;
    let r_u8 = (or * 255.0 + 0.5).clamp(0.0, a_u8 as f32) as u32;
    let g_u8 = (og * 255.0 + 0.5).clamp(0.0, a_u8 as f32) as u32;
    let b_u8 = (ob * 255.0 + 0.5).clamp(0.0, a_u8 as f32) as u32;
    (a_u8 << 24) | (r_u8 << 16) | (g_u8 << 8) | b_u8
}

#[inline]
fn paint_layer(cur: RgbaPremul, dist: f32, r: u8, g: u8, b: u8, max_alpha: f32, aa_w: f32) -> RgbaPremul {
    let cov = sdf_coverage(dist, aa_w) * max_alpha;
    if cov <= 0.0 {
        cur
    } else {
        RgbaPremul::from_rgb_u8(r, g, b, cov).over(cur)
    }
}

fn sample_emotion_subpixel(fx: f32, fy: f32, size: f32, variant: u8) -> RgbaPremul {
    // Normalize coordinates onto a 30x30 design grid so any size scales cleanly
    let s = size / 30.0;
    let x = fx / s;
    let y = fy / s;
    let aa_w = 0.28;

    let (fr, fg, fb) = match variant {
        0 => (255, 224, 108), // Happy: warm sunny yellow
        1 => (140, 184, 240), // Sad: soft periwinkle blue
        2 => (240, 92, 92),   // Angry: bold coral crimson
        3 => (220, 160, 232), // Sleepy: pastel lavender
        _ => (152, 232, 196), // Scared: pale mint teal
    };
    let (ir, ig, ib) = (20u8, 20u8, 20u8);
    let (wr, wg, wb) = (250u8, 250u8, 250u8);

    let cx = 15.0;
    let cy = 15.0;
    let face_d = sdf_circle(x, y, cx, cy, 12.0);
    let mut col = RgbaPremul::default();
    col = paint_layer(col, face_d, fr, fg, fb, 1.0, aa_w);
    col = paint_layer(col, face_d.abs() - 0.95, ir, ig, ib, 1.0, aa_w);

    match variant {
        0 => {
            // HAPPY: bright round eyes + cheerful wide smile
            let e_l = sdf_circle(x, y, 10.5, 12.5, 1.6);
            let e_r = sdf_circle(x, y, 19.5, 12.5, 1.6);
            let smile = sdf_arc(x, y, 15.0, 14.5, 6.2, std::f32::consts::FRAC_PI_2, 1.02) - 0.95;
            col = paint_layer(col, e_l.min(e_r).min(smile), ir, ig, ib, 1.0, aa_w);
        }
        1 => {
            // SAD: angled worried brows + eyes + sky-cyan teardrop + frown
            let b_l = sdf_segment(x, y, 8.5, 10.2, 12.2, 8.6) - 0.72;
            let b_r = sdf_segment(x, y, 21.5, 10.2, 17.8, 8.6) - 0.72;
            let e_l = sdf_circle(x, y, 10.5, 13.0, 1.55);
            let e_r = sdf_circle(x, y, 19.5, 13.0, 1.55);
            let frown = sdf_arc(x, y, 15.0, 22.8, 5.2, -std::f32::consts::FRAC_PI_2, 0.92) - 0.85;
            col = paint_layer(col, b_l.min(b_r).min(e_l).min(e_r).min(frown), ir, ig, ib, 1.0, aa_w);
            let tear = sdf_circle(x, y, 21.3, 16.7, 1.45);
            col = paint_layer(col, tear, 112, 234, 255, 1.0, aa_w);
        }
        2 => {
            // ANGRY: sharp V-brows + fierce eyes + gritted white teeth bar
            let b_l = sdf_segment(x, y, 8.2, 8.5, 12.8, 10.8) - 0.82;
            let b_r = sdf_segment(x, y, 21.8, 8.5, 17.2, 10.8) - 0.82;
            let e_l = sdf_circle(x, y, 10.5, 13.2, 1.55);
            let e_r = sdf_circle(x, y, 19.5, 13.2, 1.55);
            col = paint_layer(col, b_l.min(b_r).min(e_l).min(e_r), ir, ig, ib, 1.0, aa_w);
            let teeth = sdf_rounded_box(x, y, 15.0, 19.6, 5.2, 2.2, 1.0);
            col = paint_layer(col, teeth, wr, wg, wb, 1.0, aa_w);
            let teeth_out = (teeth.abs() - 0.62).min(sdf_segment(x, y, 10.2, 19.6, 19.8, 19.6) - 0.52);
            col = paint_layer(col, teeth_out, ir, ig, ib, 1.0, aa_w);
        }
        3 => {
            // SLEEPY: heavy flat closed eyelids + small yawn O mouth
            let l_l = sdf_segment(x, y, 8.3, 12.6, 12.5, 13.2) - 0.82;
            let l_r = sdf_segment(x, y, 17.5, 13.2, 21.7, 12.6) - 0.82;
            let yawn = sdf_circle(x, y, 15.0, 19.5, 2.15);
            col = paint_layer(col, l_l.min(l_r).min(yawn), ir, ig, ib, 1.0, aa_w);
        }
        _ => {
            // SCARED: wide white eyes with pinpoint pupils + open gasping mouth
            let w_l = sdf_circle(x, y, 10.5, 12.5, 2.55);
            let w_r = sdf_circle(x, y, 19.5, 12.5, 2.55);
            let eyes_w = w_l.min(w_r);
            col = paint_layer(col, eyes_w, wr, wg, wb, 1.0, aa_w);
            let eyes_out = eyes_w.abs() - 0.55;
            let p_l = sdf_circle(x, y, 10.5, 12.5, 0.95);
            let p_r = sdf_circle(x, y, 19.5, 12.5, 0.95);
            let mouth = sdf_rounded_box(x, y, 15.0, 19.8, 2.35, 2.95, 2.15);
            col = paint_layer(col, eyes_out.min(p_l).min(p_r).min(mouth), ir, ig, ib, 1.0, aa_w);
        }
    }
    col
}

/// Draws 1 of 5 bold-outlined stylized cartoon emotion icons (Happy, Sad, Angry, Sleepy, Scared)
/// using a 4x supersampled (120x120 -> 30x30) analytical SDF rasterizer and Porter-Duff premultiplied
/// `over` compositing directly onto `dib_bits`.
fn draw_emotion_icon_dib(
    dib_bits: &mut [u32],
    w: i32,
    h: i32,
    ix: i32,
    iy: i32,
    size: i32,
    seed: u64,
) {
    if w <= 0 || h <= 0 || size <= 0 {
        return;
    }
    let expected = (w as usize).saturating_mul(h as usize);
    if dib_bits.len() < expected {
        return;
    }
    let variant = (seed % 5) as u8;
    const SS: i32 = 4;
    let inv_samples = 1.0 / ((SS * SS) as f32);
    let size_f = size as f32;

    for py in 0..size {
        let dy = iy + py;
        if dy < 0 || dy >= h {
            continue;
        }
        let row_off = (dy as usize) * (w as usize);
        for px in 0..size {
            let dx = ix + px;
            if dx < 0 || dx >= w {
                continue;
            }
            let mut acc = RgbaPremul::default();
            for sy in 0..SS {
                let fy = py as f32 + (sy as f32 + 0.5) / SS as f32;
                for sx in 0..SS {
                    let fx = px as f32 + (sx as f32 + 0.5) / SS as f32;
                    acc = acc.add(sample_emotion_subpixel(fx, fy, size_f, variant));
                }
            }
            let avg = acc.scale(inv_samples);
            let idx = row_off + (dx as usize);
            dib_bits[idx] = blend_premul_over_pixel(dib_bits[idx], avg);
        }
    }
}

fn sample_mode_indicator_subpixel(fx: f32, fy: f32, box_s: f32, enabled: bool) -> RgbaPremul {
    let s = box_s / 32.0;
    let x = fx / s;
    let y = fy / s;
    let aa_w = 0.28;

    // 0x00E6A818 COLORREF -> RGB(24, 168, 230); 0x002678F5 COLORREF -> RGB(245, 120, 38)
    let (br, bg, bb) = if enabled {
        (24u8, 168u8, 230u8)
    } else {
        (245u8, 120u8, 38u8)
    };
    let (sr, sg, sb) = if enabled {
        (14u8, 34u8, 56u8)
    } else {
        (48u8, 24u8, 14u8)
    };

    let mut col = RgbaPremul::default();
    let box_d = sdf_rounded_box(x, y, 16.0, 16.0, 14.8, 14.8, 5.8);
    col = paint_layer(col, box_d, br, bg, bb, 0.96, aa_w);
    col = paint_layer(col, box_d.abs() - 0.52, 234, 234, 234, 0.92, aa_w);

    // Crisp smartphone silhouette shifted slightly down-left to leave room for radiating hack waves
    let phone_d = sdf_rounded_box(x, y, 13.8, 17.2, 6.0, 9.6, 2.0);
    col = paint_layer(col, phone_d, 255, 255, 255, 1.0, aa_w);

    // Dark screen inset
    let screen_d = sdf_rounded_box(x, y, 13.8, 16.8, 4.4, 6.6, 0.8);
    col = paint_layer(col, screen_d, sr, sg, sb, 0.96, aa_w);

    // Top earpiece slot & bottom home pill cutouts on white phone bezel
    let ear_d = sdf_segment(x, y, 12.4, 8.8, 15.2, 8.8) - 0.52;
    let home_d = sdf_segment(x, y, 12.2, 24.9, 15.4, 24.9) - 0.52;
    col = paint_layer(col, ear_d.min(home_d), sr, sg, sb, 0.92, aa_w);

    // Terminal hacker prompt `>_` inside the phone screen + radiating RF hack signal arcs top-right
    let chev_top = sdf_segment(x, y, 10.9, 14.0, 13.5, 16.2) - 0.72;
    let chev_bot = sdf_segment(x, y, 13.5, 16.2, 10.9, 18.4) - 0.72;
    let cursor = sdf_segment(x, y, 14.1, 18.8, 17.0, 18.8) - 0.72;
    let wave1 = sdf_arc(x, y, 19.3, 10.7, 3.5, -std::f32::consts::FRAC_PI_4, 0.78) - 0.78;
    let wave2 = sdf_arc(x, y, 19.3, 10.7, 6.3, -std::f32::consts::FRAC_PI_4, 0.78) - 0.78;
    let glyph_d = chev_top.min(chev_bot).min(cursor).min(wave1).min(wave2);
    col = paint_layer(col, glyph_d, 255, 255, 255, 1.0, aa_w);

    col
}

const MODE_BOX_SIZE: i32 = 32;
const MODE_BOX_RIGHT_MARGIN: i32 = 14;

fn render_mode_indicator_slice(dib_bits: &mut [u32], w: i32, h: i32, st: &HudState) {
    if !st.active || w <= 0 || h <= 0 {
        return;
    }
    let expected = (w as usize).saturating_mul(h as usize);
    if dib_bits.len() < expected {
        return;
    }
    let res_scale = (h as f32 / 1080.0).clamp(0.75, 2.5);
    let scale = (st.ui_scale as f32 / 100.0).clamp(0.7, 1.5) * res_scale;
    let box_s = (MODE_BOX_SIZE as f32 * scale).round().max(22.0) as i32;
    let margin = (MODE_BOX_RIGHT_MARGIN as f32 * scale).round().max(10.0) as i32;
    let dot_x = w - box_s - margin;
    let dot_y = h / 2 - box_s / 2;
    const SS: i32 = 4;
    let inv_samples = 1.0 / ((SS * SS) as f32);
    let box_sf = box_s as f32;

    for py in 0..box_s {
        let dy = dot_y + py;
        if dy < 0 || dy >= h {
            continue;
        }
        let row_off = (dy as usize) * (w as usize);
        for px in 0..box_s {
            let dx = dot_x + px;
            if dx < 0 || dx >= w {
                continue;
            }
            let mut acc = RgbaPremul::default();
            for sy in 0..SS {
                let fy = py as f32 + (sy as f32 + 0.5) / SS as f32;
                for sx in 0..SS {
                    let fx = px as f32 + (sx as f32 + 0.5) / SS as f32;
                    acc = acc.add(sample_mode_indicator_subpixel(fx, fy, box_sf, st.enabled));
                }
            }
            let avg = acc.scale(inv_samples);
            let idx = row_off + (dx as usize);
            dib_bits[idx] = blend_premul_over_pixel(dib_bits[idx], avg);
        }
    }
}

unsafe fn render_mode_indicator(dib_bits: *mut u32, w: i32, h: i32, st: &HudState) {
    if !st.active || dib_bits.is_null() || w <= 0 || h <= 0 {
        return;
    }
    let Some(len) = (w as usize).checked_mul(h as usize) else {
        return;
    };
    let slice = std::slice::from_raw_parts_mut(dib_bits, len);
    render_mode_indicator_slice(slice, w, h, st);
}

fn parse_prompt_rows(prompts: &str, crypto_pct: u8) -> Vec<(&'static str, String, f32, f32)> {
    let mut cd_map: HashMap<&str, (f32, f32)> = HashMap::new();
    if let Some(pos) = prompts.find("|CD:") {
        let cd_str = &prompts[pos + 4..];
        for tok in cd_str.split(',') {
            if let Some((btn, vals)) = tok.split_once('=') {
                if let Some((rem_s, tot_s)) = vals.split_once('/') {
                    if let (Ok(rem), Ok(tot)) = (rem_s.trim().parse::<f32>(), tot_s.trim().parse::<f32>()) {
                        if rem > 0.05 && rem <= tot && tot <= 3600.0 {
                            cd_map.insert(btn.trim(), (rem, tot));
                        }
                    }
                }
            }
        }
    }
    let with_cd = |btn: &'static str, base: &str| -> (&'static str, String, f32, f32) {
        if let Some(&(rem, tot)) = cd_map.get(btn) {
            let secs = rem.ceil().max(1.0) as i32;
            (btn, format!("{base} ({secs}s)"), rem, tot)
        } else {
            (btn, base.to_string(), 0.0, 0.0)
        }
    };

    let mut rows = Vec::new();
    if prompts.contains("RC DRIVE") || prompts.contains("Disconnect") {
        rows.push(with_cd("X", "Eject All"));
        rows.push(with_cd("B", "Disconnect RC"));
    } else if prompts.contains("Shock") {
        rows.push(with_cd("A", "Shock Phone"));
        let skim_lbl = if prompts.contains("Hacking...") {
            "Hacking..."
        } else if prompts.contains("Hack Credentials") {
            "Hack Credentials"
        } else if prompts.contains("Tap Signal") {
            "Tap Signal"
        } else if prompts.contains("Skim Crypto") {
            if crypto_pct > 0 { "Draining Crypto" } else { "Skim Crypto" }
        } else {
            "Skim Cash"
        };
        rows.push(with_cd("X", skim_lbl));
        rows.push(with_cd("Y", "Panic / Flee"));
    } else if prompts.contains("RC Drive") {
        rows.push(with_cd("A", "RC Drive"));
        rows.push(with_cd("X", "Eject All"));
        rows.push(with_cd("Y", "Spin Out"));
    } else if prompts.contains("View CCTV") {
        rows.push(with_cd("A", "View CCTV"));
    } else if prompts.contains("Hack ATM") {
        rows.push(with_cd("A", "Hack ATM"));
        if prompts.contains("Switchboard") {
            rows.push(with_cd("X", "Switchboard 2x"));
        }
    } else if prompts.contains("Jackpot") {
        rows.push(with_cd("A", "Jackpot ATM"));
    }
    rows
}

#[allow(clippy::too_many_arguments)]
unsafe fn render_profile_card(
    mem_dc: windows::Win32::Graphics::Gdi::HDC,
    dib_bits: *mut u32,
    w: i32,
    h: i32,
    cx: i32,
    cy: i32,
    card_w: i32,
    card_h: i32,
    _tilt_dir: i32,
    f_title: windows::Win32::Graphics::Gdi::HFONT,
    f_bold: windows::Win32::Graphics::Gdi::HFONT,
    f_norm: windows::Win32::Graphics::Gdi::HFONT,
    st: &HudState,
) {
    let res_scale = (h as f32 / 1080.0).clamp(0.75, 2.5);
    let scale = (st.ui_scale as f32 / 100.0).clamp(0.7, 1.5) * res_scale;
    let s = |v: f32| -> i32 { (v * scale).round() as i32 };
    // Compact card layout: for Vehicle Link, drop the top header row and put "VEHICLE LINK" in the white bar
    let is_veh_compact = st.profile_category == "Vehicle" || st.name.to_ascii_uppercase().contains("VEHICLE") || st.prompts.contains("RC Drive");
    let hdr_h = if is_veh_compact { 0 } else { s(28.0) };
    let fact_h = if is_veh_compact { s(30.0) } else { s(38.0) };
    let foot_h = if is_veh_compact { s(26.0) } else { (card_h - hdr_h - fact_h).max(s(34.0)) };
    let draw_h = hdr_h + fact_h + foot_h;
    let is_ped = !is_veh_compact && !matches!(st.profile_category.as_str(), "Vehicle" | "ATM" | "CCTV");
    let has_icon = is_ped && !st.target_id.is_empty();
    let icon_sz = if has_icon { s(30.0) } else { 0 };
    let fact_text_x = cx + if has_icon { s(48.0) } else { s(10.0) };
    let fact_text_w = card_w - if has_icon { s(56.0) } else { s(16.0) };
    let foot_text_x = cx + s(10.0);
    let foot_text_w = card_w - s(16.0);

    let bar_w = s(3.0).max(2);
    // Compact red "CONTRACT TARGET" tab banner flush above top-left of card (not full width!)
    if st.prompts.contains("CONTRACT_TARGET") {
        let tag_w = s(134.0).min(card_w - s(24.0));
        let tag_h = s(19.0);
        let tag_y = (cy - tag_h - s(2.0)).max(4);
        fill_rect_rgb(mem_dc, cx, tag_y, tag_w, tag_h, 0x002424CC); // Deep crisp red (BGR)
        let _ = GdiFlush();
        fix_alpha_rect(dib_bits, w, h, cx, tag_y, tag_w, tag_h, 240);
        // Small target crosshair icon on left of banner
        let icx = cx + s(10.0);
        let icy = tag_y + tag_h / 2;
        let ir = s(4.5).max(3);
        let pen_ic = CreatePen(PS_SOLID, 1, COLORREF(0x00FFFFFF));
        let br_null = GetStockObject(windows::Win32::Graphics::Gdi::HOLLOW_BRUSH);
        let old_p = SelectObject(mem_dc, HGDIOBJ(pen_ic.0));
        let old_b = SelectObject(mem_dc, br_null);
        let _ = Ellipse(mem_dc, icx - ir, icy - ir, icx + ir, icy + ir);
        let _ = MoveToEx(mem_dc, icx - ir - 2, icy, None);
        let _ = LineTo(mem_dc, icx + ir + 3, icy);
        let _ = MoveToEx(mem_dc, icx, icy - ir - 2, None);
        let _ = LineTo(mem_dc, icx, icy + ir + 3);
        SelectObject(mem_dc, old_p);
        SelectObject(mem_dc, old_b);
        let _ = DeleteObject(HGDIOBJ(pen_ic.0));
        SelectObject(mem_dc, HGDIOBJ(f_norm.0));
        draw_text_line(mem_dc, cx + s(20.0), tag_y + s(1.0), tag_w - s(24.0), tag_h - s(2.0), "CONTRACT TARGET", 0x00FFFFFF);
        let _ = GdiFlush();
        fix_alpha_nonzero_rect(dib_bits, w, h, cx, tag_y, tag_w, tag_h);
    }
    fill_rect_rgb(mem_dc, cx, cy, bar_w, draw_h, CARD_ACCENT_COLOR);
    if hdr_h > 0 {
        fill_rect_rgb(mem_dc, cx + bar_w, cy, card_w - bar_w, hdr_h, CARD_HEADER_COLOR);
    }
    fill_rect_rgb(mem_dc, cx + bar_w, cy + hdr_h, card_w - bar_w, fact_h, CARD_FACT_BG_COLOR);
    fill_rect_rgb(mem_dc, cx + bar_w, cy + hdr_h + fact_h, card_w - bar_w, foot_h, CARD_BODY_COLOR);

    let _ = GdiFlush();
    fix_alpha_rect(dib_bits, w, h, cx, cy, bar_w, draw_h, 255);
    if hdr_h > 0 {
        fix_alpha_rect(dib_bits, w, h, cx + bar_w, cy, card_w - bar_w, hdr_h, CARD_HEADER_ALPHA);
    }
    fix_alpha_rect(dib_bits, w, h, cx + bar_w, cy + hdr_h, card_w - bar_w, fact_h, CARD_FACT_BG_ALPHA);
    fix_alpha_rect(dib_bits, w, h, cx + bar_w, cy + hdr_h + fact_h, card_w - bar_w, foot_h, CARD_BODY_ALPHA);

    // Stylized 4x supersampled SDF emotion icon inside the white update (`fact`) row ONLY
    if has_icon && !dib_bits.is_null() && w > 0 && h > 0 {
        if let Some(len) = (w as usize).checked_mul(h as usize) {
            let seed: u64 = st.target_id.parse().unwrap_or(1);
            let ix = cx + s(10.0);
            let iy = cy + hdr_h + (fact_h - icon_sz) / 2;
            let slice = std::slice::from_raw_parts_mut(dib_bits, len);
            draw_emotion_icon_dib(slice, w, h, ix, iy, icon_sz, seed);
        }
    }

    // Line 1: Crisp white Name on dark header (omitted on compact Vehicle Link card)
    if hdr_h > 0 {
        SelectObject(mem_dc, HGDIOBJ(f_title.0));
        let name_w = if st.crypto_pct > 0 { card_w - s(106.0) } else { card_w - s(18.0) };
        draw_text_line(mem_dc, cx + s(11.0), cy + s(2.0), name_w.max(s(60.0)), hdr_h - s(4.0), &st.name, CARD_NAME_TEXT_COLOR);
    }

    // Thin Crypto Drain progress bar along bottom edge of header + clean right-aligned % in dark header (Gold!)
    if st.crypto_pct > 0 && hdr_h > 0 {
        const CRYPTO_GOLD: u32 = 0x0028D0FF;
        let bw = ((card_w - bar_w) * st.crypto_pct as i32 / 100).max(4);
        let prog_h = s(3.0).max(2);
        fill_rect_rgb(mem_dc, cx + bar_w, cy + hdr_h - prog_h, bw, prog_h, CRYPTO_GOLD);
        let _ = GdiFlush();
        fix_alpha_rect(dib_bits, w, h, cx + bar_w, cy + hdr_h - prog_h, bw, prog_h, 255);
        SelectObject(mem_dc, HGDIOBJ(f_norm.0));
        let pct_lbl = format!("Skim {}%", st.crypto_pct);
        draw_text_line(mem_dc, cx + card_w - s(88.0), cy + s(3.0), s(80.0), hdr_h - s(6.0), &pct_lbl, CRYPTO_GOLD);
    }

    // Line 2: Crisp dark bold Recent Update (or "VEHICLE LINK" for compact vehicles) on WD1 white bar
    SelectObject(mem_dc, HGDIOBJ(f_bold.0));
    let bar_txt = if is_veh_compact { "VEHICLE LINK" } else { st.fact.as_str() };
    draw_wrapped_centered(mem_dc, fact_text_x, cy + hdr_h + s(2.0), fact_text_w, fact_h - s(4.0), bar_txt, CARD_FACT_TEXT_COLOR);

    // Line 3 & 4: Occupation/Distance & Age (horizontal text prompts removed from Vehicle Link!)
    SelectObject(mem_dc, HGDIOBJ(f_norm.0));
    if is_veh_compact {
        draw_text_line(mem_dc, foot_text_x, cy + hdr_h + fact_h + s(4.0), foot_text_w, s(18.0), &st.job_line, 0x00EAEAEA);
    } else {
        draw_text_line(mem_dc, foot_text_x, cy + hdr_h + fact_h + s(4.0), foot_text_w, s(17.0), &st.job_line, 0x00EAEAEA);
        draw_text_line(mem_dc, foot_text_x, cy + hdr_h + fact_h + s(21.0), foot_text_w, s(17.0), &st.age_line, 0x00D8C8B8);
    }

    if st.is_ped && !st.detail.is_empty() {
        draw_text_line(mem_dc, foot_text_x, cy + hdr_h + fact_h + s(40.0), foot_text_w,
            s(17.0), &st.detail, CARD_ACCENT_COLOR);
    }
    let _ = GdiFlush();
    fix_alpha_nonzero_rect(dib_bits, w, h, cx, cy, card_w, draw_h);

    // Vertical actions listed OUTSIDE below the card with soft dark stroke + GTA VI button icons
    SelectObject(mem_dc, HGDIOBJ(f_bold.0));
    let act_x = cx + s(4.0);
    let act_step = s(23.0).max(16);
    let mut act_y = cy + draw_h + s(6.0);
    if st.remote { return; }
    let rows = parse_prompt_rows(&st.prompts, st.crypto_pct);
    for (btn, lbl, cd_rem, cd_tot) in &rows {
        if act_y + act_step < h - 8 {
            let _ = draw_gamepad_badge(mem_dc, dib_bits, w, h, act_x, act_y, btn, 0, lbl, scale, *cd_rem, *cd_tot);
            act_y += act_step;
        }
    }
    if !rows.is_empty() {
        let _ = GdiFlush();
        fix_alpha_nonzero_rect(dib_bits, w, h, act_x - 2, cy + draw_h + s(4.0), s(260.0), rows.len() as i32 * act_step + s(8.0));
    }
}

fn overlay_thread() {
    unsafe {
        let hinst = GetModuleHandleW(None).unwrap_or_default();
        let cls_name = wide("vcOS_Overlay_Class");
        let wc = WNDCLASSW {
            lpfnWndProc: Some(wnd_proc),
            hInstance: hinst.into(),
            lpszClassName: PCWSTR(cls_name.as_ptr()),
            ..Default::default()
        };
        if RegisterClassW(&wc) == 0 {
            return;
        }

        let title = wide("vcOS Overlay");
        let hwnd = match CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
            PCWSTR(cls_name.as_ptr()),
            PCWSTR(title.as_ptr()),
            WS_POPUP,
            0, 0, 1280, 720,
            None, None, Some(hinst.into()), None,
        ) {
            Ok(h) => h,
            Err(_) => {
                let _ = windows::Win32::UI::WindowsAndMessaging::UnregisterClassW(
                    PCWSTR(cls_name.as_ptr()), Some(hinst.into()),
                );
                return;
            }
        };

        // Start hidden until player is loaded in-game and window is focused
        let _ = ShowWindow(hwnd, SW_HIDE);

        // Modern condensed geometric font matching GTA VI / ViceHook UI (dynamically rebuilt when ui_scale changes)
        let font_name = wide("Bahnschrift");
        let mut cur_font_scale_pct: u32 = 100;
        let mut f_title = CreateFontW(21, 0, 0, 0, FW_BOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
        let mut f_bold = CreateFontW(15, 0, 0, 0, FW_SEMIBOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
        let mut f_norm = CreateFontW(14, 0, 0, 0, FW_NORMAL.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));

        let start = Instant::now();
        let mut cur_w = 0i32;
        let mut cur_h = 0i32;
        let mut cur_x = i32::MIN;
        let mut cur_y = i32::MIN;
        let mut z_tick: u32 = 0;
        let mut last_seq: u64 = u64::MAX;
        let mut painted_once = false;
        let mut smooth_tx = 0.5f32;
        let mut smooth_ty = 0.5f32;
        let mut last_tid = String::new();
        let mem_dc = CreateCompatibleDC(None);
        let mut dib = windows::Win32::Graphics::Gdi::HBITMAP(std::ptr::null_mut());
        let mut dib_bits: *mut u32 = std::ptr::null_mut();

        while !mem_dc.0.is_null() && RUNNING.load(Ordering::Acquire) {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }

            let Some(game_hwnd) = find_game_window(hwnd) else {
                let _ = ShowWindow(hwnd, SW_HIDE);
                std::thread::sleep(Duration::from_millis(250));
                continue;
            };

            let mut gr = RECT::default();
            if GetClientRect(game_hwnd, &mut gr).is_err() {
                let _ = ShowWindow(hwnd, SW_HIDE);
                std::thread::sleep(Duration::from_millis(100));
                continue;
            }
            let mut tl = POINT { x: 0, y: 0 };
            if !windows::Win32::Graphics::Gdi::ClientToScreen(game_hwnd, &mut tl).as_bool() {
                let _ = ShowWindow(hwnd, SW_HIDE);
                std::thread::sleep(Duration::from_millis(100));
                continue;
            }
            let w = gr.right.saturating_sub(gr.left);
            let h = gr.bottom.saturating_sub(gr.top);
            let Some(pixel_count) = surface_len(w, h) else {
                let _ = ShowWindow(hwnd, SW_HIDE);
                std::thread::sleep(Duration::from_millis(100));
                continue;
            };
            if !LOGGED_GAME_HWND.swap(true, Ordering::Relaxed) {
                vise_log_msg(&format!("vcos-overlay: attached to game window {}x{} at ({},{})", w, h, tl.x, tl.y));
            }

            let prev_w = cur_w;
            let prev_h = cur_h;
            if w != cur_w || h != cur_h {
                let bmi = BITMAPINFO {
                    bmiHeader: BITMAPINFOHEADER {
                        biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                        biWidth: w,
                        biHeight: -h, // top-down
                        biPlanes: 1,
                        biBitCount: 32,
                        biCompression: BI_RGB.0,
                        ..Default::default()
                    },
                    ..Default::default()
                };
                let mut bits_ptr: *mut c_void = std::ptr::null_mut();
                if let Ok(b) = CreateDIBSection(Some(mem_dc), &bmi, DIB_RGB_COLORS, &mut bits_ptr, None, 0) {
                    if bits_ptr.is_null() {
                        let _ = DeleteObject(HGDIOBJ(b.0));
                        let _ = ShowWindow(hwnd, SW_HIDE);
                        std::thread::sleep(Duration::from_millis(100));
                        continue;
                    }
                    let old = SelectObject(mem_dc, HGDIOBJ(b.0));
                    if old.0.is_null() {
                        let _ = ShowWindow(hwnd, SW_HIDE);
                        let _ = DeleteObject(HGDIOBJ(b.0));
                        std::thread::sleep(Duration::from_millis(100));
                        continue;
                    }
                    if !dib.0.is_null() { let _ = DeleteObject(HGDIOBJ(dib.0)); }
                    dib = b;
                    dib_bits = bits_ptr as *mut u32;
                    cur_w = w;
                    cur_h = h;
                    painted_once = false;
                } else {
                    // Never clear a previous, smaller bitmap using the new dimensions.
                    let _ = ShowWindow(hwnd,SW_HIDE);
                    std::thread::sleep(Duration::from_millis(100));
                    continue;
                }
            }
            z_tick = z_tick.wrapping_add(1);
            let need_pos = w != prev_w || h != prev_h || tl.x != cur_x || tl.y != cur_y || (z_tick % 20 == 0);

            if dib_bits.is_null() {
                std::thread::sleep(Duration::from_millis(50));
                continue;
            }

            let st = HUD_STATE.lock().map(|g| g.clone()).unwrap_or_default();
            let ds = DEDSEC_HUD.lock().map(|g| g.clone()).unwrap_or_default();
            let ds_banner_on = ds.banner_until.is_some_and(|u| Instant::now() < u) && !ds.banner_title.is_empty();
            let ds_active = ds.active && ds.updated_at.is_some_and(|t| t.elapsed() < Duration::from_secs(3));
            let fg = GetForegroundWindow();
            let is_min = IsIconic(game_hwnd).as_bool();
            let game_focused = !is_min && fg == game_hwnd;
            let loaded_in_game = (st.updated_at.is_some_and(|time| time.elapsed() < Duration::from_secs(2)) && st.in_game)
                || ds_active
                || ds_banner_on;
            if !game_focused || !loaded_in_game || (!st.active && !st.debug_on && !ds_active && !ds_banner_on) {
                let _ = ShowWindow(hwnd, SW_HIDE);
                std::thread::sleep(Duration::from_millis(80));
                continue;
            }

            if !st.active && !ds_active && !ds_banner_on && painted_once && st.state_seq == last_seq && w == prev_w && h == prev_h && tl.x == cur_x && tl.y == cur_y && !need_pos {
                std::thread::sleep(Duration::from_millis(50));
                continue;
            }

            // Clear DIB to fully transparent
            std::ptr::write_bytes(dib_bits, 0, pixel_count);

            let t_sec = start.elapsed().as_secs_f32();
            let res_scale = (h as f32 / 1080.0).clamp(0.75, 2.5);
            let ui_sc = (st.ui_scale as f32 / 100.0).clamp(0.7, 1.5) * res_scale;
            let eff_scale_pct = (ui_sc * 100.0).round() as u32;
            if eff_scale_pct != cur_font_scale_pct && (50..=400).contains(&eff_scale_pct) {
                cur_font_scale_pct = eff_scale_pct;
                vise_log_msg(&format!(
                    "vcos-overlay: effective scale -> {}% (user={}%, win_h={})",
                    cur_font_scale_pct, st.ui_scale, h
                ));
                // Windows refuses to delete a font selected into a DC.
                SelectObject(mem_dc, GetStockObject(SYSTEM_FONT));
                let _ = DeleteObject(HGDIOBJ(f_title.0));
                let _ = DeleteObject(HGDIOBJ(f_bold.0));
                let _ = DeleteObject(HGDIOBJ(f_norm.0));
                f_title = CreateFontW((21.0 * ui_sc).round() as i32, 0, 0, 0, FW_BOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
                f_bold = CreateFontW((15.0 * ui_sc).round() as i32, 0, 0, 0, FW_SEMIBOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
                f_norm = CreateFontW((14.0 * ui_sc).round() as i32, 0, 0, 0, FW_NORMAL.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            }
            let sc_i = |v: f32| -> i32 { (v * ui_sc).round() as i32 };
            SetBkMode(mem_dc, TRANSPARENT);

            // Live Debug Bar (top-left, toggled via F8) so user always has 100% visibility into state & scans
            if st.debug_on {
                let dbg = if st.debug_line.is_empty() {
                    "vcOS Overlay v0.3 ACTIVE (waiting for vcos.luau tick...)"
                } else {
                    st.debug_line.as_str()
                };
                if let Some(dw) = compute_debug_bar_width(dbg.len(), w) {
                    fill_rect_rgb(mem_dc, 16, 14, 4, 26, 0x00F5D826);
                    fill_rect_rgb(mem_dc, 20, 14, dw - 4, 26, 0x00221E1A);
                    let _ = GdiFlush();
                    fix_alpha_rect(dib_bits, w, h, 16, 14, 4, 26, 255);
                    fix_alpha_rect(dib_bits, w, h, 20, 14, dw - 4, 26, 215);
                    SelectObject(mem_dc, HGDIOBJ(f_norm.0));
                    draw_text_line(mem_dc, 26, 14, dw - 14, 26, dbg, 0x00F4F4F4);
                    let _ = GdiFlush();
                    fix_alpha_nonzero_rect(dib_bits, w, h, 16, 14, dw, 26);
                }
            }

            // Right-edge vertically centered mode indicator (hidden completely when !st.active)
            render_mode_indicator(dib_bits, w, h, &st);

            // Watch Dogs 2 top-right Cash Skim (+$XX) & ZeroDay Contract Started/Completed/Failed slot
            let top_notice: Option<(&str, u32, u32)> = if st.active && !st.cash_popup.is_empty() {
                Some((st.cash_popup.as_str(), 0x004CE070, 0x0070F588))
            } else if ds_banner_on {
                let (bar_c, txt_c) = match ds.banner_kind.as_str() {
                    "pass" => (0x004CE070, 0x0070F588), // Green (matches +$MONEY!)
                    "fail" => (0x004444FF, 0x006666FF), // Red
                    _ => (0x00FFCC33, 0x00FFFFFF),      // ZeroDay Blue
                };
                Some((ds.banner_title.as_str(), bar_c, txt_c))
            } else {
                None
            };
            if let Some((txt, bar_col, txt_col)) = top_notice {
                let cw = ((txt.len() as i32 * 9) + 34).clamp(120, 480);
                let cx_p = w - cw - 24;
                fill_rect_rgb(mem_dc, cx_p, 20, 4, 32, bar_col);
                fill_rect_rgb(mem_dc, cx_p + 4, 20, cw - 4, 32, 0x00242220);
                let _ = GdiFlush();
                fix_alpha_rect(dib_bits, w, h, cx_p, 20, 4, 32, 255);
                fix_alpha_rect(dib_bits, w, h, cx_p + 4, 20, cw - 4, 32, 235);
                SelectObject(mem_dc, HGDIOBJ(f_bold.0));
                draw_text_line(mem_dc, cx_p + 12, 20, cw - 16, 32, txt, txt_col);
                let _ = GdiFlush();
                fix_alpha_nonzero_rect(dib_bits, w, h, cx_p, 20, cw, 32);
            }

            if st.active && st.enabled {
                // Center subtle scanner reticle
                let rx = w / 2;
                let ry = h / 2;
                let rpen = CreatePen(PS_SOLID, 1, COLORREF(0x00F5D826));
                let old_rp = SelectObject(mem_dc, HGDIOBJ(rpen.0));
                let _ = MoveToEx(mem_dc, rx - 10, ry, None);
                let _ = LineTo(mem_dc, rx - 4, ry);
                let _ = MoveToEx(mem_dc, rx + 4, ry, None);
                let _ = LineTo(mem_dc, rx + 10, ry);
                let _ = MoveToEx(mem_dc, rx, ry - 10, None);
                let _ = LineTo(mem_dc, rx, ry - 4);
                let _ = MoveToEx(mem_dc, rx, ry + 4, None);
                let _ = LineTo(mem_dc, rx, ry + 10);
                SelectObject(mem_dc, old_rp);
                let _ = DeleteObject(HGDIOBJ(rpen.0));
                let _ = GdiFlush();
                fix_alpha_nonzero_rect(dib_bits, w, h, rx - 12, ry - 12, 25, 25);

                // Peer diamonds scaled cleanly with UI Scale; vehicles glow purple to distinguish from NPCs
                if !st.peers.is_empty() {
                    let pd = sc_i(8.5).max(5);
                    let stroke_w = sc_i(1.5).max(1);
                    let mut peer_pts: Vec<(i32, i32)> = Vec::with_capacity(st.peers.len());
                    let max_x = (w - pd - 2).max(pd + 1);
                    let max_y = (h - pd - 2).max(pd + 1);
                    for &(psx, psy, kind) in &st.peers {
                        if !psx.is_finite() || !psy.is_finite() || psx < -0.05 || psx > 1.05 || psy < -0.05 || psy > 1.05 {
                            continue;
                        }
                        let px = ((psx * w as f32) as i32).clamp(pd + 1, max_x);
                        let py = ((psy * h as f32) as i32).clamp(pd + 1, max_y);
                        let peer_col = match kind {
                            'V' => 0x00EE66CC, // vivid purple (BGR) for vehicles
                            'A' => 0x00E0F550, // cyan-teal for ATMs
                            _ => 0x00F5D826,   // cyan for peer NPCs
                        };
                        let pen = CreatePen(PS_SOLID, stroke_w, COLORREF(peer_col));
                        let old_pen = SelectObject(mem_dc, HGDIOBJ(pen.0));
                        let _ = MoveToEx(mem_dc, px, py - pd, None);
                        let _ = LineTo(mem_dc, px + pd, py);
                        let _ = LineTo(mem_dc, px, py + pd);
                        let _ = LineTo(mem_dc, px - pd, py);
                        let _ = LineTo(mem_dc, px, py - pd);
                        SelectObject(mem_dc, old_pen);
                        let _ = DeleteObject(HGDIOBJ(pen.0));
                        peer_pts.push((px, py));
                    }
                    let _ = GdiFlush();
                    for (px, py) in peer_pts {
                        fix_alpha_nonzero_rect(dib_bits, w, h, px - pd - stroke_w - 1, py - pd - stroke_w - 1, (pd + stroke_w) * 2 + 3, (pd + stroke_w) * 2 + 3);
                    }
                }

                // Toast at top-center
                if !st.toast.is_empty() {
                    let tw = (st.toast.len() as i32 * 8 + 28).clamp(160, 440);
                    let tx = (w - tw) / 2;
                    fill_rect_rgb(mem_dc, tx, 24, tw, 28, 0x00302C28);
                    let _ = GdiFlush();
                    fix_alpha_rect(dib_bits, w, h, tx, 24, tw, 28, 225);
                    SelectObject(mem_dc, HGDIOBJ(f_norm.0));
                    draw_text_line(mem_dc, tx + 14, 24, tw - 20, 28, &st.toast, 0x00F8F8F8);
                    let _ = GdiFlush();
                    fix_alpha_nonzero_rect(dib_bits, w, h, tx, 24, tw, 28);
                }

                // Always render circular AOE ground ring regardless of who we are currently targeting!
                let tether_ring_mode = DEDSEC_TETHER.load(Ordering::Relaxed);
                let ring_active = !st.crypto_ring.is_empty() && st.crypto_ring.len() >= 3;
                if ring_active {
                    let ring_rgb = match tether_ring_mode {
                        1 => 0x00FFCC33u32, // ZeroDay Blue (in range)
                        2 => 0x003333FFu32, // Red (out of range)
                        _ => 0x00F5D826u32, // Crypto Drain
                    };
                    let rpen = CreatePen(PS_SOLID, 2, COLORREF(ring_rgb));
                    let old_rp = SelectObject(mem_dc, HGDIOBJ(rpen.0));
                    let n = st.crypto_ring.len();
                    let mut boxes = Vec::with_capacity(n * 2);
                    for i in 0..n {
                        let p0 = st.crypto_ring[i];
                        let p1 = st.crypto_ring[(i + 1) % n];
                        let x0 = p0.0 * w as f32;
                        let y0 = p0.1 * h as f32;
                        let x1 = p1.0 * w as f32;
                        let y1 = p1.1 * h as f32;
                        if (x1 - x0).abs() > (w as f32) * 0.45 || (y1 - y0).abs() > (h as f32) * 0.45 {
                            continue;
                        }
                        let mut prev_x = x0 as i32;
                        let mut prev_y = y0 as i32;
                        let _ = MoveToEx(mem_dc, prev_x, prev_y, None);
                        for sub in 1..=3 {
                            let sf = sub as f32 / 3.0;
                            let mut nx = x0 + (x1 - x0) * sf;
                            let mut ny = y0 + (y1 - y0) * sf;
                            let seg_idx = i * 3 + sub;
                            if sub < 3 {
                                nx += (t_sec * 34.0 + seg_idx as f32 * 4.9).sin() * 2.1;
                                ny += (t_sec * 27.0 + seg_idx as f32 * 3.7).cos() * 2.1;
                            }
                            let cur_x = nx as i32;
                            let cur_y = ny as i32;
                            let hole = ((seg_idx * 5 + (t_sec * 9.0) as usize) % 7) == 0;
                            if hole {
                                let _ = MoveToEx(mem_dc, cur_x, cur_y, None);
                            } else {
                                let _ = LineTo(mem_dc, cur_x, cur_y);
                                let mx = prev_x.min(cur_x) - 2;
                                let my = prev_y.min(cur_y) - 2;
                                boxes.push((mx, my, (prev_x.max(cur_x) - mx) + 4, (prev_y.max(cur_y) - my) + 4));
                            }
                            prev_x = cur_x;
                            prev_y = cur_y;
                        }
                    }
                    SelectObject(mem_dc, old_rp);
                    let _ = DeleteObject(HGDIOBJ(rpen.0));
                    let _ = GdiFlush();
                    for (bx, by, bw, bh) in boxes {
                        fix_alpha_nonzero_rect(dib_bits, w, h, bx, by, bw, bh);
                    }
                }

                if st.has_target {
                    if st.target_id != last_tid {
                        last_tid = st.target_id.clone();
                        smooth_tx = st.tx;
                        smooth_ty = st.ty;
                    } else {
                        // Snappy smooth interpolation so card & diamond track tightly at 60 FPS
                        smooth_tx += (st.tx - smooth_tx) * 0.62;
                        smooth_ty += (st.ty - smooth_ty) * 0.62;
                    }
                    let tx = (smooth_tx * w as f32) as i32;
                    let ty = (smooth_ty * h as f32) as i32;

                    // Textured Watch Dogs signal line with animated dropout holes & depth
                    // Turns Blue when ZeroDay download/tap is in-range, Red when out-of-range!
                    if st.line_on && st.phone_valid {
                        let px0 = st.phone_sx * w as f32;
                        let py0 = st.phone_sy * h as f32;
                        let tether_mode = DEDSEC_TETHER.load(Ordering::Relaxed);
                        let (col_hi, col_mid) = match tether_mode {
                            1 => (0x00FFCC33u32, 0x00CC8818u32), // Blue (BGR) — in range!
                            2 => (0x003333FFu32, 0x002222AAu32), // Red (BGR) — out of range!
                            _ => (0x00F6F6F6u32, 0x00A8B0B8u32), // Default white
                        };
                        let pen_hi = CreatePen(PS_SOLID, if tether_mode != 0 { 2 } else { 1 }, COLORREF(col_hi));
                        let pen_mid = CreatePen(PS_SOLID, 1, COLORREF(col_mid));
                        let old_pen = SelectObject(mem_dc, HGDIOBJ(pen_hi.0));
                        let mut prev_x = px0 as i32;
                        let mut prev_y = py0 as i32;
                        let _ = MoveToEx(mem_dc, prev_x, prev_y, None);
                        const SEGS: usize = 28;
                        let mut seg_boxes: Vec<(i32, i32, i32, i32)> = Vec::with_capacity(SEGS);
                        for i in 1..=SEGS {
                            let f = i as f32 / SEGS as f32;
                            let mut nx = px0 + (tx as f32 - px0) * f;
                            let mut ny = py0 + (ty as f32 - py0) * f;
                            if i < SEGS {
                                let env = (f * std::f32::consts::PI).sin();
                                let turb = 5.8 * ui_sc;
                                let jit_x = (t_sec * 42.0 + i as f32 * 6.1).sin() * 0.68
                                          + (t_sec * 73.0 + i as f32 * 11.3).cos() * 0.42;
                                let jit_y = (t_sec * 37.0 + i as f32 * 5.3).cos() * 0.68
                                          + (t_sec * 69.0 + i as f32 * 9.7).sin() * 0.42;
                                nx += jit_x * turb * env;
                                ny += jit_y * turb * env;
                            }
                            let cur_px = nx as i32;
                            let cur_py = ny as i32;
                            let phase = (i * 7 + (t_sec * 13.0) as usize) % 9;
                            if i > 1 && i < SEGS && (phase == 0 || phase == 4) {
                                // Textured transparency hole in the signal stream
                                let _ = MoveToEx(mem_dc, cur_px, cur_py, None);
                            } else {
                                let use_dim = phase == 2 || phase == 6;
                                SelectObject(mem_dc, HGDIOBJ(if use_dim { pen_mid.0 } else { pen_hi.0 }));
                                let _ = LineTo(mem_dc, cur_px, cur_py);
                                let min_x = prev_x.min(cur_px) - 3;
                                let min_y = prev_y.min(cur_py) - 3;
                                let seg_w = (prev_x.max(cur_px) - min_x) + 5;
                                let seg_h = (prev_y.max(cur_py) - min_y) + 5;
                                seg_boxes.push((min_x, min_y, seg_w, seg_h));
                            }
                            prev_x = cur_px;
                            prev_y = cur_py;
                        }
                        SelectObject(mem_dc, old_pen);
                        let _ = DeleteObject(HGDIOBJ(pen_hi.0));
                        let _ = DeleteObject(HGDIOBJ(pen_mid.0));
                        let _ = GdiFlush();
                        for (bx, by, bw, bh) in seg_boxes {
                            fix_alpha_nonzero_rect(dib_bits, w, h, bx, by, bw, bh);
                        }
                    }

                    // Active Target diamond (purple for vehicles, bright white for pedestrians)
                    let d = sc_i(if st.lt_locked { 12.0 } else { 10.0 }).max(6);
                    let active_diamond_col = if st.fact == "VEHICLE LINK" { 0x00FF77DD } else { 0x00FFFFFF };
                    let pen = CreatePen(PS_SOLID, sc_i(2.0).max(1), COLORREF(active_diamond_col));
                    let old_pen = SelectObject(mem_dc, HGDIOBJ(pen.0));
                    let _ = MoveToEx(mem_dc, tx, ty - d, None);
                    let _ = LineTo(mem_dc, tx + d, ty);
                    let _ = LineTo(mem_dc, tx, ty + d);
                    let _ = LineTo(mem_dc, tx - d, ty);
                    let _ = LineTo(mem_dc, tx, ty - d);
                    SelectObject(mem_dc, old_pen);
                    let _ = DeleteObject(HGDIOBJ(pen.0));
                    let _ = GdiFlush();
                    fix_alpha_nonzero_rect(dib_bits, w, h, tx - d - 2, ty - d - 2, d * 2 + 5, d * 2 + 5);

                    if st.prompts.starts_with("RC_BANNER:") {
                        // Top-middle static RC Drive card: "Remote control active" + centered [B] Disconnect underneath
                        let bw = sc_i(228.0);
                        let bh = sc_i(32.0);
                        let bx = (w - bw) / 2;
                        let by = 24;
                        let bar_w = sc_i(3.0).max(2);
                        fill_rect_rgb(mem_dc, bx, by, bar_w, bh, CARD_ACCENT_COLOR);
                        fill_rect_rgb(mem_dc, bx + bar_w, by, bw - bar_w, bh, CARD_HEADER_COLOR);
                        let _ = GdiFlush();
                        fix_alpha_rect(dib_bits, w, h, bx, by, bar_w, bh, 255);
                        fix_alpha_rect(dib_bits, w, h, bx + bar_w, by, bw - bar_w, bh, 232);
                        SelectObject(mem_dc, HGDIOBJ(f_bold.0));
                        draw_text_line(mem_dc, bx + sc_i(16.0), by, bw - sc_i(24.0), bh, "Remote control active", 0x00FFFFFF);
                        let _ = GdiFlush();
                        fix_alpha_nonzero_rect(dib_bits, w, h, bx, by, bw, bh);

                        // Centered [X] Eject All  [B] Disconnect prompts cleanly underneath the card
                        let px = (w - sc_i(220.0)) / 2;
                        let py = by + bh + sc_i(7.0);
                        let next_x = draw_gamepad_badge(mem_dc, dib_bits, w, h, px, py, "X", 0, "Eject All", ui_sc, 0.0, 0.0);
                        let _ = draw_gamepad_badge(mem_dc, dib_bits, w, h, next_x + sc_i(8.0), py, "B", 0, "Disconnect", ui_sc, 0.0, 0.0);
                        let _ = GdiFlush();
                        fix_alpha_nonzero_rect(dib_bits, w, h, px - 2, py - 2, sc_i(260.0), sc_i(28.0));
                    } else {
                        // Crisp straight rectangular Watch Dogs 1 Profiler Card placed away from the player
                        let card_w = sc_i(270.0);
                        let has_extra = st.is_ped && !st.detail.is_empty();
                        let card_h = sc_i(if has_extra { 126.0 } else { 108.0 });
                        let gap = sc_i(34.0);
                        let player_sx = if st.phone_valid { (st.phone_sx * w as f32) as i32 } else { w / 2 };
                        let place_right = if tx >= player_sx {
                            tx + gap + card_w <= w - 36
                        } else {
                            tx - gap - card_w < 24
                        };
                        let cx = if place_right {
                            tx + gap
                        } else {
                            tx - gap - card_w
                        }.clamp(24, (w - card_w - 36).max(24));
                        let tilt_dir = if place_right { 1 } else { -1 };
                        let cy = (ty - card_h / 2).clamp(52, (h - card_h - 86).max(52));

                        render_profile_card(mem_dc, dib_bits, w, h, cx, cy, card_w, card_h, tilt_dir, f_title, f_bold, f_norm, &st);
                        if has_extra {
                            let side = sc_i(74.0);
                            let _ = (cx, cy, card_w, side, w, h);
                        }
                    }
                }
            }

            // DedSec GTA-Style Persistent Bottom-Center Objective Subtitle + Optional Progress Bar
            if ds_active && !ds.objective.is_empty() {
                let sub_y = h - sc_i(88.0);
                let sub_w = (w * 3 / 4).min(sc_i(860.0));
                let sub_x = (w - sub_w) / 2;
                let obj_col = if ds.warn_red { 0x005050FF } else { 0x00FFFFFF };
                SelectObject(mem_dc, HGDIOBJ(f_title.0));
                let mut r_obj = RECT { left: sub_x, top: sub_y, right: sub_x + sub_w, bottom: sub_y + sc_i(34.0) };
                let mut obuf = wide(&ds.objective);
                let olen = obuf.len().saturating_sub(1);
                SetTextColor(mem_dc, COLORREF(0x00101010));
                for (ox, oy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (1, 1)] {
                    let mut rs = RECT { left: r_obj.left + ox, top: r_obj.top + oy, right: r_obj.right + ox, bottom: r_obj.bottom + oy };
                    DrawTextW(mem_dc, &mut obuf[..olen], &mut rs, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
                }
                SetTextColor(mem_dc, COLORREF(obj_col));
                DrawTextW(mem_dc, &mut obuf[..olen], &mut r_obj, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

                if !ds.sub_hint.is_empty() {
                    SelectObject(mem_dc, HGDIOBJ(f_norm.0));
                    let mut r_h = RECT { left: sub_x, top: sub_y + sc_i(30.0), right: sub_x + sub_w, bottom: sub_y + sc_i(52.0) };
                    let mut hbuf = wide(&ds.sub_hint);
                    let hlen = hbuf.len().saturating_sub(1);
                    SetTextColor(mem_dc, COLORREF(0x00101010));
                    let mut rhs = RECT { left: r_h.left + 1, top: r_h.top + 1, right: r_h.right + 1, bottom: r_h.bottom + 1 };
                    DrawTextW(mem_dc, &mut hbuf[..hlen], &mut rhs, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
                    SetTextColor(mem_dc, COLORREF(if ds.warn_red { 0x006070FF } else { CARD_ACCENT_COLOR }));
                    DrawTextW(mem_dc, &mut hbuf[..hlen], &mut r_h, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
                }
                if ds.pct > 0 {
                    let bar_w_tot = sc_i(260.0);
                    let bar_h = sc_i(6.0).max(4);
                    let bx = (w - bar_w_tot) / 2;
                    let by = sub_y + sc_i(56.0);
                    let fill_w = (bar_w_tot * ds.pct as i32 / 100).max(4);
                    fill_rect_rgb(mem_dc, bx, by, bar_w_tot, bar_h, 0x00222222);
                    fill_rect_rgb(mem_dc, bx, by, fill_w, bar_h, if ds.warn_red { 0x004040FF } else { 0x0028D0FF });
                    let _ = GdiFlush();
                    fix_alpha_rect(dib_bits, w, h, bx, by, bar_w_tot, bar_h, 220);
                }
                let _ = GdiFlush();
                fix_alpha_nonzero_rect(dib_bits, w, h, sub_x - 4, sub_y - 4, sub_w + 8, sc_i(70.0));
            }

            // Native GTA VI toast handles ZeroDay pass/fail notices (no custom overlay pill)
            let _ = ds_banner_on;

            let _ = GdiFlush();

            let pt_dst = POINT { x: tl.x, y: tl.y };
            let sz = SIZE { cx: w, cy: h };
            let pt_src = POINT { x: 0, y: 0 };
            let blend = BLENDFUNCTION {
                BlendOp: 0, // AC_SRC_OVER
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: 1, // AC_SRC_ALPHA
            };
            if let Err(e) = UpdateLayeredWindow(
                hwnd,
                None,
                Some(&pt_dst),
                Some(&sz),
                Some(mem_dc),
                Some(&pt_src),
                COLORREF(0),
                Some(&blend),
                ULW_ALPHA,
            ) {
                let _ = ShowWindow(hwnd, SW_HIDE);
                if z_tick <= 3 {
                    vise_log_msg(&format!("vcos-overlay: UpdateLayeredWindow failed: {:?}", e));
                }
                std::thread::sleep(Duration::from_millis(100));
                continue;
            }
            if GetForegroundWindow() != game_hwnd {
                let _ = ShowWindow(hwnd, SW_HIDE);
                continue;
            }
            // Reveal only a fresh, successfully painted frame.
            if need_pos {
                cur_x = tl.x;
                cur_y = tl.y;
                let _ = SetWindowPos(hwnd, Some(HWND_TOPMOST), tl.x, tl.y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
            } else if !IsWindowVisible(hwnd).as_bool() {
                let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
            }
            if z_tick % 20 == 1 && IsWindowVisible(hwnd).as_bool() {
                PAINTED.store(true, Ordering::Release);
            }
            last_seq = st.state_seq;
            painted_once = true;

            std::thread::sleep(Duration::from_millis(if st.active { 16 } else { 50 }));
        }

        let _ = ShowWindow(hwnd, SW_HIDE);
        let _ = DestroyWindow(hwnd);
        let _ = windows::Win32::UI::WindowsAndMessaging::UnregisterClassW(PCWSTR(cls_name.as_ptr()),Some(hinst.into()));
        let _ = DeleteDC(mem_dc);
        let _ = DeleteObject(HGDIOBJ(f_title.0));
        let _ = DeleteObject(HGDIOBJ(f_bold.0));
        let _ = DeleteObject(HGDIOBJ(f_norm.0));
        if !dib.0.is_null() { let _ = DeleteObject(HGDIOBJ(dib.0)); }
    }
}

#[link(name = "winmm")]
extern "system" {
    fn mciSendStringW(lpsz_command: *const u16, lpsz_return_string: *mut u16, cch_return: u32, hwnd_callback: isize) -> u32;
}

static SFX_SEQ: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(1);

fn sound_name(payload: &str) -> Option<&str> {
    let name = payload.trim().trim_matches('"');
    matches!(
        name,
        "atm.mp3" | "eject.mp3" | "generic.mp3" | "new-target.mp3"
            | "rage.mp3" | "shock.mp3" | "waink_open.mp3"
            | "vcos-mission-complete.mp3" | "vcos-mission-failed.mp3"
    ).then_some(name)
}

fn play_sfx_file(filename: &str) {
    let Some(fname) = sound_name(filename) else { return };
    let path = match std::env::current_exe() {
        Ok(p) => {
            let Some(d) = p.parent() else { return; };
            let c1 = d.join("mods").join("vcOS").join("sfx").join(fname);
            let c2 = d.join("mods").join("vcOS").join("payload").join("scripts").join("vcos_sfx").join(fname);
            let c3 = d.join("scripts").join("vcos_sfx").join(fname);
            if c1.exists() { c1 } else if c2.exists() { c2 } else { c3 }
        }
        Err(_) => return,
    };
    if !path.exists() {
        return;
    }
    let path_str = path.to_string_lossy().to_string();
    let seq = SFX_SEQ.fetch_add(1, Ordering::Relaxed);
    let mut workers = SOUNDS.lock().unwrap_or_else(|e| e.into_inner());
    workers.retain(|t| !t.is_finished());
    if !RUNNING.load(Ordering::Acquire) || workers.len() >= 8 { return; }
    if let Ok(worker) = std::thread::Builder::new().spawn(move || {
        let alias = format!("vcos_sfx_{seq}");
        let close_cmd = wide(&format!("close {alias}"));
        let open_cmd = wide(&format!("open \"{path_str}\" type mpegvideo alias {alias}"));
        let play_cmd = wide(&format!("play {alias} from 0 wait"));
        unsafe {
            mciSendStringW(close_cmd.as_ptr(), std::ptr::null_mut(), 0, 0);
            if mciSendStringW(open_cmd.as_ptr(), std::ptr::null_mut(), 0, 0) == 0 {
                mciSendStringW(play_cmd.as_ptr(), std::ptr::null_mut(), 0, 0);
            }
            mciSendStringW(close_cmd.as_ptr(), std::ptr::null_mut(), 0, 0);
        }
    }) { workers.push(worker); }
}

unsafe extern "C" fn on_vcos_sfx_event(
    _user: *mut c_void,
    _name: ViseStrView,
    payload: ViseStrView,
) {
    play_sfx_file(payload.as_str());
}

static SUB_SFX_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle { id: 0, generation: 0 });
static SUB_DEDSEC_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle { id: 0, generation: 0 });
static SUB_TETHER_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle { id: 0, generation: 0 });
static DEDSEC_TETHER: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0); // 0=white, 1=blue, 2=red

#[derive(Clone, Default)]
struct DedSecHud {
    active: bool,
    objective: String,
    sub_hint: String,
    pct: u8,
    warn_red: bool,
    banner_kind: String,
    banner_title: String,
    banner_sub: String,
    banner_until: Option<Instant>,
    updated_at: Option<Instant>,
}

static DEDSEC_HUD: Mutex<DedSecHud> = Mutex::new(DedSecHud {
    active: false,
    objective: String::new(),
    sub_hint: String::new(),
    pct: 0,
    warn_red: false,
    banner_kind: String::new(),
    banner_title: String::new(),
    banner_sub: String::new(),
    banner_until: None,
    updated_at: None,
});

unsafe extern "C" fn on_dedsec_hud_event(
    _ctx: *mut c_void,
    _name: ViseStrView,
    payload: ViseStrView,
) {
    let raw = payload.as_str().trim().trim_matches('"');
    let parts: Vec<&str> = raw.split('~').collect();
    let Ok(mut d) = DEDSEC_HUD.lock() else { return };
    d.active = parts.first().copied() == Some("1");
    d.objective = parts.get(1).copied().unwrap_or("").to_string();
    d.sub_hint = parts.get(2).copied().unwrap_or("").to_string();
    d.pct = parts.get(3).and_then(|s| s.parse::<u8>().ok()).unwrap_or(0).min(100);
    d.warn_red = parts.get(4).copied() == Some("1");
    let bkind = parts.get(5).copied().unwrap_or("");
    if !bkind.is_empty() {
        d.banner_kind = bkind.to_string();
        d.banner_title = parts.get(6).copied().unwrap_or("").to_string();
        d.banner_sub = parts.get(7).copied().unwrap_or("").to_string();
        d.banner_until = Some(Instant::now() + Duration::from_millis(4500));
    }
    d.updated_at = Some(Instant::now());
}

unsafe extern "C" fn on_dedsec_tether_event(
    _ctx: *mut c_void,
    _name: ViseStrView,
    payload: ViseStrView,
) {
    let raw = payload.as_str().trim().trim_matches('"');
    let mode = match raw {
        "blue" => 1u8,
        "red" => 2u8,
        _ => 0u8,
    };
    DEDSEC_TETHER.store(mode, Ordering::Relaxed);
}

static VCOS_PAUSE_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle { id: 0, generation: 0 });
static VCOS_TICK_HANDLE: Mutex<ViseHandle> = Mutex::new(ViseHandle { id: 0, generation: 0 });
static VCOS_PAUSE_REG: AtomicBool = AtomicBool::new(false);
static VCOS_POLL_ACCUM: Mutex<f64> = Mutex::new(0.0);

pub(crate) fn emit_vcos_cfg(payload_json: &str) -> bool {
    const VISE_EVENT_EMIT_DEFERRED: u32 = 1;
    let ptr = *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner());
    if ptr == 0 {
        return false;
    }
    unsafe {
        let host = &*(ptr as *const ViseHostApiV1);
        if let Some(f) = host.emit_event {
            return f(
                host.ctx,
                ViseStrView { data: c"vcos_cfg".as_ptr(), len: 8 },
                ViseStrView {
                    data: payload_json.as_ptr() as *const c_char,
                    len: payload_json.len(),
                },
                VISE_EVENT_EMIT_DEFERRED,
            ) == VISE_OK;
        }
    }
    false
}

unsafe extern "C" fn on_select_vcos_pause(_user: *mut c_void, _entry: ViseHandle) -> i32 {
    if vise_settings::open_vcos_settings() {
        vise_log_msg("vcos-overlay: opened native GTA VI Settings page");
        return 1;
    }
    0
}

unsafe extern "C" fn on_vcos_tick(_user: *mut c_void, dt: f64) {
    if !VCOS_PAUSE_REG.swap(true, Ordering::AcqRel) {
        let ptr = *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner());
        if ptr != 0 {
            let h = &*(ptr as *const ViseHostApiV1);
            if h.abi_major == 1 && h.abi_minor >= 5 {
                if let Some(reg_pause) = h.register_pause_entry {
                    let desc = VisePauseEntryDescV1 {
                        size: std::mem::size_of::<VisePauseEntryDescV1>() as u32,
                        flags: 0,
                        label: ViseStrView::from_static("vcOS Profiler"),
                        on_select: Some(on_select_vcos_pause),
                        on_command: None,
                        user: std::ptr::null_mut(),
                    };
                    let mut ph = ViseHandle::default();
                    if reg_pause(h.ctx, &desc, &mut ph) == VISE_OK && ph.id != 0 {
                        *VCOS_PAUSE_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = ph;
                    }
                }
            }
        }
    }
    if let Ok(mut acc) = VCOS_POLL_ACCUM.lock() {
        *acc += dt.max(0.0);
        if *acc >= 0.1 {
            *acc = 0.0;
            vise_settings::tick_poll();
        }
    }
}

/// Registers the HUD listener and starts the overlay worker.
///
/// # Safety
/// VISE supplies a valid ABI 1.5+ host until shutdown returns, writable
/// plugin metadata and serialized calls to the plugin lifecycle functions.
#[no_mangle]
pub unsafe extern "C" fn vise_plugin_init(
    host: *const ViseHostApiV1,
    info: *mut VisePluginInfoV1,
) -> i32 {
    if host.is_null() || info.is_null() {
        return 1;
    }
    if (*host).abi_major != 1 || (*host).abi_minor < 5 || (*host).size < std::mem::size_of::<ViseHostApiV1>() as u32 {
        return 1;
    }
    let h = &*host;
    let out = &mut *info;
    out.size = std::mem::size_of::<VisePluginInfoV1>() as u32;
    out.abi_major = 1;
    out.abi_minor = h.abi_minor.min(11);
    out.name = ViseStrView::from_static("vcOS Overlay");
    out.version = ViseStrView::from_static(env!("CARGO_PKG_VERSION"));
    out.author = ViseStrView::from_static("vcOS");
    VCOS_PAUSE_REG.store(false, Ordering::Relaxed);

    if RUNNING.load(Ordering::Acquire) || h.subscribe_event.is_none() || h.unsubscribe_event.is_none() {
        return 1;
    }
    *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner()) = host as usize;
    if let Some(sub) = h.subscribe_event {
        let mut handle = ViseHandle::default();
        let st = sub(
            h.ctx,
            ViseStrView::from_static("vcos:hud"),
            on_vcos_hud_event,
            std::ptr::null_mut(),
            &mut handle,
        );
        if st != VISE_OK {
            *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner()) = 0;
            return 1;
        }
        *SUB_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = handle;
        let mut sfx_h = ViseHandle::default();
        if sub(
            h.ctx,
            ViseStrView::from_static("vcos:sfx"),
            on_vcos_sfx_event,
            std::ptr::null_mut(),
            &mut sfx_h,
        ) == VISE_OK
        {
            *SUB_SFX_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = sfx_h;
        }
        let mut ds_h = ViseHandle::default();
        if sub(
            h.ctx,
            ViseStrView::from_static("dedsec:hud"),
            on_dedsec_hud_event,
            std::ptr::null_mut(),
            &mut ds_h,
        ) == VISE_OK
        {
            *SUB_DEDSEC_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = ds_h;
        }
        let mut th_h = ViseHandle::default();
        if sub(
            h.ctx,
            ViseStrView::from_static("dedsec:tether"),
            on_dedsec_tether_event,
            std::ptr::null_mut(),
            &mut th_h,
        ) == VISE_OK
        {
            *SUB_TETHER_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = th_h;
        }
    }
    if let Some(reg_tick) = h.register_tick {
        let mut th = ViseHandle::default();
        if reg_tick(h.ctx, on_vcos_tick, std::ptr::null_mut(), &mut th) == VISE_OK && th.id != 0 {
            *VCOS_TICK_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = th;
        }
    }
    if !RUNNING.swap(true, Ordering::SeqCst) {
        if let Ok(thread) = std::thread::Builder::new().spawn(overlay_thread) {
            *OVERLAY.lock().unwrap_or_else(|e| e.into_inner()) = Some(thread);
        } else {
            vise_plugin_shutdown(host);
            return 1;
        }
    }
    if let Some(log) = h.log {
        log(h.ctx, 2, ViseStrView::from_static(concat!("vcos-overlay ", env!("CARGO_PKG_VERSION"), " initialized")));
    }
    VISE_OK
}

/// Unsubscribes while the host is alive, then joins all plugin workers.
///
/// # Safety
/// Called by the same VISE host as initialization before unloading the DLL.
/// The host must not start any more callbacks after unsubscription.
#[no_mangle]
pub unsafe extern "C" fn vise_plugin_shutdown(host: *const ViseHostApiV1) {
    vise_settings::shutdown();
    RUNNING.store(false, Ordering::SeqCst);
    if !host.is_null() {
        let h = &*host;
        let ph = std::mem::take(&mut *VCOS_PAUSE_HANDLE.lock().unwrap_or_else(|e| e.into_inner()));
        if ph.id != 0 {
            if let Some(f) = h.unregister_pause_entry { f(h.ctx, ph); }
        }
        let th = std::mem::take(&mut *VCOS_TICK_HANDLE.lock().unwrap_or_else(|e| e.into_inner()));
        if th.id != 0 {
            if let Some(f) = h.unregister_tick { f(h.ctx, th); }
        }
    }
    for slot in [&SUB_HANDLE, &SUB_SFX_HANDLE, &SUB_DEDSEC_HANDLE, &SUB_TETHER_HANDLE] {
        let handle = std::mem::take(&mut *slot.lock().unwrap_or_else(|e|e.into_inner()));
        if !host.is_null() && handle.id != 0 {
            let h = &*host;
            if let Some(unsub) = h.unsubscribe_event { unsub(h.ctx,handle); }
        }
    }
    if let Some(worker) = OVERLAY.lock().unwrap_or_else(|e|e.into_inner()).take() {
        let _ = worker.join();
    }
    for worker in SOUNDS.lock().unwrap_or_else(|e|e.into_inner()).drain(..) {
        let _ = worker.join();
    }
    PAINTED.store(false,Ordering::Release);
    *HUD_STATE.lock().unwrap_or_else(|e|e.into_inner()) = HudState::default();
    *HOST_PTR.lock().unwrap_or_else(|e| e.into_inner()) = 0;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remote_profile_disables_local_actions_and_legacy_frames_clear_portrait_data() {
        let mut st = HudState::default();
        let fields = [
            "1", "1", "1", "1", "1", "0.54", "0.62", "1", "0.5", "0.5", "0.47", "0.46",
            "127", "PED:1:0X000000000000002A:4m", "AP", "", "", "", "CCTV   /   Read only",
            "", "0", "", "", "0.1,0.4,C", "0", "", "1", "110", "0.08", "2.6 m/s   /   Wallet", "1",
        ];
        assert!(parse_hud_payload(&fields.join("~"), &mut st));
        assert!(st.remote && st.is_ped && st.has_target);
        assert!(!st.lt_locked && !st.line_on);
        assert_eq!(st.ui_scale, 110);
        assert_eq!(st.head_span, 0.08);
        assert_eq!(st.detail, "2.6 m/s   /   Wallet");
        assert_eq!(st.peers, vec![(0.1, 0.4, 'C')]);
        assert!(parse_prompt_rows(&st.prompts, 0).is_empty());
        assert!(parse_hud_payload(&fields[..22].join("~"), &mut st));
        assert!(!st.remote);
        assert!(st.line_on && st.lt_locked);
        assert_eq!(st.head_span, 0.0);
        assert!(st.detail.is_empty());
    }

    #[test]
    fn malformed_frames_never_become_portraits_or_large_screen_offsets() {
        let mut st = HudState::default();
        let fields = [
            "1", "1", "1", "1", "1", "1e30", "-0.21", "1", "0.5", "0.2", "1e99", "0.46",
            "127", "PED:1:0X2A:4m", "A", "", "", "", "", "", "0", "", "",
            "0.1,0.4,P;0.5,1e30,V", "111", "0.1,0.1;1e30,0.5", "1", "0", "0.15", "Moving", "0",
        ];
        assert!(parse_hud_payload(&fields.join("~"), &mut st));
        assert!(!st.phone_valid);
        assert_eq!(st.head_span, 0.0);
        assert_eq!(st.ui_scale, 70);
        assert_eq!(st.crypto_pct, 100);
        assert_eq!(st.peers.len(), 1);
        assert_eq!(st.crypto_ring.len(), 1);
        assert!(!parse_hud_payload(&"~".repeat(MAX_EVENT_BYTES + 1), &mut st));
        assert!(!parse_hud_payload("1~1~1", &mut st));
        assert_eq!(st.state_seq, 1);
    }

    #[test]
    fn surface_size_covers_8k_and_rejects_unusable_dibs() {
        assert_eq!(surface_len(7680, 4320), Some(33_177_600));
        assert_eq!(surface_len(640, 360), Some(230_400));
        for (w, h) in [(0, 0), (-1, 360), (640, -1), (1, 1), (32768, 16384), (i32::MAX, i32::MAX)] {
            assert_eq!(surface_len(w, h), None);
        }
    }

    #[test]
    fn sound_events_resolve_only_bundled_effects() {
        for file in ["atm.mp3", "eject.mp3", "generic.mp3", "new-target.mp3",
                     "rage.mp3", "shock.mp3", "waink_open.mp3"] {
            assert_eq!(sound_name(&format!("\"{file}\"")), Some(file));
            let effects = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../payload/scripts/vcos_sfx");
            assert!(effects.join(file).is_file());
        }
        for invalid in ["", "../atm.mp3", "other.mp3", "atm.mp3\0", "file:///atm.mp3", "atm.mp3 wait"] {
            assert_eq!(sound_name(invalid), None);
        }
    }

    #[test]
    fn advanced_atm_prompt_preserves_quick_trace_and_respects_availability() {
        let rows = parse_prompt_rows("[A] Hack ATM   [X] Switchboard 2x", 0);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].0, "A");
        assert_eq!(rows[1], ("X", "Switchboard 2x".to_owned(), 0.0, 0.0));
        assert_eq!(parse_prompt_rows("[A] Hack ATM", 0).len(), 1);
        assert!(parse_prompt_rows("", 0).is_empty());
    }

    #[test]
    fn device_prompts_and_invalid_cooldowns() {
        assert_eq!(parse_prompt_rows("[A] Hack ATM", 0)[0].1, "Hack ATM");
        assert_eq!(parse_prompt_rows("[A] View CCTV", 0)[0].1, "View CCTV");
        let rows = parse_prompt_rows("Shock |CD:X=inf/inf,Y=100/10", 0);
        assert!(rows.iter().all(|(_, _, rem, tot)| *rem == 0.0 && *tot == 0.0));
    }

    #[test]
    fn parses_json_quoted_tilde_payload() {
        let mut st = HudState { ui_scale: 133, ..HudState::default() };
        let raw = "\"1~1~1~1~1~0.42~0.75~1~0.51~0.49~0.51~0.42~PED123~Tyler Miller~TM~OWES CHILD SUPPORT~Barista~Age: 28 | $42000~[A] Electrocute [X] Skim [LB] Frame~Skimmed +$80~1~vcOS st=9 WAiNK=ON peds=3\"";
        assert!(parse_hud_payload(raw, &mut st));
        assert!(st.active);
        assert!(st.enabled);
        assert!(st.has_target);
        assert!(st.debug_on);
        assert_eq!(st.name, "Tyler Miller");
        assert_eq!(st.fact, "OWES CHILD SUPPORT");
        assert_eq!(st.debug_line, "vcOS st=9 WAiNK=ON peds=3");
        assert!(st.peers.is_empty());
        assert_eq!(st.state_seq, 1);

        // 23-field backwards compatibility (cash_popup present, no peers)
        let raw23 = "\"1~1~0~1~1~0.42~0.75~1~0.51~0.49~0.51~0.42~PED124~Jane Doe~JD~LIKES DOGS~Chef~Age: 30 | $52000~[A] Zap~Toast~0~dbg~+$120\"";
        assert!(parse_hud_payload(raw23, &mut st));
        assert_eq!(st.cash_popup, "+$120");
        assert!(st.peers.is_empty());
        assert_eq!(st.state_seq, 2);
    }

    #[test]
    fn parses_24_field_peers_with_cap_and_malformed_filtering() {
        let mut st = HudState { ui_scale: 133, ..HudState::default() };
        // Include malformed entries (missing kind, non-numeric, extra col, NaN) and 18 valid entries to verify cap at 16
        let mut peers_list = vec![
            "bad".to_string(),
            "0.1,0.2".to_string(),
            "abc,0.2,P".to_string(),
            "NaN,0.2,P".to_string(),
            "0.1,0.2,P,extra".to_string(),
        ];
        for i in 0..18 {
            let kind = match i % 3 {
                0 => 'P',
                1 => 'V',
                _ => 'A',
            };
            peers_list.push(format!("{:.3},{:.3},{}", 0.1 + i as f32 * 0.04, 0.25 + (i % 4) as f32 * 0.1, kind));
        }
        let raw = format!(
            "\"1~1~0~1~1~0.5~0.5~1~0.5~0.5~0.5~0.4~100~VEHICLE LINK~VL~Parked~Sedan~200m~Forward~~1~dbg~+$0~{}\"",
            peers_list.join(";")
        );
        assert!(parse_hud_payload(&raw, &mut st));
        assert_eq!(st.peers.len(), 16);
        assert_eq!(st.peers[0].2, 'P');
        assert_eq!(st.peers[1].2, 'V');
        assert_eq!(st.peers[2].2, 'A');
        assert!((st.peers[0].0 - 0.1).abs() < 0.001);
        assert!((st.peers[0].1 - 0.25).abs() < 0.001);
    }

    #[test]
    fn fix_alpha_nonzero_rect_preserves_transparent_background() {
        let w = 16i32;
        let h = 16i32;
        let mut buf = vec![0u32; (w * h) as usize];
        // Drawn non-zero RGB pixel with alpha=0 inside rect
        buf[(5 * w + 5) as usize] = 0x0026D8F5;
        // Drawn non-zero RGB pixel with alpha=0 outside rect
        buf[(w + 1) as usize] = 0x00FFFFFF;
        // Pre-existing non-zero alpha pixel inside rect should remain untouched
        buf[(6 * w + 6) as usize] = 0xEB102B52;

        unsafe {
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, 4, 4, 4, 4);
        }

        // Untouched transparent background remains 0x00000000
        assert_eq!(buf[(4 * w + 4) as usize], 0x00000000);
        // Inside rect, alpha=0 non-zero RGB pixel got 0xFF alpha
        assert_eq!(buf[(5 * w + 5) as usize], 0xFF26D8F5);
        // Pre-existing alpha pixel kept its alpha
        assert_eq!(buf[(6 * w + 6) as usize], 0xEB102B52);
        // Outside rect was not touched
        assert_eq!(buf[(w + 1) as usize], 0x00FFFFFF);
    }

    #[test]
    fn layered_window_renders_blue_profile_card_and_succeeds() {
        unsafe {
            let hinst = GetModuleHandleW(None).unwrap_or_default();
            let cls_name = wide("vcOS_Test_Overlay_Class");
            let wc = WNDCLASSW {
                lpfnWndProc: Some(wnd_proc),
                hInstance: hinst.into(),
                lpszClassName: PCWSTR(cls_name.as_ptr()),
                ..Default::default()
            };
            RegisterClassW(&wc);
            let title = wide("vcOS Test Overlay");
            let hwnd = CreateWindowExW(
                WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
                PCWSTR(cls_name.as_ptr()),
                PCWSTR(title.as_ptr()),
                WS_POPUP,
                0, 0, 800, 600,
                None, None, Some(hinst.into()), None,
            ).expect("CreateWindowExW failed");

            let mem_dc = CreateCompatibleDC(None);
            let bmi = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: 800,
                    biHeight: -600,
                    biPlanes: 1,
                    biBitCount: 32,
                    biCompression: BI_RGB.0,
                    ..Default::default()
                },
                ..Default::default()
            };
            let mut bits_ptr: *mut c_void = std::ptr::null_mut();
            let dib = CreateDIBSection(Some(mem_dc), &bmi, DIB_RGB_COLORS, &mut bits_ptr, None, 0)
                .expect("CreateDIBSection failed");
            SelectObject(mem_dc, HGDIOBJ(dib.0));
            let bits = bits_ptr as *mut u32;
            std::ptr::write_bytes(bits, 0, 800 * 600);

            let font_name = wide("Bahnschrift");
            let f_title = CreateFontW(22, 0, 0, 0, FW_BOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(5), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            let f_bold = CreateFontW(15, 0, 0, 0, FW_SEMIBOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(5), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            let f_norm = CreateFontW(14, 0, 0, 0, FW_NORMAL.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(5), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));

            let mut st = HudState { ui_scale: 133, ..HudState::default() };
            st.name = "Tyler Miller".into();
            st.fact = "Paid parking ticket late".into();
            st.job_line = "Marine Mechanic".into();
            st.age_line = "Age: 28  |  Income: $42000  |  5m".into();
            st.prompts = "[A] Shock  [X] Skim Cash  [Y] Distract".into();

            SetBkMode(mem_dc, TRANSPARENT);
            let cx = 60;
            let cy = 80;
            let card_w = 224;
            let card_h = 104;
            render_profile_card(mem_dc, bits, 800, 600, cx, cy, card_w, card_h, 1, f_title, f_bold, f_norm, &st);

            // Verify untouched outside pixel remains transparent 0x00000000
            assert_eq!(*bits.add(10 * 800 + 10), 0x00000000);

            // Verify header pixel (dark charcoal WD1 header)
            let hdr_px = *bits.add((cy + 3) as usize * 800 + (cx + card_w - 10) as usize);
            let hdr_a = (hdr_px >> 24) & 0xFF;
            assert_eq!(hdr_a, CARD_HEADER_ALPHA as u32, "header alpha mismatch: 0x{:08X}", hdr_px);

            // Verify white WD1 fact bar pixel
            let fact_px = *bits.add((cy + 28) as usize * 800 + (cx + card_w - 10) as usize);
            let fact_a = (fact_px >> 24) & 0xFF;
            let fact_r = (fact_px >> 16) & 0xFF;
            let fact_b = fact_px & 0xFF;
            assert_eq!(fact_a, CARD_FACT_BG_ALPHA as u32, "fact bar alpha mismatch: 0x{:08X}", fact_px);
            assert!(fact_r > 200 && fact_b > 200, "expected white WD1 fact bar, got 0x{:08X}", fact_px);

            // Verify 3px left cyan accent strip
            let acc_px = *bits.add((cy + 10) as usize * 800 + (cx + 2) as usize);
            assert_eq!(acc_px, 0xFF26D8F5, "expected cyan accent 0xFF26D8F5, got 0x{:08X}", acc_px);

            // Verify footer dark slate body
            let bar_px = *bits.add((cy + card_h - 4) as usize * 800 + (cx + card_w - 8) as usize);
            assert_eq!((bar_px >> 24) & 0xFF, CARD_BODY_ALPHA as u32);

            // Verify crisp white text pixels were rendered in the header name region
            let mut found_white_text = false;
            for py in (cy + 2)..(cy + 24) {
                for px in (cx + 10)..(cx + 140) {
                    let v = *bits.add(py as usize * 800 + px as usize);
                    let a = (v >> 24) & 0xFF;
                    let r = (v >> 16) & 0xFF;
                    let g = (v >> 8) & 0xFF;
                    let b = v & 0xFF;
                    if a == 255 && r > 200 && g > 200 && b > 200 {
                        found_white_text = true;
                        break;
                    }
                }
                if found_white_text {
                    break;
                }
            }
            assert!(found_white_text, "expected crisp white text pixels in blue card header");

            let pt_dst = POINT { x: 0, y: 0 };
            let sz = SIZE { cx: 800, cy: 600 };
            let pt_src = POINT { x: 0, y: 0 };
            let blend = BLENDFUNCTION {
                BlendOp: 0,
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: 1,
            };
            UpdateLayeredWindow(
                hwnd,
                None,
                Some(&pt_dst),
                Some(&sz),
                Some(mem_dc),
                Some(&pt_src),
                COLORREF(0),
                Some(&blend),
                ULW_ALPHA,
            ).expect("UpdateLayeredWindow failed");

            let _ = DeleteDC(mem_dc);
            let _ = DeleteObject(HGDIOBJ(f_title.0));
            let _ = DeleteObject(HGDIOBJ(f_bold.0));
            let _ = DeleteObject(HGDIOBJ(f_norm.0));
            let _ = DestroyWindow(hwnd);
            let _ = windows::Win32::UI::WindowsAndMessaging::UnregisterClassW(
                PCWSTR(cls_name.as_ptr()), Some(hinst.into()),
            );
            let _ = DeleteObject(HGDIOBJ(dib.0));
        }
    }

    #[test]
    fn parses_all_vcos_luau_hud_payload_variants() {
        let mut st = HudState { ui_scale: 133, ..HudState::default() };

        // 1. Inactive 23-field payload emitted by vcos.luau emit_hud_payload(false)
        let inactive = "\"0~1~0~1~0~0~0~0~0~0~0~0~~~~~~~~~1~vcOS [F8/F9] st=-1 mode=1 WAiNK=OFF~\"";
        assert!(parse_hud_payload(inactive, &mut st));
        assert!(!st.active);
        assert!(st.enabled);
        assert!(!st.has_target);
        assert!(st.peers.is_empty());

        // 2. Active PED payload with uppercase 0X hex from string.upper(mh)
        let ped_payload = "\"1~1~0~1~1~0.4100~0.7600~1~0.5120~0.4880~0.5120~0.4210~123456789~PED:1:0X6B13B6B43F959856:6m~~~~~[X / E] Hack Ped~~1~vcOS [F8/F9] st=9 p=3 e=0 v=1 a=0 cone=2~~0.312,0.540,P;0.741,0.482,V\"";
        assert!(parse_hud_payload(ped_payload, &mut st));
        assert!(st.active);
        assert!(st.has_target);
        assert!(!st.name.is_empty());
        assert!(st.age_line.ends_with("6m"), "expected distance suffix 6m, got {}", st.age_line);
        assert_eq!(st.prompts, "[X / E] Hack Ped");
        assert_eq!(st.peers.len(), 2);

        // 3. Active VEHICLE LINK payload
        let veh_payload = "\"1~1~1~1~1~0.4100~0.7600~1~0.6000~0.5000~0.6000~0.4500~98765~VEHICLE LINK~VH~REMOTE DRIVE-BY-WIRE READY~Distance: 9m~[A] Forward  [X] Alarm  [Y] Disarm~[A] Forward   [X] Alarm   [Y] Disarm~Vehicle boosted forward!~1~dbg~+$0~\"";
        assert!(parse_hud_payload(veh_payload, &mut st));
        assert_eq!(st.profile_category, "Vehicle");
        assert!(st.prompts.contains("Forward"));
        assert!(st.peers.is_empty());

        // 4. Active FLEECA ATM payload
        let atm_payload = "\"1~1~0~1~1~0.4100~0.7600~1~0.5000~0.5000~0.5000~0.4500~55555~FLEECA ATM~$~CASH DISPENSER EXPLOITABLE~Leonida ATM Terminal~Status: Vulnerable~[A] Jackpot ATM~~1~dbg~+$950~\"";
        assert!(parse_hud_payload(atm_payload, &mut st));
        assert_eq!(st.profile_category, "ATM");
        assert!(st.prompts.contains("Jackpot"));
        assert_eq!(st.cash_popup, "+$950");
    }

    #[test]
    fn fix_alpha_nonzero_rect_clips_out_of_bounds_safely() {
        let w = 16i32;
        let h = 16i32;
        let mut buf = vec![0u32; (w * h) as usize];
        // Edge pixels inside bounds
        buf[0] = 0x00112233;
        buf[(15 * w + 15) as usize] = 0x00445566;

        unsafe {
            // Partially negative top-left
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, -4, -4, 8, 8);
            // Partially past bottom-right
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, 12, 12, 10, 10);
            // Completely off-screen right/bottom and left/top
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, 32, 32, 8, 8);
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, -20, -20, 8, 8);
        }

        assert_eq!(buf[0], 0xFF112233);
        assert_eq!(buf[(15 * w + 15) as usize], 0xFF445566);
        assert_eq!(buf[1], 0x00000000);
    }

    #[test]
    fn regression_fix_alpha_nonzero_rect_handles_extreme_coords_without_overflow() {
        let w = 16i32;
        let h = 16i32;
        let mut buf = vec![0u32; (w * h) as usize];
        unsafe {
            fix_alpha_nonzero_rect(buf.as_mut_ptr(), w, h, i32::MAX - 2, 0, 10, 4);
            fix_alpha_rect(buf.as_mut_ptr(), w, h, i32::MAX - 2, 0, 10, 4, 255);
        }
    }

    #[test]
    fn regression_parse_hud_payload_sanitizes_non_finite_coords() {
        let mut st = HudState { ui_scale: 133, ..HudState::default() };
        let raw = "\"1~1~0~1~1~NaN~inf~1~-inf~NaN~inf~-inf~123~VEHICLE LINK~VH~fact~job~age~Forward~~1~dbg~\"";
        assert!(parse_hud_payload(raw, &mut st));
        assert!(st.phone_sx.is_finite(), "phone_sx should be finite, got {}", st.phone_sx);
        assert!(st.phone_sy.is_finite(), "phone_sy should be finite, got {}", st.phone_sy);
        assert!(st.tx.is_finite(), "tx should be finite, got {}", st.tx);
        assert!(st.ty.is_finite(), "ty should be finite, got {}", st.ty);
        assert!(st.head_sx.is_finite(), "head_sx should be finite, got {}", st.head_sx);
        assert!(st.head_sy.is_finite(), "head_sy should be finite, got {}", st.head_sy);
        assert!(!st.phone_valid, "non-finite phone coords should clear phone_valid");
        assert!(!st.has_target, "non-finite target coords should clear has_target");
    }

    #[test]
    fn debug_bar_width_handles_small_windows_without_panic() {
        assert_eq!(compute_debug_bar_width(40, 1), None);
        assert_eq!(compute_debug_bar_width(40, 59), None);
        assert_eq!(compute_debug_bar_width(40, 60), Some(20));
        assert_eq!(compute_debug_bar_width(40, 320), Some(280));
        assert_eq!(compute_debug_bar_width(10, 360), Some(320));
        assert_eq!(compute_debug_bar_width(10, 1920), Some(320));
        assert_eq!(compute_debug_bar_width(500, 1920), Some(1880));
    }

    #[test]
    fn mode_indicator_is_completely_hidden_when_inactive() {
        let w = 800i32;
        let h = 600i32;
        let mut buf = vec![0u32; (w * h) as usize];
        let mut st = HudState { ui_scale: 133, ..HudState::default() };
        st.active = false;
        st.enabled = true;
        unsafe {
            render_mode_indicator(buf.as_mut_ptr(), w, h, &st);
        }
        let dot_x = w - MODE_BOX_SIZE - MODE_BOX_RIGHT_MARGIN;
        let dot_y = h / 2 - MODE_BOX_SIZE / 2;
        for y in dot_y..(dot_y + MODE_BOX_SIZE) {
            for x in dot_x..(dot_x + MODE_BOX_SIZE) {
                assert_eq!(
                    buf[(y * w + x) as usize],
                    0,
                    "expected zero pixel at ({}, {}) when !st.active",
                    x,
                    y
                );
            }
        }
        assert!(buf.iter().all(|&p| p == 0), "entire DIB must remain untouched when !st.active");
    }

    #[test]
    fn mode_indicator_renders_blue_box_and_antialiased_phone_hacker_glyph_when_active() {
        let w = 800i32;
        let h = 600i32;
        let mut buf = vec![0u32; (w * h) as usize];
        let mut st = HudState { ui_scale: 133, ..HudState::default() };
        st.active = true;
        st.enabled = true;
        unsafe {
            render_mode_indicator(buf.as_mut_ptr(), w, h, &st);
        }

        let dot_x = w - MODE_BOX_SIZE - MODE_BOX_RIGHT_MARGIN;
        let dot_y = h / 2 - MODE_BOX_SIZE / 2;
        let mut blue_bg_pixels = 0usize;
        let mut white_glyph_pixels = 0usize;
        let mut dark_screen_pixels = 0usize;
        let mut aa_edge_pixels = 0usize;

        for y in dot_y..(dot_y + MODE_BOX_SIZE) {
            for x in dot_x..(dot_x + MODE_BOX_SIZE) {
                let px = buf[(y * w + x) as usize];
                let a = (px >> 24) & 0xFF;
                let r = (px >> 16) & 0xFF;
                let g = (px >> 8) & 0xFF;
                let b = px & 0xFF;
                if a > 0 && a < 235 {
                    aa_edge_pixels += 1;
                }
                if a >= 230 && b > 190 && g > 140 && r < 45 {
                    blue_bg_pixels += 1;
                }
                if a >= 230 && r > 225 && g > 225 && b > 225 {
                    white_glyph_pixels += 1;
                }
                if a >= 230 && r < 30 && g < 55 && b < 75 {
                    dark_screen_pixels += 1;
                }
            }
        }
        assert!(blue_bg_pixels > 150, "expected blue rounded box pixels, got {}", blue_bg_pixels);
        assert!(white_glyph_pixels > 40, "expected crisp white phone hacker glyph pixels, got {}", white_glyph_pixels);
        assert!(dark_screen_pixels > 30, "expected dark smartphone screen inset pixels, got {}", dark_screen_pixels);
        assert!(aa_edge_pixels > 10, "expected anti-aliased corner/edge pixels, got {}", aa_edge_pixels);

        // Standby mode should use orange/amber box instead of blue
        let mut buf_standby = vec![0u32; (w * h) as usize];
        st.enabled = false;
        unsafe {
            render_mode_indicator(buf_standby.as_mut_ptr(), w, h, &st);
        }
        let sample_px = buf_standby[((dot_y + 4) * w + (dot_x + 4)) as usize];
        let sr = (sample_px >> 16) & 0xFF;
        let sb = sample_px & 0xFF;
        assert!(sr > 200 && sb < 60, "expected standby orange box pixel, got 0x{:08X}", sample_px);
    }

    #[test]
    fn emotion_icon_fits_exclusively_in_update_row_with_smooth_aa_and_zero_foot_spill() {
        unsafe {
            let w = 800i32;
            let h = 600i32;
            let mem_dc = CreateCompatibleDC(None);
            let bmi = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: w,
                    biHeight: -h,
                    biPlanes: 1,
                    biBitCount: 32,
                    biCompression: BI_RGB.0,
                    ..Default::default()
                },
                ..Default::default()
            };
            let mut bits_ptr: *mut c_void = std::ptr::null_mut();
            let dib = CreateDIBSection(Some(mem_dc), &bmi, DIB_RGB_COLORS, &mut bits_ptr, None, 0)
                .expect("CreateDIBSection failed");
            SelectObject(mem_dc, HGDIOBJ(dib.0));
            let bits = bits_ptr as *mut u32;

            let font_name = wide("Bahnschrift");
            let f_title = CreateFontW(21, 0, 0, 0, FW_BOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            let f_bold = CreateFontW(15, 0, 0, 0, FW_SEMIBOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            let f_norm = CreateFontW(14, 0, 0, 0, FW_NORMAL.0 as i32, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, FONT_QUALITY(4), DEFAULT_PITCH.0 as u32, PCWSTR(font_name.as_ptr()));
            SetBkMode(mem_dc, TRANSPARENT);

            let cx = 60;
            let cy = 80;
            let card_w = 300;
            let card_h = 112;
            let hdr_h = 28;
            let fact_h = 38;

            for seed in 0..5u64 {
                std::ptr::write_bytes(bits, 0, (w * h) as usize);
                let mut st = HudState { ui_scale: 133, ..HudState::default() };
                st.target_id = seed.to_string();
                st.profile_category = "Ped".into();
                st.name = "Alex Rivera".into();
                st.fact = "Bought three iced coffees in a row".into();
                st.job_line = "Marine Mechanic".into();
                st.age_line = "Age: 28  |  $42000  |  5m".into();

                render_profile_card(mem_dc, bits, w, h, cx, cy, card_w, card_h, 1, f_title, f_bold, f_norm, &st);

                let ix = cx + 10;
                let iy = cy + hdr_h + (fact_h - 30) / 2;
                let mut icon_pixels = 0usize;
                let mut smooth_aa_pixels = 0usize;

                // Expected premultiplied white fact background pixel for CARD_FACT_BG_COLOR (0xF4) at alpha 246
                let bg_c = (0xF4u32 * CARD_FACT_BG_ALPHA as u32) / 255;
                let expected_fact_bg = (CARD_FACT_BG_ALPHA as u32) << 24 | (bg_c << 16) | (bg_c << 8) | bg_c;

                for py in (cy + hdr_h)..(cy + hdr_h + fact_h) {
                    for px in ix..(ix + 30) {
                        let v = *bits.add(py as usize * w as usize + px as usize);
                        let a = (v >> 24) & 0xFF;
                        assert!(
                            a >= CARD_FACT_BG_ALPHA as u32 && a <= 255,
                            "unexpected alpha {} in fact icon region",
                            a
                        );
                        if v != expected_fact_bg {
                            icon_pixels += 1;
                            if a > CARD_FACT_BG_ALPHA as u32 && a < 255 {
                                smooth_aa_pixels += 1;
                            }
                        }
                    }
                }
                assert!(icon_pixels > 250, "seed {} expected >250 icon pixels, got {}", seed, icon_pixels);
                assert!(smooth_aa_pixels > 20, "seed {} expected smooth AA edge alphas (247..254), got {}", seed, smooth_aa_pixels);

                // Top and bottom margins inside fact row outside icon bounds (iy..iy+30) must be clean fact bg
                for py in (cy + hdr_h)..iy {
                    for px in ix..(ix + 30) {
                        let v = *bits.add(py as usize * w as usize + px as usize);
                        assert_eq!(
                            v, expected_fact_bg,
                            "seed {} emotion icon spilled into top fact margin at ({}, {}): 0x{:08X}",
                            seed, px, py, v
                        );
                    }
                }
                for py in (iy + 30)..(cy + hdr_h + fact_h) {
                    for px in ix..(ix + 30) {
                        let v = *bits.add(py as usize * w as usize + px as usize);
                        assert_eq!(
                            v, expected_fact_bg,
                            "seed {} emotion icon spilled into bottom fact margin at ({}, {}): 0x{:08X}",
                            seed, px, py, v
                        );
                    }
                }

                // Foot row directly under icon (cx+10..cx+40, cy+hdr_h+fact_h..cy+hdr_h+fact_h+4) must remain untouched dark body
                for py in (cy + hdr_h + fact_h)..(cy + hdr_h + fact_h + 4) {
                    for px in ix..(ix + 30) {
                        let v = *bits.add(py as usize * w as usize + px as usize);
                        assert_eq!(
                            (v >> 24) & 0xFF,
                            CARD_BODY_ALPHA as u32,
                            "seed {} emotion icon spilled into foot row at ({}, {}): 0x{:08X}",
                            seed, px, py, v
                        );
                    }
                }
            }

            let _ = DeleteDC(mem_dc);
            let _ = DeleteObject(HGDIOBJ(f_title.0));
            let _ = DeleteObject(HGDIOBJ(f_bold.0));
            let _ = DeleteObject(HGDIOBJ(f_norm.0));
            let _ = DeleteObject(HGDIOBJ(dib.0));
        }
    }

    #[test]
    fn ped_prompt_badge_parses_panic_flee_label() {
        let rows = parse_prompt_rows("[A] Shock Phone  [X] Skim Cash  [Y] Panic / Flee", 0);
        let labels = |v: &[(&'static str,String,f32,f32)]| v.iter().map(|(key,name,_,_)| (*key,name.clone())).collect::<Vec<_>>();
        assert_eq!(labels(&rows), vec![("A", "Shock Phone".to_string()), ("X", "Skim Cash".to_string()), ("Y", "Panic / Flee".to_string())]);

        let crypto_rows = parse_prompt_rows("[A] Shock Phone  [X] Skim Crypto  [Y] Panic / Flee", 45);
        assert_eq!(
            labels(&crypto_rows),
            vec![("A", "Shock Phone".to_string()), ("X", "Draining Crypto".to_string()), ("Y", "Panic / Flee".to_string())]
        );
    }
}
