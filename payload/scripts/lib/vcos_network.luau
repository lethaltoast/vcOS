--!nonstrict
-- Street network for vcOS. All natives run on the script thread.
-- The HUD consumes projected points and never calls game natives itself.
local Operations = require("vcos_operations")
local Board = require("vcos_switchboard")
local Network = {}
Network.__index = Network

local WALLET, LIMIT = 0x96F2DE61, 1000000
local CORE = 0xC27BFEA1
local CLAIM_SECONDS, CLAIM_RADIUS, TRACK_RADIUS = 2, 0.18, 6
local PICKUP_DELAY = 0.75
local SKILLS = {
    { name = "Buffer", detail = "+3s to beat a terminal trace" },
    { name = "Overflow", detail = "25% more cash per bundle", parent = 1 },
    { name = "Optics", detail = "CCTV zoom up to 4x" },
    { name = "Relay", detail = "Hop between nearby cameras", parent = 3 },
    { name = "Cover", detail = "Hold Shadow progress for a 1.5s gap" },
    { name = "Inside Man", detail = "Shadow takes 6s and pays 25% more", parent = 5 },
}
local MENU_ROWS = #SKILLS + 1
local KEYS = { "A", "X", "Y" }
local KBD = { "ENTER", "E", "Q" }

local function finite(v)
    return type(v) == "number" and v == v and math.abs(v) < 1e9
end

local function read(key, max)
    if vise.storage then
        local ok, n = pcall(vise.storage.get, key)
        if ok and finite(n) then
            return math.clamp(math.floor(n), 0, max)
        end
    end
    return 0
end

local function save(key, value)
    if vise.storage then
        pcall(vise.storage.set, key, value)
    end
end

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function position(x, y, z)
    if finite(x) and finite(y) and finite(z) then
        return { x = x, y = y, z = z }
    end
    return nil
end

local function site(p)
    -- Map handles can change after streaming out. Cooldowns belong to a place.
    return string.format("%d/%d/%d", math.round(p.x * 2), math.round(p.y * 2), math.round(p.z * 2))
end

