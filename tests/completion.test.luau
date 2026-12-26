local T = require("vise_test")

T.test("finish a complete ATM trace with the keyboard and collect three wallet credits", function()
    -- This file gets a fresh mod VM, so its clock starts at zero. With a
    -- terminal at (100,101,5) and activation 1.06s into the test, the
    -- scanner selects A/Y/X and splits a $913 award into 304/305/304.
    T.reset()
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
    T.press("ENTER")
    T.wait(70)
    T.assert_called("STREAMING::REQUEST_NAMED_PTFX_ASSET", 1)
    -- Accept all creation requests but never return a matching spawned
    -- handle. The player should still collect via markers after stowing.
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)
    T.fake("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "b", true)
    T.fake("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "i32", 31)
    T.fake("VISE::_CREATE_OBJECT", "i32", 1)
    for _, key in ipairs({ "ENTER", "Q", "E" }) do
        T.press(key)
        T.wait(70)
    end
    T.assert_called("VISE::_CREATE_OBJECT", 3)
    T.assert_called("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", 1)
    T.assert_not_called("VISE::_ADD_CASH")
    T.fake_seq("VISE::_ADD_CASH", "i64", { 1000, 1304, 1304, 1609, 1609, 1913 })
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
    T.equal(sum, 913)
    T.assert_called("GRAPHICS::STOP_PARTICLE_FX_LOOPED", 1)
    T.assert_not_called("OBJECT::DELETE_OBJECT")
    T.wait(1200)
    T.assert_called("VISE::_ADD_CASH", 6)
    local values = T.storage_read("vcos")
    T.equal(values.street_xp, 65)
end)
