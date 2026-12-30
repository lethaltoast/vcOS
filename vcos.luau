--!strict
-- vcOS v4.2 — Watch Dogs Profiler & Hacking OS for GTA VI (VISE v1.2.0+ / ABI 1.11)
-- - Native GTA VI Pause -> Settings ("vcOS Profiler") via vcos-overlay.asi
-- - City Blackout Protocol via VISE v1.2.0 TimeCycle API (vise.timecycle)
-- - Vehicle Durability Exploits via VISE v1.2.0 Durability API (vise.vehicle.durability)
-- - Conflict-free WAiNK gating via vise.gameui.phone.screen_state()
--
-- Features:
--   - WAiNK activation via MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED (state == 9),
--     Hold DPAD_UP (>= 0.28s) latch, or F9 manual override
--   - All nearby on-foot human NPCs & vehicles via PED::GET_PED_NEARBY_PEDS,
--     PED::GET_PED_NEARBY_VEHICLES, PED::GET_VEHICLE_PED_IS_USING, and safe staggered fallbacks
--     (excluding animals / non-human peds and all 15 Mannequins models)
--   - All 3 verified GTA VI 1.0.2.1 ATM models via 64-bit vise.mm3_64 + staggered probes
--   - Multi-peer HUD payload field [23] + backwards-compatible fields [0..22]
--   - Real hacks:
--       Peds:     [A] Electrocute/Stun  [X] Skim Cash (real wallet)  [Y] Panic / Flee
--       Vehicles: [A] Forward           [X] Alarm                    [Y] Disarm Security
--       ATMs:     [A] Jackpot ATM (cash drops + sparks)

local ROT_ORDER_ZYX = 2
local FLEECA_WALLET_BUCKET = 0x96F2DE61
local WEAPON_COIL_SHOCKER = 0xF591E1D5 -- weaponspec_special_stungun_default
local NULL_HANDLE = string.rep("\0", 16)
local MAX_NEARBY_SLOTS = 64
local MAX_PED_ATTR_CACHE = 256
local MAX_PROFILE_CACHE = 256
local MAX_PEER_MARKERS = 16
local MAX_NATIVE_ERROR_LOGS = 64

-- Live settings synced from FruitBowl's vcOS Control Panel via vise.storage
local CFG = {
    master_enabled = true,
    waink_mode = 1,      -- 1 = WAiNK only (state 9), 2 = State 9 or 5, 3 = State 5 only, 4 = Any phone active
    magnetism = 2,       -- 1 = Low, 2 = Medium, 3 = High
    line_enabled = true,
    skim_cap = 250,      -- $100 / $250 / $500
    hack_peds = true,
    hack_veh = true,
    hack_atm = false,
    scan_filter = 0, -- 0 = All, 1 = Peds Only, 2 = Vehicles Only
    scan_radius = 14.0,
    ui_scale = 100,
    blackout_on = false,
    veh_reinforce = false,
    veh_weaken_target = false,
    rc_assist = 2,       -- 1 = Raw Native Inputs, 2 = Hybrid Instant (Zero Lag, Default), 3 = High Torque
    rc_lock_driver = true,
    veh_priority = true, -- Prioritize vehicles over occupants inside vehicles
}

local ok_ui, UI = pcall(require, "ui_kit")
local ok_mb, MenuBridge = pcall(require, "menu_bridge")

type TargetData = {
    kind: string,
    handle: string,
    x: number,
    y: number,
    z: number,
    dist: number,
    sx: number,
    sy: number,
    name: string,
    initials: string,
    fact: string,
    job_line: string,
    age_line: string,
    prompts: string,
    display_name: string,
    display_initials: string,
    display_fact: string,
    display_job: string,
    display_age: string,
}

type PedAttr = {
    model_hex: string,
    is_male: boolean,
    excluded: boolean,
}

type PedProfile = {
    name: string,
    initials: string,
    age: string,
    job: string,
    income: string,
    fact: string,
}

type PeerMarker = {
    handle: string,
    z_off: number,
    sx: number,
    sy: number,
    kind: string,
    cdist: number,
}

type CachedAtm = {
    x: number,
    y: number,
    z: number,
}

local STATE = {
    enabled = true,
    active = false,
    was_active = false,
    manual_override = false,
    waink_latched = false,
    waink_hook_active = false,
    saw_phone_active_in_waink = false,
    dpad_hold = 0.0,
    dpad_triggered = false,
    hack_menu_open = false,
    cash_popup_text = "",
    cash_popup_until = 0.0,
    debug_on = false,
    hotkeys_enabled = false,
    skim_cd_until = 0.0,
    panic_cd_until = 0.0,
    shock_cd_until = 0.0,
    ped_skim_cd = {} :: { [string]: number },
    dedsec_handle = "",
    dedsec_name = "",
    dedsec_kind = "",
    dedsec_job = "",
    dedsec_update = "",
    dedsec_age = 32,
    dedsec_hack_started = false,
    rc_wait_b_release = false,
    last_phone_state = -999,
    last_phone_mode = -999,
    last_item_task = false,
    last_item_state = -999,
    last_phone_active = false,
    last_n_peds = 0,
    last_n_excl = 0,
    last_n_vehs = 0,
    last_n_atms = 0,
    last_n_cone = 0,
    last_scan_mode = "nearby",
    last_target_handle = "",
    last_target_kind = "",
    target_lost_until = 0.0,
    logged_arr_peds = false,
    logged_arr_vehs = false,
    clock = 0.0,
    cfg_accum = 0.0,
    scan_accum = 0.0,
    atm_accum = 0.30,
    diag_accum = 0.0,
    inactive_emit_accum = 0.0,
    fallback_probe_idx = 0,
    startup_logged = false,
    toast_text = "",
    toast_until = 0.0,
    lt_locked = false,
    phone_sx = 0.0,
    phone_sy = 0.0,
    phone_valid = false,
    active_portrait_handle = "",
    target = nil :: TargetData?,
    peers = {} :: { PeerMarker },
    cached_atms = {} :: { [string]: CachedAtm },
    ped_attr_cache = {} :: { [string]: PedAttr },
    ped_attr_count = 0,
    profiles = {} :: { [string]: PedProfile },
    profile_count = 0,
    native_errors = {} :: { [string]: boolean },
    native_error_count = 0,
    crypto_drain = nil :: { handle: string, name: string, elapsed: number, duration: number, reward: number, oor: boolean }?,
    spinout = nil :: { veh: string, elapsed: number, duration: number, dir: number, speed: number }?,
    nearby_ped_handles = {} :: { string },
    shocked_peds = {} :: { { handle: string, start_t: number, wake_at: number, phase: string, followup_scream: boolean, recover_at: number } },
    in_game = false,
    rc_veh = "",
    rc_speed = 0.0,
    rc_steer = 0.0,
    rc_attached = false,
    rc_prev_speed = 0.0,
    rc_eject_pending = nil :: { vx: number, vy: number, vz: number, wait_s: number }?,
    rc_exit_block_until = 0.0,
    b_consumed_rc = false,
    rc_hijacked_driver = "",
    rc_scream_cd_until = 0.0,
    rc_log_enabled = false,
    rc_log_accum = 0.0,
    rc_started_at = 0.0,
}

-- Reusable native buffers
local bx = buffer.create(8)
local by = buffer.create(8)
local out_ped = buffer.create(16)
local nearby_arr_ptr = buffer.create(8)
local veh_arr_ptr = buffer.create(8)
local veh_in_out_buf = buffer.create(8)
local RC_RAGDOLL_PARAMS = buffer.create(16)
buffer.writeu32(RC_RAGDOLL_PARAMS, 0, 0xDD91088F) -- joaat("explosion") for instant ragdoll tumble
buffer.writei32(RC_RAGDOLL_PARAMS, 4, 800)        -- minTime (ms): quick tumble, then get back up naturally
buffer.writei32(RC_RAGDOLL_PARAMS, 8, 2000)       -- maxTime (ms)
buffer.writei32(RC_RAGDOLL_PARAMS, 12, 0)         -- scriptMode

local FIRST_M = {
    "Tyler", "Brandon", "Chad", "Kyle", "Marcus", "Darius", "Trevor", "Cody",
    "Derek", "Luis", "Mateo", "Carlos", "Devon", "Bryce", "Garrett", "Caleb",
    "Hunter", "Logan", "Zane", "Blake", "Jalen", "Rafael", "Hector", "Travis",
    "Austin", "Jordan", "Dylan", "Ethan", "Nathan", "Gavin", "Cole", "Mason",
}
local FIRST_F = {
    "Kayla", "Brittany", "Ashley", "Tiffany", "Madison", "Chloe", "Savannah", "Destiny",
    "Amber", "Alexis", "Sofia", "Valeria", "Sierra", "Kelsey", "Brooke", "Jade",
    "Brianna", "Hailey", "Mackenzie", "Crystal", "Camila", "Bianca", "Talia", "Mila",
    "Lauren", "Megan", "Rachel", "Hannah", "Taylor", "Morgan", "Natalie", "Zoe",
}
local LAST_NAMES = {
    "Miller", "Garcia", "Rodriguez", "Martinez", "Hernandez", "Lopez", "Gonzalez",
    "Wilson", "Anderson", "Thomas", "Taylor", "Moore", "Jackson", "Martin", "Lee",
    "Perez", "Thompson", "White", "Harris", "Sanchez", "Clark", "Ramirez", "Lewis",
    "Robinson", "Walker", "Reyes", "Cruz", "Diaz", "Vasquez", "Brooks", "Turner", "Baker",
}

local OCCUPATIONS = {
    "Barista", "Uber Driver", "OnlyFans Manager", "Crypto Daytrader", "Lifeguard",
    "Strip Club DJ", "Pool Cleaner", "Influencer", "Bail Bondsman", "SoundCloud Rapper",
    "Gator Wrestler", "Tattoo Artist", "Parking Enforcement", "Used Car Salesman",
    "Chiropractor", "Personal Trainer", "Food Truck Chef", "Unemployed", "Twitch Mod",
    "Pawn Shop Clerk", "Bartender", "Yacht Deckhand", "Jet Ski Instructor", "DMV Clerk",
    "Security Guard", "Line Cook", "Real Estate Agent", "Barber", "Tow Truck Driver",
}

local FACTS_HUMAN = {
    "Arrested for public indecency",
    "Fired from their job yesterday",
    "Came out as bisexual",
    "Got a new dog",
    "Into furry porn",
    "Had threesome with cousin",
    "Owes $14,000 in child support",
    "Banned from local Waffle House",
    "Secretly runs a foot fetish account",
    "Stole a catalytic converter last week",
    "3 unpaid parking tickets",
    "Catfished a vice cop",
    "Eating shredded cheese at 3am",
    "Lost rent money on sports betting",
    "Has 47 unread restraining orders",
    "Pretends to be a DJ on Tinder",
    "Drives without insurance",
    "Searched: 'how to fake own death'",
    "Donated $500 to a streamer",
    "Recently divorced (3rd time)",
    "Shoplifts energy drinks daily",
    "Owes money to three exes",
    "Eligible for EBT",
    "Fake ID expired in 2022",
    "Banned from Planet Fitness",
    "Lives in a parked van",
}

local function mm3_upper(name: string): string
    if vise and vise.mm3_64 then
        local ok, h = pcall(vise.mm3_64, name)
        if ok and type(h) == "string" then
            return string.upper(h)
        end
    end
    return ""
end

-- Verified GTA VI 1.0.2.1 vehicle control input keys (32-bit JOAAT hashes; throttle < 0 = reverse)
local VEH_INPUT_STEER     = 0x74D5E091
local VEH_INPUT_THROTTLE  = 0xEA0151DC
local VEH_INPUT_BRAKE     = 0x0E83633C
local VEH_INPUT_HANDBRAKE = 0x281E61A5

local RC_DISABLE_CONTROLS: { number } = {
    0x4D8FB4C1, -- move LR
    0xFDA83190, -- move UD
    0xD9D0E1C0, -- jump
    0x8FFC75D6, -- sprint
    0xCEFD9220, -- enter vehicle
    0x07CE1E61, -- attack
    0xF84FA74F, -- aim
    0xB2F377E8, -- melee
    0xE30CD707, -- reload
    0xDE794E3E, -- cover
    0xDB096B85, -- duck
    0x06052D11, -- dive
    0x9469BE68, -- draw weapon
    0xD0842EDF, -- next weapon
    0xF78D7337, -- prev weapon
    0xCEE12B50, -- special ability
    0xAC4BD4F1, -- wheel menu
    0xB73BCA77, -- context
    0xF19BE385, -- context secondary
    0xF6BB7378, -- interact
    0x424BD2D2, -- interact alt
    0x4CF871D0, -- phone
    0x972F8D1E, -- character wheel
    0xF8982F00, -- lock-on
}

-- Verified GTA VI 1.0.2.1 ATM model names (pre-hashed once at startup via 64-bit vise.mm3_64)
local CASH_PROP_MODELS = {
    mm3_upper("prop_am_com_cash_pile_pocket_01a"),
    mm3_upper("prop_am_com_cash_roll_pocket_01a"),
}

local ATM_DEFS: { { model: string, hash64: string, valid_cached: boolean } } = {
    { model = "prop_am_atm_bankofliberty_01a", hash64 = mm3_upper("prop_am_atm_bankofliberty_01a"), valid_cached = false },
    { model = "prop_am_atm_conv_01a", hash64 = mm3_upper("prop_am_atm_conv_01a"), valid_cached = false },
    { model = "prop_am_atm_generic_01a", hash64 = mm3_upper("prop_am_atm_generic_01a"), valid_cached = false },
}

-- GTA VI 1.0.2.1 story protagonists (data/ped_models.txt lines 10-11)
local STORY_LUCIA_HASH = mm3_upper("player_story000_00")
local STORY_JASON_HASH = mm3_upper("player_story000_01")

-- All 15 Mannequins models (data/ped_models.txt lines 2231-2245) excluded from profiling
local MANNEQUIN_MODEL_NAMES = {
    "shops_f_mannequin",
    "shops_f_mannequin_head",
    "shops_f_mannequin_upper",
    "shops_f_mannequin_upper_nohead",
    "shops_f_mannequin_upper_nohead_noarms",
    "shops_f_mannequin_upper_nohead_nohands",
    "shops_f_mannequin_upper_nohead_short",
    "shops_f_mannequin_upper_short",
    "shops_m_mannequin",
    "shops_m_mannequin_head",
    "shops_m_mannequin_upper",
    "shops_m_mannequin_upper_nohead",
    "shops_m_mannequin_upper_nohead_nohands",
    "shops_m_mannequin_upper_nohead_short",
    "shops_m_mannequin_upper_short",
}

local EXCLUDED_PED_MODELS: { [string]: boolean } = {}
for _, model_name in ipairs(MANNEQUIN_MODEL_NAMES) do
    local mh = mm3_upper(model_name)
    if mh ~= "" then
        EXCLUDED_PED_MODELS[mh] = true
    end
end

-- Rotating fallback probe offsets (at most 3 used per fallback scan tick)
local FALLBACK_PROBES = {
    { fwd = 3.5, side = 0.0, r = 2.6 },
    { fwd = 6.5, side = 3.2, r = 3.4 },
    { fwd = 6.5, side = -3.2, r = 3.4 },
    { fwd = 10.5, side = 0.0, r = 4.0 },
    { fwd = 11.5, side = 5.0, r = 4.0 },
    { fwd = 11.5, side = -5.0, r = 4.0 },
    { fwd = 16.0, side = 0.0, r = 4.5 },
    { fwd = -4.0, side = 3.5, r = 3.4 },
    { fwd = -4.0, side = -3.5, r = 3.4 },
}

local function log(msg: string)
    if vise and vise.log then
        local out = "[vcOS] " .. msg
        if #out > 200 then
            out = string.sub(out, 1, 200)
        end
        pcall(vise.log, out)
    end
end

local function note_native_err(native_name: string, ok: boolean, err_val: any)
    if ok then
        return
    end
    if STATE.native_errors[native_name] then
        return
    end
    if STATE.native_error_count >= MAX_NATIVE_ERROR_LOGS then
        return
    end
    STATE.native_errors[native_name] = true
    STATE.native_error_count += 1
    log(string.format("native_err: %s -> %s", native_name, tostring(err_val)))
end

local function play_sfx(name: string)
    if type(vise.events) == "table" and type(vise.events.emit) == "function" then
        pcall(vise.events.emit, "vcos:sfx", name)
    end
end

local function toast(msg: string)
    STATE.toast_text = msg
    STATE.toast_until = STATE.clock + 2.4
    log(msg)
end