function Network.new(api)
    local self = setmetatable({
        api = api,
        nodes = {},
        models = {},
        cursor = 0,
        clock = 0,
        drops = {},
        locked = {},
        seen = {},
        selection = 1,
        points = 0,
        xp = read("street_xp", 999999),
        skills = {},
        view = nil,
        panel = false,
        portraits = read("street_portrait", 1) == 1,
        nextProbe = 0,
        nextGrant = 0,
        nextPickup = 0,
        status = "",
        statusUntil = 0,
        overlayUntil = 0,
    }, Network)
    for _, suffix in ipairs({
        "01a",
        "01b",
        "02a",
        "03a",
        "04a",
        "04b",
        "06a",
        "07a",
        "07b",
        "07c",
        "08a",
        "09a",
        "10a",
    }) do
        local model = api.hash("prop_am_cctv_camera_" .. suffix)
        if model ~= "" then
            table.insert(self.models, model)
        end
    end
    self.ops = Operations.new(self, read("street_contracts", 999999))
    local mask = read("street_skills", 2 ^ #SKILLS - 1)
    self.points = math.min(#SKILLS, math.floor(self.xp / 100))
    for i, s in ipairs(SKILLS) do
        if bit32.btest(mask, 2 ^ (i - 1)) and self.points > 0 and (not s.parent or self.skills[s.parent]) then
            self.skills[i] = true
            self.points -= 1
        end
    end
    if api.subscribe then
        api.subscribe("vcos:renderer", function()
            self.overlayUntil = self.clock + 2
        end)
    end
    return self
end

function Network:call(name, sig, ...)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        self.api.error(name, false, a)
    end
    return ok, a, b, c
end

function Network:pos(h)
    local ok, x, y, z = self:call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok then
        return position(x, y, z)
    end
    return nil
end

function Network:matches(h, model)
    if type(h) ~= "string" or not self.api.exists(h) then
        return false
    end
    local ok, m = self:call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
    return ok and type(m) == "string" and string.upper(m :: string) == model
end

function Network:nearest(p, model, r, mission)
    local ok, h = self:call(
        "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE",
        "v3,f32,u64,u64,b->h",
        p.x,
        p.y,
        p.z,
        r,
        model,
        0,
        mission
    )
    -- Only an explicit invalid handle is evidence of a clear point. A failed
    -- query or a mismatched live object cannot authorize a physical spawn.
    if not ok or type(h) ~= "string" then
        return nil, false
    end
    if not vise.native.handle_valid(h) then
        return nil, true
    end
    if self:matches(h, model) then
        return h, false
    end
    return nil, false
end

function Network:clearPoint(p, model)
    for _, mission in ipairs({ true, false }) do
        local _, clear = self:nearest(p, model, 0.55, mission)
        if not clear then
            return false
        end
    end
    return true
end

function Network:notice(msg)
    self.status, self.statusUntil = msg, self.clock + 3
    self.api.log(msg)
end

function Network:earn(id, amount)
    if self.seen[id] and self.seen[id] > self.clock then
        return
    end
    self.seen[id] = self.clock + 120
    local before = math.min(#SKILLS, math.floor(self.xp / 100))
    self.xp = math.min(999999, self.xp + amount)
    local delta = math.min(#SKILLS, math.floor(self.xp / 100)) - before
    self.points += delta
    save("street_xp", self.xp)
    self:notice(
        if delta > 0
            then "Skill point earned   /   RB or K"
            else "+" .. amount .. " XP   /   " .. self.xp .. " XP"
    )
end

-- Both cash hacks and physical collections use the balance returned by VISE.
-- A zero delta reads the wallet. -1 indicates an unavailable inventory.
function Network:credit(amount)
    if not finite(amount) or amount < 1 then
        return 0, "Invalid credit"
    end
    local ok, balance = self:call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, 0)
    if not ok or not finite(balance) or balance < 0 then
        return 0, "Wallet unavailable"
    end
    local delta = math.min(math.floor(amount), LIMIT - balance)
    if delta <= 0 then
        return 0, "Wallet at limit"
    end
    local wrote, after = self:call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, delta)
    if not wrote or not finite(after) then
        return 0, "Unconfirmed credit", true
    end
    -- Only -1 is a documented rejection. A stale balance or unrelated
    -- change after a write cannot prove that it is safe to issue it again.
    if after == -1 then
        return 0, "Wallet rejected credit"
    end
    if after ~= balance + delta then
        return 0, "Wallet changed during credit", true
    end
    self.api.cash(delta)
    return delta
end

function Network:probe(player, radius)
    if self.clock < self.nextProbe or #self.models == 0 then
        return
    end
    self.nextProbe = self.clock + 0.12
    -- Amortize the catalog over seven sweeps. Only keep live props in reach.
    for h, node in pairs(self.nodes) do
        if distance(node, player) > radius or self.clock - node.checked > 4 or not self.api.exists(h) then
            self.nodes[h] = nil
        end
    end
    for _ = 1, 2 do
        self.cursor = self.cursor % #self.models + 1
        local model = self.models[self.cursor]
        local h = self:nearest(player, model, radius, false)
        if h then
            local p = self:pos(h)
            if p and distance(p, player) <= radius then
                p.handle, p.checked, p.model = h, self.clock, model
                self.nodes[h] = p
            end
        end
    end
end

function Network:describe(t)
    local cam = t.kind == "cctv"
    local seconds = math.ceil((self.locked[site(t)] or 0) - self.clock)
    local busy = #self.drops > 0
    t.name = if cam then "CCTV   /   " .. string.sub(t.handleId or "", 1, 6) else "FLEECA ATM"
    t.initials = if cam then "CC" else "$"
    t.fact = if cam
        then "Street camera"
        elseif seconds > 0 then "Terminal locked"
        elseif busy then "Collect the cash"
        else "Cash dispenser online"
    t.job_line = if cam then "Pan and zoom   /   Live profiler" else "Quick trace or double payout"
    t.age_line = string.format(
        "%.0fm   /   %s",
        t.dist,
        if cam then "Local feed" elseif seconds > 0 then seconds .. "s" else "Local access"
    )
    t.prompts = if cam
        then "[A] View CCTV"
        elseif seconds > 0 or busy then ""
        else "[A] Hack ATM   [X] Switchboard 2x"
    t.display_name, t.display_initials, t.display_fact = t.name, t.initials, t.fact
    t.display_job, t.display_age = t.job_line, t.age_line
    return t
end

function Network:startATM(t, me, advanced)
    if not t.model or not self:matches(t.handle, t.model) then
        self:notice("Terminal unavailable")
        return
    end
    local id = site(t)
    if (self.locked[id] or 0) > self.clock or #self.drops > 0 then
        self:notice("Terminal busy")
        return
    end
    if not self.api.has("VISE::_ADD_CASH") then
        self:notice("Wallet not supported")
        return
    end
    local seed = self.api.seed(id .. "/" .. math.floor(self.clock * 5))
    local board = if advanced then Board.new(seed) else nil
    local sequence = {}
    for i = 1, 3 do
        sequence[i] = seed % 3 + 1
        seed = math.floor(seed / 3)
    end
    local duration = (if advanced then 32 else 6) + (if self.skills[1] then 3 else 0)
    self.challenge = {
        at = table.clone(t),
        id = id,
        me = me,
        sequence = sequence,
        board = board,
        index = 1,
        deadline = self.clock + duration,
        duration = duration,
        reward = (750 + seed % 1051) * (if advanced then 2 else 1),
    }
    -- Warm the physics models during the challenge. The queued VISE
    -- creation requests keep their own streaming references afterwards.
    self.loadedModels = {}
    for _, model in ipairs(self.api.cashModels) do
        if model ~= "" and self:call("STREAMING::REQUEST_MODEL", "u64->", model) then
            table.insert(self.loadedModels, model)
        end
    end
    self:call("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", CORE)
    self.api.sfx("generic.mp3")
end

function Network:releaseModels()
    if not self.loadedModels then
        return
    end
    for _, model in ipairs(self.loadedModels) do
        self:call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
    end
    self.loadedModels = nil
end

function Network:stopFX()
    if self.fx then
        self:call("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32,b->", self.fx, false)
        self:call("GRAPHICS::REMOVE_PARTICLE_FX", "i32,b->", self.fx, false)
        self.fx = nil
    end
    if self.challenge or self.burst then
        self:call("STREAMING::REMOVE_NAMED_PTFX_ASSET", "u32->", CORE)
    end
    self.burst = nil
end

function Network:burstTick()
    local b = self.burst
    if not b then
        return
    end
    if self.clock >= b.untilTime then
        self:stopFX()
        return
    end
    if self.fx or b.tried then
        return
    end
    local ok, ready = self:call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", CORE)
    if ok and ready then
        b.tried = true
        self:call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", CORE)
        local started, h = self:call(
            "GRAPHICS::_START_PTFX_LOOPED_AT_COORD",
            "u32,v3,v3,f32,b,b,b,b,i32->i32",
            vise.joaat("ent_amb_electric_sparks_lrg"),
            b.x,
            b.y,
            b.z,
            0,
            0,
            0,
            0.8,
            false,
            false,
            false,
            false,
            0
        )
        if started and finite(h) and h > 0 then
            self.fx = h
        end
    end
end

-- VISE queues props without returning a handle. Never delete an ambient object.
-- Reject occupied spawn points, then claim only a new matching object at its origin.
function Network:release(d)
    if d.handle and self:matches(d.handle, d.model) then
        local p = self:pos(d.handle)
        if p and distance(p, d.origin) < TRACK_RADIUS then
            self:call("OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(d.handle))
        end
    end
    d.handle = nil
end

function Network:dispense(job, player)
    local t = job.at
    local dx, dy = player.x - t.x, player.y - t.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then
        dx, dy = 0, 1
    else
        dx, dy = dx / len, dy / len
    end
    self.locked[job.id] = self.clock + 120
    self.burst = { x = t.x + dx * 0.36, y = t.y + dy * 0.36, z = t.z + 0.72, untilTime = self.clock + 1.4 }
    self.api.sfx("atm.mp3")
    self:burstTick()
    local total = math.floor(job.reward * (if self.skills[2] then 1.25 else 1))
    -- Session-only receipt. Count independently confirmed inventory changes,
    -- never the requested reward or the player's absolute wallet balance.
    self.receipt = { total = total, paid = 0, matched = 0, uncertain = 0, expires = self.clock + 35 }
    for i = 1, 3 do
        local side = (i - 2) * 0.86
        local p = position(t.x + dx * 0.72 - dy * side, t.y + dy * 0.72 + dx * side, t.z + 0.63)
        local m = self.api.cashModels[i] or ""
        local d = {
            model = m,
            origin = p,
            at = p,
            me = job.me,
            id = job.id,
            born = self.clock,
            collectAt = self.clock + PICKUP_DELAY,
            xp = if job.board then 100 else 65,
            expires = self.receipt.expires,
            amount = math.floor(total / 3) + (if i == 2 then total % 3 else 0),
            vx = dx * 1.1 - dy * side,
            vy = dy * 1.1 + dx * side,
        }
        if
            m ~= ""
            and self.api.has("VISE::_CREATE_OBJECT")
            and self.api.has("OBJECT::DELETE_OBJECT")
            and self:clearPoint(p, m)
        then
            local ok, accepted = self:call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", m, p.x, p.y, p.z, true)
            d.pending = ok and accepted == 1
        end
        table.insert(self.drops, d)
    end
    self:releaseModels()
    self:notice("Move to the bundles to collect   /   35s")
end

function Network:updateDrop(d)
    -- Check the deadline before searching. A frame that straddles the
    -- deadline must not claim an unrelated prop which just appeared.
    if d.pending and self.clock - d.born > CLAIM_SECONDS then
        d.pending = false
    end
    if d.pending then
        local h = self:nearest(d.origin, d.model, CLAIM_RADIUS, true)
            or self:nearest(d.origin, d.model, CLAIM_RADIUS, false)
        if h then
            local p = self:pos(h)
            if p and distance(p, d.origin) < CLAIM_RADIUS then
                d.handle, d.pending = h, false
                -- Streaming can take longer than the pickup delay. A player
                -- standing at the ATM should still get to see the prop move.
                d.collectAt = self.clock + PICKUP_DELAY
                self.receipt.matched += 1
                self:call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, d.vx, d.vy, 1.4)
            end
        end
    end
    if d.handle then
        local p = self:matches(d.handle, d.model) and self:pos(d.handle)
        if p and distance(p, d.origin) < TRACK_RADIUS then
            d.at = p
        else
            -- Only the original marker is still trustworthy. Never pay at a
            -- recycled handle's last position or delete a replacement prop.
            d.handle, d.at = nil, d.origin
        end
    end
    d.visible, d.sx, d.sy = self.api.project(d.at.x, d.at.y, d.at.z + 0.25)
end

function Network:world(dt, me, player)
    self.clock += dt
    self.ops:tick(me, player)
    self:burstTick()
    if self.clock >= self.nextGrant then
        self.nextGrant = self.clock + 5
        for _, entries in ipairs({ self.seen, self.locked }) do
            for k, v in pairs(entries) do
                if v <= self.clock then
                    entries[k] = nil
                end
            end
        end
    end
    for i = #self.drops, 1, -1 do
        local d = self.drops[i]
        local remove = self.clock >= d.expires or me ~= d.me
        if not remove then
            self:updateDrop(d)
            if
                not d.pending
                and self.clock >= self.nextPickup
                and self.clock >= d.collectAt
                and distance(d.at, player) < 1.85
            then
                local paid, why, uncertain = self:credit(d.amount)
                if paid > 0 then
                    self.receipt.paid += paid
                    self:earn("atm" .. d.id, d.xp)
                    self:notice("+$" .. paid .. " collected   /   " .. (#self.drops - 1) .. " remaining")
                    self.nextPickup = self.clock + 0.22
                    remove = true
                else
                    self:notice(why)
                    -- Never issue another write for an ambiguous native reply.
                    remove = uncertain == true
                    if remove then
                        self.receipt.uncertain += 1
                    end
                    self.nextPickup = self.clock + 1
                end
            end
        end
        if remove then
            self:release(d)
            table.remove(self.drops, i)
        end
    end
    -- A request on the pickup tick must see the new count and confirmed sum.
    self.ops:replyToPhone()
end

function Network:closeCamera()
    local v = self.view
    if not v then
        return
    end
    self.view = nil
    if self.api.feedChanged then
        self.api.feedChanged()
    end
    local ok, rendering = self:call("CAMERA::IS_CAM_RENDERING", "i32->b", v.cam)
    -- A cutscene or another mod may take over before our first rendered frame.
    -- Only cancel a pending transition if gameplay still owns the screen.
    local restore = ok and rendering == true
    if v.requested and not v.live and not restore then
        local known, gameplay = self:call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b")
        restore = known and gameplay == true
    end
    if v.requested and restore then
        self:call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    end
    self:call("CAMERA::SET_CAM_ACTIVE", "i32,b->", v.cam, false)
    self:call("CAMERA::DESTROY_CAM", "i32,b->", v.cam, false)
end

local function cameraPose(node, player)
    local dx, dy = player.x - node.x, player.y - node.y
    local len = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    local pitch = math.clamp(math.atan2(player.z - node.z, len), -1.1, 0.25)
    return node.x + dx / len * 0.38, node.y + dy / len * 0.38, node.z - 0.18, pitch, math.atan2(-dx, dy)
end

function Network:cameraPosition(node)
    if node and self:matches(node.handle, node.model) then
        local p = self:pos(node.handle)
        if p and distance(node, p) <= 0.5 then
            return p
        end
    end
    return nil
end

function Network:connect(h, player, me)
    if self.view then
        return
    end
    local node = self.nodes[h]
    local p = self:cameraPosition(node)
    if not p then
        self:notice("Camera offline")
        return
    end
    local known, gameplay = self:call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b")
    if not known or gameplay ~= true then
        self:notice("Another camera is active")
        return
    end
    for _, name in ipairs({
        "CREATE_CAMERA_WITH_PARAMS",
        "SET_CAM_ACTIVE",
        "RENDER_SCRIPT_CAMS",
        "DESTROY_CAM",
        "SET_CAM_ROT",
        "SET_CAM_FOV",
        "IS_CAM_RENDERING",
    }) do
        if not self.api.has("CAMERA::" .. name) then
            self:notice("Camera unavailable")
            return
        end
    end
    local x, y, z, pitch, yaw = cameraPose(p, player)
    local ok, cam = self:call(
        "CAMERA::CREATE_CAMERA_WITH_PARAMS",
        "u32,v3,v3,f32,b,i32->i32",
        vise.joaat("DEFAULT_SCRIPTED_CAMERA"),
        x,
        y,
        z,
        pitch,
        0,
        yaw,
        58,
        true,
        2
    )
    if not ok or not finite(cam) or cam <= 0 then
        self:notice("Feed unavailable")
        return
    end
    self.view = { cam = cam, node = node, me = me, yaw = yaw, pitch = pitch, zoom = 1, start = self.clock }
    if self.api.feedChanged then
        self.api.feedChanged()
    end
    if self:call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true) then
        self.view.requested =
            self:call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    end
    if not self.view.requested then
        self:closeCamera()
        self:notice("Feed unavailable")
    end
end

-- Relay moves the one camera that we already own. Keep its zoom and the
-- original session deadline, even when the source leaves the discovery cache.
function Network:relay(player, radius)
    local v = self.view
    if not v or not v.live then
        return
    end
    if not self.api.has("CAMERA::SET_CAM_COORD") then
        self:notice("Relay unavailable")
        return
    end
    local targets = { v.node.handle }
    for h, node in pairs(self.nodes) do
        if h ~= v.node.handle and distance(node, player) <= radius then
            table.insert(targets, h)
        end
    end
    table.sort(targets)
    local index = table.find(targets, v.node.handle)
    for offset = 1, #targets - 1 do
        local h = targets[(index - 1 + offset) % #targets + 1]
        local node = self.nodes[h]
        local p = self:cameraPosition(node)
        if not p or distance(player, p) > radius then
            continue
        end
        local ok, owned = self:call("CAMERA::IS_CAM_RENDERING", "i32->b", v.cam)
        if not ok or not owned then
            self:closeCamera()
            self:notice("Camera disconnected")
            return
        end
        local x, y, z, pitch, yaw = cameraPose(p, player)
        if not self:call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", v.cam, pitch, 0, yaw, 2, true) then
            self:notice("Relay unavailable")
            return
        end
        if not self:call("CAMERA::SET_CAM_COORD", "i32,v3,b->", v.cam, x, y, z, false) then
            self:call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", v.cam, v.pitch, 0, v.yaw, 2, true)
            self:notice("Relay unavailable")
            return
        end
        v.node, v.pitch, v.yaw = node, pitch, yaw
        self.ops.focus = nil
        if self.api.feedChanged then
            self.api.feedChanged()
        end
        self:earn("cam" .. site(node), 35)
        return
    end
    self:notice("No other camera in range")
end

function Network:cameraTick(dt, player, me, radius, target)
    local v = self.view
    local ok, rendering = self:call("CAMERA::IS_CAM_RENDERING", "i32->b", v.cam)
    if
        me ~= v.me
        or not self:matches(v.node.handle, v.node.model)
        or distance(player, v.node) > radius
        or self.clock - v.start > 60
        or not ok
        or (not rendering and (v.live or self.clock - v.start > 0.6))
    then
        self:closeCamera()
        self:notice("Camera disconnected")
        return
    end
    if not rendering then
        return
    end
    if not v.live then
        v.live = true
        self:earn("cam" .. site(v.node), 35)
    end
    local a = self.api
    if a.pressed("RB", "K") then
        self.ops:tag(target, player, me, radius)
        return
    end
    if a.pressed("Y", "Q") and self.skills[4] then
        self:relay(player, radius)
        return
    end
    if a.pressed("X", "E") then
        v.zoom = if v.zoom == 1 then 2 elseif v.zoom == 2 and self.skills[3] then 4 else 1
        self:call("CAMERA::SET_CAM_FOV", "i32,f32->", v.cam, 58 / v.zoom)
    end
    local function axis(name, neg, pos)
        local n = a.axis(name)
        return (if math.abs(n) > 0.14 then n else 0)
            + (if a.down(pos) then 1 else 0)
            - (if a.down(neg) then 1 else 0)
    end
    v.yaw -= axis("RX", "LEFT", "RIGHT") * dt * 1.65 / v.zoom
    v.pitch = math.clamp(v.pitch + axis("RY", "DOWN", "UP") * dt * 1.25 / v.zoom, -1.45, 0.55)
    if not self:call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", v.cam, v.pitch, 0, v.yaw, 2, true) then
        self:closeCamera()
    end
end

function Network:cancel()
    self.ops.focus = nil
    if self.challenge then
        self:stopFX()
        self:releaseModels()
        self.challenge = nil
    end
    self:closeCamera()
    self.panel = false
end

function Network:reset()
    self:cancel()
    self.ops:cleanup()
    self:stopFX()
    for _, d in ipairs(self.drops) do
        self:release(d)
    end
    table.clear(self.drops)
    table.clear(self.nodes)
    self.receipt = nil
    self.statusUntil = 0
end

function Network:busy()
    return self.challenge ~= nil or self.view ~= nil or self.panel
end

function Network:buy()
    local n = self.selection
    if n > #SKILLS then
        self.portraits = not self.portraits
        save("street_portrait", if self.portraits then 1 else 0)
        return
    end
    local skill = SKILLS[n]
    if self.skills[n] then
        return
    end
    if skill.parent and not self.skills[skill.parent] then
        self:notice("Requires " .. SKILLS[skill.parent].name)
    elseif self.points < 1 then
        self:notice("Earn 100 XP per point")
    else
        self.points -= 1
        self.skills[n] = true
        local mask = 0
        for i = 1, #SKILLS do
            if self.skills[i] then
                mask += 2 ^ (i - 1)
            end
        end
        save("street_skills", mask)
        self:notice(skill.name .. " unlocked")
    end
end

function Network:input(dt, me, player, t, radius)
    local a = self.api
    if self.ops.job and a.pressed("LS", "T") then
        self.ops:finish("Shadow cancelled")
        return true
    end
    if self.challenge then
        local q = self.challenge
        local at = self:matches(q.at.handle, q.at.model) and self:pos(q.at.handle)
        if
            not at
            or q.me ~= me
            or distance(at, q.at) > 0.5
            or distance(player, at) > radius
            or not t
            or t.kind ~= "atm"
            or t.handle ~= q.at.handle
            or not a.project(at.x, at.y, at.z + 0.55)
        then
            self:cancel()
            self:notice("Signal lost")
            return true
        end
        if q.board then
            if self.clock >= q.deadline then
                self.locked[q.id] = self.clock + 45
                self:cancel()
                self:notice("Trace complete   /   Locked for 45s")
            elseif q.board:input(a.pressed) then
                self.challenge = nil
                self:dispense(q, player)
            end
            return true
        end
        local key
        for i = 1, 3 do
            if a.pressed(KEYS[i], KBD[i]) then
                key = i
                break
            end
        end
        if self.clock >= q.deadline or (key and key ~= q.sequence[q.index]) then
            self.locked[q.id] = self.clock + 20
            self:cancel()
            self:notice("Trace complete   /   Locked for 20s")
        elseif key then
            q.index += 1
            if q.index > #q.sequence then
                self.challenge = nil
                self:dispense(q, player)
            end
        end
        return true
    elseif self.view then
        self:cameraTick(dt, player, me, radius, t)
        return true
    elseif a.pressed("RB", "K") then
        self.panel = not self.panel
        return true
    elseif self.panel then
        if a.pressed("DPAD_UP", "UP") then
            self.selection = (self.selection - 2) % MENU_ROWS + 1
        end
        if a.pressed("DPAD_DOWN", "DOWN") then
            self.selection = self.selection % MENU_ROWS + 1
        end
        if a.pressed("A", "ENTER") then
            self:buy()
        end
        return true
    elseif t and t.kind == "vehicle" and a.pressed("DPAD_RIGHT", "R") then
        self.ops:decoy(t, player, radius)
        return true
    elseif t and (t.kind == "atm" or t.kind == "cctv") then
        local advanced = t.kind == "atm" and a.pressed("X", "E")
        if
            t.dist <= radius
            and (advanced or a.pressed("A", "ENTER"))
            and a.exists(t.handle)
            and a.project(t.x, t.y, t.z + (if t.kind == "atm" then 0.55 else 0))
        then
            if t.kind == "atm" then
                self:startATM(t, me, advanced)
            else
                self:connect(t.handle, player, me)
            end
        end
        return true
    end
    return false
end

-- A live game-window thumbnail is opt-in. No image data travels over the bus.
function Network:head(t)
    if t.kind ~= "ped" then
        return false, 0, 0, 0, ""
    end
    local got, speed = self:call("ENTITY::GET_ENTITY_SPEED", "h->f32", t.handle)
    local motion = if got and finite(speed) then string.format("%.1f m/s", speed) else "Signal"
    local label = motion .. (if self.api.crypto(t.handle) then "   /   Crypto" else "   /   Wallet")
    if not self.portraits then
        return false, 0, 0, 0, label
    end
    local ok, x, y, z = self:call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", t.handle, 31086, 0, 0, 0)
    local p = ok and position(x, y, z)
    if not p or distance(p, t) > 1.6 then
        x, y, z = t.x, t.y, t.z + 0.6
    end
    local on, sx, sy = self.api.project(x, y, z)
    local span = 0
    if on then
        local lo, _, bottom = self.api.project(x, y, z - 0.58)
        if lo then
            span = math.abs(bottom - sy)
        end
    end
    return on, sx, sy, span, label
end

-- A close group of three bundles often projects onto the same few
-- pixels. Keep the labels apart without changing the collection points.
function Network.layoutDrops(drops, w, h)
    local labels = {}
    if w < 72 or h < 88 then
        return labels
    end
    -- Leave the bottom strip for collection notices and the controls.
    local bottom = math.max(60, h - 111)
    local function free(x, y)
        if y < 4 or y > bottom then
            return false
        end
        for _, item in ipairs(labels) do
            if math.abs(item.x - x) < 67 and math.abs(item.y - y) < 26 then
                return false
            end
        end
        return true
    end
    for _, d in ipairs(drops) do
        if d.visible and finite(d.sx) and finite(d.sy) then
            local ax, ay = math.clamp(w * d.sx, 1, w - 1), math.clamp(h * d.sy, 1, h - 1)
            local x, y = math.clamp(ax - 32, 4, w - 68), math.clamp(ay - 12, 4, bottom)
            -- The model caps a batch at three. Try up first, then down.
            for step = 0, 4 do
                local offset = math.ceil(step / 2) * 27 * (if step % 2 == 0 then 1 else -1)
                if free(x, y + offset) then
                    table.insert(labels, { x = x, y = y + offset, ax = ax, ay = ay, amount = d.amount })
                    break
                end
            end
        end
    end
    return labels
end

function Network:draw(w, h, active, targetKind)
    self.ops:draw(w, h, active)
    local ui = vise.ui
    local function text(x, y, v, bright)
        if bright then
            ui.draw_text(x, y, v, 0.25, 0.93, 0.91, 1)
        else
            ui.draw_text(x, y, v, 0.93, 0.96, 1, 1)
        end
    end
    local function box(x, y, width, height)
        ui.draw_rect(x, y, width, height, 0.03, 0.065, 0.085, 0.94, 4)
        ui.draw_rect(x, y, 3, height, 0.20, 0.85, 0.81, 1, 0)
    end
    if #self.drops > 0 and not self.panel and not self.view then
        local labels = Network.layoutDrops(self.drops, w, h)
        for _, item in ipairs(labels) do
            if math.abs(item.y + 12 - item.ay) > 14 then
                ui.draw_line(item.ax, item.ay, item.x + 32, item.y + 12, 0.27, 0.92, 0.84, 0.9, 1.5)
            end
        end
        for _, item in ipairs(labels) do
            box(item.x, item.y, 64, 23)
            text(item.x + 8, item.y + 3, "$" .. item.amount, true)
        end
    end
    if self.clock < self.statusUntil then
        box(w / 2 - 183, h - 68, 366, 28)
        text(w / 2 - 171, h - 62, self.status, true)
    end
    if not active then
        return
    end
    if self.challenge then
        local q = self.challenge
        local left = math.max(0, q.deadline - self.clock)
        if q.board then
            q.board:draw(w, h, left, q.duration)
            return
        end
        local x, y = w / 2 - 190, h - 201
        box(x, y, 380, 112)
        text(x + 16, y + 10, string.format("ATM   /   ROUTE SIGNALS          TRACE %.1fs", left), true)
        for i = 1, 3 do
            local px = x + 16 + (i - 1) * 118
            local k = q.sequence[i]
            local current = i == q.index
            ui.draw_rect(px, y + 38, 110, 32, 0.07, if current then 0.42 else 0.16, 0.24, 1, 2)
            text(px + 9, y + 45, if i < q.index then "LINKED" else KEYS[k] .. " / " .. KBD[k], current)
        end
        text(x + 16, y + 79, "Match left to right   /   B or Backspace aborts")
        ui.draw_rect(x + 3, y + 108, 377 * left / q.duration, 4, 0.98, 0.57, 0.21, 1, 0)
    elseif self.view then
        local v = self.view
        local msg = string.format("CCTV   /   %dx     RS or arrows   /   X or E zoom   /   B exit", v.zoom)
        box(w / 2 - 231, h - 138, 462, 52)
        text(w / 2 - 219, h - 132, msg, true)
        if not self.ops.focus and targetKind == "ped" then
            box(18, h - 59, 220, 28)
            text(29, h - 53, "Hold LT / Tab   Focus", true)
        end
        local tag = if self.ops.job then "Shadow active" else "RB / K   Tag pedestrian"
        text(w / 2 - 219, h - 111, tag .. (if self.skills[4] then "       Y / Q   Next camera" else ""))
    elseif self.panel then
        local height = 123 + MENU_ROWS * 33
        local x, y = w / 2 - 184, h / 2 - height / 2
        box(x, y, 368, height)
        text(
            x + 16,
            y + 15,
            string.format(
                "SKILLS    /    %d XP    /    %d %s",
                self.xp,
                self.points,
                if self.points == 1 then "POINT" else "POINTS"
            ),
            true
        )
        for i = 1, MENU_ROWS do
            local top = y + 44 + (i - 1) * 33
            local selected = self.selection == i
            if selected then
                ui.draw_rect(x + 10, top, 348, 30, 0.06, 0.28, 0.34, 1, 2)
            end
            local s = SKILLS[i]
            text(
                x + 17,
                top + 7,
                if not s then "Live portrait" elseif s.parent then "   + " .. s.name else s.name,
                selected
            )
            local label = if not s
                then (if self.portraits then "ON" else "OFF")
                elseif self.skills[i] then "OWNED"
                elseif s.parent and not self.skills[s.parent] then "LOCKED"
                else "1 PT"
            text(x + 284, top + 7, label, selected)
        end
        local s = SKILLS[self.selection]
        text(x + 16, y + height - 69, if s then s.detail else "Game window only   /   No images saved", true)
        text(x + 16, y + height - 33, "Up / Down   A or Enter   B or Backspace")
    else
        if targetKind == "ped" and not self.ops.focus then
            box(18, h - 91, 220, 28)
            text(29, h - 85, "Hold LT / Tab   Focus", true)
        elseif targetKind == "vehicle" then
            box(18, h - 91, 222, 28)
            local left = math.ceil(self.ops.alarmUntil - self.clock)
            text(
                29,
                h - 85,
                if left > 0 then "Decoy in " .. left .. "s" else "D-pad Right / R   Decoy",
                left <= 0
            )
        end
        box(18, h - 59, 220, 28)
        text(29, h - 53, "RB / K   Skills   " .. self.xp .. " XP", true)
    end
end

return Network
