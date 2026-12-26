--!nonstrict
-- Contracts and distractions use the existing scanner for selection. All
-- entity checks, payments, and changes to the world happen on script ticks.
local Nav = require("world_nav")
local Operations = {}
Operations.__index = Operations

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function validModel(m)
    return type(m) == "string"
        and #m == 18
        and string.match(m, "^0[Xx]%x+$")
        and string.upper(m) ~= "0X0000000000000000"
end

function Operations.new(network, completed)
    local self = setmetatable({
        n = network,
        blips = Nav.BlipTracker.new(),
        wins = completed,
        alarmUntil = 0,
        contractUntil = 0,
        nextReply = 0,
        nextPoll = 0,
    }, Operations)
    -- A phone can ask for a progress snapshot. It can never direct a payout,
    -- select a character, or acquire control of the camera through this event.
    if network.api.subscribe then
        network.api.subscribe("vcos:query", function(data)
            if
                type(data) == "table"
                and data.version == 1
                and type(data.request) == "number"
                and data.request >= 1
                and data.request <= 1000000
                and data.request % 1 == 0
            then
                self.reply = data.request
            end
        end)
    end
    return self
end

function Operations:replyToPhone()
    local n = self.n
    if self.reply and self.nextReply <= n.clock then
        local request = self.reply
        self.reply = nil
        self.nextReply = n.clock + 0.2
        local job = self.job
        local state = if job then (if job.escape then 2 else 1) else 0
        local remaining = if job then math.max(0, math.ceil(job.deadline - n.clock)) else 0
        local status = {
            version = 1,
            request = request,
            xp = n.xp,
            points = n.points,
            contracts = self.wins,
            phase = state,
            seconds = remaining,
            bundles = #n.drops,
            portrait = if n.portraits then 1 else 0,
        }
        local r = n.receipt
        if r then
            status.atmTotal, status.atmPaid = r.total, r.paid
            status.atmMatched, status.atmUncertain = r.matched, r.uncertain
            status.atmSeconds = if #n.drops > 0 then math.max(0, math.ceil(r.expires - n.clock)) else 0
        end
        pcall(vise.events.emit, "vcos:status", status)
    end
end

local function onFoot(n, ped)
    local ok, inVehicle = n:call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    return ok and inVehicle == false
end

function Operations:validSubject(h, model)
    if not validModel(model) or not self.n:matches(h, model) then
        return false
    end
    local living, dead = self.n:call("ENTITY::IS_ENTITY_DEAD", "h->b", h)
    local ok, human = self.n:call("PED::IS_PED_HUMAN", "h->b", h)
    return living and dead == false and ok and human == true
end

-- Focus never issues an action or stores an image. It stays bound to the
-- visible subject and only polls the more expensive details four times/sec.
local function sample(n, name, sig, ...): any
    if n.api.has(name) then
        local ok, value = n:call(name, sig, ...)
        if ok then
            return value
        end
    end
    return nil
end

