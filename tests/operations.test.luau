local T = require("vise_test")
local Network = require("vcos_network")

local owner, target, cam = T.handle(1), T.handle(2), T.handle(3)
local model = "0X000000000000002A"
local ped = { kind = "ped", handle = target, model = model }
local car = { kind = "vehicle", handle = target, model = model }
local function player(dist)
    return { x = 100, y = 100 - dist, z = 5 }
end
local button, paid
local function setup(mask, xp)
    T.reset()
    vise.storage.set("street_contracts", 0)
    vise.storage.set("street_xp", xp or 0)
    vise.storage.set("street_skills", mask or 0)
    button, paid = nil, 0
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", false)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 100, 5)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 42)
    T.fake("PED::IS_PED_HUMAN", "b", true)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "b", true)
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", true)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", true)
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 87)
    T.fake("MAP::BLIP_ADD_FOR_ENTITY", "i32", 221)
    T.fake_out_buf("MAP::REMOVE_BLIP", 1, "i32", 0)
    T.fake("VEHICLE::IS_VEHICLE_ALARM_ACTIVATED", "b", false)
    local net = Network.new({
        hash = function()
            return ""
        end,
        skim = function()
            return 1490
        end,
        crypto = function()
            return true
        end,
        cash = function(money)
            paid += money
        end,
        pressed = function(key)
            return button == key
        end,
        axis = function()
            return 0
        end,
        down = function()
            return false
        end,
        log = function() end,
        exists = function(h)
            return vise.native.handle_valid(h)
        end,
        project = function()
            return true, 0.4, 0.5
        end,
        has = function(name)
            return vise.native.resolve(name) ~= nil
        end,
        error = function(name, _, why)
            T.fail(name .. " " .. tostring(why))
        end,
    })
    net.nodes[cam] = { x = 100, y = 100, z = 5, handle = cam, model = model }
    return net
end
local function signal(n, key, t)
    button = key
    n:input(0.05, owner, player(9), t or ped, 20)
    button = nil
end
local function tag(n)
    n:connect(cam, player(9), owner)
    signal(n, "RB")
    T.truthy(n.ops.job, n.status)
    T.equal(n.view, nil)
end
local function follow(n, ticks, dist)
    for _ = 1, ticks do
        n:world(0.1, owner, player(dist or 9))
    end
end
local function escape(n)
    T.truthy(n.ops.job.escape)
    for d = 10, 26 do
        follow(n, 1, d)
    end
    T.equal(n.ops.job, nil)
end

T.test("CCTV to street contract needs clear sight then separation and pays exactly once", function()
    local n = setup()
    tag(n)
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("MAP::BLIP_ADD_FOR_ENTITY", 1)
    follow(n, 82)
    T.assert_not_called("VISE::_ADD_CASH")
    T.fake_seq("VISE::_ADD_CASH", "i64", { 100, 750 })
    escape(n)
    follow(n, 20, 26)
    T.equal(paid, 650)
    T.equal(n.ops.wins, 1)
    T.equal(n.xp, 120)
    T.assert_called("VISE::_ADD_CASH", 2)
    T.assert_called("MAP::REMOVE_BLIP", 1)
    T.assert_not_called("MAP::CLEAR_GPS_PLAYER_WAYPOINT")
    n:connect(cam, player(9), owner)
    signal(n, "RB")
    T.equal(n.ops.job, nil)
    follow(n, 270)
    signal(n, "RB")
    T.equal(n.ops.job, nil)
    T.assert_not_called("TASK::TASK_KNOCKED_OUT")
end)

T.test("losing sight costs the clean bonus and restarts the tail", function()
    local n = setup()
    tag(n)
    follow(n, 30)
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "b", false)
    follow(n, 8)
    T.equal(n.ops.job.elapsed, 0)
    T.equal(n.ops.job.clean, false)
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "b", true)
    follow(n, 82)
    T.fake_seq("VISE::_ADD_CASH", "i64", { 0, 525 })
    escape(n)
    T.equal(paid, 525)
end)

T.test(
    "being spotted, a vehicle, changed character, expired timer or a reused handle cancel cleanly",
    function()
        for _, reason in ipairs({
            "close",
            "vehicle",
            "owner",
            "timer",
            "model",
            "jump",
            "dead",
            "cancel",
            "unload",
        }) do
            local n = setup()
            tag(n)
            if reason == "close" then
                follow(n, 55, 2)
            elseif reason == "vehicle" then
                T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", true)
                follow(n, 1)
            elseif reason == "owner" then
                n:world(0.1, T.handle(99), player(9))
            elseif reason == "timer" then
                n:world(61, owner, player(9))
            elseif reason == "model" then
                T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 56)
                follow(n, 1)
            elseif reason == "jump" then
                follow(n, 82)
                follow(n, 1, 42)
            elseif reason == "dead" then
                T.fake("ENTITY::IS_ENTITY_DEAD", "b", true)
                follow(n, 1)
            elseif reason == "cancel" then
                signal(n, "LS")
            else
                n:reset()
            end
            T.equal(n.ops.job, nil, reason)
            T.assert_not_called("VISE::_ADD_CASH")
            T.assert_called("MAP::REMOVE_BLIP", 1)
        end
    end
)

