local T = require("vise_test")
local Network = require("vcos_network")
local input = nil
local player = { x = 10, y = 9, z = 5 }
local me, object = T.handle(1), T.handle(2)
local terminal =
    { handle = object, x = 10, y = 10, z = 5, dist = 1, kind = "atm", model = "0X000000000000002A" }
local paid, notices = 0, {}
local function make(keepProgress)
    T.reset()
    -- T.reset clears input and native fakes, but the test VM retains storage.
    if not keepProgress then
        vise.storage.set("street_xp", 0)
        vise.storage.set("street_skills", 0)
        vise.storage.set("street_portrait", 0)
    end
    paid = 0
    input = nil
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 10, 10, 5)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 42)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", true)
    return Network.new({
        cashModels = { "0X0000000000000064", "0X0000000000000065", "0X0000000000000066" },
        log = function(s)
            table.insert(notices, s)
        end,
        cash = function(n)
            paid += n
        end,
        sfx = function() end,
        seed = function()
            return 21
        end,
        hash = function(name)
            return string.upper(vise.mm3_64(name))
        end,
        pressed = function(btn)
            return input == btn
        end,
        down = function()
            return false
        end,
        axis = function()
            return 0
        end,
        exists = function(h)
            return vise.native.handle_valid(h)
        end,
        project = function(x, y, z)
            return true, x / 100, y / 100
        end,
        error = function(n, ok, message)
            vise.log("native failure " .. n .. " " .. tostring(message))
        end,
        crypto = function()
            return false
        end,
        has = function(n)
            return vise.native.resolve(n) ~= nil
        end,
    })
end
local function press(s, key)
    input = key
    s:input(0.05, me, player, terminal, 14)
    input = nil
end
local function beat(s)
    press(s, "A")
    T.truthy(s.challenge)
    press(s, "A")
    press(s, "X")
    press(s, "Y")
end

