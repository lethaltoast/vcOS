//! Native VISE ABI 1.11 GTA VI Pause -> Settings Page bridge (`vcOS Profiler`)
//! via runtime lookup of `vise_core.dll` -> `vise_core_get_gameui_api`.

#![allow(dead_code, non_snake_case)]

use std::ffi::{c_char, c_void, CString};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use windows::core::{s, PCSTR};
use windows::Win32::System::LibraryLoader::{GetModuleHandleA, GetProcAddress};

use crate::emit_vcos_cfg;

const VISE_OK: i32 = 0;
const VISE_SETTINGS_ROW_BOOL: u32 = 0;
const VISE_SETTINGS_ROW_LIST: u32 = 3;

type SettingsCreateFn = unsafe extern "C" fn(*mut c_void, *const c_char, *mut u32) -> i32;
type SettingsDestroyFn = unsafe extern "C" fn(*mut c_void, u32) -> i32;
type SettingsTabAddFn = unsafe extern "C" fn(*mut c_void, u32, *const c_char, *mut u32) -> i32;
type SettingsSectionAddFn = unsafe extern "C" fn(*mut c_void, u32, *const c_char, *mut u32) -> i32;
type SettingsRowAddFn =
    unsafe extern "C" fn(*mut c_void, u32, *const ViseSettingsRowDescV1, *mut u32) -> i32;
type SettingsRowPollFn =
    unsafe extern "C" fn(*mut c_void, u32, *mut i32, *mut f32, *mut i32) -> i32;
type SettingsPageOpenFn = unsafe extern "C" fn(*mut c_void, u32) -> i32;