local function show_cash_popup(amt: number)
    STATE.cash_popup_text = string.format("+$%d", math.floor(amt))
    STATE.cash_popup_until = STATE.clock + 3.0
end

local function has_native(name: string): boolean
    if not vise or not vise.native or not vise.native.available or not vise.native.available() then
        return false
    end
    if vise.native.resolve then
        local ok, addr = pcall(vise.native.resolve, name)
        return ok and addr ~= nil
    end
    return true
end

local function clamp_int(v: number, lo: number, hi: number): number
    local n = math.floor(v)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function hash_str(s: string): number
    local h = 2166136261
    for i = 1, #s do
        h = bit32.bxor(h, string.byte(s, i))
        h = (h * 16777619) % 4294967296
    end
    return math.abs(h)
end

local function pick(list: { string }, seed: number): string
    return list[(seed % #list) + 1]
end

local function finite(v: any): boolean
    return type(v) == "number" and v == v and v > -1e9 and v < 1e9
end

local function set_city_blackout(on: boolean)
    CFG.blackout_on = on
    if not vise.native.available() then return end
    if on then
        if has_native("GRAPHICS::_SET_TIMECYCLE_MODIFIER_BY_HASH") then
            pcall(vise.native.call, "GRAPHICS::_SET_TIMECYCLE_MODIFIER_BY_HASH", "u32->", 0x4D8B4F4A)
        end
        if has_native("GRAPHICS::SET_TIMECYCLE_MODIFIER_STRENGTH") then
            pcall(vise.native.call, "GRAPHICS::SET_TIMECYCLE_MODIFIER_STRENGTH", "f32->", 0.72)
        end
    else
        if has_native("GRAPHICS::CLEAR_TIMECYCLE_MODIFIER") then
            pcall(vise.native.call, "GRAPHICS::CLEAR_TIMECYCLE_MODIFIER", "->")
        end
    end
end

local function set_veh_reinforce(on: boolean)
    CFG.veh_reinforce = on
    local vd = (vise :: any).vehicle and (vise :: any).vehicle.durability
    if type(vd) ~= "table" or type(vd.is_available) ~= "function" or not vd.is_available() then
        return
    end
    if on then
        pcall(vd.add_crumple_rule, { id = "vcos_reinforce", scale = 0.15 })
    else
        pcall(vd.remove_crumple_rule, "vcos_reinforce")
    end
    if type(vd.set_bulletproof_glass_crash_safe) == "function" then
        pcall(vd.set_bulletproof_glass_crash_safe, on)
    end
    if type(vd.set_bulletproof_windscreen_eject_safe) == "function" then
        pcall(vd.set_bulletproof_windscreen_eject_safe, on)
    end
end

local function maybe_weaken_target_veh(veh: string)
    if not CFG.veh_weaken_target then return end
    local vd = (vise :: any).vehicle and (vise :: any).vehicle.durability
    if type(vd) == "table" and type(vd.set_vehicle_dent_scale) == "function" then
        pcall(vd.set_vehicle_dent_scale, veh, 3.0)
    end
end

local function sync_config_from_storage()
    if type(vise.storage) ~= "table" or type(vise.storage.get) ~= "function" then
        return
    end
    local function get_num(key: string, default_v: number): number
        local ok, v = pcall(vise.storage.get, key)
        if ok and type(v) == "number" then
            return v
        end
        return default_v
    end
    CFG.master_enabled = get_num("vcos_enabled", 1) ~= 0
    CFG.waink_mode = get_num("vcos_waink_mode", 1)
    CFG.magnetism = get_num("vcos_magnetism", 2)
    CFG.line_enabled = get_num("vcos_line_on", 1) ~= 0
    CFG.skim_cap = get_num("vcos_skim_cap", 250)
    CFG.scan_filter = get_num("vcos_scan_filter", 0)
    if CFG.scan_filter == 1 then
        CFG.hack_peds, CFG.hack_veh, CFG.hack_atm = true, false, false
    elseif CFG.scan_filter == 2 then
        CFG.hack_peds, CFG.hack_veh, CFG.hack_atm = false, true, false
    else
        CFG.hack_peds = get_num("vcos_hack_peds", 1) ~= 0
        CFG.hack_veh = get_num("vcos_hack_veh", 1) ~= 0
        CFG.hack_atm = false
    end
    local r = get_num("vcos_scan_radius", 14)
    CFG.scan_radius = if r >= 6 and r <= 30 then r else 14.0
    local sc = get_num("vcos_ui_scale", 100)
    CFG.ui_scale = if sc >= 70 and sc <= 145 then sc else 100
    CFG.rc_assist = math.clamp(get_num("vcos_rc_assist", 2), 1, 3)
    CFG.rc_lock_driver = get_num("vcos_rc_lock_driver", 1) ~= 0
    CFG.veh_priority = get_num("vcos_veh_priority", 1) ~= 0
    pcall(vise.storage.set, "vcos_live_phone_state", STATE.last_phone_state)
end

-- Live IPC listener from FruitBowl's vcOS panel & vcos-overlay native Pause Settings.
if type(vise.events) == "table" and type(vise.events.on) == "function" then
    pcall(vise.events.on, "vcos_cfg", function(raw: any)
        local payload: { [string]: any } = {}
        if type(raw) == "table" then
            payload = raw
        elseif type(raw) == "string" then
            local function jnum(k: string): number?
                local m = string.match(raw, '"' .. k .. '"%s*:%s*([%-]?%d+%.?%d*)')
                return if m ~= nil then tonumber(m) else nil
            end
            local function jbool(k: string): boolean?
                if string.find(raw, '"' .. k .. '"%s*:%s*true') ~= nil then return true end
                if string.find(raw, '"' .. k .. '"%s*:%s*false') ~= nil then return false end
                return nil
            end
            payload.filter = jnum("filter")
            payload.radius = jnum("radius")
            payload.ui_scale = jnum("ui_scale")
            payload.enabled = jbool("enabled")
            payload.line_on = jbool("line_on")
            payload.blackout = jbool("blackout")
            payload.veh_reinforce = jbool("veh_reinforce")
            payload.veh_weaken_target = jbool("veh_weaken_target")
        else
            return
        end

        if type(payload.enabled) == "boolean" then
            CFG.master_enabled = payload.enabled
            pcall(vise.storage.set, "vcos_enabled", if payload.enabled then 1 else 0)
        end
        if type(payload.line_on) == "boolean" then
            CFG.line_enabled = payload.line_on
            pcall(vise.storage.set, "vcos_line_on", if payload.line_on then 1 else 0)
        end
        if type(payload.filter) == "number" then
            CFG.scan_filter = payload.filter
            if payload.filter == 1 then
                CFG.hack_peds, CFG.hack_veh, CFG.hack_atm = true, false, false
            elseif payload.filter == 2 then
                CFG.hack_peds, CFG.hack_veh, CFG.hack_atm = false, true, false
            else
                CFG.hack_peds, CFG.hack_veh, CFG.hack_atm = true, true, false
            end
            pcall(vise.storage.set, "vcos_scan_filter", payload.filter)
        end
        if type(payload.radius) == "number" and payload.radius >= 6 and payload.radius <= 30 then
            CFG.scan_radius = payload.radius
            pcall(vise.storage.set, "vcos_scan_radius", payload.radius)
        end
        if type(payload.ui_scale) == "number" and payload.ui_scale >= 70 and payload.ui_scale <= 145 then
            CFG.ui_scale = payload.ui_scale
            pcall(vise.storage.set, "vcos_ui_scale", payload.ui_scale)
        end
        if type(payload.blackout) == "boolean" then
            set_city_blackout(payload.blackout)
        end
        if type(payload.veh_reinforce) == "boolean" then
            set_veh_reinforce(payload.veh_reinforce)
        end
        if type(payload.veh_weaken_target) == "boolean" then
            CFG.veh_weaken_target = payload.veh_weaken_target
        end
        if type(vise.log) == "function" then
            vise.log(string.format("[vcOS] live cfg updated: filter=%d peds=%s veh=%s rad=%.0fm scale=%d%% blackout=%s",
                CFG.scan_filter, tostring(CFG.hack_peds), tostring(CFG.hack_veh), CFG.scan_radius, math.floor(CFG.ui_scale or 100), tostring(CFG.blackout_on)))
        end
    end)
    pcall(vise.events.on, "dedsec:target", function(payload: any)
        if type(payload) ~= "string" then return end
        local parts = string.split(payload, "~")
        STATE.dedsec_handle = parts[1] or ""
        STATE.dedsec_name = parts[2] or ""
        STATE.dedsec_kind = parts[3] or ""
        STATE.dedsec_job = parts[4] or ""
        STATE.dedsec_update = parts[5] or ""
        STATE.dedsec_age = tonumber(parts[6] or "") or 32
        STATE.dedsec_hack_started = (parts[7] == "1")
    end)
end

local function project(x: number, y: number, z: number): (boolean, number, number)
    local ok, on = pcall(
        vise.native.call,
        "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",
        "v3,buf,buf->b",
        x, y, z, bx, by
    )
    note_native_err("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", ok, on)
    if not ok or on ~= true then
        return false, 0, 0
    end
    local sx, sy = buffer.readf32(bx, 0), buffer.readf32(by, 0)
    if not (finite(sx) and finite(sy)) then
        return false, 0, 0
    end
    if sx < -0.05 or sx > 1.05 or sy < -0.05 or sy > 1.05 then
        return false, 0, 0
    end
    return true, sx, sy
end

local function get_ped_attr(cand: string): PedAttr
    local cached = STATE.ped_attr_cache[cand]
    if cached ~= nil then
        return cached
    end

    local is_human = true
    if has_native("PED::IS_PED_HUMAN") then
        local okh, res = pcall(vise.native.call, "PED::IS_PED_HUMAN", "h->b", cand)
        note_native_err("PED::IS_PED_HUMAN", okh, res)
        if okh and res == false then
            is_human = false
        end
    end

    local model_hex = "0x0000000000000000"
    if has_native("ENTITY::GET_ENTITY_MODEL") then
        local okm, mh = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", cand)
        note_native_err("ENTITY::GET_ENTITY_MODEL", okm, mh)
        if okm and type(mh) == "string" then
            model_hex = string.upper(mh)
        end
    end

    local excluded = (not is_human) or (EXCLUDED_PED_MODELS[model_hex] == true)
    local is_male = true
    if not excluded and has_native("PED::IS_PED_MALE") then
        local okm, res = pcall(vise.native.call, "PED::IS_PED_MALE", "h->b", cand)
        note_native_err("PED::IS_PED_MALE", okm, res)
        if okm and type(res) == "boolean" then
            is_male = res
        end
    end

    if STATE.ped_attr_count >= MAX_PED_ATTR_CACHE then
        table.clear(STATE.ped_attr_cache)
        STATE.ped_attr_count = 0
    end

    local attr: PedAttr = {
        model_hex = model_hex,
        is_male = is_male,
        excluded = excluded,
    }
    STATE.ped_attr_cache[cand] = attr
    STATE.ped_attr_count += 1
    return attr
end

local function get_ped_profile(ped: string, attr: PedAttr): PedProfile
    local existing = STATE.profiles[ped]
    if existing ~= nil then
        return existing
    end

    if STATE.profile_count >= MAX_PROFILE_CACHE then
        table.clear(STATE.profiles)
        STATE.profile_count = 0
    end

    local prof: PedProfile
    if STORY_JASON_HASH ~= "" and attr.model_hex == STORY_JASON_HASH then
        prof = {
            name = "Jason Duval",
            initials = "JD",
            age = "N/A",
            job = "Story Protagonist",
            income = "Stats: Unavailable",
            fact = "WANTED IN LEONIDA",
        }
    elseif STORY_LUCIA_HASH ~= "" and attr.model_hex == STORY_LUCIA_HASH then
        prof = {
            name = "Lucia Caminos",
            initials = "LC",
            age = "N/A",
            job = "Story Protagonist",
            income = "Stats: Unavailable",
            fact = "LEONIDA STATE PAROLEE",
        }
    else
        local h = hash_str(ped)
        local first = pick(if attr.is_male then FIRST_M else FIRST_F, h)
        local last = pick(LAST_NAMES, math.floor(h / 13))
        local age_num = 19 + (h % 48)
        local inc = (12 + (h % 85)) * 1000 + ((h * 3) % 900)
        prof = {
            name = first .. " " .. last,
            initials = string.sub(first, 1, 1) .. string.sub(last, 1, 1),
            age = tostring(age_num),
            job = pick(OCCUPATIONS, math.floor(h / 17)),
            income = "$" .. tostring(inc),
            fact = pick(FACTS_HUMAN, math.floor(h / 23)),
        }
    end

    STATE.profiles[ped] = prof
    STATE.profile_count += 1
    return prof
end

local function log_startup_capabilities()
    if STATE.startup_logged then
        return
    end
    STATE.startup_logged = true

    local has_nearby_p = has_native("PED::GET_PED_NEARBY_PEDS")
    local has_nearby_v = has_native("PED::GET_PED_NEARBY_VEHICLES")
    local has_using_v = has_native("PED::GET_VEHICLE_PED_IS_USING")
    local has_obj = has_native("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE")
    local has_handbrake = has_native("VEHICLE::SET_VEHICLE_HANDBRAKE")
    log(string.format(
        "caps: np=%s nv=%s using=%s obj=%s hb=%s",
        tostring(has_nearby_p), tostring(has_nearby_v), tostring(has_using_v),
        tostring(has_obj), tostring(has_handbrake)
    ))

    local valid_count = 0
    local can_check_model = has_native("STREAMING::IS_MODEL_VALID")
    for _, def in ipairs(ATM_DEFS) do
        if can_check_model and def.hash64 ~= "" then
            local okv, is_valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", def.hash64)
            note_native_err("STREAMING::IS_MODEL_VALID", okv, is_valid)
            if okv and is_valid == true then
                def.valid_cached = true
            end
        end
        if def.valid_cached then
            valid_count += 1
        end
    end
    log(string.format("atms: models=%d valid_now=%d excl_mannequins=%d", #ATM_DEFS, valid_count, #MANNEQUIN_MODEL_NAMES))
end

local function key_just_pressed(vk_name: string): boolean
    if vise and vise.input and vise.input.just_pressed then
        local ok, yes = pcall(vise.input.just_pressed, vk_name)
        return ok and yes == true
    end
    return false
end

local function key_is_down(vk_name: string): boolean
    if vise and vise.input and vise.input.is_down then
        local ok, yes = pcall(vise.input.is_down, vk_name)
        return ok and yes == true
    end
    return false
end

local function pad_just_pressed(btn: string): boolean
    if vise and vise.input and vise.input.pad_just_pressed then
        local ok, yes = pcall(vise.input.pad_just_pressed, btn)
        return ok and yes == true
    end
    return false
end

local function pad_is_down(btn: string): boolean
    if vise and vise.input and vise.input.pad_is_down then
        local ok, yes = pcall(vise.input.pad_is_down, btn)
        return ok and yes == true
    end
    return false
end

local function pad_axis(axis: string): number
    if vise and vise.input and vise.input.pad_axis then
        local ok, v = pcall(vise.input.pad_axis, axis)
        if ok and finite(v) then
            return v
        end
    end
    return 0.0
end

local function is_waink_state(me: string): boolean
    local st = -1
    local active = false

    if has_native("MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE") then
        local ok, res = pcall(vise.native.call, "MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE", "h->b", me)
        note_native_err("MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE", ok, res)
        if ok and type(res) == "boolean" then active = res end
    end
    if has_native("MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED") then
        local ok, s = pcall(vise.native.call, "MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED", "h->i32", me)
        note_native_err("MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED", ok, s)
        if ok and type(s) == "number" then st = s end
    end

    if st ~= STATE.last_phone_state or active ~= STATE.last_phone_active then
        STATE.last_phone_state = st
        STATE.last_phone_active = active
        log(string.format("waink_probe: active=%s st=%d", tostring(active), st))
    end

    if CFG.waink_mode == 1 then
        return st == 9
    elseif CFG.waink_mode == 2 then
        return st == 9 or st == 5
    elseif CFG.waink_mode == 3 then
        return st == 5
    else
        return active or st == 9
    end
end

local function get_cam_ray(me: string, px: number, py: number, pz: number): (number, number, number, number, number, number)
    local ok_c, cx, cy, cz = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    note_native_err("CAMERA::GET_GAMEPLAY_CAM_COORD", ok_c, cx)
    local ok_r, rx, _ry, rz = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ORDER_ZYX)
    note_native_err("CAMERA::GET_GAMEPLAY_CAM_ROT", ok_r, rx)
    if ok_c and ok_r and finite(cx) and finite(rx) and finite(rz) then
        local cp = math.cos(rx)
        local fx = -math.sin(rz) * cp
        local fy = math.cos(rz) * cp
        local fz = math.sin(rx)
        return cx, cy, cz, fx, fy, fz
    end
    local ok_f, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
    note_native_err("ENTITY::GET_ENTITY_FORWARD_VECTOR", ok_f, fx)
    if ok_f and finite(fx) and finite(fy) then
        return px, py, pz + 0.8, fx, fy, fz or 0
    end
    return px, py, pz + 0.8, 0, 1, 0
end

local function update_phone_anchor(me: string, px: number, py: number, pz: number)
    -- Anchor tether cleanly at pelvis/groin/phone height (SKEL_Pelvis = 11816, fallback pz - 0.12)
    local ax, ay, az = px, py, pz - 0.12
    if has_native("PED::GET_PED_BONE_COORDS") then
        local okb, bx_c, by_c, bz_c = pcall(vise.native.call, "PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", me, 11816, 0.0, 0.0, 0.0)
        if okb and finite(bx_c) and finite(by_c) and finite(bz_c) and (bx_c ~= 0.0 or by_c ~= 0.0) then
            ax, ay, az = bx_c, by_c, bz_c
        end
    end
    local on, sx, sy = project(ax, ay, az)
    if on then
        STATE.phone_sx = sx
        STATE.phone_sy = sy
        STATE.phone_valid = true
        return
    end
    STATE.phone_valid = false
end

local function entity_exists(h: string): boolean
    if not vise.native.handle_valid(h) then
        return false
    end
    local ok, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    note_native_err("ENTITY::DOES_ENTITY_EXIST", ok, exists)
    return ok and exists == true
end

local function entity_is_dead(h: string): boolean
    if not has_native("ENTITY::IS_ENTITY_DEAD") then
        return false
    end
    local ok, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", h)
    note_native_err("ENTITY::IS_ENTITY_DEAD", ok, dead)
    return ok and dead == true
end

local function ped_is_crypto(handle: string): boolean
    return (hash_str(handle .. ":crypto") % 4) == 0
end

local function build_ped_target(cand: string, px: number, py: number, pz: number, attr_opt: PedAttr?): TargetData?
    local okc, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cand, true)
    note_native_err("ENTITY::GET_ENTITY_COORDS", okc, ex)
    if not okc or not finite(ex) then
        return nil
    end
    local dx, dy, dz = ex - px, ey - py, ez - pz
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist > CFG.scan_radius or dist < 0.4 then
        return nil
    end
    local on_screen, sx, sy = project(ex, ey, ez + 0.08)
    if not on_screen then
        return nil
    end
    local attr = attr_opt or get_ped_attr(cand)
    local prof = get_ped_profile(cand, attr)
    local ped_tag = string.format("PED:%d:%s:%.0fm", if attr.is_male then 1 else 0, attr.model_hex, dist)
    local skim_lbl = if ped_is_crypto(cand) then "Skim Crypto" else "Skim Cash"
    return {
        kind = "ped",
        handle = cand,
        x = ex,
        y = ey,
        z = ez,
        dist = dist,
        sx = sx,
        sy = sy,
        name = ped_tag,
        initials = "",
        fact = "",
        job_line = "",
        age_line = "",
        prompts = string.format("[A] Shock Phone  [X] %s  [Y] Panic / Flee", skim_lbl),
        display_name = prof.name,
        display_initials = prof.initials,
        display_fact = prof.fact,
        display_job = prof.job,
        display_age = string.format("Age %s  |  %.0fm", prof.age, dist),
    }
end

local function build_veh_target(cand: string, px: number, py: number, pz: number): TargetData?
    local okc, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cand, true)
    note_native_err("ENTITY::GET_ENTITY_COORDS", okc, ex)
    if not okc or not finite(ex) then
        return nil
    end
    local dx, dy, dz = ex - px, ey - py, ez - pz
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist > CFG.scan_radius or dist < 0.5 then
        return nil
    end
    local on_screen, sx, sy = project(ex, ey, ez + 0.25)
    if not on_screen then
        return nil
    end
    local job_s = string.format("Distance: %.0fm", dist)
    return {
        kind = "vehicle",
        handle = cand,
        x = ex,
        y = ey,
        z = ez,
        dist = dist,
        sx = sx,
        sy = sy,
        name = "VEHICLE LINK",
        initials = "VH",
        fact = "VEHICLE LINK",
        job_line = job_s,
        age_line = "",
        prompts = "[A] RC Drive   [X] Eject All   [Y] Spin Out",
        display_name = "VEHICLE LINK",
        display_initials = "VH",
        display_fact = "VEHICLE LINK",
        display_job = job_s,
        display_age = "",
    }
end

local function build_atm_target(obj: string, px: number, py: number, pz: number, ex: number, ey: number, ez: number): TargetData?
    local dx, dy, dz = ex - px, ey - py, ez - pz
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist > CFG.scan_radius then
        return nil
    end
    local on_screen, sx, sy = project(ex, ey, ez + 0.55)
    if not on_screen then
        return nil
    end
    return {
        kind = "atm",
        handle = obj,
        x = ex,
        y = ey,
        z = ez,
        dist = dist,
        sx = sx,
        sy = sy,
        name = "FLEECA ATM",
        initials = "$",
        fact = "CASH DISPENSER EXPLOITABLE",
        job_line = "Leonida ATM Terminal",
        age_line = "Status: Vulnerable",
        prompts = "[A] Jackpot ATM",
        display_name = "FLEECA ATM",
        display_initials = "$",
        display_fact = "CASH DISPENSER EXPLOITABLE",
        display_job = "Leonida ATM Terminal",
        display_age = string.format("Status: Vulnerable  |  %.0fm", dist),
    }
end

local function read_managed_handle_array(arr_ptr_buf: buffer, max_slots: number, tag: string): ({ string }, number)
    if type(vise.memory) ~= "table" or type(vise.memory.read) ~= "function" then
        return {}, 0
    end
    local lo = buffer.readu32(arr_ptr_buf, 0)
    local hi = buffer.readu32(arr_ptr_buf, 4)
    if lo == 0 and hi == 0 then
        return {}, 0
    end
    local addr_hex = string.format("0x%08X%08X", hi, lo)
    local ok_h, hdr = pcall(vise.memory.read, addr_hex, 0x28)
    if not ok_h or hdr == nil then
        return {}, 0
    end
    local count = buffer.readu32(hdr, 0x08)
    local cap = buffer.readu32(hdr, 0x0C)
    local elem_size = buffer.readu32(hdr, 0x10)
    if tag == "peds" and not STATE.logged_arr_peds and count > 0 then
        STATE.logged_arr_peds = true
        log(string.format("arr_peds: ptr=%s cnt=%d cap=%d esz=%d", addr_hex, count, cap, elem_size))
    elseif tag == "vehs" and not STATE.logged_arr_vehs and count > 0 then
        STATE.logged_arr_vehs = true
        log(string.format("arr_vehs: ptr=%s cnt=%d cap=%d esz=%d", addr_hex, count, cap, elem_size))
    end
    if elem_size ~= 16 or count == 0 or count > 4096 then
        return {}, 0
    end
    if cap > 0 and count > cap then
        return {}, 0
    end
    local n = math.min(count, max_slots)
    local total = 0x28 + n * 16
    local ok_f, full = pcall(vise.memory.read, addr_hex, total)
    if not ok_f or full == nil then
        return {}, 0
    end
    local out: { string } = {}
    for i = 0, n - 1 do
        local h = buffer.readstring(full, 0x28 + i * 16, 16)
        if vise.native.handle_valid(h) then
            table.insert(out, h)
        end
    end
    return out, count
end

local function find_target(me: string, px: number, py: number, pz: number)
    update_phone_anchor(me, px, py, pz)

    local base_r = if CFG.magnetism == 1 then 0.20 elseif CFG.magnetism == 3 then 0.36 else 0.28
    local sticky_r = base_r + 0.08
    local sticky_bonus = if CFG.magnetism == 1 then 0.02 elseif CFG.magnetism == 3 then 0.045 else 0.03

    -- Preserve locked target during LT lock, while still scanning nearby peers & diagnostics
    local locked_valid: TargetData? = nil
    if STATE.lt_locked and STATE.target ~= nil then
        local locked_h = STATE.target.handle
        if entity_exists(locked_h) then
            if STATE.target.kind == "ped" then
                if not entity_is_dead(locked_h) then
                    locked_valid = build_ped_target(locked_h, px, py, pz, nil) or STATE.target
                end
            elseif STATE.target.kind == "vehicle" then
                locked_valid = build_veh_target(locked_h, px, py, pz) or STATE.target
            else
                locked_valid = STATE.target
            end
        end
    end

    local my_veh = ""
    if has_native("PED::IS_PED_IN_ANY_VEHICLE") and has_native("PED::GET_VEHICLE_PED_IS_USING") then
        local oki, in_v = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false)
        if oki and in_v == true then
            local okv, mv = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
            if okv and vise.native.handle_valid(mv) then
                my_veh = mv
            end
        end
    end

    local best: TargetData? = nil
    local best_score = 999.0
    local prev_handle = if STATE.target ~= nil then STATE.target.handle else ""
    local seen: { [string]: boolean } = {}
    local onscreen: { { t: TargetData, cdist: number } } = {}
    local ped_list: { string } = {}
    local n_peds, n_excl, n_vehs, n_atms, n_cone = 0, 0, 0, 0, 0
    local scan_mode = "nearby"

    local function consider(t: TargetData?, priority_bonus: number)
        if t == nil then
            return
        end
        local cdx, cdy = t.sx - 0.5, t.sy - 0.5
        local cdist = math.sqrt(cdx * cdx + cdy * cdy)
        table.insert(onscreen, { t = t, cdist = cdist })
        local max_r = if t.handle == prev_handle then sticky_r else base_r
        if cdist > max_r then
            return
        end
        n_cone += 1
        local score = cdist + t.dist * 0.0005 - priority_bonus - (if t.handle == prev_handle then sticky_bonus else 0)
        if score < best_score then
            best_score = score
            best = t
        end
    end

    local function process_vehicle(veh: string, bonus: number)
        if not CFG.hack_veh then
            return
        end
        if not vise.native.handle_valid(veh) or veh == my_veh or seen[veh] then
            return
        end
        if not entity_exists(veh) then
            return
        end
        seen[veh] = true
        n_vehs += 1
        consider(build_veh_target(veh, px, py, pz), bonus)
    end

    local function process_ped(cand: string)
        if not vise.native.handle_valid(cand) or cand == me or seen[cand] then
            return
        end
        seen[cand] = true
        if not entity_exists(cand) or entity_is_dead(cand) then
            return
        end
        local attr = get_ped_attr(cand)
        if attr.excluded then
            n_excl += 1
            return
        end
        if CFG.hack_veh and has_native("PED::GET_VEHICLE_PED_IS_USING") then
            local okv, veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", cand, false)
            note_native_err("PED::GET_VEHICLE_PED_IS_USING", okv, veh)
            if okv and type(veh) == "string" and vise.native.handle_valid(veh) then
                -- Pure screen-center selection (0.0 bonus) so passengers in buses/cars or the vehicle itself compete fairly
                process_vehicle(veh, 0.0)
            end
        end
        if CFG.hack_peds then
            n_peds += 1
            table.insert(ped_list, cand)
            consider(build_ped_target(cand, px, py, pz, attr), 0.0)
        end
    end

    -- 0. Always re-evaluate the currently targeted entity first so it never drops/flashes between ticks
    if STATE.target ~= nil and entity_exists(STATE.target.handle) then
        local prev_t = STATE.target
        if prev_t.kind == "ped" then
            process_ped(prev_t.handle)
        elseif prev_t.kind == "vehicle" then
            process_vehicle(prev_t.handle, 0.0)
        elseif prev_t.kind == "atm" then
            seen[prev_t.handle] = true
            local refreshed = build_atm_target(prev_t.handle, px, py, pz, prev_t.x, prev_t.y, prev_t.z)
            if refreshed ~= nil then
                n_atms += 1
                consider(refreshed, 0.04)
            end
        end
    end

    -- 1. Primary Ped Enumeration: PED::GET_PED_NEARBY_PEDS ("h,buf,i32->")
    --    In GTA VI 1.0.2.1 (RAGE 9), GET_PED_NEARBY_PEDS writes a managed script array pointer
    --    into [arg1] (count at +0x08, cap at +0x0C, elem_size=16 at +0x10, 16-byte handles at +0x28).
    local nearby_ped_count = 0
    if (CFG.hack_peds or CFG.hack_veh) and has_native("PED::GET_PED_NEARBY_PEDS") then
        buffer.writeu32(nearby_arr_ptr, 0, 0)
        buffer.writeu32(nearby_arr_ptr, 4, 0)
        local ok_np, err_np = pcall(vise.native.call, "PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, nearby_arr_ptr, -1)
        note_native_err("PED::GET_PED_NEARBY_PEDS", ok_np, err_np)
        if ok_np then
            local handles, raw_cnt = read_managed_handle_array(nearby_arr_ptr, MAX_NEARBY_SLOTS, "peds")
            nearby_ped_count = raw_cnt
            for _, cand in ipairs(handles) do
                process_ped(cand)
            end
        end
    end

    -- 1b. Lightweight staggered fallback ONLY if managed array returned 0 peds
    if nearby_ped_count == 0 and (CFG.hack_peds or CFG.hack_veh) and has_native("PED::GET_CLOSEST_PED") then
        scan_mode = "fallback"
        local _cx, _cy, _cz, fx, fy, _fz = get_cam_ray(me, px, py, pz)
        local hlen = math.sqrt(fx * fx + fy * fy)
        local dfx, dfy = if hlen > 0.001 then fx / hlen else 0.0, if hlen > 0.001 then fy / hlen else 1.0
        local rx, ry = dfy, -dfx
        local total_probes = #FALLBACK_PROBES
        for step_i = 1, 3 do
            local idx = (STATE.fallback_probe_idx % total_probes) + 1
            STATE.fallback_probe_idx += 1
            local pdef = FALLBACK_PROBES[idx]
            local qx = px + dfx * pdef.fwd + rx * pdef.side
            local qy = py + dfy * pdef.fwd + ry * pdef.side
            local d_player = math.sqrt((qx - px) ^ 2 + (qy - py) ^ 2)
            if d_player >= 1.5 then
                local safe_r = math.min(pdef.r, math.max(1.2, d_player - 0.85))
                local okp, found = pcall(
                    vise.native.call,
                    "PED::GET_CLOSEST_PED",
                    "v3,f32,b,b,buf,b,b,b,b->b",
                    qx, qy, pz, safe_r,
                    true, true, out_ped, false, false, false, false
                )
                note_native_err("PED::GET_CLOSEST_PED", okp, found)
                if okp and found == true then
                    local cand = buffer.readstring(out_ped, 0, 16)
                    process_ped(cand)
                end
            end
        end
    end

    -- 2. Primary Vehicle Scan: PED::GET_PED_NEARBY_VEHICLES ("h,buf->")
    --    Same RAGE 9 managed script array pointer layout as GET_PED_NEARBY_PEDS.
    local nearby_veh_count = 0
    if CFG.hack_veh and has_native("PED::GET_PED_NEARBY_VEHICLES") then
        buffer.writeu32(veh_arr_ptr, 0, 0)
        buffer.writeu32(veh_arr_ptr, 4, 0)
        local ok_nv, err_nv = pcall(vise.native.call, "PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, veh_arr_ptr)
        note_native_err("PED::GET_PED_NEARBY_VEHICLES", ok_nv, err_nv)
        if ok_nv then
            local veh_handles, raw_vcnt = read_managed_handle_array(veh_arr_ptr, MAX_NEARBY_SLOTS, "vehs")
            nearby_veh_count = raw_vcnt
            for _, veh in ipairs(veh_handles) do
                process_vehicle(veh, 0.0)
            end
        end
    end

    -- Primary vehicle enumeration uses PED::GET_PED_NEARBY_VEHICLES managed script array

    -- 3. Staggered ATM Scan (~0.30s) across all 3 verified GTA VI 1.0.2.1 ATM models + cached ATM refresh
    if CFG.hack_atm then
        if STATE.atm_accum >= 0.30 and has_native("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE") then
            STATE.atm_accum = 0.0
            local can_check_model = has_native("STREAMING::IS_MODEL_VALID")
            local cached_count = 0
            for _ in pairs(STATE.cached_atms) do
                cached_count += 1
            end
            if cached_count > 16 then
                table.clear(STATE.cached_atms)
            end
            for _, def in ipairs(ATM_DEFS) do
                if def.hash64 ~= "" then
                    if not def.valid_cached and can_check_model then
                        local okm, is_valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", def.hash64)
                        note_native_err("STREAMING::IS_MODEL_VALID", okm, is_valid)
                        if okm and is_valid == true then
                            def.valid_cached = true
                        end
                    end
                    local ok_obj, obj = pcall(
                        vise.native.call,
                        "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE",
                        "v3,f32,u64,u64,b->h",
                        px, py, pz, 22.0, def.hash64, 0, false
                    )
                    note_native_err("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", ok_obj, obj)
                    if ok_obj and type(obj) == "string" and vise.native.handle_valid(obj) and entity_exists(obj) then
                        local okc, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", obj, true)
                        note_native_err("ENTITY::GET_ENTITY_COORDS", okc, ex)
                        if okc and finite(ex) then
                            STATE.cached_atms[obj] = { x = ex, y = ey, z = ez }
                        end
                    end
                end
            end
        end

        for obj, pos in pairs(STATE.cached_atms) do
            if not entity_exists(obj) then
                STATE.cached_atms[obj] = nil
            else
                local d = math.sqrt((pos.x - px) ^ 2 + (pos.y - py) ^ 2 + (pos.z - pz) ^ 2)
                if d > 24.0 then
                    STATE.cached_atms[obj] = nil
                elseif not seen[obj] then
                    seen[obj] = true
                    local t_atm = build_atm_target(obj, px, py, pz, pos.x, pos.y, pos.z)
                    if t_atm ~= nil then
                        n_atms += 1
                        consider(t_atm, 0.04)
                    end
                end
            end
        end
    end

    local final_target = if locked_valid ~= nil then locked_valid else best
    if final_target ~= nil then
        STATE.target_lost_until = STATE.clock + 0.35
    elseif STATE.target ~= nil and STATE.clock < STATE.target_lost_until and entity_exists(STATE.target.handle) then
        -- Hold existing target briefly during transient occlusion/edge crossings so card never flashes
        if STATE.target.kind ~= "ped" or not entity_is_dead(STATE.target.handle) then
            final_target = STATE.target
        end
    end
    local final_handle = if final_target ~= nil then final_target.handle else ""

    if final_target == nil or final_target.handle ~= STATE.active_portrait_handle then
        STATE.hack_menu_open = false
    end
    STATE.target = final_target
    STATE.nearby_ped_handles = ped_list
    STATE.last_n_peds = n_peds
    STATE.last_n_excl = n_excl
    STATE.last_n_vehs = n_vehs
    STATE.last_n_atms = n_atms
    STATE.last_n_cone = n_cone
    STATE.last_scan_mode = scan_mode

    if final_target ~= nil and final_target.handle ~= STATE.active_portrait_handle then
        STATE.active_portrait_handle = final_target.handle
    end

    -- Edge-triggered target/profile activation log
    if final_handle ~= STATE.last_target_handle then
        STATE.last_target_handle = final_handle
        STATE.last_target_kind = if final_target ~= nil then final_target.kind else ""
        if final_target ~= nil then
            play_sfx("new-target.mp3")
            log(string.format(
                "tgt: kind=%s name=%s dist=%.1fm",
                final_target.kind, final_target.display_name, final_target.dist
            ))
        end
    end

    -- Build up to 16 secondary on-screen peer markers (closest to center first)
    table.sort(onscreen, function(a, b)
        return a.cdist < b.cdist
    end)
    local peers_out: { PeerMarker } = {}
    for _, item in ipairs(onscreen) do
        if #peers_out >= MAX_PEER_MARKERS then
            break
        end
        if item.t.handle ~= final_handle then
            local kind_ch = if item.t.kind == "vehicle" then "V" elseif item.t.kind == "atm" then "A" else "P"
            local z_off = if item.t.kind == "atm" then 0.55 elseif item.t.kind == "vehicle" then 0.25 else 0.08
            table.insert(peers_out, {
                handle = item.t.handle,
                z_off = z_off,
                sx = item.t.sx,
                sy = item.t.sy,
                kind = kind_ch,
                cdist = item.cdist,
            })
        end
    end
    STATE.peers = peers_out

    if STATE.diag_accum >= 2.0 then
        STATE.diag_accum = 0.0
        log(string.format(
            "scan: mode=%s st=%d peds=%d excl=%d vehs=%d atms=%d cone=%d tgt=%s",
            scan_mode, STATE.last_phone_state, n_peds, n_excl, n_vehs, n_atms, n_cone,
            if final_target ~= nil then final_target.display_name else "none"
        ))
    end
end

local function tick_crypto_drain(px: number, py: number, pz: number, dt: number)
    local d = STATE.crypto_drain
    if d == nil then
        return
    end
    if not entity_exists(d.handle) or entity_is_dead(d.handle) then
        STATE.crypto_drain = nil
        if d.oor then pcall(vise.events.emit, "dedsec:tether", "") end
        toast("Crypto Drain Lost!")
        return
    end
    local okc, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", d.handle, true)
    if not okc or not finite(ex) then
        STATE.crypto_drain = nil
        if d.oor then pcall(vise.events.emit, "dedsec:tether", "") end
        toast("Crypto Drain Lost!")
        return
    end
    local dist = math.sqrt((ex - px) ^ 2 + (ey - py) ^ 2 + (ez - pz) ^ 2)
    local aggro = false
    if has_native("PED::IS_PED_IN_COMBAT") then
        local ok1, r1 = pcall(vise.native.call, "PED::IS_PED_IN_COMBAT", "h,h->b", d.handle, "")
        if ok1 and r1 == true then aggro = true end
    end
    if not aggro and has_native("PED::IS_PED_FLEEING") then
        local ok2, r2 = pcall(vise.native.call, "PED::IS_PED_FLEEING", "h->b", d.handle)
        if ok2 and r2 == true then aggro = true end
    end
    if aggro or dist > 12.5 then
        STATE.crypto_drain = nil
        if d.oor then pcall(vise.events.emit, "dedsec:tether", "") end
        toast(if aggro then "Crypto Drain Aborted (Aggro)!" else "Crypto Drain Cancelled (Too Far)")
        return
    end
    if dist > 6.5 then
        -- Pause progress while outside the 6.5m circle and highlight ring RED!
        if not d.oor then
            d.oor = true
            pcall(vise.events.emit, "dedsec:tether", "red")
            toast("Out of range — step back inside circle")
        end
        return
    elseif d.oor then
        d.oor = false
        pcall(vise.events.emit, "dedsec:tether", "")
    end

    d.elapsed += dt
    if d.elapsed >= d.duration then
        local amt = d.reward
        STATE.crypto_drain = nil
        if has_native("VISE::_ADD_CASH") then
            local ok, res = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", FLEECA_WALLET_BUCKET, amt)
            note_native_err("VISE::_ADD_CASH", ok, res)
            if ok then
                play_sfx("generic.mp3")
                show_cash_popup(amt)
                local fn = string.match(d.name, "^(%S+)") or d.name
                pcall(vise.events.emit, "vcos:activity", string.format("+$%d|Crypto (%s)", amt, fn))
                log(string.format("hack: crypto_complete ped=%s amt=$%d", d.name, amt))
                return
            end
        end
    end
end

local function set_veh_input_float(veh: string, input_hash: number, val: number)
    if input_hash ~= 0 and has_native("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT") then
        pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_CONTROL_INPUT_FLOAT", "h,u32,f32,i32->", veh, input_hash, val, 0)
    end
end

local function set_veh_input_enabled(veh: string, input_hash: number, enabled: boolean)
    if input_hash ~= 0 and has_native("VEHICLE::_SET_VEHICLE_CONTROL_INPUT_ENABLED") then
        pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_CONTROL_INPUT_ENABLED", "h,u32,b->", veh, input_hash, enabled)
    end
end

local function try_read_veh_input(veh: string, input_hash: number): (boolean, number)
    if input_hash == 0 or not has_native("VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE") then
        return false, 0.0
    end
    buffer.writef32(veh_in_out_buf, 0, 0.0)
    local ok, got = pcall(vise.native.call, "VEHICLE::_TRY_GET_VEHICLE_CONTROL_INPUT_VALUE", "h,u32,buf->b", veh, input_hash, veh_in_out_buf)
    if ok and got == true then
        return true, buffer.readf32(veh_in_out_buf, 0)
    end
    return false, 0.0
end

local function claim_vehicle_control(veh: string, active: boolean)
    if not entity_exists(veh) then
        return
    end
    if active then
        if has_native("ENTITY::FREEZE_ENTITY_POSITION") then
            pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, false)
        end
        if has_native("VEHICLE::SET_VEHICLE_UNDRIVEABLE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", veh, false)
        end
        if has_native("VEHICLE::SET_VEHICLE_ENGINE_ON") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
        end
        if has_native("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT") then
            pcall(vise.native.call, "VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT", "h->", veh)
        end
        if has_native("VEHICLE::_FORCE_VEHICLE_STAY_ACTIVE") then
            pcall(vise.native.call, "VEHICLE::_FORCE_VEHICLE_STAY_ACTIVE", "h,b->", veh, true)
        end
        if has_native("VEHICLE::_SET_IS_SCRIPT_CONTROLLED_VEHICLE") then
            pcall(vise.native.call, "VEHICLE::_SET_IS_SCRIPT_CONTROLLED_VEHICLE", "h,b->", veh, true)
        end
        if has_native("VEHICLE::_SET_VEHICLE_SMOOTH_STEERING") then
            pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_SMOOTH_STEERING", "h,b->", veh, false)
        end
        if has_native("VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS") then
            pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS", "h,b->", veh, true)
        end
        if has_native("VEHICLE::_ENABLE_VEHICLE_DIRECT_CONTROL") then
            pcall(vise.native.call, "VEHICLE::_ENABLE_VEHICLE_DIRECT_CONTROL", "h,b->", veh, true)
        end
        if has_native("VEHICLE::SET_VEHICLE_HANDBRAKE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, false)
        end
        if has_native("VEHICLE::SET_VEHICLE_BRAKE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BRAKE", "h,f32->", veh, 0.0)
        end
        set_veh_input_enabled(veh, VEH_INPUT_THROTTLE, true)
        set_veh_input_enabled(veh, VEH_INPUT_BRAKE, true)
        set_veh_input_enabled(veh, VEH_INPUT_STEER, true)
        set_veh_input_enabled(veh, VEH_INPUT_HANDBRAKE, true)
    else
        if has_native("VEHICLE::SET_VEHICLE_UNDRIVEABLE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", veh, false)
        end
        if has_native("VEHICLE::SET_VEHICLE_STEER_BIAS") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_STEER_BIAS", "h,f32->", veh, 0.0)
        end
        if has_native("VEHICLE::SET_VEHICLE_HANDBRAKE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, false)
        end
        if has_native("VEHICLE::SET_VEHICLE_BRAKE") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BRAKE", "h,f32->", veh, 0.0)
        end
        if has_native("VEHICLE::SET_VEHICLE_REDUCE_GRIP") then
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_REDUCE_GRIP", "h,b->", veh, false)
        end
        set_veh_input_float(veh, VEH_INPUT_THROTTLE, 0.0)
        set_veh_input_float(veh, VEH_INPUT_BRAKE, 0.0)
        set_veh_input_float(veh, VEH_INPUT_STEER, 0.0)
        set_veh_input_float(veh, VEH_INPUT_HANDBRAKE, 0.0)
        -- Keep native input channels ENABLED so the player & released NPC drivers can drive normally!
        set_veh_input_enabled(veh, VEH_INPUT_THROTTLE, true)
        set_veh_input_enabled(veh, VEH_INPUT_BRAKE, true)
        set_veh_input_enabled(veh, VEH_INPUT_STEER, true)
        set_veh_input_enabled(veh, VEH_INPUT_HANDBRAKE, true)
        if has_native("VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS") then
            pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_OVERRIDE_CONTROL_INPUTS", "h,b->", veh, false)
        end
        if has_native("VEHICLE::_ENABLE_VEHICLE_DIRECT_CONTROL") then
            pcall(vise.native.call, "VEHICLE::_ENABLE_VEHICLE_DIRECT_CONTROL", "h,b->", veh, false)
        end
        if has_native("VEHICLE::_SET_VEHICLE_SMOOTH_STEERING") then
            pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_SMOOTH_STEERING", "h,b->", veh, false)
        end
        if has_native("VEHICLE::_SET_IS_SCRIPT_CONTROLLED_VEHICLE") then
            pcall(vise.native.call, "VEHICLE::_SET_IS_SCRIPT_CONTROLLED_VEHICLE", "h,b->", veh, false)
        end
        if has_native("VEHICLE::_FORCE_VEHICLE_STAY_ACTIVE") then
            pcall(vise.native.call, "VEHICLE::_FORCE_VEHICLE_STAY_ACTIVE", "h,b->", veh, false)
        end
    end
end

local function apply_vehicle_drive_inputs(
    veh: string,
    throttle: number,
    brake: number,
    steer_bias: number,
    handbrake: boolean,
    action_id: number?
)
    if has_native("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT") then
        pcall(vise.native.call, "VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT", "h->", veh)
    end
    if has_native("VEHICLE::SET_VEHICLE_HANDBRAKE") then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, handbrake)
    end
    if has_native("VEHICLE::SET_VEHICLE_BRAKE") then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BRAKE", "h,f32->", veh, brake)
    end
    if has_native("VEHICLE::SET_VEHICLE_STEER_BIAS") then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_STEER_BIAS", "h,f32->", veh, steer_bias)
    end

    if action_id ~= nil then
        local driver = ""
        if has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
            local okd, d = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1)
            if okd and type(d) == "string" and vise.native.handle_valid(d) and entity_exists(d) and not entity_is_dead(d) then
                driver = d
            end
        end
        if driver ~= "" and has_native("TASK::TASK_VEHICLE_TEMP_ACTION") then
            pcall(vise.native.call, "TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", driver, veh, action_id, 250)
        elseif driver == "" and has_native("TASK::_TASK_VEHICLE_TEMP_ACTION_FOR_VEHICLE") then
            pcall(vise.native.call, "TASK::_TASK_VEHICLE_TEMP_ACTION_FOR_VEHICLE", "h,i32,i32->", veh, action_id, 250)
        end
    end

    set_veh_input_float(veh, VEH_INPUT_THROTTLE, throttle)
    set_veh_input_float(veh, VEH_INPUT_BRAKE, brake)
    set_veh_input_float(veh, VEH_INPUT_STEER, steer_bias)
    set_veh_input_float(veh, VEH_INPUT_HANDBRAKE, if handbrake then 1.0 else 0.0)
end

local function read_vehicle_frame(veh: string): (boolean, number, number, number, number, number, number, number, number)
    local on_wheels = true
    if has_native("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS") then
        local okw, w_res = pcall(vise.native.call, "VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", veh)
        if okw and type(w_res) == "boolean" then
            on_wheels = w_res
        end
    end
    local okv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", veh, 0)
    note_native_err("ENTITY::GET_ENTITY_VELOCITY", okv, vx)
    local okf, fx, fy, _fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
    note_native_err("ENTITY::GET_ENTITY_FORWARD_VECTOR", okf, fx)
    if not (okv and okf and finite(vx) and finite(vy) and finite(vz) and finite(fx) and finite(fy)) then
        return false, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0
    end
    local hlen = math.sqrt(fx * fx + fy * fy)
    if hlen < 0.001 then
        return false, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0
    end
    local dfx, dfy = fx / hlen, fy / hlen
    local rx, ry = dfy, -dfx
    local v_fwd = vx * dfx + vy * dfy
    local v_lat = vx * rx + vy * ry
    return on_wheels, v_fwd, v_lat, vz, dfx, dfy, rx, ry, 1.0
end

local function tick_spinout(step: number)
    local s = STATE.spinout
    if s == nil then
        return
    end
    if not entity_exists(s.veh) or s.elapsed >= s.duration then
        claim_vehicle_control(s.veh, false)
        STATE.spinout = nil
        return
    end
    s.elapsed += step
    local prog = math.min(1.0, s.elapsed / s.duration)
    claim_vehicle_control(s.veh, true)

    local steer = math.sin(prog * math.pi) * s.dir
    local reduce_grip = prog >= 0.35
    local handbrake = prog >= 0.48 and prog < 0.82
    local throttle = if prog < 0.72 then 1.0 else 0.0
    local action_id = if prog < 0.35
        then (if s.dir > 0.0 then 7 else 8)
        else (if s.dir > 0.0 then 30 else 31)

    if has_native("VEHICLE::SET_VEHICLE_REDUCE_GRIP") then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_REDUCE_GRIP", "h,b->", s.veh, reduce_grip)
    end
    apply_vehicle_drive_inputs(s.veh, throttle, 0.0, steer, handbrake, action_id)

    local on_wheels, v_fwd, v_lat, vz, dfx, dfy, rx, ry, frame_ok = read_vehicle_frame(s.veh)
    if frame_ok > 0.5 and on_wheels then
        if prog < 0.50 then
            v_fwd = math.min(22.0, v_fwd + 24.0 * step)
        else
            v_fwd = v_fwd * math.exp(-0.65 * step)
        end
        v_lat = v_lat * math.exp(-1.4 * step)
        s.speed = v_fwd
        if has_native("ENTITY::SET_ENTITY_VELOCITY") then
            pcall(
                vise.native.call,
                "ENTITY::SET_ENTITY_VELOCITY",
                "h,v3->",
                s.veh,
                dfx * v_fwd + rx * v_lat,
                dfy * v_fwd + ry * v_lat,
                vz
            )
        end
        if has_native("ENTITY::SET_ENTITY_ANGULAR_VELOCITY") then
            local wx, wy = 0.0, 0.0
            if has_native("ENTITY::GET_ENTITY_ROTATION_VELOCITY") then
                local okw, rwx, rwy, _rwz = pcall(vise.native.call, "ENTITY::GET_ENTITY_ROTATION_VELOCITY", "h->v3", s.veh)
                if okw and finite(rwx) and finite(rwy) then
                    wx, wy = rwx, rwy
                end
            end
            local omega_z = 0.0
            if math.abs(v_fwd) >= 0.8 then
                omega_z = (v_fwd / 2.65) * math.tan(steer * 0.52)
                if prog >= 0.38 and prog < 0.85 then
                    omega_z *= 1.45
                end
                if omega_z > 3.6 then
                    omega_z = 3.6
                elseif omega_z < -3.6 then
                    omega_z = -3.6
                end
            end
            pcall(vise.native.call, "ENTITY::SET_ENTITY_ANGULAR_VELOCITY", "h,v3->", s.veh, wx, wy, omega_z)
        end
    end
end

local function tick_shocked_peds()
    local i = 1
    while i <= #STATE.shocked_peds do
        local entry = STATE.shocked_peds[i]
        local h = entry.handle
        if not entity_exists(h) or entity_is_dead(h) then
            table.remove(STATE.shocked_peds, i)
        elseif entry.phase == "down" then
            if not entry.followup_scream and STATE.clock >= entry.start_t + 0.35 then
                entry.followup_scream = true
                local speaking = false
                if has_native("AUDIO::IS_ANY_SPEECH_PLAYING") then
                    local oks, res = pcall(vise.native.call, "AUDIO::IS_ANY_SPEECH_PLAYING", "h->b", h)
                    if oks and res == true then
                        speaking = true
                    end
                end
                if not speaking and has_native("AUDIO::IS_AMBIENT_SPEECH_PLAYING") then
                    local oks, res = pcall(vise.native.call, "AUDIO::IS_AMBIENT_SPEECH_PLAYING", "h->b", h)
                    if oks and res == true then
                        speaking = true
                    end
                end
                if not speaking then
                    if has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
                        pcall(
                            vise.native.call,
                            "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE",
                            "h,str,str,i32->",
                            h,
                            "GENERIC_FRIGHTENED_HIGH",
                            "SPEECH_PARAMS_FORCE_SHOUTED",
                            0
                        )
                    end
                    if has_native("AUDIO::PLAY_PAIN") then
                        pcall(vise.native.call, "AUDIO::PLAY_PAIN", "h,i32,f32,b->", h, 8, 1.0, false)
                    end
                end
            end
            if STATE.clock >= entry.wake_at then
                -- Clear KO state only so Euphoria / CTaskGetUp performs natural clamber-up recovery
                if has_native("PED::_REMOVE_KNOCKED_OUT_STATE") then
                    pcall(vise.native.call, "PED::_REMOVE_KNOCKED_OUT_STATE", "h->", h)
                end
                entry.phase = "recovering"
                entry.recover_at = STATE.clock
            end
            i += 1
        else
            local rec_elapsed = STATE.clock - entry.recover_at
            local ready = false
            if rec_elapsed >= 3.5 then
                ready = true
            elseif rec_elapsed >= 0.6 then
                local getting_up = false
                local is_ragdoll = false
                if has_native("TASK::IS_PED_GETTING_UP") then
                    local okg, resg = pcall(vise.native.call, "TASK::IS_PED_GETTING_UP", "h->b", h)
                    if okg and resg == true then
                        getting_up = true
                    end
                end
                if has_native("PED::IS_PED_RAGDOLL") then
                    local okr, resr = pcall(vise.native.call, "PED::IS_PED_RAGDOLL", "h->b", h)
                    if okr and resr == true then
                        is_ragdoll = true
                    end
                end
                local being_stunned = false
                if has_native("PED::IS_PED_BEING_STUNNED") then
                    local okb, resb = pcall(vise.native.call, "PED::IS_PED_BEING_STUNNED", "h->b", h)
                    if okb and resb == true then
                        being_stunned = true
                    end
                end
                if not getting_up and not is_ragdoll and not being_stunned then
                    ready = true
                end
            end
            if ready then
                if has_native("TASK::TASK_WANDER_STANDARD") then
                    pcall(vise.native.call, "TASK::TASK_WANDER_STANDARD", "h,f32,i32->", h, 0.0, 0)
                end
                table.remove(STATE.shocked_peds, i)
            else
                i += 1
            end
        end
    end
end

local function eject_vehicle_occupants(veh: string, me: string)
    if not entity_exists(veh) then
        return
    end
    if has_native("VEHICLE::SET_VEHICLE_DOOR_OPEN") then
        for door = 0, 3 do
            local ok, err = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", veh, door, false, false)
            note_native_err("VEHICLE::SET_VEHICLE_DOOR_OPEN", ok, err)
        end
    end
    local ejected = 0
    local _ow, _vf, _vl, _vz, _dfx, _dfy, rx, ry, fok = read_vehicle_frame(veh)
    local ok_vv, vvx, vvy, _vvz = pcall(vise.native.call, "ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", veh, 0)
    local base_vx = if ok_vv and finite(vvx) then vvx else 0.0
    local base_vy = if ok_vv and finite(vvy) then vvy else 0.0
    if has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
        for seat = -1, 3 do
            local oks, occ = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, seat)
            note_native_err("VEHICLE::GET_PED_IN_VEHICLE_SEAT", oks, occ)
            if oks and type(occ) == "string" and vise.native.handle_valid(occ) and occ ~= me and entity_exists(occ) then
                if has_native("TASK::CLEAR_PED_TASKS_IMMEDIATELY") then
                    pcall(vise.native.call, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", occ, false, false)
                end
                if has_native("TASK::TASK_LEAVE_VEHICLE") then
                    pcall(vise.native.call, "TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", occ, veh, 4160, NULL_HANDLE, "0x0000000000000000", 0)
                end
                local side = if (seat == -1 or seat == 1) then -1.0 else 1.0
                local s_rx = if fok > 0.5 then rx * side else side
                local s_ry = if fok > 0.5 then ry * side else 0.0
                local okp, ox, oy, oz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", occ, true)
                if okp and finite(ox) and has_native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET") then
                    pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", occ, ox + s_rx * 2.1, oy + s_ry * 2.1, oz + 0.35, false, false, false)
                end
                if has_native("PED::SET_PED_CAN_RAGDOLL") then
                    pcall(vise.native.call, "PED::SET_PED_CAN_RAGDOLL", "h,b->", occ, true)
                end
                if has_native("TASK::TASK_KNOCKED_OUT") then
                    pcall(vise.native.call, "TASK::TASK_KNOCKED_OUT", "h,f32,b->", occ, 3.8, true)
                end
                if has_native("ENTITY::SET_ENTITY_VELOCITY") then
                    pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", occ, base_vx * 0.65 + s_rx * 7.5, base_vy * 0.65 + s_ry * 7.5, 4.8)
                end
                ejected += 1
            end
        end
    end
    play_sfx("eject.mp3")
    log(string.format("veh_link: eject_all ejected=%d", ejected))
    toast(if ejected > 0 then string.format("Force-Ejected %d!", ejected) else "All Doors Opened!")
end

local function hijack_lock_driver(veh: string, drv: string, me: string)
    if drv == "" or drv == me or not entity_exists(drv) or entity_is_dead(drv) then
        return
    end
    if STATE.rc_hijacked_driver ~= drv then
        STATE.rc_hijacked_driver = drv
        STATE.rc_scream_cd_until = STATE.clock + 0.1
        if has_native("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY") then
            pcall(vise.native.call, "TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
        end
        if has_native("TASK::CLEAR_PED_TASKS") then
            pcall(vise.native.call, "TASK::CLEAR_PED_TASKS", "h,b->", drv, false)
        end
        if has_native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS") then
            pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", drv, true)
        end
        if has_native("PED::SET_DRIVER_ABILITY") then
            pcall(vise.native.call, "PED::SET_DRIVER_ABILITY", "h,f32->", drv, 0.0)
        end
        if has_native("PED::SET_DRIVER_AGGRESSIVENESS") then
            pcall(vise.native.call, "PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", drv, 0.0)
        end
        if has_native("VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED") then
            pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h,b->", veh, drv, true)
        end
        if has_native("PED::SET_PED_COMBAT_ATTRIBUTES") then
            pcall(vise.native.call, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", drv, 2, false) -- disable drive-by combat
            pcall(vise.native.call, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", drv, 46, false) -- CanFightArmedPedsWhenNotArmed
        end
        if has_native("PED::SET_PED_KEEP_TASK") then
            pcall(vise.native.call, "PED::SET_PED_KEEP_TASK", "h,b->", drv, true)
        end
        if has_native("TASK::TASK_COWER") then
            pcall(vise.native.call, "TASK::TASK_COWER", "h,i32,h,i32->", drv, -1, NULL_HANDLE, 0)
        end
        log("veh_link: hijacked driver locked in seat (cowering)")
    end
    -- Re-trigger panicked scream periodically while trapped inside the RC car
    if STATE.clock >= STATE.rc_scream_cd_until then
        STATE.rc_scream_cd_until = STATE.clock + 3.2
        if has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
            pcall(vise.native.call, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,str,str,i32->",
                drv, "GENERIC_FRIGHTENED_HIGH", "SPEECH_PARAMS_FORCE_SHOUTED", 0)
        end
    end
end

local function release_hijacked_driver(veh: string)
    local drv = STATE.rc_hijacked_driver
    STATE.rc_hijacked_driver = ""
    STATE.rc_scream_cd_until = 0.0
    if drv == "" or not entity_exists(drv) or entity_is_dead(drv) then
        return
    end
    if entity_exists(veh) and has_native("VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED") then
        pcall(vise.native.call, "VEHICLE::_SET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h,b->", veh, drv, false)
    end
    if has_native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS") then
        pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", drv, false)
    end
    if has_native("PED::SET_DRIVER_ABILITY") then
        pcall(vise.native.call, "PED::SET_DRIVER_ABILITY", "h,f32->", drv, 0.8)
    end
    if has_native("PED::SET_DRIVER_AGGRESSIVENESS") then
        pcall(vise.native.call, "PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", drv, 0.5)
    end
    if has_native("PED::SET_PED_KEEP_TASK") then
        pcall(vise.native.call, "PED::SET_PED_KEEP_TASK", "h,b->", drv, false)
    end
    if has_native("TASK::CLEAR_PED_TASKS") then
        pcall(vise.native.call, "TASK::CLEAR_PED_TASKS", "h,b->", drv, false)
    end
    if entity_exists(veh) and has_native("TASK::TASK_VEHICLE_DRIVE_WANDER") then
        pcall(vise.native.call, "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", drv, veh, 18.0, 0x00104083, true)
    end
    log("veh_link: released hijacked driver back to normal AI driving")
end

local function stop_rc_drive(me: string)
    local old_veh = STATE.rc_veh
    local was_attached = STATE.rc_attached
    local vvx, vvy, vvz = 0.0, 0.0, 0.0
    local got_vel = false
    if was_attached and old_veh ~= "" and entity_exists(old_veh) and has_native("ENTITY::GET_ENTITY_VELOCITY") then
        local okv, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", old_veh, 0)
        if okv and finite(x) and finite(y) and finite(z) then
            vvx, vvy, vvz = x, y, z
            got_vel = true
        end
    end
    if was_attached and vise.native.handle_valid(me) and has_native("ENTITY::DETACH_ENTITY") then
        pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", me, true, true)
        if has_native("ENTITY::SET_ENTITY_COLLISION") then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b->", me, true, true)
        end
        local okp, mx, my, mz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
        if okp and finite(mx) and finite(my) and finite(mz) and has_native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET") then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", me, mx, my, mz + 0.48, false, false, false)
        end
        if got_vel and has_native("ENTITY::SET_ENTITY_VELOCITY") then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", me, vvx, vvy, math.max(vvz, 0.25) + 0.8)
        end
    end
    STATE.rc_attached = false
    STATE.rc_prev_speed = 0.0
    STATE.rc_eject_pending = nil
    -- Release script vehicle control FIRST so TASK_VEHICLE_DRIVE_WANDER on the driver isn't cleared
    if old_veh ~= "" and entity_exists(old_veh) then
        claim_vehicle_control(old_veh, false)
    end
    release_hijacked_driver(old_veh)
    STATE.rc_veh = ""
    STATE.rc_speed = 0.0
    STATE.rc_steer = 0.0
    if vise.native.handle_valid(me) and has_native("ENTITY::FREEZE_ENTITY_POSITION") then
        pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", me, false)
    end
end

local function tick_rc_drive(step: number, me: string)
    local veh = STATE.rc_veh
    if veh == "" then
        return
    end
    if not entity_exists(veh) then
        stop_rc_drive(me)
        toast("RC Link Lost")
        return
    end
    if pad_just_pressed("B") or key_just_pressed("BACKSPACE") then
        stop_rc_drive(me)
        STATE.b_consumed_rc = true
        STATE.rc_wait_b_release = true
        -- Swallow B/Cancel until physically released + 0.45s so disconnecting RC NEVER puts the phone away
        STATE.rc_exit_block_until = STATE.clock + 0.55
        toast("RC Disconnected")
        return
    end
    if pad_just_pressed("X") or key_just_pressed("E") then
        eject_vehicle_occupants(veh, me)
    end

    -- Suppress game character walking/action inputs WITHOUT freezing gravity,
    -- so standing on a moving vehicle never leaves the player floating in mid-air!
    if has_native("PAD::DISABLE_CONTROL_ACTION") then
        for _, ctrl_hash in ipairs(RC_DISABLE_CONTROLS) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ctrl_hash, true)
        end
    end
    if has_native("PAD::ENABLE_CONTROL_ACTION") then
        pcall(vise.native.call, "PAD::ENABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0x0F39B3D4, true) -- allow DPAD_DOWN minimap expand
    end

    -- Read throttle/brake (RT/LT or W/S), steering (LX or A/D), and handbrake (RB or SPACE)
    local rt = math.max(pad_axis("RT"), if key_is_down("W") then 1.0 else 0.0)
    local lt = math.max(pad_axis("LT"), if key_is_down("S") then 1.0 else 0.0)
    local hb = pad_is_down("RB") or key_is_down("SPACE")
    local lx = pad_axis("LX")
    if math.abs(lx) < 0.10 then
        if key_is_down("A") then
            lx = -1.0
        elseif key_is_down("D") then
            lx = 1.0
        else
            lx = 0.0
        end
    end

    -- Immediate 1:1 steering (zero smoothing/lerp lag!) feeding GTA VI's steering axis (0x74D5E091)
    STATE.rc_steer = lx
    local steer_input = math.clamp(-lx, -1.0, 1.0)

    -- Keep any seated NPC driver locked & cowering when enabled without re-claiming control handles every tick
    if CFG.rc_lock_driver and has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
        local okd, d = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1)
        if okd and type(d) == "string" and vise.native.handle_valid(d) and d ~= me and entity_exists(d) and not entity_is_dead(d) then
            hijack_lock_driver(veh, d, me)
        elseif STATE.rc_hijacked_driver ~= "" then
            STATE.rc_hijacked_driver = ""
        end
    end

    local on_wheels, v_fwd, _v_lat, _vz, dfx, dfy, _rx, _ry, frame_ok = read_vehicle_frame(veh)

    -- Pure native 1.0.2.1 vehicle control mapping (zero velocity/yaw hacks, zero coasting brake-slam):
    --   * RT / W  -> positive throttle (0xEA0151DC)
    --   * LT / S  -> brake (0x0E83633C) while moving forward, negative throttle (0xEA0151DC) to reverse
    --   * Coast   -> throttle=0, brake=0, handbrake=false + STOP_BRINGING_VEHICLE_TO_HALT so car rolls naturally
    local throttle_in = 0.0
    local brake_in = 0.0
    if rt > 0.05 then
        throttle_in = rt
        brake_in = 0.0
    elseif lt > 0.05 then
        if v_fwd > 1.0 then
            throttle_in = 0.0
            brake_in = lt
        else
            throttle_in = -lt
            brake_in = 0.0
        end
    end

    -- Clean crash eject: detach, clear roof collider, trigger instant ragdoll (NO KO!), then launch forward
    local eject = STATE.rc_eject_pending
    if eject ~= nil then
        eject.wait_s += step
        local in_ragdoll = false
        if has_native("PED::IS_PED_RAGDOLL") then
            local okr, rr = pcall(vise.native.call, "PED::IS_PED_RAGDOLL", "h->b", me)
            in_ragdoll = okr and rr == true
        end
        if in_ragdoll or eject.wait_s >= 0.08 then
            if has_native("ENTITY::SET_ENTITY_VELOCITY") then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", me, eject.vx, eject.vy, eject.vz)
            end
            STATE.rc_eject_pending = nil
        end
    elseif STATE.rc_attached and vise.native.handle_valid(me) then
        local cur_spd = 0.0
        if has_native("ENTITY::GET_ENTITY_SPEED") then
            local oks, sp = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
            if oks and type(sp) == "number" then cur_spd = sp end
        end
        local prev_spd = STATE.rc_prev_speed
        local speed_drop = prev_spd - cur_spd
        STATE.rc_prev_speed = cur_spd
        local hard_crash = speed_drop >= 6.5
        if hard_crash then
            if has_native("ENTITY::DETACH_ENTITY") then
                pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", me, true, true)
            end
            STATE.rc_attached = false
            -- Lift cleanly forward/up off the vehicle roof so the roof collider cannot trap the player
            local okp, mx, my, mz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
            if okp and finite(mx) and finite(my) and finite(mz) and has_native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET") then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", me, mx + dfx * 0.70, my + dfy * 0.70, mz + 0.45, false, false, false)
            end
            if has_native("TASK::CLEAR_PED_TASKS_IMMEDIATELY") then
                pcall(vise.native.call, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, true)
            end
            if has_native("PED::SET_PED_CAN_RAGDOLL") then
                pcall(vise.native.call, "PED::SET_PED_CAN_RAGDOLL", "h,b->", me, true)
            end
            if has_native("PED::_REQUEST_RAGDOLL_FOR_PED") then
                pcall(vise.native.call, "PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", me, RC_RAGDOLL_PARAMS)
            end
            local fling = math.clamp(prev_spd * 0.95, 8.5, 20.0)
            STATE.rc_eject_pending = { vx = dfx * fling, vy = dfy * fling, vz = 2.8, wait_s = 0.0 }
            log(string.format("RC surf crash eject! prev_spd=%.1f drop=%.1f fling=%.1f", prev_spd, speed_drop, fling))
        end
    end

    -- Apply native vehicle controls + crisp launch assist (eliminates low-end spool delay without changing turning/coast feel)
    apply_vehicle_drive_inputs(veh, throttle_in, brake_in, steer_input, hb, nil)
    if CFG.rc_assist >= 2 and on_wheels and frame_ok > 0.5 and has_native("ENTITY::GET_ENTITY_VELOCITY") and has_native("ENTITY::SET_ENTITY_VELOCITY") then
        local assist_gain = if CFG.rc_assist == 3 then 12.0 else 6.0
        local max_assist_spd = if CFG.rc_assist == 3 then 24.0 else 12.0
        local push = 0.0
        if rt > 0.05 and v_fwd < max_assist_spd then
            push = rt * assist_gain * step
        elseif lt > 0.05 and v_fwd <= 1.0 and v_fwd > -10.0 then
            push = -lt * (assist_gain * 0.85) * step
        end
        if push ~= 0.0 then
            local okv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", veh, 0)
            if okv and finite(vx) and finite(vy) and finite(vz) then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", veh, vx + dfx * push, vy + dfy * push, vz)
            end
        end
    end
    STATE.rc_speed = v_fwd

    -- Telemetry read-back during first 3s of RC or when F11 Drive Logger is toggled ON
    if STATE.rc_log_enabled or (STATE.clock - STATE.rc_started_at) <= 3.0 then
        STATE.rc_log_accum += step
        if STATE.rc_log_accum >= 0.35 then
            STATE.rc_log_accum = 0.0
            local ok_st, r_st = try_read_veh_input(veh, VEH_INPUT_STEER)
            local ok_th, r_th = try_read_veh_input(veh, VEH_INPUT_THROTTLE)
            local ok_br, r_br = try_read_veh_input(veh, VEH_INPUT_BRAKE)
            local ok_hb, r_hb = try_read_veh_input(veh, VEH_INPUT_HANDBRAKE)
            local has_drv = false
            if has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
                local okd, d = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, -1)
                has_drv = okd and type(d) == "string" and vise.native.handle_valid(d) and entity_exists(d)
            end
            log(string.format(
                "rc_telemetry: drv=%s v_fwd=%.2f cmd(th=%.2f br=%.2f st=%.2f hb=%s) read(th=%s:%.2f br=%s:%.2f st=%s:%.2f hb=%s:%.2f)",
                tostring(has_drv), v_fwd, throttle_in, brake_in, steer_input, tostring(hb),
                tostring(ok_th), r_th, tostring(ok_br), r_br, tostring(ok_st), r_st, tostring(ok_hb), r_hb
            ))
        end
    end
