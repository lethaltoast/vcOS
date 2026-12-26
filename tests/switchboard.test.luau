local T = require("vise_test")
local Board = require("vcos_switchboard")

T.test("one thousand shuffled networks start dark and can be solved with legal moves", function()
    for seed = 1, 1000 do
        local layout, source, goal = Board.layout(seed * 65537)
        local puzzle = Board.new(seed * 65537)
        T.equal(puzzle:power(), false)
        T.equal(puzzle.source, source)
        T.equal(puzzle.goal, goal)
        T.truthy(source >= 1 and source <= 3 and goal >= 1 and goal <= 3)
        T.equal(#layout, 12)
        for i = 1, 12 do
            puzzle.selected = i
            for _ = 1, 3 do
                if puzzle.tiles[i] == layout[i] then
                    break
                end
                puzzle:rotate(1)
            end
            T.equal(puzzle.tiles[i], layout[i])
        end
        T.truthy(puzzle:power(), "failed solvable seed " .. seed)
        if seed % 5 == 0 then
            T.wait(0)
        end
    end
end)

T.test("current requires reciprocal connections and a matching output on the goal row", function()
    local p = Board.new(1)
    p.source, p.goal = 1, 2
    p.tiles = { 10, 10, 10, 10, 10, 10, 10, 10, 5, 5, 5, 5 }
    T.equal(p:power(), false)
    T.truthy(p.live[4])
    T.equal(p.live[5], nil)
    p.goal = 1
    T.truthy(p:power())
    p.tiles[2] = 5
    T.equal(p:power(), false)
    T.equal(p.live[2], nil)
    p.tiles[2], p.tiles[4] = 10, 9
    T.equal(p:power(), false)
    T.truthy(p.live[4])
end)

T.test("board cursor wraps in both axes and clockwise and reverse rotations undo each other", function()
    local p = Board.new(987)
    p.selected = 1
    local function key(k)
        p:input(function(btn, keyboard)
            return k == btn or k == keyboard
        end)
    end
    key("DPAD_LEFT")
    T.equal(p.selected, 4)
    key("UP")
    T.equal(p.selected, 12)
    key("DPAD_RIGHT")
    T.equal(p.selected, 9)
    key("DOWN")
    T.equal(p.selected, 1)
    local mask = p.tiles[1]
    key("ENTER")
    T.truthy(p.tiles[1] ~= mask)
    key("X")
    T.equal(p.tiles[1], mask)
    T.equal(p.moves, 2)
end)