T.test("old four-skill saves retain purchases, Cover bridges a gap and Inside Man improves reward", function()
    local n = setup(15, 600)
    T.truthy(n.skills[1] and n.skills[2] and n.skills[3] and n.skills[4])
    T.equal(n.points, 2)
    n.selection = 6
    n:buy()
    T.equal(n.skills[6], nil)
    n.selection = 5
    n:buy()
    n.selection = 6
    n:buy()
    T.equal(n.points, 0)
    tag(n)
    follow(n, 33)
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "b", false)
    follow(n, 10)
    T.truthy(n.ops.job.clean)
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "b", true)
    follow(n, 29)
    T.fake_seq("VISE::_ADD_CASH", "i64", { 0, 812 })
    escape(n)
    T.equal(paid, 812)
end)

T.test("a failed transaction ends the job without fabricating wins or XP", function()
    local n = setup()
    T.fake("MAP::BLIP_ADD_FOR_ENTITY", "i32", 0)
    tag(n)
    follow(n, 82)
    T.fake("VISE::_ADD_CASH", "i64", -1)
    escape(n)
    follow(n, 40)
    T.equal(paid, 0)
    T.equal(n.ops.wins, 0)
    T.equal(n.xp, 35)
    T.assert_called("VISE::_ADD_CASH", 1)
    T.assert_not_called("MAP::REMOVE_BLIP")
end)

T.test("the decoy only stops a matching vehicle alarm and enforces its cooldown", function()
    local n = setup()
    T.fake("VEHICLE::IS_VEHICLE_ALARM_ACTIVATED", "b", true)
    signal(n, "DPAD_RIGHT", car)
    T.assert_not_called("VEHICLE::START_VEHICLE_ALARM")
    T.fake("VEHICLE::IS_VEHICLE_ALARM_ACTIVATED", "b", false)
    signal(n, "DPAD_RIGHT", car)
    signal(n, "DPAD_RIGHT", car)
    T.assert_called("VEHICLE::START_VEHICLE_ALARM", 1)
    follow(n, 61)
    T.assert_called("VEHICLE::_STOP_VEHICLE_ALARM", 1)
    signal(n, "DPAD_RIGHT", car)
    T.assert_called("VEHICLE::START_VEHICLE_ALARM", 1)
    follow(n, 125)
    signal(n, "DPAD_RIGHT", car)
    T.assert_called("VEHICLE::START_VEHICLE_ALARM", 2)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 65)
    n:reset()
    T.assert_called("VEHICLE::_STOP_VEHICLE_ALARM", 1)
end)

local function focusTarget()
    return { handle = target, kind = "ped", x = 100, y = 100, z = 5, model = model, dist = 9 }
end

T.test("Focus reads a valid profile after 800ms and throttles busy game calls", function()
    local n = setup()
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", 187)
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 1.25)
    T.fake("MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE", "b", true)
    local t = focusTarget()
    local function read(dt)
        n:world(dt, owner, player(9))
        n.ops:focusTick(true, t, owner, 20)
        return n.ops.focus
    end
    T.equal(read(0).health, nil)
    T.equal(read(0.79).health, nil)
    T.assert_not_called("ENTITY::GET_ENTITY_HEALTH")
    local f = read(0.02)
    T.equal(f.activity, "On foot")
    T.equal(f.device, "Phone active")
    T.equal(f.reward, "Crypto   /   $1490")
    T.equal(f.health, "187 HP")
    T.fake("PED::IS_PED_SHOOTING", "b", true)
    for _ = 1, 10 do
        read(0.016)
    end
    T.assert_called("ENTITY::GET_ENTITY_HEALTH", 1)
    T.equal(read(0.1).activity, "Firing")
    T.assert_called("ENTITY::GET_ENTITY_HEALTH", 2)
    n.ops:focusTick(false, t, owner, 20)
    T.equal(n.ops.focus, nil)
    T.assert_not_called("VISE::_ADD_CASH")
    T.equal(n.xp, 0)
end)

T.test("Focus restarts after target or camera changes and drops stale or unprojectable subjects", function()
    local n = setup()
    local t = focusTarget()
    local function poll(dt)
        n:world(dt, owner, player(9))
        n.ops:focusTick(true, t, owner, 20)
        return n.ops.focus
    end
    poll(0)
    t.handle = T.handle(18)
    T.equal(poll(1).health, nil)
    T.assert_not_called("ENTITY::GET_ENTITY_HEALTH")
    n:connect(cam, player(9), owner)
    T.equal(poll(0.1), nil)
    n.view.live = true
    T.equal(poll(1).health, nil)
    T.equal(poll(1).health, "HP unknown")
    T.truthy(n.ops.focus.feed)
    T.assert_not_called("VISE::_ADD_CASH")
    T.assert_not_called("TASK::TASK_KNOCKED_OUT")
    t.dist = 30
    T.equal(poll(0), nil)
    t.dist = 9
    n.api.project = function()
        return false
    end
    T.equal(poll(0.1), nil)
    n.api.project = function()
        return true
    end
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 43)
    T.equal(poll(0.1), nil)
    n:reset()
    T.equal(n.ops.focus, nil)
end)

T.test("a passenger leaving on wheels ends a tail without credit", function()
    local n = setup()
    tag(n)
    T.fake_seq("PED::IS_PED_IN_ANY_VEHICLE", "b", { true, false })
    follow(n, 2)
    T.equal(n.ops.job, nil)
    T.assert_called("MAP::REMOVE_BLIP", 1)
    T.assert_not_called("VISE::_ADD_CASH")
end)