end

local function tick_player_drive_logger(step: number, me: string)
    if key_just_pressed("F11") then
        STATE.rc_log_enabled = not STATE.rc_log_enabled
        STATE.rc_log_accum = 0.0
        toast(if STATE.rc_log_enabled then "vcOS Drive Input Logger: ON (vise.log)" else "vcOS Drive Input Logger: OFF")
        log("drive_logger toggled: " .. tostring(STATE.rc_log_enabled))
    end
    if not STATE.rc_log_enabled or STATE.rc_veh ~= "" then
        return
    end
    if not has_native("PED::IS_PED_IN_ANY_VEHICLE") or not has_native("PED::GET_VEHICLE_PED_IS_USING") then
        return
    end
    local okin, in_veh = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false)
    if not (okin and in_veh == true) then
        return
    end
    STATE.rc_log_accum += step
    if STATE.rc_log_accum < 0.25 then
        return
    end
    STATE.rc_log_accum = 0.0
    local okv, pveh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
    if not (okv and type(pveh) == "string" and vise.native.handle_valid(pveh) and entity_exists(pveh)) then
        return
    end
    local spd = 0.0
    if has_native("ENTITY::GET_ENTITY_SPEED") then
        local oks, s = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", pveh)
        if oks and type(s) == "number" then spd = s end
    end
    local ok_st, r_st = try_read_veh_input(pveh, VEH_INPUT_STEER)
    local ok_th, r_th = try_read_veh_input(pveh, VEH_INPUT_THROTTLE)
    local ok_br, r_br = try_read_veh_input(pveh, VEH_INPUT_BRAKE)
    local ok_hb, r_hb = try_read_veh_input(pveh, VEH_INPUT_HANDBRAKE)
    log(string.format(
        "player_drive: spd=%.2f th=%s:%.2f br=%s:%.2f st=%s:%.2f hb=%s:%.2f",
        spd, tostring(ok_th), r_th, tostring(ok_br), r_br, tostring(ok_st), r_st, tostring(ok_hb), r_hb
    ))
