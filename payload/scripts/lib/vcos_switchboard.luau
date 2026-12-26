--!nonstrict
-- The high-reward ATM game uses a 4x3 lattice of straight and elbow tiles.
-- Opposite ports must meet. Visual connectivity is computed from the same
-- masks that decide the win, and is recomputed only when a tile changes.
local Board = {}
Board.__index = Board
local N, E, S, W = 1, 2, 4, 8
local COLS, ROWS = 4, 3
local PORTS = { N, E, S, W }
local BACK = { S, W, N, E }
local DX = { 0, 1, 0, -1 }
local DY = { -1, 0, 1, 0 }

local function index(col, row)
    return (row - 1) * COLS + col
end
local function cell(i)
    return 1 + (i - 1) % COLS, 1 + math.floor((i - 1) / COLS)
end
local function turn(mask, dir)
    if dir > 0 then
        return bit32.band(mask * 2, 15) + bit32.rshift(mask, 3)
    end
    return bit32.rshift(mask, 1) + bit32.band(mask, 1) * 8
end

-- Construct a route from left to right before scrambling. The first two
-- columns must turn, so a board can never be four straight pieces in a row.
function Board.layout(seed)
    local value = math.max(1, math.floor(seed) % 2147483647)
    local function pick(n)
        value = value * 48271 % 2147483647
        return value % n
    end
    local row = 1 + pick(ROWS)
    local start = row
    local tiles = {}
    for c = 1, COLS do
        local nextRow = 1 + pick(ROWS)
        if c <= 2 and nextRow == row then
            nextRow = row % ROWS + 1
        end
        if nextRow == row then
            tiles[index(c, row)] = W + E
        else
            local dir = if nextRow > row then 1 else -1
            tiles[index(c, row)] = W + (if dir == 1 then S else N)
            for y = row + dir, nextRow - dir, dir do
                tiles[index(c, y)] = N + S
            end
            tiles[index(c, nextRow)] = E + (if dir == 1 then N else S)
        end
        row = nextRow
    end
    for i = 1, ROWS * COLS do
        if not tiles[i] then
            tiles[i] = if pick(2) == 0 then E + N else N + S
        end
    end
    return tiles, start, row, pick
end

function Board.new(seed)
    local tiles, source, goal, pick = Board.layout(seed)
    local first = index(1, source)
    for i = 1, #tiles do
        for _ = 1, pick(4) do
            tiles[i] = turn(tiles[i], 1)
        end
    end
    for _ = 1, 3 do
        if not bit32.btest(tiles[first], W) then
            break
        end
        tiles[first] = turn(tiles[first], 1)
    end
    local self =
        setmetatable({ tiles = tiles, source = source, goal = goal, selected = first, moves = 0 }, Board)
    self:power()
    return self
end

function Board:power()
    local live = {}
    self.live = live
    local first = index(1, self.source)
    if not bit32.btest(self.tiles[first], W) then
        return false
    end
    local queue = { first }
    live[first] = true
    local cursor = 1
    while cursor <= #queue do
        local i = queue[cursor]
        local x, y = cell(i)
        cursor += 1
        for k = 1, 4 do
            if bit32.btest(self.tiles[i], PORTS[k]) then
                local nx, ny = x + DX[k], y + DY[k]
                if nx >= 1 and nx <= COLS and ny >= 1 and ny <= ROWS then
                    local other = index(nx, ny)
                    if not live[other] and bit32.btest(self.tiles[other], BACK[k]) then
                        live[other] = true
                        table.insert(queue, other)
                    end
                end
            end
        end
    end
    local last = index(COLS, self.goal)
    return live[last] == true and bit32.btest(self.tiles[last], E)
end

function Board:rotate(dir)
    self.tiles[self.selected] = turn(self.tiles[self.selected], dir)
    self.moves += 1
    return self:power()
end

function Board:input(pressed)
    local x, y = cell(self.selected)
    if pressed("DPAD_LEFT", "LEFT") then
        x = (x - 2) % COLS + 1
    elseif pressed("DPAD_RIGHT", "RIGHT") then
        x = x % COLS + 1
    elseif pressed("DPAD_UP", "UP") then
        y = (y - 2) % ROWS + 1
    elseif pressed("DPAD_DOWN", "DOWN") then
        y = y % ROWS + 1
    elseif pressed("A", "ENTER") then
        return self:rotate(1)
    elseif pressed("X", "E") then
        return self:rotate(-1)
    end
    self.selected = index(x, y)
    return false
end

function Board:draw(w, h, left, duration)
    local ui = vise.ui
    local rect = ui.draw_rect
    local cx = w / 2
    local y = (h - 356) / 2
    local x = cx - 213
    rect(x, y, 426, 356, 0.025, 0.054, 0.086, 0.975, 8)
    rect(x, y, 426, 4, 0.16, 0.9, 0.77, 1, 1)
    ui.draw_text(x + 18, y + 15, "FLEECA    /    SWITCHBOARD    /    2x", 0.36, 0.98, 0.87, 1)
    ui.draw_text(x + 348, y + 15, string.format("%.1fs", left), 1, 0.7, 0.22, 1)
    ui.draw_text(x + 18, y + 40, "Connect the cyan input to the amber exit", 0.89, 0.94, 1, 1)
    ui.draw_rect(x + 18, y + 65, 390, 4, 0.13, 0.23, 0.28, 1, 1)
    ui.draw_rect(x + 18, y + 65, 390 * math.clamp(left / duration, 0, 1), 4, 1, 0.69, 0.22, 1, 1)
    local d = 63
    local gx, gy = cx - 2 * d, y + 83
    for i, mask in ipairs(self.tiles) do
        local col, row = cell(i)
        local sx, sy = gx + (col - 1) * d, gy + (row - 1) * d
        local a, b = sx + d / 2, sy + d / 2
        local bright = self.live[i]
        local sel = i == self.selected
        rect(
            sx + 2,
            sy + 2,
            d - 4,
            d - 4,
            0.055,
            if sel then 0.26 else 0.12,
            if sel then 0.31 else 0.17,
            1,
            4
        )
        for k = 1, 4 do
            if bit32.btest(mask, PORTS[k]) then
                ui.draw_line(
                    a,
                    b,
                    a + DX[k] * d / 2,
                    b + DY[k] * d / 2,
                    if bright then 0.22 else 0.36,
                    if bright then 0.99 else 0.53,
                    if bright then 0.81 else 0.61,
                    1,
                    5
                )
            end
        end
        rect(a - 5, b - 5, 10, 10, if bright then 0.47 else 0.78, if bright then 1 else 0.84, 0.9, 1, 5)
        if sel then
            ui.draw_rect_outline(sx + 2, sy + 2, d - 4, d - 4, 1, 0.81, 0.36, 1, 4, 2)
        end
    end
    local a, b = gy + (self.source - 0.5) * d, gy + (self.goal - 0.5) * d
    rect(gx - 19, a - 3, 19, 6, 0.23, 0.97, 0.83, 1, 1)
    rect(gx + 4 * d, b - 3, 19, 6, 1, 0.67, 0.13, 1, 1)
    ui.draw_text(gx - 46, a - 8, "IN", 0.23, 0.97, 0.83, 1)
    ui.draw_text(gx + 4 * d + 25, b - 8, "OUT", 1, 0.75, 0.31, 1)
    ui.draw_text(x + 18, y + 287, "D-pad or arrows   Move      B / Backspace   Exit", 0.85, 0.91, 0.96, 1)
    ui.draw_text(x + 18, y + 313, "A / Enter   Rotate      X / E   Reverse", 0.33, 0.97, 0.86, 1)
end

return Board