T.test("three signals queue three real physics props and a short spark burst before any credit", function()
    local s = make()
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "i32", 44)
    beat(s)
    T.equal(#s.drops, 3)
    T.assert_called("VISE::_CREATE_OBJECT", 3)
    T.assert_called("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", 1)
    T.assert_not_called("VISE::_ADD_CASH")
    s:world(2, me, { x = 30, y = 30, z = 5 })
    T.assert_called("GRAPHICS::STOP_PARTICLE_FX_LOOPED", 1)
    T.assert_called("GRAPHICS::REMOVE_PARTICLE_FX", 1)
    T.assert_not_called("VISE::_ADD_CASH")
    T.fake_seq("VISE::_ADD_CASH", "i64", { 0, 250, 250, 500, 500, 750 })
    for _ = 1, 5 do
        s:world(0.3, me, player)
    end
    T.equal(paid, 750)
    T.equal(#s.drops, 0)
    T.equal(s.xp, 65)
    T.assert_called("VISE::_ADD_CASH", 6)
    press(s, "A")
    T.equal(s.challenge, nil)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
end)

T.test("wrong key, timeout, target loss and stow never pay", function()
    local s = make()
    press(s, "A")
    press(s, "Y")
    T.equal(s.challenge, nil)
    press(s, "A")
    T.equal(s.challenge, nil)
    s:world(21, me, player)
    press(s, "A")
    T.truthy(s.challenge)
    s:world(10, me, player)
    press(s, "A")
    T.equal(s.challenge, nil)
    s:world(21, me, player)
    press(s, "A")
    s:input(0.1, me, player, nil, 14)
    T.equal(s.challenge, nil)
    press(s, "A")
    s:cancel()
    T.equal(s:busy(), false)
    T.assert_not_called("VISE::_CREATE_OBJECT")
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("negative inventory replies, wallet limit and expiry are handled", function()
    local s = make()
    local before = s.xp
    beat(s)
    T.fake_seq("VISE::_ADD_CASH", "i64", { -1, 1000000, 100, -1 })
    for _ = 1, 3 do
        s:world(1.2, me, player)
    end
    T.equal(paid, 0)
    T.equal(#s.drops, 3)
    s:world(35, me, player)
    T.equal(#s.drops, 0)
    T.equal(s.xp, before)
end)

local function solveBoard(s)
    local layout = require("vcos_switchboard").layout(21)
    local p = s.challenge.board
    for i = 1, 12 do
        p.selected = i
        for _ = 1, 3 do
            if not s.challenge or p.tiles[i] == layout[i] then
                break
            end
            press(s, "A")
        end
    end
    T.equal(s.challenge, nil)
end

T.test("solving the ATM board doubles the three drops and awards one point only on collection", function()
    local s = make()
    press(s, "X")
    T.truthy(s.challenge.board)
    T.equal(s.challenge.duration, 32)
    solveBoard(s)
    T.equal(#s.drops, 3)
    T.equal(s.drops[1].amount + s.drops[2].amount + s.drops[3].amount, 1500)
    T.equal(s.xp, 0)
    T.assert_not_called("VISE::_ADD_CASH")
    T.fake_seq("VISE::_ADD_CASH", "i64", { 0, 500, 500, 1000, 1000, 1500 })
    for _ = 1, 5 do
        s:world(1, me, player)
    end
    T.equal(#s.drops, 0)
    T.equal(paid, 1500)
    T.equal(s.xp, 100)
    T.equal(s.points, 1)
    press(s, "A")
    T.equal(s.challenge, nil)
    T.assert_called("VISE::_ADD_CASH", 6)
end)

T.test("board timeout locks both games for 45s and aborting or moving away releases streaming", function()
    local s = make()
    press(s, "X")
    s:world(32, me, player)
    press(s, "X")
    T.equal(s.challenge, nil)
    s:world(44, me, player)
    press(s, "A")
    press(s, "X")
    T.equal(s.challenge, nil)
    s:world(1, me, player)
    press(s, "X")
    T.truthy(s.challenge.board)
    s:input(0.1, me, { x = 10, y = 80, z = 5 }, terminal, 14)
    T.equal(s.challenge, nil)
    press(s, "X")
    s:cancel()
    T.assert_called("STREAMING::REMOVE_NAMED_PTFX_ASSET", 3)
    T.assert_called("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", 9)
    T.assert_not_called("VISE::_CREATE_OBJECT")
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("Buffer and Overflow apply to the advanced ATM route as well", function()
    local s = make()
    s.skills[1], s.skills[2] = true, true
    press(s, "X")
    T.equal(s.challenge.duration, 35)
    solveBoard(s)
    T.equal(s.drops[1].amount + s.drops[2].amount + s.drops[3].amount, 1875)
    s:reset()
    T.equal(#s.drops, 0)
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("XP cooldowns are per site, skill points stop at six and invalid purchases do not survive", function()
    local s = make()
    s:earn("cam-1", 35)
    s:earn("cam-1", 35)
    T.equal(s.xp, 35)
    s:earn("atm-1", 65)
    T.equal(s.points, 1)
    s:world(121, me, player)
    s:earn("cam-1", 35)
    T.equal(s.xp, 135)
    s:earn("training", 500)
    T.equal(s.points, 6)
    vise.storage.set("street_skills", 10)
    local restored = make(true)
    T.equal(restored.points, 6)
    T.equal(restored.skills[2], nil)
    T.equal(restored.skills[4], nil)
    vise.storage.set("street_xp", 100)
    vise.storage.set("street_skills", 15)
    restored = make(true)
    T.equal(restored.points, 0)
    T.truthy(restored.skills[1])
    T.equal(restored.skills[2], nil)
    T.equal(restored.skills[3], nil)
end)

T.test("skill prerequisites, points, camera ownership and release", function()
    local s = make()
    s:earn("ped", 200)
    s.selection = 4
    s:buy()
    T.equal(s.skills[4], nil)
    s.selection = 3
    s:buy()
    s:buy()
    T.equal(s.points, 1)
    s.selection = 4
    s:buy()
    T.equal(s.points, 0)
    local model = "0X000000000000002A"
    s.nodes[object] = { handle = object, model = model, x = 10, y = 10, z = 5 }
    local h = T.handle(3)
    s.nodes[h] = { handle = h, model = model, x = 12, y = 10, z = 6 }
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 41)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", true)
    s:connect(object, player, me)
    T.truthy(s.view)
    press(s, "X")
    press(s, "X")
    T.equal(s.view.zoom, 4)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 12, 10, 6)
    press(s, "Y")
    T.equal(s.view.node.handle, h)
    s:cameraTick(0.1, { x = 60, y = 10, z = 5 }, me, 14)
    T.equal(s.view, nil)
    T.assert_called("CAMERA::SET_CAM_COORD", 1)
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 2)
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("failed camera creation leaves gameplay camera alone", function()
    local s = make()
    s.nodes[object] = { handle = object, model = "0X000000000000002A", x = 10, y = 10, z = 5 }
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 0)
    s:connect(object, player, me)
    T.equal(s.view, nil)
    T.assert_not_called("CAMERA::RENDER_SCRIPT_CAMS")
    T.assert_not_called("CAMERA::DESTROY_CAM")
end)

T.test("only an exact new prop at its origin is kicked and removed on expiry", function()
    local s = make()
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    beat(s)
    local d = s.drops[3]
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 12)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 102)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", d.origin.x, d.origin.y, d.origin.z)
    s:world(0.05, me, player)
    T.equal(d.handle, T.handle(12))
    T.equal(s.drops[1].handle, nil)
    T.equal(s.drops[2].handle, nil)
    T.assert_called("ENTITY::SET_ENTITY_VELOCITY", 1)
    s:world(35, me, player)
    T.assert_called("OBJECT::DELETE_OBJECT", 1)
    T.assert_not_called("VISE::_ADD_CASH")
    s:reset()
    T.assert_called("OBJECT::DELETE_OBJECT", 1)
end)

T.test("a pre-existing or mismatched object forces markers without claiming any prop", function()
    local s = make()
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 12)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    beat(s)
    T.equal(#s.drops, 3)
    T.assert_not_called("VISE::_CREATE_OBJECT")
    s:world(0.1, T.handle(99), player)
    T.equal(#s.drops, 0)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("wallet cap pays the exact difference and an inconsistent reply cannot repeat", function()
    local s = make()
    T.fake_seq("VISE::_ADD_CASH", "i64", { 999995, 1000000 })
    T.equal(s:credit(100), 5)
    T.equal(paid, 5)
    T.equal(T.calls("VISE::_ADD_CASH", "u32,i64")[2][2], 5)
    beat(s)
    T.fake_seq("VISE::_ADD_CASH", "i64", { 10, 10000 })
    s:world(1, me, player)
    T.equal(#s.drops, 2)
    T.equal(paid, 5)
    T.equal(s.status, "Wallet changed during credit")
    s:world(0.5, me, player)
    T.assert_called("VISE::_ADD_CASH", 4)
end)

T.test(
    "unchanged, falling and short balance replies retire a pickup without duplicate credits or XP",
    function()
        local s = make()
        beat(s)
        T.fake_seq("VISE::_ADD_CASH", "i64", { 400, 400, 400, 399, 400, 401 })
        for remaining = 2, 0, -1 do
            s:world(1.25, me, player)
            T.equal(#s.drops, remaining)
            T.equal(s.status, "Wallet changed during credit")
        end
        s:world(2, me, player)
        T.equal(paid, 0)
        T.equal(s.xp, 0)
        T.assert_called("VISE::_ADD_CASH", 6)
    end
)

T.test("an explicit inventory rejection permits a later collection when the wallet recovers", function()
    local s = make()
    beat(s)
    T.fake_seq("VISE::_ADD_CASH", "i64", { 10, -1, 10, 260 })
    s:world(1, me, player)
    T.equal(#s.drops, 3)
    T.equal(s.xp, 0)
    s:world(1.1, me, player)
    T.equal(#s.drops, 2)
    T.equal(paid, 250)
    T.equal(s.xp, 65)
    T.assert_called("VISE::_ADD_CASH", 4)
end)

T.test("foreign camera ownership is respected on entry and loss of a live feed", function()
    local s = make()
    s.nodes[object] = { handle = object, model = terminal.model, x = 10, y = 10, z = 5 }
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", false)
    s:connect(object, player, me)
    T.assert_not_called("CAMERA::CREATE_CAMERA_WITH_PARAMS")
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", true)
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 51)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", true)
    s:connect(object, player, me)
    s:cameraTick(0.05, player, me, 14)
    T.truthy(s.view.live)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", false)
    s:cameraTick(0.05, player, me, 14)
    T.equal(s.view, nil)
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 1)
end)

T.test("live portrait requests are opt-in and project a head-sized crop only for peds", function()
    local s = make()
    local t = { kind = "ped", handle = object, x = 10, y = 10, z = 5 }
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 3.25)
    T.fake("PED::GET_PED_BONE_COORDS", "v3", 10, 10, 5.7)
    s.api.project = function(x, _y, z)
        return true, x / 20, 0.5 - (z - 5.7) / 10
    end
    s.portraits = false
    local on, _, _, span, details = s:head(t)
    T.equal(on, false)
    T.equal(span, 0)
    T.truthy(string.find(details, "Wallet", 1, true))
    T.assert_not_called("PED::GET_PED_BONE_COORDS")
    s.selection = 7
    s:buy()
    local valid, _, _, height = s:head(t)
    T.truthy(valid)
    T.truthy(height > 0.057 and height < 0.059)
    T.equal(s:head(terminal), false)
    T.assert_called("PED::GET_PED_BONE_COORDS", 1)
    s:buy()
end)

T.test("ATM branch spends once, persists and unlocks time then bonus", function()
    local s = make()
    s:earn("training", 400)
    s.selection = 1
    s:buy()
    s.selection = 2
    s:buy()
    T.truthy(s.skills[1] and s.skills[2])
    local n = s.points
    s:buy()
    T.equal(s.points, n)
    local restored = make(true)
    T.truthy(restored.skills[1] and restored.skills[2])
    press(restored, "A")
    T.equal(restored.challenge.duration, 9)
    press(restored, "A")
    press(restored, "X")
    press(restored, "Y")
    local sum = 0
    for _, drop in ipairs(restored.drops) do
        sum += drop.amount
    end
    T.equal(sum, 937)
end)

T.test("a different camera taking over during startup is never switched off by a failed link", function()
    local s = make()
    local before = s.xp
    s.nodes[object] = { handle = object, model = terminal.model, x = 10, y = 10, z = 5 }
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 51)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", false)
    s:connect(object, player, me)
    T.truthy(s.view)
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", false)
    s:world(0.7, me, player)
    s:cameraTick(0.05, player, me, 14)
    T.equal(s.view, nil)
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 1)
    T.equal(s.xp, before)
end)

T.test("projected bundle labels stay separated and on screen even at clipped corners", function()
    for _, size in ipairs({ { 640, 360 }, { 1280, 720 }, { 1920, 1080 }, { 3440, 1440 }, { 3840, 2160 } }) do
        local w, h = unpack(size)
        for _, u in ipairs({ -0.05, 0, 0.5, 1, 1.05 }) do
            for _, v in ipairs({ -0.05, 0, 0.5, 1, 1.05 }) do
                local ds = { { visible = false } }
                for i = 1, 3 do
                    table.insert(ds, { visible = true, sx = u, sy = v, amount = 600 + i })
                end
                local labels = Network.layoutDrops(ds, w, h)
                T.equal(#labels, 3)
                for i, k in ipairs(labels) do
                    T.truthy(k.x >= 0 and k.y >= 0 and k.x + 64 <= w and k.y + 23 <= h - 80)
                    for j = 1, i - 1 do
                        T.truthy(math.abs(labels[j].y - k.y) >= 26)
                    end
                end
            end
        end
        T.wait(0)
    end
end)

local function linkedFeed()
    local net = make()
    net.skills[4] = true
    net.nodes[object] = { handle = object, model = terminal.model, x = 10, y = 10, z = 5 }
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 51)
    T.fake("CAMERA::IS_CAM_RENDERING", "b", true)
    net:connect(object, player, me)
    net:cameraTick(0.05, player, me, 14)
    T.truthy(net.view.live)
    local destination = T.handle(3)
    net.nodes[destination] = { handle = destination, model = terminal.model, x = 12, y = 10, z = 6 }
    return net, destination
end

T.test("Relay reuses the live camera without dropping the feed or changing global render state", function()
    local net, destination = linkedFeed()
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 12, 10, 6)
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 0)
    local before = net.view.start
    net.clock = 38
    press(net, "X")
    press(net, "Y")
    T.truthy(net.view, "Relay closed the original feed")
    T.equal(net.view.cam, 51)
    T.equal(net.view.node.handle, destination)
    T.equal(net.view.zoom, 2)
    T.equal(net.view.start, before)
    T.assert_called("CAMERA::SET_CAM_COORD", 1)
    T.assert_called("CAMERA::CREATE_CAMERA_WITH_PARAMS", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 1)
    T.assert_not_called("CAMERA::DESTROY_CAM")
    net.clock = 61
    net:cameraTick(0.1, player, me, 14)
    T.equal(net.view, nil)
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 2)
end)

T.test("Relay skips stale candidates and finds a live feed after the original cache entry expires", function()
    local net, stale = linkedFeed()
    net.nodes[object] = nil
    net.nodes[stale].model = "0X0000000000000033"
    local good = T.handle(4)
    net.nodes[good] = { handle = good, model = terminal.model, x = 14, y = 10, z = 7 }
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 14, 10, 7)
    press(net, "Y")
    T.equal(net.view.node.handle, good)
    T.assert_called("CAMERA::SET_CAM_COORD", 1)
    T.assert_not_called("CAMERA::DESTROY_CAM")
    net:cancel()
end)