end

local function handle_actions(_step: number, me: string)
    local t = STATE.target

    if key_just_pressed("F10") then
        STATE.enabled = not STATE.enabled
        STATE.hack_menu_open = false
        toast(if STATE.enabled then "vcOS ONLINE" else "vcOS STANDBY")
        return
    end

    if not STATE.enabled or STATE.rc_veh ~= "" or t == nil then
        return
    end

    if t.kind == "ped" then
        if pad_just_pressed("A") or key_just_pressed("ENTER") then
            if STATE.clock < (STATE.shock_cd_until or 0.0) then
                local rem = math.ceil((STATE.shock_cd_until or 0.0) - STATE.clock)
                toast(string.format("Shock cooldown: %ds", rem))
                return
            end
            -- Guard against re-shocking while already shocked (prevents jerking KO loop)
            local already_shocked = false
            for _, entry in ipairs(STATE.shocked_peds) do
                if entry.handle == t.handle then
                    already_shocked = true
                    break
                end
            end
            if already_shocked then
                return
            end
            STATE.shock_cd_until = STATE.clock + 8.0
            -- Shock Phone: fire an unowned Coil Shocker (stun gun) dart into the target ped's torso
            -- so GTA VI natively plays the electrical stun animation, sparks, sound, and recovery.
            if has_native("PED::_REMOVE_KNOCKED_OUT_STATE") then
                pcall(vise.native.call, "PED::_REMOVE_KNOCKED_OUT_STATE", "h->", t.handle)
            end
            if has_native("PED::SET_PED_CAN_RAGDOLL") then
                local ok, err = pcall(vise.native.call, "PED::SET_PED_CAN_RAGDOLL", "h,b->", t.handle, true)
                note_native_err("PED::SET_PED_CAN_RAGDOLL", ok, err)
            end
            if has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
                local ok, err = pcall(
                    vise.native.call,
                    "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE",
                    "h,str,str,i32->",
                    t.handle,
                    "GENERIC_SHOCKED_HIGH",
                    "SPEECH_PARAMS_FORCE_SHOUTED",
                    0
                )
                note_native_err("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", ok, err)
            end
            if has_native("AUDIO::PLAY_PAIN") then
                local ok, err = pcall(vise.native.call, "AUDIO::PLAY_PAIN", "h,i32,f32,b->", t.handle, 8, 1.0, false)
                note_native_err("AUDIO::PLAY_PAIN", ok, err)
            end

            local stunned_by_dart = false
            if has_native("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS") then
                local fx, fy = 0.0, 1.0
                if has_native("ENTITY::GET_ENTITY_FORWARD_VECTOR") then
                    local ok_fv, vx, vy, _vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", t.handle)
                    if ok_fv and finite(vx) and finite(vy) and (math.abs(vx) + math.abs(vy)) > 0.05 then
                        fx, fy = vx, vy
                    end
                end
                local start_x = t.x + fx * 0.65
                local start_y = t.y + fy * 0.65
                local start_z = t.z + 0.35
                local target_z = t.z + 0.25
                local ok_shot, err_shot = pcall(
                    vise.native.call,
                    "MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS",
                    "v3,v3,i32,b,u32,h,b,f32,b->",
                    start_x, start_y, start_z,
                    t.x, t.y, target_z,
                    1,
                    false,
                    WEAPON_COIL_SHOCKER,
                    NULL_HANDLE,
                    true,
                    120.0,
                    false
                )
                note_native_err("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", ok_shot, err_shot)
                stunned_by_dart = ok_shot
            end
            if not stunned_by_dart then
                if has_native("TASK::TASK_KNOCKED_OUT") then
                    local ok, err = pcall(vise.native.call, "TASK::TASK_KNOCKED_OUT", "h,f32,b->", t.handle, 6.0, true)
                    note_native_err("TASK::TASK_KNOCKED_OUT", ok, err)
                end
                if has_native("TASK::_TASK_KNOCKED_OUT_SET_DURATION") then
                    local ok, err = pcall(vise.native.call, "TASK::_TASK_KNOCKED_OUT_SET_DURATION", "h,f32->", t.handle, 6.0)
                    note_native_err("TASK::_TASK_KNOCKED_OUT_SET_DURATION", ok, err)
                end
            end
            table.insert(STATE.shocked_peds, {
                handle = t.handle,
                start_t = STATE.clock,
                wake_at = STATE.clock + (if stunned_by_dart then 4.5 else 6.0),
                phase = if stunned_by_dart then "recovering" else "down",
                followup_scream = false,
                recover_at = STATE.clock,
            })
            play_sfx("shock.mp3")
            local fn = string.match(t.display_name, "^(%S+)") or t.display_name
            pcall(vise.events.emit, "vcos:activity", "shock|Shocked " .. fn .. "'s phone")
            log(string.format("hack: shock_phone ped=%s", t.display_name))
            toast("Shock Phone!")
        elseif pad_just_pressed("X") or key_just_pressed("E") then
            -- ZeroDay Contract manual [X] Hack replaces Skim Cash / Crypto on contract targets!
            if STATE.dedsec_handle ~= "" and t.handle == STATE.dedsec_handle and (STATE.dedsec_kind == "cred_heist" or STATE.dedsec_kind == "tail_track") then
                if not STATE.dedsec_hack_started then
                    STATE.dedsec_hack_started = true
                    play_sfx("generic.mp3")
                    pcall(vise.events.emit, "dedsec:hack_start", t.handle)
                    log("ZeroDay manual [X] hack triggered on " .. STATE.dedsec_name)
                end
                return
            end
            -- Per-ped 60s skim cooldown (switching to a different ped is instant!)
            -- Never start or apply cooldown if out of range!
            local is_crypto = ped_is_crypto(t.handle)
            local req_range = if is_crypto then 6.5 else 10.0
            local ped_cd = STATE.ped_skim_cd[t.handle] or 0.0
            if t.dist > req_range then
                toast(string.format("Too far to skim (need <= %.0fm)", req_range))
            elseif STATE.clock < ped_cd then
                local rem = math.ceil(ped_cd - STATE.clock)
                toast(string.format("Already skimmed (%ds)", rem))
            elseif is_crypto then
                if STATE.crypto_drain == nil or STATE.crypto_drain.handle ~= t.handle then
                    local reward = 600 + (hash_str(t.handle .. ":amt") % 1900)
                    STATE.crypto_drain = {
                        handle = t.handle,
                        name = t.display_name,
                        elapsed = 0.0,
                        duration = 6.0,
                        reward = reward,
                        oor = false,
                    }
                    STATE.ped_skim_cd[t.handle] = STATE.clock + 60.0
                    play_sfx("generic.mp3")
                    log(string.format("hack: crypto_start ped=%s reward=$%d", t.display_name, reward))
                end
            else
                local cap = math.max(CFG.skim_cap, 50)
                local amt = 40 + (hash_str(t.handle) % (cap - 24))
                local added = false
                if has_native("VISE::_ADD_CASH") then
                    local ok, res = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", FLEECA_WALLET_BUCKET, amt)
                    note_native_err("VISE::_ADD_CASH", ok, res)
                    added = ok
                end
                if added then
                    STATE.ped_skim_cd[t.handle] = STATE.clock + 60.0
                    -- Single clean top-right +$XX popup only (no duplicate toast)
                    play_sfx("generic.mp3")
                    show_cash_popup(amt)
                    local fn = string.match(t.display_name, "^(%S+)") or t.display_name
                    pcall(vise.events.emit, "vcos:activity", string.format("+$%d|Skim (%s)", amt, fn))
                    log(string.format("hack: skim ped=%s amt=$%d", t.display_name, amt))
                end
            end
        elseif pad_just_pressed("Y") or key_just_pressed("Q") then
            if STATE.clock < (STATE.panic_cd_until or 0.0) then
                local rem = math.ceil((STATE.panic_cd_until or 0.0) - STATE.clock)
                toast(string.format("Panic cooldown: %ds", rem))
                return
            end
            STATE.panic_cd_until = STATE.clock + 10.0
            if has_native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK") and has_native("MOBILE::_DESTROY_MOBILE_PHONE_FOR_PED") then
                local okp, on_phone = pcall(vise.native.call, "PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", "h->b", t.handle)
                note_native_err("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", okp, on_phone)
                if okp and on_phone == true then
                    pcall(vise.native.call, "MOBILE::_DESTROY_MOBILE_PHONE_FOR_PED", "h->", t.handle)
                end
            end
            if has_native("TASK::CLEAR_PED_SECONDARY_TASK") then
                local ok, err = pcall(vise.native.call, "TASK::CLEAR_PED_SECONDARY_TASK", "h->", t.handle)
                note_native_err("TASK::CLEAR_PED_SECONDARY_TASK", ok, err)
            end
            if has_native("TASK::CLEAR_PED_TASKS") then
                local ok, err = pcall(vise.native.call, "TASK::CLEAR_PED_TASKS", "h,b->", t.handle, true)
                note_native_err("TASK::CLEAR_PED_TASKS", ok, err)
            end
            if has_native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS") then
                local ok, err = pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", t.handle, false)
                note_native_err("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", ok, err)
            end
            if has_native("PED::SET_PED_KEEP_TASK") then
                local ok, err = pcall(vise.native.call, "PED::SET_PED_KEEP_TASK", "h,b->", t.handle, true)
                note_native_err("PED::SET_PED_KEEP_TASK", ok, err)
            end
            if has_native("PED::SET_PED_ALERTNESS") then
                pcall(vise.native.call, "PED::SET_PED_ALERTNESS", "h,i32->", t.handle, 3)
            end

            -- Pick the nearest OTHER living ped as threat/combat target
            local fear_src: string = me
            local best_fd = 20.0
            for _, cand in ipairs(STATE.nearby_ped_handles) do
                if cand ~= t.handle and cand ~= me and entity_exists(cand) and not entity_is_dead(cand) then
                    local okc, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cand, true)
                    if okc and finite(fx) then
                        local d = math.sqrt((fx - t.x) ^ 2 + (fy - t.y) ^ 2 + (fz - t.z) ^ 2)
                        if d < best_fd and d > 0.3 then
                            best_fd = d
                            fear_src = cand
                        end
                    end
                end
            end

            local ped_is_armed = false
            if has_native("WEAPON::IS_PED_ARMED") then
                local oka, res_a = pcall(vise.native.call, "WEAPON::IS_PED_ARMED", "h,i32->b", t.handle, 4)
                ped_is_armed = oka and res_a == true
            end

            if ped_is_armed and fear_src ~= me and has_native("TASK::TASK_COMBAT_PED") then
                -- Armed ped snaps and opens fire at the closest nearby NPC
                pcall(vise.native.call, "TASK::TASK_COMBAT_PED", "h,h,i32,i32,i32,i32->", t.handle, fear_src, 0, 16, 15000, 0)
                if has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
                    pcall(vise.native.call, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,str,str,i32->", t.handle, "GENERIC_INSULT_HIGH", "SPEECH_PARAMS_FORCE_SHOUTED", 0)
                end
                play_sfx("rage.mp3")
                log(string.format("hack: panic_combat ped=%s armed=true", t.display_name))
                toast("Panic: Armed Rampage!")
            else
                -- Fire a 0-damage warning bullet right beside the ped so they hear the near-miss and bolt
                if has_native("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS") then
                    local ok_sh, err_sh = pcall(
                        vise.native.call,
                        "MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS",
                        "v3,v3,i32,b,u32,h,b,f32,b->",
                        t.x + 1.15, t.y - 0.90, t.z + 0.45,
                        t.x + 1.15, t.y + 0.90, t.z + 0.45,
                        0,
                        false,
                        0x1B06D571, -- WEAPON_PISTOL (0 damage near-miss crack)
                        NULL_HANDLE,
                        true,
                        220.0,
                        false
                    )
                    note_native_err("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", ok_sh, err_sh)
                end
                if has_native("PED::SET_PED_FLEE_ATTRIBUTES") then
                    pcall(vise.native.call, "PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", t.handle, 0, true)
                    pcall(vise.native.call, "PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", t.handle, 2, true)
                    pcall(vise.native.call, "PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", t.handle, 512, true)
                end
                if has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
                    pcall(vise.native.call, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,str,str,i32->", t.handle, "GENERIC_FRIGHTENED_HIGH", "SPEECH_PARAMS_FORCE_SHOUTED", 0)
                end
                if has_native("TASK::TASK_FLEE_PED") then
                    pcall(vise.native.call, "TASK::TASK_FLEE_PED", "h,h,i32,u64->", t.handle, fear_src, 0, "0x0000000000000000")
                end
                if has_native("PED::SET_PED_MAX_MOVE_BLEND_RATIO") then
                    pcall(vise.native.call, "PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", t.handle, 3.0)
                end
                if has_native("TASK::SET_PED_DESIRED_MOVE_BLEND_RATIO") then
                    pcall(vise.native.call, "TASK::SET_PED_DESIRED_MOVE_BLEND_RATIO", "h,f32->", t.handle, 3.0)
                end
                play_sfx("rage.mp3")
                log(string.format("hack: panic_flee ped=%s near_miss=0dmg", t.display_name))
                toast("Panic / Flee!")
            end
        end
    elseif t.kind == "vehicle" then
        if pad_just_pressed("A") or key_just_pressed("ENTER") then
            STATE.rc_veh = t.handle
            STATE.rc_speed = 0.0
            STATE.rc_steer = 0.0
            STATE.rc_attached = false
            STATE.rc_prev_speed = 0.0
            STATE.rc_started_at = STATE.clock
            STATE.rc_log_accum = 0.0
            if has_native("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY") then
                pcall(vise.native.call, "TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", t.handle)
            end
            if CFG.rc_lock_driver and has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
                local okd, d = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", t.handle, -1)
                if okd and type(d) == "string" and vise.native.handle_valid(d) and d ~= me and entity_exists(d) and not entity_is_dead(d) then
                    hijack_lock_driver(t.handle, d, me)
                end
            end
            claim_vehicle_control(t.handle, true)
            apply_vehicle_drive_inputs(t.handle, 0.0, 0.0, 0.0, false, nil)
            -- If player is standing/crouched ON or touching the vehicle (e.g. pickup bed or roof), attach for smooth RC surfing!
            if has_native("ENTITY::ATTACH_ENTITY_TO_ENTITY") and has_native("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS") then
                local okp, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
                local okv, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", t.handle, true)
                if okp and okv and finite(px) and finite(vx) then
                    local touching = false
                    if has_native("ENTITY::IS_ENTITY_TOUCHING_ENTITY") then
                        local okt, tch = pcall(vise.native.call, "ENTITY::IS_ENTITY_TOUCHING_ENTITY", "h,h->b", me, t.handle)
                        touching = okt and tch == true
                    end
                    local dx, dy = px - vx, py - vy
                    local on_top = (dx * dx + dy * dy) <= (2.3 * 2.3) and pz > (vz + 0.35) and pz < (vz + 2.8)
                    if touching or on_top then
                        local oko, ox, oy, oz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", t.handle, px, py, pz)
                        if oko and finite(ox) and finite(oy) and finite(oz) then
                            -- Preserve player's current facing direction instead of snapping forward!
                            local rel_hdg = 0.0
                            if has_native("ENTITY::GET_ENTITY_HEADING") then
                                local ok1, ph = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", me)
                                local ok2, vh = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", t.handle)
                                if ok1 and ok2 and finite(ph) and finite(vh) then
                                    rel_hdg = ph - vh
                                end
                            end
                            local oka = pcall(vise.native.call, "ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
                                me, t.handle, 0, ox, oy, oz, 0.0, 0.0, rel_hdg, false, true, true, true, 2)
                            if oka then
                                STATE.rc_attached = true
                                log(string.format("RC surf attached (touch=%s top=%s hdg=%.1f) at (%.2f, %.2f, %.2f)", tostring(touching), tostring(on_top), rel_hdg, ox, oy, oz))
                            end
                        end
                    end
                end
            end
            play_sfx("generic.mp3")
            if STATE.dedsec_handle ~= "" and t.handle == STATE.dedsec_handle then
                pcall(vise.events.emit, "dedsec:veh_sabotaged", t.handle)
            end
            log(string.format("veh_link: rc_start dist=%.1fm", t.dist))
            toast("RC Drive Active — [RT/LT] Gas/Rev  [B] Disconnect")
        elseif pad_just_pressed("X") or key_just_pressed("E") then
            eject_vehicle_occupants(t.handle, me)
            if STATE.dedsec_handle ~= "" and t.handle == STATE.dedsec_handle then
                pcall(vise.events.emit, "dedsec:veh_sabotaged", t.handle)
            end
        elseif pad_just_pressed("Y") or key_just_pressed("Q") then
            -- Smooth natural acceleration & fishtail spin-out using real steering & velocity
            if has_native("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY") then
                pcall(vise.native.call, "TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", t.handle)
            end
            if CFG.rc_lock_driver and has_native("VEHICLE::GET_PED_IN_VEHICLE_SEAT") then
                local okd, d = pcall(vise.native.call, "VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", t.handle, -1)
                if okd and type(d) == "string" and vise.native.handle_valid(d) and d ~= me and entity_exists(d) and not entity_is_dead(d) then
                    hijack_lock_driver(t.handle, d, me)
                end
            end
            claim_vehicle_control(t.handle, true)
            apply_vehicle_drive_inputs(t.handle, 0.0, 0.0, 0.0, false, nil)
            maybe_weaken_target_veh(t.handle)
            if has_native("VEHICLE::SET_VEHICLE_HANDBRAKE") then
                pcall(vise.native.call, "VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", t.handle, false)
            end
            -- Randomise spin-out direction cleanly between left (-1) and right (+1)
            local dir = if (math.floor(STATE.clock * 1000) + hash_str(t.handle)) % 2 == 0 then 1.0 else -1.0
            STATE.spinout = { veh = t.handle, elapsed = 0.0, duration = 2.6, dir = dir, speed = 0.0 }
            play_sfx("generic.mp3")
            if STATE.dedsec_handle ~= "" and t.handle == STATE.dedsec_handle then
                pcall(vise.events.emit, "dedsec:veh_sabotaged", t.handle)
            end
            log(string.format("veh_link: spin_out_start dir=%.0f dist=%.1fm", dir, t.dist))
            toast(if dir > 0 then "Spin Out (Right)!" else "Spin Out (Left)!")
        end
    elseif t.kind == "atm" then
        if pad_just_pressed("A") or key_just_pressed("ENTER") then
            -- Sparks/burst FX + spawn physical cash bundles spraying out + wallet payout
            if has_native("FIRE::ADD_EXPLOSION") then
                local ok, err = pcall(vise.native.call, "FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", t.x, t.y, t.z + 0.65, 22, 0.35, true, false, 0.15)
                note_native_err("FIRE::ADD_EXPLOSION", ok, err)
            end
            if has_native("VISE::_CREATE_OBJECT") then
                for i = 1, 6 do
                    local prop = CASH_PROP_MODELS[((i - 1) % #CASH_PROP_MODELS) + 1]
                    if prop ~= "" then
                        local ang = (i - 1) * (math.pi * 2 / 6)
                        local ox = t.x + math.cos(ang) * 0.45
                        local oy = t.y + math.sin(ang) * 0.45
                        local oz = t.z + 0.75 + (i % 3) * 0.18
                        local ok, res = pcall(vise.native.call, "VISE::_CREATE_OBJECT", "u64,v3,b->i32", prop, ox, oy, oz, true)
                        note_native_err("VISE::_CREATE_OBJECT", ok, res)
                    end
                end
            end
            play_sfx("atm.mp3")
            local jackpot = 500 + (hash_str(t.handle .. tostring(math.floor(STATE.clock))) % 1500)
            if has_native("VISE::_ADD_CASH") then
                local ok, res = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", FLEECA_WALLET_BUCKET, jackpot)
                note_native_err("VISE::_ADD_CASH", ok, res)
                if ok then
                    show_cash_popup(jackpot)
                    log(string.format("atm: jackpot=$%d", jackpot))
                    toast(string.format("ATM Jackpot! +$%d", jackpot))
                    return
                end
            end
            log("atm: jackpot_fx")
            toast("ATM Jackpotted!")
        end
    end
end

local function emit_hud_payload(is_active: boolean)
    if type(vise.events) ~= "table" or type(vise.events.emit) ~= "function" then
        return
    end
    local function clean(s: string): string
        local out = string.gsub(s, "~", " ")
        return out
    end

    local in_game_s = if STATE.in_game then "1" else "0"
    if not is_active then
        local dbg = string.format("vcOS [F8/F9] st=%d mode=%d WAiNK=OFF",
            STATE.last_phone_state, CFG.waink_mode)
        local payload = table.concat({
            "0", if STATE.enabled then "1" else "0", "0", if CFG.line_enabled then "1" else "0",
            "0", "0", "0", "0", "0", "0", "0", "0",
            "", "", "", "", "", "", "", "",
            if STATE.debug_on then "1" else "0",
            clean(dbg),
            "", "", "0", "", in_game_s,
        }, "~")
        pcall(vise.events.emit, "vcos:hud", payload)
        return
    end

    local t = STATE.target
    local toast_s = if STATE.clock < STATE.toast_until then clean(STATE.toast_text) else ""
    local cash_s = if STATE.clock < STATE.cash_popup_until then clean(STATE.cash_popup_text) else ""
    local dbg = string.format("vcOS [F8/F9] st=%d p=%d e=%d v=%d a=%d cone=%d",
        STATE.last_phone_state, STATE.last_n_peds, STATE.last_n_excl,
        STATE.last_n_vehs, STATE.last_n_atms, STATE.last_n_cone)

    local peer_parts: { string } = {}
    for _, p in ipairs(STATE.peers) do
        table.insert(peer_parts, string.format("%.3f,%.3f,%s", p.sx, p.sy, p.kind))
    end
    local peers_s = clean(table.concat(peer_parts, ";"))

    local crypto_pct_s = "0"
    local ring_s = ""
    local cd = STATE.crypto_drain
    if cd ~= nil and entity_exists(cd.handle) then
        -- Only attach the hack progress bar/percentage to the actual hacked target's card!
        if t ~= nil and t.handle == cd.handle then
            crypto_pct_s = tostring(clamp_int(math.floor((cd.elapsed / cd.duration) * 100), 1, 99))
        end
        local okc, cx, cy, cz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cd.handle, true)
        if okc and finite(cx) then
            local rpts: { string } = {}
            local rad = 6.5
            for i = 0, 19 do
                local ang = (i / 20) * math.pi * 2
                local on, rsx, rsy = project(cx + math.cos(ang) * rad, cy + math.sin(ang) * rad, cz - 0.85)
                if on then
                    table.insert(rpts, string.format("%.3f,%.3f", rsx, rsy))
                end
            end
            ring_s = table.concat(rpts, ";")
        end
    elseif STATE.dedsec_hack_started and STATE.dedsec_handle ~= "" and entity_exists(STATE.dedsec_handle) then
        -- ZeroDay Credential Breach 16m Blue/Red AOE ring around target!
        local okc, cx, cy, cz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", STATE.dedsec_handle, true)
        if okc and finite(cx) then
            local rpts: { string } = {}
            local rad = 16.0
            for i = 0, 27 do
                local ang = (i / 28) * math.pi * 2
                local on, rsx, rsy = project(cx + math.cos(ang) * rad, cy + math.sin(ang) * rad, cz - 0.85)
                if on then
                    table.insert(rpts, string.format("%.3f,%.3f", rsx, rsy))
                end
            end
            ring_s = table.concat(rpts, ";")
        end
    end

    local fields: { string }
    if t ~= nil then
        local hon, hsx, hsy = project(t.x, t.y, t.z + 0.55)
        if not hon then hsx, hsy = t.sx, t.sy end
        local name_out = t.name
        local fact_out = if STATE.rc_veh ~= "" then "RC DRIVE ACTIVE" else t.fact
        local job_out = t.job_line
        local age_out = t.age_line
        local prompts_out = if STATE.rc_veh ~= "" then "RC_BANNER:Vehicle" else t.prompts
        local is_zd_target = STATE.dedsec_handle ~= "" and t.handle == STATE.dedsec_handle
        if is_zd_target and STATE.rc_veh == "" then
            name_out = STATE.dedsec_name
            fact_out = if STATE.dedsec_update ~= "" then STATE.dedsec_update else "Fokk Surveillance Asset"
            job_out = if STATE.dedsec_job ~= "" then STATE.dedsec_job else "ZeroDay Target"
            age_out = if STATE.dedsec_age > 0 then string.format("Age: %d  |  %dm", STATE.dedsec_age, math.floor(t.dist)) else string.format("%dm", math.floor(t.dist))
            if t.kind == "ped" and STATE.dedsec_kind == "cred_heist" then
                local x_lbl = if STATE.dedsec_hack_started then "Hacking..." else "Hack Credentials"
                prompts_out = string.format("[A] Shock Phone  |  [X] %s  |  [Y] Panic / Flee", x_lbl)
            end
            prompts_out = prompts_out .. "|CONTRACT_TARGET"
        end
        if STATE.rc_veh == "" and t.kind == "ped" then
            local shock_rem = math.max(0.0, (STATE.shock_cd_until or 0.0) - STATE.clock)
            local skim_rem = if is_zd_target then 0.0 else math.max(0.0, (STATE.ped_skim_cd[t.handle] or 0.0) - STATE.clock)
            local panic_rem = math.max(0.0, (STATE.panic_cd_until or 0.0) - STATE.clock)
            if shock_rem > 0.05 or skim_rem > 0.05 or panic_rem > 0.05 then
                prompts_out = string.format("%s|CD:A=%.2f/8.0,X=%.2f/60.0,Y=%.2f/10.0", prompts_out, shock_rem, skim_rem, panic_rem)
            end
        end
        fields = {
            if STATE.active then "1" else "0",
            if STATE.enabled then "1" else "0",
            if STATE.lt_locked then "1" else "0",
            if CFG.line_enabled then "1" else "0",
            if STATE.phone_valid then "1" else "0",
            string.format("%.4f", STATE.phone_sx),
            string.format("%.4f", STATE.phone_sy),
            "1",
            string.format("%.4f", t.sx),
            string.format("%.4f", t.sy),
            string.format("%.4f", hsx),
            string.format("%.4f", hsy),
            tostring(hash_str(t.handle)),
            clean(name_out),
            clean(t.initials),
            clean(fact_out),
            clean(job_out),
            clean(age_out),
            clean(prompts_out),
            toast_s,
            if STATE.debug_on then "1" else "0",
            clean(dbg),
            cash_s,
            peers_s,
            crypto_pct_s,
            ring_s,
            in_game_s,
            tostring(math.floor(CFG.ui_scale or 100)),
        }
    else
        fields = {
            if STATE.active then "1" else "0",
            if STATE.enabled then "1" else "0",
            if STATE.lt_locked then "1" else "0",
            if CFG.line_enabled then "1" else "0",
            if STATE.phone_valid then "1" else "0",
            string.format("%.4f", STATE.phone_sx),
            string.format("%.4f", STATE.phone_sy),
            "0", "0", "0", "0", "0",
            "", "", "", "", "", "", "",
            toast_s,
            if STATE.debug_on then "1" else "0",
            clean(dbg),
            cash_s,
            peers_s,
            crypto_pct_s,
            ring_s,
            in_game_s,
            tostring(math.floor(CFG.ui_scale or 100)),
        }
    end
    pcall(vise.events.emit, "vcos:hud", table.concat(fields, "~"))
end

vise.on_tick(function(dt: number)
    local step = if type(dt) == "number" and dt > 0 then dt else (1.0 / 60.0)
    if ok_ui and type(UI) == "table" and type(UI.tick) == "function" then
        UI.tick(step)
    end
    if STATE.mb_bridge ~= nil then
        pcall(function() STATE.mb_bridge:poll() end)
    end
    STATE.clock += step
    STATE.cfg_accum += step
    STATE.diag_accum += step
    STATE.atm_accum += step
    STATE.inactive_emit_accum += step

    if STATE.cfg_accum >= 0.5 then
        STATE.cfg_accum = 0.0
        sync_config_from_storage()
    end

    if not CFG.master_enabled then
        if STATE.rc_veh ~= "" then
            claim_vehicle_control(STATE.rc_veh, false)
            STATE.rc_veh = ""
            STATE.rc_speed = 0.0
            STATE.rc_steer = 0.0
        end
        if STATE.spinout ~= nil then
            claim_vehicle_control(STATE.spinout.veh, false)
            STATE.spinout = nil
        end
        STATE.active = false
        STATE.target = nil
        STATE.peers = {}
        if STATE.was_active or STATE.inactive_emit_accum >= 1.0 then
            STATE.was_active = false
            STATE.inactive_emit_accum = 0.0
            emit_hud_payload(false)
        end
        return
    end

    if not (vise and vise.native and vise.native.available and vise.native.available()) then
        return
    end

    log_startup_capabilities()

    local ok_me, me = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    note_native_err("PLAYER::PLAYER_PED_ID", ok_me, me)
    if not ok_me or not vise.native.handle_valid(me) then
        STATE.in_game = false
        if STATE.was_active or STATE.inactive_emit_accum >= 0.5 then
            STATE.was_active = false
            STATE.inactive_emit_accum = 0.0
            emit_hud_payload(false)
        end
        return
    end

    local ok_pos, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
    note_native_err("ENTITY::GET_ENTITY_COORDS", ok_pos, px)
    local is_paused = false
    if has_native("MISC::_GET_PAUSE_STATE_FLAGS") then
        local ok_pm, pm = pcall(vise.native.call, "MISC::_GET_PAUSE_STATE_FLAGS", "->b")
        if ok_pm and pm == true then is_paused = true end
    end
    local in_world = (not is_paused) and ok_pos and finite(px) and finite(py) and (px * px + py * py) > 1.0
    STATE.in_game = in_world

    tick_shocked_peds()

    if not in_world then
        if STATE.rc_veh ~= "" then
            stop_rc_drive(me)
        end
        if STATE.spinout ~= nil then
            claim_vehicle_control(STATE.spinout.veh, false)
            STATE.spinout = nil
        end
        STATE.active = false
        STATE.target = nil
        STATE.peers = {}
        if STATE.was_active or STATE.inactive_emit_accum >= 0.35 then
            STATE.was_active = false
            STATE.inactive_emit_accum = 0.0
            emit_hud_payload(false)
        end
        return
    end

    -- F8/F9 hotkeys disabled by default so they never hijack Vodka's FPS hotkey.
    if STATE.hotkeys_enabled then
        if key_just_pressed("F8") then
            STATE.debug_on = not STATE.debug_on
        end
        if key_just_pressed("F9") then
            STATE.manual_override = not STATE.manual_override
            toast(if STATE.manual_override then "vcOS Manual Test: ON" else "vcOS Manual Test: OFF")
        end
    end

    if key_just_pressed("L") and (STATE.waink_latched or STATE.waink_hook_active) then
        set_city_blackout(not CFG.blackout_on)
        play_sfx("generic.mp3")
        toast(if CFG.blackout_on then "CITY BLACKOUT: GRID OFFLINE" else "CITY GRID RESTORED")
    end

    local phone_busy = false
    pcall(function()
        local gp = (vise :: any).gameui and (vise :: any).gameui.phone
        if type(gp) == "table" and type(gp.screen_state) == "function" then
            local st = gp.screen_state()
            if type(st) == "table" and st.native_overlay_busy == true then
                phone_busy = true
            end
        end
    end)

    if not phone_busy and pad_is_down("DPAD_UP") then
        STATE.dpad_hold += step
        -- Match GTA VI's native WAiNK hold duration (~0.35s) so vcOS activates right with WAiNK
        if STATE.dpad_hold >= 0.35 and not STATE.dpad_triggered then
            STATE.dpad_triggered = true
            STATE.waink_latched = true
            STATE.saw_phone_active_in_waink = false
            toast("vcOS WAiNK: ONLINE")
        end
    else
        -- Short tap (< 0.30s) opens/toggles the normal phone, NEVER WAiNK -> ensure vcOS is OFF
        if STATE.dpad_hold > 0.01 and STATE.dpad_hold < 0.30 and not STATE.dpad_triggered then
            STATE.waink_latched = false
            STATE.waink_hook_active = false
        end
        STATE.dpad_hold = 0.0
        STATE.dpad_triggered = false
    end

    -- Poll native phone state for diagnostics only (in WAiNK scanner mode,
    -- MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE drops to false after ~0.5s while WAiNK stays open!)
    local _ = is_waink_state(me)

    if STATE.waink_latched or STATE.waink_hook_active then
        if STATE.b_consumed_rc then
            STATE.b_consumed_rc = false
        elseif STATE.rc_veh == "" and STATE.clock >= STATE.rc_exit_block_until and (pad_just_pressed("B") or key_just_pressed("BACKSPACE")) then
            STATE.waink_latched = false
            STATE.waink_hook_active = false
            STATE.hack_menu_open = false
            toast("vcOS WAiNK: OFF")
        elseif has_native("PED::IS_PED_IN_ANY_VEHICLE") then
            local okv, in_v = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false)
            note_native_err("PED::IS_PED_IN_ANY_VEHICLE", okv, in_v)
            if okv and in_v == true then
                if STATE.rc_veh ~= "" then
                    stop_rc_drive(me)
                end
                STATE.waink_latched = false
                STATE.waink_hook_active = false
                STATE.hack_menu_open = false
                log("waink_latch: cleared (entered vehicle)")
            end
        end
    end

    STATE.active = STATE.manual_override or STATE.waink_latched or STATE.waink_hook_active
    if STATE.active ~= STATE.was_active then
        if STATE.active then
            play_sfx("waink_open.mp3")
        end
        log(string.format(
            "active: %s (man=%s latch=%s hook=%s)",
            tostring(STATE.active), tostring(STATE.manual_override),
            tostring(STATE.waink_latched), tostring(STATE.waink_hook_active)
        ))
    end

    if not STATE.active then
        if STATE.rc_veh ~= "" then
            stop_rc_drive(me)
        end
        if STATE.spinout ~= nil then
            claim_vehicle_control(STATE.spinout.veh, false)
            STATE.spinout = nil
        end
        STATE.target = nil
        STATE.peers = {}
        STATE.lt_locked = false
        STATE.crypto_drain = nil
        STATE.last_target_handle = ""
        if STATE.was_active or STATE.inactive_emit_accum >= 1.0 then
            STATE.was_active = false
            STATE.inactive_emit_accum = 0.0
            emit_hud_payload(false)
        end
        return
    end

    STATE.was_active = true
    STATE.lt_locked = pad_axis("LT") > 0.35 and STATE.rc_veh == ""

    if STATE.rc_wait_b_release then
        if pad_is_down("B") or key_is_down("BACKSPACE") then
            -- Keep extending suppression while B is still physically held down
            STATE.rc_exit_block_until = math.max(STATE.rc_exit_block_until, STATE.clock + 0.30)
        else
            STATE.rc_wait_b_release = false
        end
    end

    -- Suppress melee/kick (X), enter vehicle (Y), and attack while WAiNK/vcOS is active,
    -- plus swallow B/Cancel on BOTH player (0) and frontend (2) control groups during RC Drive
    -- and until B is released + 0.30s so disconnecting RC NEVER puts the phone away.
    if has_native("PAD::DISABLE_CONTROL_ACTION") then
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0xCEFD9220, true) -- enter vehicle (Y)
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0xB2F377E8, true) -- melee/kick (X)
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0x07CE1E61, true) -- attack
        if STATE.rc_veh ~= "" or STATE.rc_wait_b_release or STATE.clock < STATE.rc_exit_block_until then
            local b_hashes = {
                0x156F7119, -- INPUT_FRONTEND_CANCEL
                0x3B102E31, -- INPUT_CELLPHONE_CANCEL
                0x8E90C7BB, -- INPUT_PHONE_CANCEL / back
                0x4A903C11, -- INPUT_FRONTEND_PAUSE_ALTERNATE
            }
            for _, ch in ipairs(b_hashes) do
                pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ch, true)
                pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 2, ch, true)
            end
        end
    end

    tick_rc_drive(step, me)
    tick_player_drive_logger(step, me)
    tick_spinout(step)

    local ok_pos, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
    note_native_err("ENTITY::GET_ENTITY_COORDS", ok_pos, px)
    if ok_pos and finite(px) then
        tick_crypto_drain(px, py, pz, step)
        update_phone_anchor(me, px, py, pz)
        if STATE.target ~= nil then
            local t_cur = STATE.target
            local alive = entity_exists(t_cur.handle) and (t_cur.kind ~= "ped" or not entity_is_dead(t_cur.handle))
            if not alive then
                STATE.target = nil
                STATE.hack_menu_open = false
            else
                local okc, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", t_cur.handle, true)
                note_native_err("ENTITY::GET_ENTITY_COORDS", okc, ex)
                if okc and finite(ex) then
                    local z_off = if t_cur.kind == "atm" then 0.55 elseif t_cur.kind == "vehicle" then 0.25 else 0.08
                    local on_s, sx, sy = project(ex, ey, ez + z_off)
                    if on_s then
                        t_cur.x, t_cur.y, t_cur.z = ex, ey, ez
                        t_cur.sx, t_cur.sy = sx, sy
                        t_cur.dist = math.sqrt((ex - px) ^ 2 + (ey - py) ^ 2 + (ez - pz) ^ 2)
                    end
                end
            end
        end
        -- Re-project all peer diamonds at 60 Hz so vehicle/ped diamonds glide smoothly without jitter
        for _, p in ipairs(STATE.peers) do
            if entity_exists(p.handle) then
                local okp, pex, pey, pez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", p.handle, true)
                if okp and finite(pex) then
                    local on_p, psx, psy = project(pex, pey, pez + p.z_off)
                    if on_p then
                        p.sx, p.sy = psx, psy
                    end
                end
            end
        end
        STATE.scan_accum += step
        if STATE.enabled and STATE.scan_accum >= 0.09 and STATE.rc_veh == "" then
            STATE.scan_accum = 0.0
            find_target(me, px, py, pz)
        end
    end

    handle_actions(step, me)
    -- Re-check B right after tick_rc_drive so disconnecting RC never stows WAiNK on the same frame
    if STATE.b_consumed_rc then
        STATE.b_consumed_rc = false
    end
    emit_hud_payload(true)
