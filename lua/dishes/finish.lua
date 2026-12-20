-- Dishes: the finish popup. Once every dish is put away (and the jingle had
-- a moment), the game dims under a card: "Vaisselle terminée !", the time,
-- the record, a "Continuer" button. Closing it (click, Enter, Space) ends
-- the minigame: the story's dishes_on_finished(result) if set, else back to
-- the menu. R replays the round.
-- Its planes are made when it shows (drawn after everything else: the UI
-- draws its planes in order).
-- Run in the scene's environment (dsh_require), after flow.lua & the UI.

local C = dishes_config
local F = C.finish

dsh_finish = {
    shown = false,
    t = 0,              -- time since the round ended
    age = 0,            -- time since the popup showed
    closed = false,
    was_held = false,
}

local function text (s, w, size, color)
    local h = math.floor(size * 2)
    local area = TR.Area.new(w, h)
    local fmt = TR.Fmt.new()
    fmt.charsize = size
    fmt.alignment = TR.Alignment.Center
    fmt.has_outline = true
    if (color ~= nil) then fmt.text_color = color end
    area:setFmt(fmt)
    area.string = s
    local plane = GL.Plane.new(area)
    plane.scaling = vec3.new(h, h, 1)
    dsh_ui:addPlane(plane)
    return { plane = plane, h = h }
end

local function card_texture ()
    return petanque_tex.sdf(256, {
        { shape = "box", x = 0, y = 0, hw = 0.98, hh = 0.98, radius = 0.12, color = 0x6b4a2f },
        { shape = "box", x = 0, y = 0, hw = 0.93, hh = 0.93, radius = 0.09, color = 0xf7efe2 },
    })
end
local function button_texture ()
    return petanque_tex.sdf(128, {
        { shape = "box", x = 0, y = 0, hw = 0.98, hh = 0.98, radius = 0.4, color = 0x3f7f4a },
        { shape = "box", x = 0, y = -0.06, hw = 0.92, hh = 0.86, radius = 0.36, color = 0x5fae6e },
    })
end

local function show ()
    local P = dsh_finish
    local R = dsh_round
    P.shown = true
    P.age = 0
    P.dim = GL.Plane.new(dsh_color_texture(0x000000, 255))
    dsh_ui:addPlane(P.dim)
    P.card = GL.Plane.new(card_texture())
    dsh_ui:addPlane(P.card)
    P.button = GL.Plane.new(button_texture())
    dsh_ui:addPlane(P.button)
    P.title = text("Vaisselle terminée !", 900, 40)
    P.time = text(string.format("Temps : %s", dsh_format_time(R.time)), 900, 30)
    local record
    if (R.record and R.best ~= nil)
    then
        record = string.format("Nouveau record ! (avant : %s)", dsh_format_time(R.best))
    elseif (R.record)
    then
        record = "Premier record !"
    else
        record = string.format("Record : %s", dsh_format_time(R.best))
    end
    P.record = text(record, 900, 24)
    P.done = text(string.format("%d / %d rangées", R.dried, C.dish_count), 900, 22)
    P.label = text("Continuer", 400, 28)
    P.keys = text("Entrée : continuer    -    R : rejouer", 900, 18)
end

-- Ends the minigame: the story's hook, else the menu
local function close ()
    local P = dsh_finish
    if (P.closed) then return end
    P.closed = true
    dsh_sfx("pick")
    if (type(dishes_on_finished) == "function")
    then
        dishes_on_finished(dsh_round.result)
    else
        menu()
    end
end

-- The pointer in UI pixels & held (the mouse, or dsh_input_override)
local function pointer (ww, wh)
    local o = dsh_input_override
    local cx, cy, held
    if (o ~= nil)
    then
        cx, cy, held = o.cx, o.cy, o.held
    else
        cx, cy = window:getCursorPos()
        held = window:clickIsHeld(GL.LEFT_CLICK)
    end
    if (cx == nil) then return nil end
    return cx - ww / 2, wh / 2 - cy, held
end

local function key (name)
    local ok, k = pcall(function () return GL[name] end)
    return ok and k ~= nil and window:keyIsPressed(k)
end

-- Every frame. Returns true while the popup is up (the game behind takes no
-- input)
function dsh_finish_update (dt, ww, wh)
    local P = dsh_finish
    if (not dsh_round_over()) then return false end
    P.t = P.t + dt
    if (not P.shown)
    then
        if (P.t < F.delay) then return false end
        show()
    end
    P.age = P.age + dt

    -- Pops in: the dim fades in, the card grows with a little overshoot
    local k = math.min(P.age / F.pop_time, 1)
    local s = 1 + 0.12 * math.sin(k * math.pi) * (1 - k) - 0.2 * (1 - k) ^ 3
    local a = math.min(1, P.age / F.pop_time)
    local cw, ch = F.width * s, F.height * s
    P.dim.translation = vec3.new(0, 0, 0.9)
    P.dim.scaling = vec3.new(ww + 4, wh + 4, 1)
    P.dim.alpha = F.dim * a
    -- (the card's texture is square: stretched to its size)
    P.card.translation = vec3.new(0, 0, 0.91)
    P.card.scaling = vec3.new(cw, ch, 1)
    P.card.alpha = a
    local lines = {
        { P.title, 0.30 }, { P.time, 0.13 }, { P.record, 0.02 }, { P.done, -0.08 },
        { P.label, -0.27 }, { P.keys, -0.42 },
    }
    for _, l in ipairs(lines) do
        l[1].plane.translation = vec3.new(0, l[2] * ch, 0.93)
        l[1].plane.scaling = vec3.new(l[1].h * s, l[1].h * s, 1)
        l[1].plane.alpha = a
    end
    -- Button, under its label; hovered: a little bigger
    local bx, by, bw, bh = 0, -0.27 * ch, F.button_width * s, F.button_height * s
    local px, py, held = pointer(ww, wh)
    local over = px ~= nil and math.abs(px - bx) < bw / 2 and math.abs(py - by) < bh / 2
    local bs = over and 1.06 or 1
    P.button.translation = vec3.new(bx, by, 0.92)
    P.button.scaling = vec3.new(bw * bs, bh * bs, 1)
    P.button.alpha = a

    -- Closing: the button clicked (pressed & released over it), Enter, Space
    local pressed = held and not P.was_held
    P.was_held = held
    if (pressed and over) then P.pressing = true end
    if (P.pressing and not held)
    then
        P.pressing = false
        if (over) then close() end
    end
    if (P.age > F.pop_time and (key("KEY_ENTER") or key("KEY_KP_ENTER") or key("KEY_SPACE"))) then close() end
    if (key("KEY_R")) then reload_scene() end
    return true
end

-- The button's center in window pixels (the autotest)
function dsh_finish_button_window ()
    local ww, wh = window:getDimensions()
    return ww / 2, wh / 2 + 0.27 * F.height
end
