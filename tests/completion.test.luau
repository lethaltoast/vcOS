local T = require("vise_test")

local function run(openKey, inputs, balances, expected, xp)
    -- Reload before the world is available. The first live tick starts
    -- the scanner clock and both games get the same terminal and seed.
    T.reset()
    T.storage_seed("vcos", {})
    T.truthy(T.reload("vcos") > 0)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 101, 5)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "b", true)
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 3, "f32", 0.5)
    T.fake_out_buf("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", 4, "f32", 0.5)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 2)
    -- Preserve both 32-bit halves of the model ID in the fake return cell.
    local hex = vise.mm3_64("prop_am_atm_bankofliberty_01a")
    local words = buffer.create(8)
    buffer.writeu32(words, 0, tonumber(string.sub(hex, 11), 16))
    buffer.writeu32(words, 4, tonumber(string.sub(hex, 3, 10), 16))
    T.fake("ENTITY::GET_ENTITY_MODEL", "v3", buffer.readf32(words, 0), buffer.readf32(words, 4), 0)
    vise.events.emit("vcos_cfg", { filter = 3 })
    T.hold("CTRL")
    T.hold("UP")
    T.wait(940)
    T.release("UP")
    T.release("CTRL")
    T.wait(120)
    T.press(openKey)
    T.wait(70)
    T.assert_called("STREAMING::REQUEST_NAMED_PTFX_ASSET", 1)
    -- Accept all creation requests but never return a matching spawned
    -- handle. The player should still collect via markers after stowing.
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "i32", 31)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    for _, key in ipairs(inputs) do
        T.press(key)
        T.wait(70)
    end
    T.assert_called("VISE::_CREATE_OBJECT", 3)
    -- The test host converts u64 arguments to lossy doubles. Read that
    -- cell as two packed f32 values here and compare each word instead.
    local halves = T.calls("VISE::_CREATE_OBJECT", "v3")
    local requested = T.calls("VISE::_CREATE_OBJECT", "u64,v3,b")
    for i, suffix in ipairs({ "02a", "03a", "04a" }) do
        local wanted = vise.mm3_64("prop_am_com_cash_pile_used_" .. suffix)
        buffer.writef32(words, 0, halves[i][1].x)
        buffer.writef32(words, 4, halves[i][1].y)
        T.equal(buffer.readu32(words, 0), tonumber(string.sub(wanted, 11), 16))
        T.equal(buffer.readu32(words, 4), tonumber(string.sub(wanted, 3, 10), 16))
        T.equal(requested[i][3], true)
    end
    T.assert_called("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", 3)
    T.assert_called("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", 1)
    T.assert_not_called("VISE::_ADD_CASH")
    T.fake_seq("VISE::_ADD_CASH", "i64", balances)
    T.press("BACKSPACE")
    T.wait(3500)
    local calls = T.calls("VISE::_ADD_CASH", "u32,i64")
    T.equal(#calls, 6)
    local sum = 0
    for i, call in ipairs(calls) do
        T.equal(call[1], 0x96F2DE61)
        if i % 2 == 1 then
            T.equal(call[2], 0)
        else
            sum += call[2]
        end
    end
    T.equal(sum, expected)
    T.assert_called("GRAPHICS::STOP_PARTICLE_FX_LOOPED", 1)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
    T.wait(1200)
    T.assert_called("VISE::_ADD_CASH", 6)
    local values = T.storage_read("vcos")
    T.equal(values.street_xp, xp)
end

T.test("finish a complete ATM trace with the keyboard and collect three wallet credits", function()
    run("ENTER", { "ENTER", "Q", "E" }, { 1000, 1304, 1304, 1609, 1609, 1913 }, 913, 65)
end)

T.test("play a whole Switchboard with keyboard movement, both rotations, stow and pickup", function()
    -- Terminal (100,101,5) at 1.06s. The signal enters the top left and
    -- exits the bottom right. This test only presses keys in the live VM.
    run("E", {
        "ENTER",
        "ENTER",
        "RIGHT",
        "ENTER",
        "RIGHT",
        "RIGHT",
        "ENTER",
        "ENTER",
        "RIGHT",
        "DOWN",
        "ENTER",
        "RIGHT",
        "ENTER",
        "RIGHT",
        "RIGHT",
        "E",
        "RIGHT",
        "RIGHT",
        "DOWN",
        "E",
        "RIGHT",
        "E",
        "RIGHT",
        "ENTER",
    }, { 1000, 1608, 1608, 2218, 2218, 2826 }, 1826, 100)
end)