end)

-- (Legacy vise.ui.on_hud duplicate blue box removed; vcos-overlay.asi renders the sole crisp HUD)

if type(vise.events) == "table" and type(vise.events.on) == "function" then
    pcall(vise.events.on, "vcos:waink", function(payload: any)
        local s = tostring(payload or "")
        if string.find(s, "1", 1, true) ~= nil then
            STATE.waink_hook_active = true
            STATE.saw_phone_active_in_waink = false
        else
            STATE.waink_hook_active = false
            STATE.waink_latched = false
            STATE.saw_phone_active_in_waink = false
            STATE.hack_menu_open = false
        end
    end)
end

if type(vise.on_unload) == "function" then
    pcall(vise.on_unload, function(reason: string)
        pcall(function()
            local tc = (vise :: any).timecycle
            if type(tc) == "table" and type(tc.clear) == "function" then tc.clear() end
            local vd = (vise :: any).vehicle and (vise :: any).vehicle.durability
            if type(vd) == "table" and type(vd.remove_crumple_rule) == "function" then
                vd.remove_crumple_rule("vcos_reinforce")
            end
        end)
        if reason ~= "shutdown" and vise and vise.native and vise.native.available and vise.native.available() then
            if STATE.rc_veh ~= "" then
                local ok_me, me = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
                stop_rc_drive(if ok_me and type(me) == "string" then me else "")
            end
            if STATE.spinout ~= nil then
                claim_vehicle_control(STATE.spinout.veh, false)
                STATE.spinout = nil
            end
        end
    end)