T.test("Relay refuses a moved or unavailable destination and preserves the current feed", function()
    local net = linkedFeed()
    local focus = net.view
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 200, 100, 6)
    press(net, "Y")
    T.equal(net.view, focus)
    T.assert_not_called("CAMERA::SET_CAM_COORD")
    T.assert_not_called("CAMERA::DESTROY_CAM")
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 1)
    net:cancel()
end)

T.test("an unresolved prop arriving outside the claim window never gets kicked or deleted", function()
    local net = make()
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    beat(net)
    local d = net.drops[3]
    local far = { x = 80, y = 90, z = 5 }
    net:world(1.99, me, far)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 14)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 102)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", d.origin.x, d.origin.y, d.origin.z)
    net:world(0.06, me, far)
    T.assert_not_called("ENTITY::SET_ENTITY_VELOCITY")
    net:reset()
    T.assert_not_called("OBJECT::DELETE_OBJECT")
    T.assert_not_called("VISE::_ADD_CASH")
end)

T.test("a recycled prop handle cannot pay from its stale position or delete an unrelated object", function()
    local net = make()
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    beat(net)
    local d = net.drops[3]
    local far = { x = 80, y = 90, z = 5 }
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 14)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 102)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", d.origin.x, d.origin.y, d.origin.z)
    net:world(0.1, me, far)
    T.equal(d.handle, T.handle(14))
    local old = { x = d.origin.x + 4, y = d.origin.y, z = d.origin.z }
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", old.x, old.y, old.z)
    net:world(0.5, me, far)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 789)
    T.fake_seq("VISE::_ADD_CASH", "i64", { 100, 350 })
    net:world(0.4, me, old)
    T.assert_not_called("VISE::_ADD_CASH")
    T.equal(d.handle, nil)
    T.equal(d.at.x, d.origin.x)
    net:world(0.3, me, d.origin)
    T.equal(paid, 250)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