#[repr(C)]
struct ViseSettingsRowDescV1 {
    size: u32,
    kind: u32,
    label: *const c_char,
    help: *const c_char,
    int_value: i32,
    int_min: i32,
    int_max: i32,
    int_step: i32,
    int_default: i32,
    float_value: f32,
    float_min: f32,
    float_max: f32,
    float_step: f32,
    float_default: f32,
    options: *const *const c_char,
    option_count: u32,
    flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct ViseGameUiApiV1 {
    size: u32,
    version: u32,
    available: u32,
    reserved: u32,
    ctx: *mut c_void,

    status: *const c_void,
    notice_show: *const c_void,
    notice_cancel: *const c_void,
    hud_show: *const c_void,
    hud_poll: *const c_void,
    prompt_show: *const c_void,
    prompt_pressed: *const c_void,
    prompt_hide: *const c_void,
    group_show: *const c_void,
    group_poll: *const c_void,
    group_close: *const c_void,
    page_show: *const c_void,
    page_close: *const c_void,
    page_update: *const c_void,
    page_poll: *const c_void,
    phone_app_add: *const c_void,
    phone_app_remove: *const c_void,
    phone_reminder_add: *const c_void,
    phone_message_send: *const c_void,
    phone_feed_post: *const c_void,
    phone_wallpaper_set: *const c_void,
    phone_picture_set: *const c_void,
    pause_row_add: *const c_void,
    pause_row_remove: *const c_void,
    settings_section_add: *const c_void,
    settings_section_remove: *const c_void,
    settings_row_add: *const c_void,
    settings_row_remove: *const c_void,
    settings_row_add_ex: *const c_void,
    settings_row_poll: *const c_void,
    radio_station_add: *const c_void,
    radio_station_remove: *const c_void,
    radio_tile_set: *const c_void,
    picture_load: *const c_void,
    picture_release: *const c_void,
    picture_bind: *const c_void,
    game_atlas: *const c_void,
    texture_set_request: *const c_void,
    texture_set_release: *const c_void,
    phone_is_open: *const c_void,
    phone_screen_rect: *const c_void,
    phone_set_screen_rect: *const c_void,
    phone_contact_add: *const c_void,
    phone_contact_remove: *const c_void,
    phone_contact_poll: *const c_void,
    phone_app_poll: *const c_void,
    mission_flag_get: *const c_void,
    phone_app_add_clone: *const c_void,
    phone_app_lock: *const c_void,
    save_data_get: *const c_void,
    save_data_set: *const c_void,
    phone_label_watch: *const c_void,
    phone_label_show: *const c_void,
    phone_label_rows: *const c_void,
    page_update_buttons: *const c_void,
    text_key: *const c_void,
    text_key_release: *const c_void,
    phone_call_show: *const c_void,
    phone_call_update: *const c_void,
    phone_call_end: *const c_void,
    phone_call_state: *const c_void,
    map_style_add: *const c_void,
    map_style_remove: *const c_void,
    map_sprite_add: *const c_void,
    map_sprite_remove: *const c_void,
    map_row_add: *const c_void,
    map_row_remove: *const c_void,
    phone_home_apps: *const c_void,
    phone_selected_app: *const c_void,
    phone_open_app: *const c_void,
    phone_messages: *const c_void,
    picture_rgba: *const c_void,
    phone_grid_snapshot: *const c_void,
    map_sprite_swap: *const c_void,
    text_set: *const c_void,
    text_clear: *const c_void,
    phone_screen_state: *const c_void,
    phone_overlay_set: *const c_void,
    phone_contact_callable_add: *const c_void,
    phone_contact_callable_remove: *const c_void,
    phone_contact_callable_clear: *const c_void,
    phone_contact_callable_poll: *const c_void,
    phone_contact_callable_choose: *const c_void,
    prompt_show_for: *const c_void,
    prompt_shown: *const c_void,
    picture_key: *const c_void,
    picture_source: *const c_void,
    text_override: *const c_void,
    phone_select_watch: *const c_void,
    phone_select_poll: *const c_void,
    prompt_stack_snapshot: *const c_void,
    save_data_reset: *const c_void,
    phone_app_dot: *const c_void,
    pause_close: *const c_void,
    need_text: *const c_void,
    glyph_atlas: *const c_void,

    settings_page_create: Option<SettingsCreateFn>,
    settings_page_destroy: Option<SettingsDestroyFn>,
    settings_page_tab_add: Option<SettingsTabAddFn>,
    settings_page_section_add: Option<SettingsSectionAddFn>,
    settings_page_row_add: Option<SettingsRowAddFn>,
    settings_page_row_set_int: *const c_void,
    settings_page_row_set_float: *const c_void,
    settings_page_row_set_range: *const c_void,
    settings_page_row_poll: Option<SettingsRowPollFn>,
    settings_page_open: Option<SettingsPageOpenFn>,
    settings_page_is_open: *const c_void,
    settings_page_row_set_help: *const c_void,
    settings_page_get_focused_row: *const c_void,
    settings_page_select_tab: *const c_void,

    raster_frame: *const c_void,
    sprite_budget: *const c_void,
}

impl Default for ViseGameUiApiV1 {
    fn default() -> Self {
        unsafe { std::mem::zeroed() }
    }
}

unsafe impl Send for ViseGameUiApiV1 {}
unsafe impl Sync for ViseGameUiApiV1 {}

type GetGameUiApiFn = unsafe extern "C" fn(*mut c_void, u32) -> i32;

struct PageRows {
    page_id: u32,
    row_enabled: u32,
    row_line: u32,
    row_filter: u32,
    row_radius: u32,
    row_scale: u32,
    row_blackout: u32,
    row_veh_reinforce: u32,
    row_veh_weaken: u32,
}

static STATE: Mutex<Option<PageRows>> = Mutex::new(None);
static API_CACHE: Mutex<Option<ViseGameUiApiV1>> = Mutex::new(None);
static BUILT: AtomicBool = AtomicBool::new(false);

const FILTERS: [&str; 3] = ["All Targets", "Peds Only", "Vehicles Only"];
const RADII: [&str; 4] = ["10m", "14m", "20m", "28m"];
const RADII_VALS: [i32; 4] = [10, 14, 20, 28];
const SCALES: [&str; 4] = ["80%", "100%", "120%", "140%"];
const SCALE_VALS: [i32; 4] = [80, 100, 120, 140];

unsafe fn resolve_gameui_api() -> Option<ViseGameUiApiV1> {
    let hmod = GetModuleHandleA(s!("vise_core.dll")).ok()?;
    let proc_addr = GetProcAddress(hmod, PCSTR(c"vise_core_get_gameui_api".as_ptr() as *const u8))?;
    let get_api: GetGameUiApiFn = std::mem::transmute(proc_addr);
    let mut api = ViseGameUiApiV1::default();
    let expected = std::mem::size_of::<ViseGameUiApiV1>() as u32;
    if get_api(&mut api as *mut _ as *mut c_void, expected) == 0 {
        return None;
    }
    if api.size < expected || api.available == 0 || api.ctx.is_null() {
        return None;
    }
    if api.settings_page_create.is_none()
        || api.settings_page_tab_add.is_none()
        || api.settings_page_section_add.is_none()
        || api.settings_page_row_add.is_none()
        || api.settings_page_row_poll.is_none()
        || api.settings_page_open.is_none()
    {
        return None;
    }
    Some(api)
}

unsafe fn add_bool_row(
    api: &ViseGameUiApiV1,
    sec: u32,
    label: &str,
    help: &str,
    val: bool,
    def: bool,
) -> u32 {
    let c_label = CString::new(label).unwrap_or_default();
    let c_help = CString::new(help).unwrap_or_default();
    let desc = ViseSettingsRowDescV1 {
        size: std::mem::size_of::<ViseSettingsRowDescV1>() as u32,
        kind: VISE_SETTINGS_ROW_BOOL,
        label: c_label.as_ptr(),
        help: c_help.as_ptr(),
        int_value: if val { 1 } else { 0 },
        int_min: 0,
        int_max: 1,
        int_step: 1,
        int_default: if def { 1 } else { 0 },
        float_value: 0.0,
        float_min: 0.0,
        float_max: 0.0,
        float_step: 0.0,
        float_default: 0.0,
        options: std::ptr::null(),
        option_count: 0,
        flags: 0,
    };
    let mut id = 0u32;
    if let Some(f) = api.settings_page_row_add {
        let _ = f(api.ctx, sec, &desc, &mut id);
    }
    id
}

unsafe fn add_list_row(
    api: &ViseGameUiApiV1,
    sec: u32,
    label: &str,
    help: &str,
    opts: &[&str],
    val_idx: i32,
    def_idx: i32,
) -> u32 {
    let c_label = CString::new(label).unwrap_or_default();
    let c_help = CString::new(help).unwrap_or_default();
    let c_opts: Vec<CString> = opts
        .iter()
        .map(|s| CString::new(*s).unwrap_or_default())
        .collect();
    let ptrs: Vec<*const c_char> = c_opts.iter().map(|c| c.as_ptr()).collect();
    let desc = ViseSettingsRowDescV1 {
        size: std::mem::size_of::<ViseSettingsRowDescV1>() as u32,
        kind: VISE_SETTINGS_ROW_LIST,
        label: c_label.as_ptr(),
        help: c_help.as_ptr(),
        int_value: val_idx,
        int_min: 0,
        int_max: (opts.len() as i32).saturating_sub(1),
        int_step: 1,
        int_default: def_idx,
        float_value: 0.0,
        float_min: 0.0,
        float_max: 0.0,
        float_step: 0.0,
        float_default: 0.0,
        options: ptrs.as_ptr(),
        option_count: ptrs.len() as u32,
        flags: 0,
    };
    let mut id = 0u32;
    if let Some(f) = api.settings_page_row_add {
        let _ = f(api.ctx, sec, &desc, &mut id);
    }
    id
}

unsafe fn ensure_built() -> bool {
    if BUILT.load(Ordering::Acquire) {
        return STATE.lock().map(|g| g.is_some()).unwrap_or(false);
    }
    let Some(api) = resolve_gameui_api() else {
        return false;
    };
    let c_title = CString::new("vcOS Profiler").unwrap();
    let mut page_id = 0u32;
    if (api.settings_page_create.unwrap())(api.ctx, c_title.as_ptr(), &mut page_id) != VISE_OK
        || page_id == 0
    {
        return false;
    }

    let make_tab = |label: &str| -> u32 {
        let c = CString::new(label).unwrap();
        let mut tid = 0u32;
        if (api.settings_page_tab_add.unwrap())(api.ctx, page_id, c.as_ptr(), &mut tid) == VISE_OK
        {
            tid
        } else {
            0
        }
    };
    let make_sec = |tab_id: u32, label: &str| -> u32 {
        if tab_id == 0 {
            return 0;
        }
        let c = CString::new(label).unwrap();
        let mut sid = 0u32;
        if (api.settings_page_section_add.unwrap())(api.ctx, tab_id, c.as_ptr(), &mut sid)
            == VISE_OK
        {
            sid
        } else {
            0
        }
    };

    let t1 = make_tab("Profiler");
    let s1 = make_sec(t1, "WAiNK Scanner & HUD");
    let row_enabled = add_bool_row(&api, s1, "vcOS Profiler Enabled", "Master switch for Watch Dogs WAiNK profiling and targeting.", true, true);
    let row_line = add_bool_row(&api, s1, "Show Tether Line", "Draws vector link tether from your phone to locked targets.", true, true);
    let row_filter = add_list_row(&api, s1, "Target Filter", "Restrict profiler scanning to Peds, Vehicles, or All.", &FILTERS, 0, 0);
    let row_radius = add_list_row(&api, s1, "Scan Radius", "Maximum WAiNK target acquisition range in meters.", &RADII, 1, 1);
    let row_scale = add_list_row(&api, s1, "HUD Card Scale", "Scales profiler profile card width and typography.", &SCALES, 1, 1);

    let t2 = make_tab("Grid & Hacks");
    let s2 = make_sec(t2, "VISE v1.2.0 Infrastructure Exploits");
    let row_blackout = add_bool_row(&api, s2, "City Blackout Protocol", "Kills street light pollution & dims sky exposure via VISE TimeCycle.", false, false);
    let row_veh_reinforce = add_bool_row(&api, s2, "Reinforce Player Chassis", "Hardens chassis crumple and protects windscreen glass in your current ride.", false, false);
    let row_veh_weaken = add_bool_row(&api, s2, "Amplify Rival Crash Dent (3x)", "Softens scanned rival vehicle chassis during vcOS Spin-Out hacks.", false, false);

    *API_CACHE.lock().unwrap_or_else(|e| e.into_inner()) = Some(api);
    *STATE.lock().unwrap_or_else(|e| e.into_inner()) = Some(PageRows {
        page_id,
        row_enabled,
        row_line,
        row_filter,
        row_radius,
        row_scale,
        row_blackout,
        row_veh_reinforce,
        row_veh_weaken,
    });
    BUILT.store(true, Ordering::Release);
    true
}

pub fn open_vcos_settings() -> bool {
    unsafe {
        if !ensure_built() {
            return false;
        }
        let api = *API_CACHE.lock().unwrap_or_else(|e| e.into_inner());
        let st = STATE.lock().unwrap_or_else(|e| e.into_inner());
        if let (Some(api), Some(rows)) = (api, st.as_ref()) {
            if let Some(open_fn) = api.settings_page_open {
                return open_fn(api.ctx, rows.page_id) == VISE_OK;
            }
        }
    }
    false
}

unsafe fn poll_row(api: &ViseGameUiApiV1, row_id: u32) -> Option<i32> {
    if row_id == 0 {
        return None;
    }
    let poll = api.settings_page_row_poll?;
    let mut iv = 0i32;
    let mut fv = 0.0f32;
    let mut changed = 0i32;
    if poll(api.ctx, row_id, &mut iv, &mut fv, &mut changed) == VISE_OK && changed != 0 {
        Some(iv)
    } else {
        None
    }
}

pub fn tick_poll() {
    unsafe {
        if !BUILT.load(Ordering::Acquire) {
            return;
        }
        let api = match *API_CACHE.lock().unwrap_or_else(|e| e.into_inner()) {
            Some(a) => a,
            None => return,
        };
        let rows_guard = STATE.lock().unwrap_or_else(|e| e.into_inner());
        let Some(r) = rows_guard.as_ref() else {
            return;
        };

        let mut updates = Vec::new();
        if let Some(v) = poll_row(&api, r.row_enabled) {
            updates.push(format!(r#""enabled":{}"#, v != 0));
        }
        if let Some(v) = poll_row(&api, r.row_line) {
            updates.push(format!(r#""line_on":{}"#, v != 0));
        }
        if let Some(idx) = poll_row(&api, r.row_filter) {
            updates.push(format!(r#""filter":{}"#, idx.clamp(0, 2)));
        }
        if let Some(idx) = poll_row(&api, r.row_radius) {
            let rad = RADII_VALS.get(idx as usize).copied().unwrap_or(14);
            updates.push(format!(r#""radius":{rad}"#));
        }
        if let Some(idx) = poll_row(&api, r.row_scale) {
            let sc = SCALE_VALS.get(idx as usize).copied().unwrap_or(100);
            updates.push(format!(r#""ui_scale":{sc}"#));
        }
        if let Some(v) = poll_row(&api, r.row_blackout) {
            updates.push(format!(r#""blackout":{}"#, v != 0));
        }
        if let Some(v) = poll_row(&api, r.row_veh_reinforce) {
            updates.push(format!(r#""veh_reinforce":{}"#, v != 0));
        }
        if let Some(v) = poll_row(&api, r.row_veh_weaken) {
            updates.push(format!(r#""veh_weaken_target":{}"#, v != 0));
        }
        if !updates.is_empty() {
            let json = format!("{{{}}}", updates.join(","));
            emit_vcos_cfg(&json);
        }
    }
}

pub fn shutdown() {
    unsafe {
        let api = API_CACHE.lock().unwrap_or_else(|e| e.into_inner()).take();
        let st = STATE.lock().unwrap_or_else(|e| e.into_inner()).take();
        if let (Some(api), Some(rows)) = (api, st) {
            if let Some(destroy) = api.settings_page_destroy {
                let _ = destroy(api.ctx, rows.page_id);
            }
        }
    }
    BUILT.store(false, Ordering::Release);
}