end

sync_config_from_storage()

-- Settings live exclusively in Pause -> VISE PLUGINS -> vcOS Profiler (vcos-overlay.asi).
-- Keep MenuBridge registered for legacy VISE script-menu compatibility only if present.
if ok_mb and type(MenuBridge) == "table" and type(MenuBridge.new) == "function" then
    local ok_n, br = pcall(MenuBridge.new)
    if ok_n and br ~= nil then
        STATE.mb_bridge = br
        local vp = br:add_menu("vcos_profiler", "vcOS Profiler", "Watch Dogs Profiler, RC Vehicle Link & Blackout")
        vp:add_toggle("vcos_on", "Enable vcOS Profiler", "Master toggle for vcOS Profiler & WAiNK scanning", CFG.master_enabled, function(v: boolean)
            CFG.master_enabled = v
            pcall(vise.storage.set, "vcos_enabled", if v then 1 else 0)
        end)
        vp:add_toggle("vcos_veh_prio", "Vehicle Target Priority", "Prefer vehicles over seated passengers when targeting", CFG.veh_priority, function(v: boolean)
            CFG.veh_priority = v
            pcall(vise.storage.set, "vcos_veh_priority", if v then 1 else 0)
        end)
        vp:add_toggle("vcos_lock_drv", "Lock NPC Driver in Seat", "Keep NPC drivers cowering in seat -1 during RC Drive", CFG.rc_lock_driver, function(v: boolean)
            CFG.rc_lock_driver = v
            pcall(vise.storage.set, "vcos_rc_lock_driver", if v then 1 else 0)
        end)
        vp:add_toggle("vcos_blackout", "City Blackout Protocol", "Toggle city-wide power grid blackout", CFG.blackout_on, function(v: boolean)
            set_city_blackout(v)
        end)
        vp:add_toggle("vcos_reinf", "Reinforce Driven Vehicle", "Strengthen vehicle durability while driving", CFG.veh_reinforce, function(v: boolean)
            CFG.veh_reinforce = v
            sync_veh_reinforce()
        end)
        br:sync(true)
    end
end

log("v4.2 loaded (Zero-lag RC drive, roof-safe surf detach, VISE PLUGINS settings)")