end)

T.test("a camera takeover during Relay stops the switch without dismissing another renderer", function()
    local net = linkedFeed()
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 12, 10, 6)
    T.fake_seq("CAMERA::IS_CAM_RENDERING", "b", { true, false })
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "b", false)
    press(net, "Y")
    T.equal(net.view, nil)
    T.assert_not_called("CAMERA::SET_CAM_COORD")
    T.assert_called("CAMERA::DESTROY_CAM", 1)
    T.assert_called("CAMERA::RENDER_SCRIPT_CAMS", 1)
end)

T.test("Relay leaves the original feed usable if coordinate control is unavailable", function()
    local net = linkedFeed()
    local has = net.api.has
    net.api.has = function(name)
        return name ~= "CAMERA::SET_CAM_COORD" and has(name)
    end
    press(net, "Y")
    T.equal(net.status, "Relay unavailable")
    T.equal(net.view.node.handle, object)
    press(net, "X")
    T.equal(net.view.zoom, 2)
    T.assert_not_called("CAMERA::SET_CAM_COORD")
    T.assert_not_called("CAMERA::DESTROY_CAM")
end)

T.test(
    "an ATM receipt reports only confirmed credits including limited wallet space and expires cleanly",
    function()
        local net = make()
        beat(net)
        T.equal(net.receipt.total, 750)
        T.equal(net.receipt.matched, 0)
        T.fake_seq("VISE::_ADD_CASH", "i64", { 999980, 1000000, 1000000 })
        net.ops.reply = 23
        T.clear_events()
        net:world(1, me, player)
        T.equal(net.receipt.paid, 20)
        T.equal(net.receipt.uncertain, 0)
        T.equal(net.xp, 65)
        T.wait(55)
        local replies = T.events("vcos:status")
        T.equal(#replies, 1)
        local snap = replies[1].payload
        T.equal(snap.request, 23)
        T.equal(snap.atmTotal, 750)
        T.equal(snap.atmPaid, 20)
        T.equal(snap.bundles, 2)
        T.equal(snap.atmSeconds, 34)
        T.equal(snap.wallet, nil)
        net:world(1, me, player)
        net:world(35, me, player)
        T.equal(#net.drops, 0)
        T.equal(net.receipt.paid, 20)
        T.assert_called("VISE::_ADD_CASH", 3)
        net:reset()
        T.equal(net.receipt, nil)
    end
)

T.test(
    "receipt counts one matched model even over repeated frames and never equates it to a credit",
    function()
        local net = make()
        T.fake("VISE::_CREATE_OBJECT", "i32", 1)
        beat(net)
        local origin = net.drops[3].origin
        T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 14)
        T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 102)
        T.fake("ENTITY::GET_ENTITY_COORDS", "v3", origin.x, origin.y, origin.z)
        for _ = 1, 8 do
            net:world(0.05, me, player)
        end
        T.equal(net.receipt.matched, 1)
        T.equal(net.receipt.paid, 0)
        T.assert_not_called("VISE::_ADD_CASH")
        T.fake_seq("VISE::_ADD_CASH", "i64", { 100, 100 })
        net:world(0.5, me, player)
        T.equal(net.receipt.uncertain, 1)
        T.equal(net.receipt.paid, 0)
        T.equal(net.xp, 0)
        T.assert_called("OBJECT::DELETE_OBJECT", 1)
        T.assert_called("VISE::_ADD_CASH", 2)
    end
)

