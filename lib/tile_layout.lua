-- Plan a keyboard resize from one snapshot. Index 1 is the focused window.
-- Work in edge coordinates so changing a seam leaves every far edge fixed.
local M = {}
local opposite = {left = "right", right = "left", top = "bottom", bottom = "top"}
local axes = {
    {low = "left", high = "right", size = "w", start = "top", finish = "bottom"},
    {low = "top", high = "bottom", size = "h", start = "left", finish = "right"},
}

local function edges(f)
    return {left = f.x, right = f.x + f.w, top = f.y, bottom = f.y + f.h}
end

local function rect(e)
    return {x = e.left, y = e.top, w = e.right - e.left, h = e.bottom - e.top}
end

-- A T-junction can have several windows on either side. Follow only opposite
-- edges with real overlap, then require both sides to tile the same interval
-- exactly once. A corner, incomplete stack or duplicate window is not a seam.
local function seam(boxes, axis, side, tolerance)
    local start, finish = axis.start, axis.finish
    local line = boxes[1][side]
    local group = {{index = 1, side = side}}
    local seen = {[1] = true}
    local spans = {[side] = {}, [opposite[side]] = {}}
    local head = 1
    while head <= #group do
        local member = group[head]
        head = head + 1
        local a = boxes[member.index]
        local list = spans[member.side]
        list[#list + 1] = a
        local other = opposite[member.side]
        for i, b in ipairs(boxes) do
            if not seen[i] and math.abs(b[other] - line) <= tolerance
                and math.min(a[finish], b[finish]) - math.max(a[start], b[start]) > tolerance then
                seen[i] = true
                group[#group + 1] = {index = i, side = other}
            end
        end
    end
    if #group == 1 then return nil end

    local function extent(list)
        table.sort(list, function(a, b) return a[start] < b[start] end)
        for i = 2, #list do
            if math.abs(list[i][start] - list[i-1][finish]) > tolerance then return nil end
        end
        return list[1][start], list[#list][finish]
    end
    local a, b = extent(spans[side])
    local c, d = extent(spans[opposite[side]])
    if a and c and math.abs(a-c) <= tolerance and math.abs(b-d) <= tolerance then
        return group
    end
end

-- Limit a held resize at the first tile that would become too small. Snaps
-- are exact, so reject the whole change if the requested seam cannot fit.
local function moveSeam(boxes, axis, group, value, minSize, held)
    local lower, upper = -math.huge, math.huge
    for _, member in ipairs(group) do
        local box = boxes[member.index]
        local minimum = math.min(minSize, box[axis.high] - box[axis.low])
        if member.side == axis.low then
            upper = math.min(upper, box[axis.high] - minimum)
        else
            lower = math.max(lower, box[axis.low] + minimum)
        end
    end
    if lower > upper then return false end
    if not held and (value < lower or value > upper) then return false end
    value = math.max(lower, math.min(upper, value))
    for _, member in ipairs(group) do boxes[member.index][member.side] = value end
    return true
end

local function intersects(a, b, tolerance)
    return math.min(a.x+a.w, b.x+b.w) - math.max(a.x, b.x) > tolerance
       and math.min(a.y+a.h, b.y+b.h) - math.max(a.y, b.y) > tolerance
end

function M.equal(a, b)
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

-- Return nil for an independent placement, false for an unsafe tile resize,
-- or the complete set of destination rectangles. Allow just one point of
-- rounding at a keyboard seam, even if mouse drags have a larger tolerance.
function M.plan(frames, target, held, config)
    local tolerance = math.min(config.edgeTolerance or 1, 1)
    local boxes = {}
    for i, f in ipairs(frames) do boxes[i] = edges(f) end
    local source, goal = boxes[1], edges(target)
    local attached = false
    for _, axis in ipairs(axes) do
        local low, high = axis.low, axis.high
        -- Resolve the second axis against the first axis's result. At a
        -- four-way intersection this picks up both arms of the new T-junction.
        local before = seam(boxes, axis, low, tolerance)
        local after = seam(boxes, axis, high, tolerance)
        local a, b = goal[low], goal[high]
        if held then
            -- A tiled group keeps its outer perimeter. Give a single shared
            -- edge the whole step, or divide it between two opposing edges.
            local delta = target[axis.size] - frames[1][axis.size]
            local left = before and (after and math.floor(delta / 2) or delta) or 0
            a = source[low] - left
            b = source[high] + (after and (delta - left) or 0)
            attached = attached or before ~= nil or after ~= nil
        end
        for _, side in ipairs({low, high}) do
            local value = side == low and a or b
            local group = before
            if side == high then group = after end
            if value ~= source[side] then
                if group then
                    attached = true
                    if not moveSeam(boxes, axis, group, value, config.minSize or 80, held) then
                        return false
                    end
                else
                    source[side] = value
                end
            end
        end
    end
    if not attached then return nil end

    local result = {}
    for i, box in ipairs(boxes) do
        local f, old = rect(box), frames[i]
        local minimum = config.minSize or 80
        if f.w < math.min(old.w, minimum) or f.h < math.min(old.h, minimum) then return false end
        for j = 1, i - 1 do
            if intersects(f, result[j], tolerance) and not intersects(old, frames[j], tolerance) then
                return false
            end
        end
        result[i] = f
    end
    return result
end

return M