function Operations:focusTick(held, t, me, radius)
    local n = self.n
    if
        not held
        or not t
        or t.kind ~= "ped"
        or t.handle == me
        or n.panel
        or n.challenge
        or (n.view and not n.view.live)
        or type(t.dist) ~= "number"
        or not (t.dist <= radius)
    then
        self.focus = nil
        return
    end
    local f = self.focus
    if not f or f.handle ~= t.handle or f.model ~= t.model or f.feed ~= n.view then
        f = { handle = t.handle, model = t.model, feed = n.view, started = n.clock, poll = 0 }
        self.focus = f
    end
    if n.clock < f.poll then
        return
    end
    local h = t.handle
    if not self:validSubject(h, t.model) or not n.api.project(t.x, t.y, t.z + 0.35) then
        self.focus = nil
        return
    end
    if n.clock < f.started + 0.8 then
        f.poll = math.min(n.clock + 0.25, f.started + 0.8)
        return
    end
    f.poll = n.clock + 0.25
    local health = sample(n, "ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
    local speed = sample(n, "ENTITY::GET_ENTITY_SPEED", "h->f32", h)
    local riding = sample(n, "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", h, false, false, false)
    local mobile = sample(n, "MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE", "h->b", h)
    local firing = sample(n, "PED::IS_PED_SHOOTING", "h->b", h)
    local fallen = sample(n, "PED::IS_PED_RAGDOLL", "h->b", h)
    f.health = if type(health) == "number"
            and health > 0
            and health <= 99999
        then tostring(math.floor(health)) .. " HP"
        else "HP unknown"
    f.speed = if type(speed) == "number"
            and speed >= 0
            and speed < 1000
        then string.format("%.1f m/s", speed)
        else "Speed unknown"
    f.activity = if firing == true
        then "Firing"
        elseif fallen == true then "Down"
        elseif riding == true then "In vehicle"
        elseif riding == false then "On foot"
        else "Unknown"
    f.device = if mobile == true
        then "Phone active"
        elseif mobile == false then "Phone idle"
        else "Phone unknown"
    f.reward = if n.api.crypto(h) then "Crypto   /   $" .. n.api.skim(h) else "Cash   /   $" .. n.api.skim(h)
end

function Operations:drawFocus(h)
    local f = self.focus
    if not f then
        return
    end
    local ui = vise.ui
    local x, y = 18, h - 188
    ui.draw_rect(x, y, 265, 111, 0.03, 0.065, 0.085, 0.96, 5)
    ui.draw_text(
        x + 12,
        y + 9,
        if f.feed then "FOCUS   /   CCTV" else "FOCUS   /   STREET",
        0.37,
        0.94,
        0.87,
        1
    )
    local p = math.clamp((self.n.clock - f.started) / 0.8, 0, 1)
    ui.draw_rect(x + 12, y + 32, 241, 3, 0.14, 0.25, 0.28, 1, 1)
    ui.draw_rect(x + 12, y + 32, 241 * p, 3, 1, 0.71, 0.29, 1, 1)
    if f.health then
        ui.draw_text(x + 12, y + 42, f.health .. "   /   " .. f.speed, 0.94, 0.98, 1, 1)
        ui.draw_text(x + 12, y + 63, f.activity .. "   /   " .. f.device, 0.94, 0.98, 1, 1)
        ui.draw_text(x + 12, y + 84, f.reward .. " est.", 1, 0.76, 0.36, 1)
    else
        ui.draw_text(x + 12, y + 47, "Analysing live signal", 0.94, 0.98, 1, 1)
        ui.draw_text(x + 12, y + 74, "Keep holding LT / Tab", 0.74, 0.79, 0.86, 1)
    end
end

function Operations:tag(t, player, me, radius)
    local n = self.n
    if self.job then
        n:notice("Finish the current shadow first")
        return
    end
    if self.contractUntil > n.clock then
        n:notice("Shadow available in " .. math.ceil(self.contractUntil - n.clock) .. "s")
        return
    end
    if
        not n.view
        or not n.view.live
        or not t
        or t.kind ~= "ped"
        or t.handle == me
        or not self:validSubject(t.handle, t.model)
    then
        n:notice("Centre a pedestrian in the live feed")
        return
    end
    local at = n:pos(t.handle)
    if not at or distance(player, at) > radius or not n.api.project(at.x, at.y, at.z + 0.45) then
        n:notice("Subject out of view")
        return
    end
    local id = "shadow" .. t.handle
    if (n.seen[id] or 0) > n.clock then
        n:notice("Find a different subject")
        return
    end
    if not n.api.has("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY") or not n.api.has("VISE::_ADD_CASH") then
        n:notice("Shadow unavailable on this runner")
        return
    end
    if not onFoot(n, me) or not onFoot(n, t.handle) then
        n:notice("Choose a pedestrian on foot")
        return
    end
    local marker = self.blips:add_entity_blip(t.handle, { color = Nav.COLORS.YELLOW, scale = 0.85 })
    self.job = {
        owner = me,
        lastPlayer = player,
        last = n.clock,
        target = t.handle,
        model = t.model,
        id = id,
        at = at,
        marker = marker,
        deadline = n.clock + 60,
        grace = n.clock + 3,
        elapsed = 0,
        tooClose = 0,
        lost = 0,
        duration = if n.skills[6] then 6 else 8,
        tolerance = if n.skills[5] then 1.5 else 0.35,
        bonus = if n.skills[6] then 1.25 else 1,
        clean = true,
        escape = false,
        dist = distance(player, at),
        hint = "Keep 4-16 m and a clear view",
        visible = false,
    }
    n:closeCamera()
    n:notice("SHADOW   /   Track on foot, then get clear")
end

function Operations:finish(msg)
    local j = self.job
    if not j then
        return
    end
    self.job = nil
    if j.marker and self.blips:count() > 0 then
        self.blips:remove_blip(j.marker)
    end
    if msg then
        self.n:notice(msg)
    end
end

function Operations:settle()
    local n, j = self.n, self.job
    self:finish()
    self.contractUntil = n.clock + 25
    -- Resolve only once. A late or ambiguous inventory response must not
    -- cause another write, even if the next tick sees the same position.
    local reward = math.floor((if j.clean then 650 else 525) * j.bonus)
    local paid, why = n:credit(reward)
    if paid <= 0 then
        n:notice(why)
        return
    end
    self.wins = math.min(999999, self.wins + 1)
    if vise.storage then
        pcall(vise.storage.set, "street_contracts", self.wins)
    end
    n:earn(j.id, 85)
    n:notice("SHADOW   /   +$" .. paid .. "   /   +85 XP")
end

function Operations:track(me, player)
    local n, j = self.n, self.job
    if not j or n.clock < self.nextPoll then
        return
    end
    self.nextPoll = n.clock + 0.08
    if me ~= j.owner or n.clock >= j.deadline then
        self:finish("Shadow expired")
        return
    end
    if not self:validSubject(j.target, j.model) or not onFoot(n, j.target) then
        self:finish("Shadow lost")
        return
    end
    if not onFoot(n, me) then
        self:finish("Shadow failed   /   Stay on foot")
        return
    end
    local at = n:pos(j.target)
    if not at or distance(at, j.at) > 12 then
        self:finish("Shadow lost")
        return
    end
    local dt = math.clamp(n.clock - j.last, 0, 0.2)
    j.last = n.clock
    j.at = at
    j.dist = distance(player, at)
    j.visible, j.sx, j.sy = n.api.project(at.x, at.y, at.z + 1.05)
    if j.dist > 65 or (j.lastPlayer and distance(player, j.lastPlayer) > 12) then
        self:finish("Shadow signal lost")
        return
    end
    j.lastPlayer = player
    if j.escape then
        if j.dist >= 25 then
            self:settle()
            return
        end
        return
    end
    if n.clock >= j.grace and j.dist < 3 then
        j.tooClose += dt
        if j.tooClose >= 2 then
            self:finish("Spotted   /   Shadow failed")
            return
        end
    else
        j.tooClose = 0
    end
    local inRange = j.dist >= 4 and j.dist <= 16
    local visible = false
    if inRange and not n.view then
        local ok, los =
            n:call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", me, j.target, false, false)
        visible = ok and los == true
    end
    if visible then
        j.elapsed += dt
        j.lost = 0
        j.hint = "Keep visual contact"
        if j.elapsed >= j.duration then
            j.escape = true
            j.hint = "Break contact   /   Reach 25 m"
            n:notice("Profile copied   /   Walk away")
        end
    else
        j.lost += dt
        if j.lost > j.tolerance and j.elapsed > 0 then
            j.clean, j.elapsed = false, 0
        end
        j.hint = if j.dist < 4
            then "Back up   /   Too close"
            elseif j.dist > 16 then "Close to 16 m"
            else "Regain line of sight"
    end
end

function Operations:decoy(t, player, radius)
    local n = self.n
    if self.alarm or n.clock < self.alarmUntil then
        n:notice("Decoy cooling down")
        return
    end
    if not t or t.kind ~= "vehicle" or not validModel(t.model) or not n:matches(t.handle, t.model) then
        n:notice("Vehicle unavailable")
        return
    end
    local at = n:pos(t.handle)
    if not at or distance(player, at) > radius or not n.api.project(at.x, at.y, at.z + 0.25) then
        n:notice("Vehicle out of view")
        return
    end
    if not n.api.has("VEHICLE::_STOP_VEHICLE_ALARM") or not n.api.has("VEHICLE::START_VEHICLE_ALARM") then
        n:notice("Alarm unavailable on this runner")
        return
    end
    local ok, running = n:call("VEHICLE::IS_VEHICLE_ALARM_ACTIVATED", "h->b", t.handle)
    if not ok or running ~= false then
        n:notice("Alarm already active or unavailable")
        return
    end
    if not n:call("VEHICLE::START_VEHICLE_ALARM", "h->", t.handle) then
        n:notice("Alarm unavailable")
        return
    end
    self.alarm = { handle = t.handle, model = t.model, expires = n.clock + 6 }
    self.alarmUntil = n.clock + 18
    n:notice("Decoy requested   /   6s")
end

function Operations:stopAlarm()
    local a = self.alarm
    self.alarm = nil
    if a and self.n:matches(a.handle, a.model) then
        self.n:call("VEHICLE::_STOP_VEHICLE_ALARM", "h,b->", a.handle, false)
    end
end

function Operations:tick(me, player)
    self.blips:tick()
    if self.alarm and self.n.clock >= self.alarm.expires then
        self:stopAlarm()
    end
    self:track(me, player)
end

function Operations:cleanup()
    self.reply = nil
    self.focus = nil
    self:finish()
    self:stopAlarm()
    self.blips:cleanup()
    self.blips:tick()
end

function Operations:draw(w, h, active)
    if active then
        self:drawFocus(h)
    end
    local ui = vise.ui
    local j = self.job
    if j then
        local x = math.max(8, w - 360)
        local y = 26
        local p = if j.escape then math.min(1, j.dist / 25) else math.min(1, j.elapsed / j.duration)
        ui.draw_rect(x, y, 336, 82, 0.03, 0.065, 0.085, 0.95, 5)
        ui.draw_text(
            x + 13,
            y + 8,
            string.format(
                "SHADOW   /   %ds     %.0f m     %s",
                math.max(0, math.ceil(j.deadline - self.n.clock)),
                j.dist,
                if j.escape then "EXIT" else "TAIL"
            ),
            0.3,
            0.94,
            0.87,
            1
        )
        ui.draw_text(x + 13, y + 28, j.hint, 1, 0.98, 0.91, 1)
        ui.draw_text(
            x + 13,
            y + 48,
            if active then "LS / T   Cancel" else "Open scanner to cancel",
            0.72,
            0.81,
            0.87,
            1
        )
        ui.draw_rect(x + 12, y + 70, 312, 4, 0.14, 0.25, 0.28, 1, 1)
        ui.draw_rect(x + 12, y + 70, 312 * p, 4, 1, 0.71, 0.29, 1, 1)
        if j.visible and not self.n.view and not self.n.panel then
            local sx, sy =
                math.clamp(w * j.sx - 21, 0, math.max(0, w - 42)),
                math.clamp(h * j.sy - 10, 0, math.max(0, h - 21))
            ui.draw_rect(sx, sy, 42, 21, 0.03, 0.065, 0.085, 0.94, 4)
            ui.draw_text(sx + 6, sy + 3, string.format("%.0fm", j.dist), 1, 0.71, 0.29, 1)
        end
    end
end

return Operations