T.test("a delayed bundle gets time to move before it can be collected under the player", function()
    local net = make()
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    beat(net)
    local d = net.drops[3]
    local spot = { x = d.origin.x + 1.35, y = d.origin.y, z = d.origin.z }
    T.fake_seq("VISE::_ADD_CASH", "i64", { 100, 350 })
    net:world(1.8, me, spot)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 14)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 102)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", d.origin.x, d.origin.y, d.origin.z)
    net:world(0.05, me, spot)
    T.assert_called("ENTITY::SET_ENTITY_VELOCITY", 1)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
    net:world(0.7, me, spot)
    T.assert_not_called("VISE::_ADD_CASH")
    net:world(0.1, me, spot)
    T.equal(net.receipt.paid, 250)
    T.assert_called("OBJECT::DELETE_OBJECT", 1)
end)

T.test("the first feed also rejects a recycled camera at a different position", function()
    local net = make()
    net.nodes[object] = { handle = object, model = terminal.model, x = 10, y = 10, z = 5 }
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 12, 12, 5)
    T.fake("CAMERA::CREATE_CAMERA_WITH_PARAMS", "i32", 51)
    net:connect(object, player, me)
    T.equal(net.view, nil)
    T.assert_not_called("CAMERA::CREATE_CAMERA_WITH_PARAMS")
    T.assert_not_called("CAMERA::RENDER_SCRIPT_CAMS")
end)
