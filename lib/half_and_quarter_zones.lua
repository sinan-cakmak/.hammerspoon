-- Split the usable screen frame at a shared seam, including on odd-sized displays.
return function(frame)
    local left = math.floor(frame.w / 2)
    local top = math.floor(frame.h / 2)
    local right, bottom = frame.w - left, frame.h - top
    local x, y = frame.x, frame.y
    return {
        left        = {x = x,        y = y,       w = left,  h = frame.h},
        right       = {x = x + left, y = y,       w = right, h = frame.h},
        topleft     = {x = x,        y = y,       w = left,  h = top},
        topright    = {x = x + left, y = y,       w = right, h = top},
        bottomleft  = {x = x,        y = y + top, w = left,  h = bottom},
        bottomright = {x = x + left, y = y + top, w = right, h = bottom},
    }
end
