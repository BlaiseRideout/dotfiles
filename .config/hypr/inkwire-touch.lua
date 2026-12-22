-- Touch gestures on Inkwire's tablet touchscreen ("Inkwire Touch", bound to the INKWIRE-*
-- monitor by the host; github.com/BlaiseRideout/inkwire). The Yoga's hyprgrass gestures
-- (yoga/hypr/touch.lua) that make sense on a drawing tablet: workspaces, moving windows,
-- fullscreen. No on-screen keyboard, no edge swipes. Loaded last by hyprland.lua, in a
-- pcall, on machines without the Yoga module. Called with the host table:
--   local host = ...   -- host.ws_step(delta, move), hyprland.lua's workspace stepper
--
-- Leaving room for the drawing apps. Inkwire passes raw multitouch through, so Krita and
-- Clip Studio Paint run their own gestures (two-finger pan / pinch / rotate, two-, three-
-- and four-finger taps for undo / redo / canvas-only) and the tablet app opens its menu on
-- a four-finger hold. So nothing below uses two fingers or a tap, and:
--   - hold_touches is off: touches reach the window at once (no 40 ms wait for more
--     fingers, and three- and four-finger taps still reach the app; with it on, hyprgrass
--     keeps every touch of a sequence with three fingers from the window). A gesture, once
--     recognised, cancels the touches the window already has.
--   - edges are left alone: the tablet's own system gestures (back, home, bars) own them.
-- hyprgrass sees every touchscreen; on this desk that is only Inkwire's.
--
-- Gestures:
--   3 fingers left/right    the tablet's next / previous workspace (the keyboard's step)
--   3 fingers hold, drag    move the window (floating drag)
--   3 fingers pinch out/in  fullscreen / leave fullscreen (in on a normal window: float)
--   4 fingers left/right    the window to the next / previous workspace, following it
--   4 fingers up            the window to the screen above (the desk)
--
-- The plugin: hyprpm's hyprgrass build (`hyprpm add https://github.com/horriblename/hyprgrass`
-- once; after a Hyprland upgrade `hyprpm update`, then log out and in). It is loaded ONLY at
-- login, by inkwire-touch.sh load from the start hook below; loading the plugin reloads the
-- config, and that pass registers the gestures. Never load it into a running session
-- (`hyprpm enable`/`hyprpm reload`): on 2026-12-15 that killed every app. Never call
-- hl.plugin.load here (every reload would load it again; seen on the Yoga).
-- Rescue: SUPER+CTRL+SHIFT+Escape (as on the Yoga) = inkwire-touch.sh recover: unloads the
-- plugin, reloads, and keeps it off at later logins until `inkwire-touch.sh enable`.

local host = ...
local home = os.getenv("HOME") or ""
local state_dir = (os.getenv("XDG_STATE_HOME") or (home .. "/.local/state")) .. "/inkwire-touch"
local off_file = state_dir .. "/plugins.off"

local function exists(path)
    local f = io.open(path, "r")
    if f then f:close() return true end
    return false
end
local function warn(text)
    pcall(hl.notification.create, { text = "inkwire-touch: " .. text, timeout = 6000 })
end
local function try(what, fn)
    local ok, err = pcall(fn)
    if not ok then warn(what .. ": " .. tostring(err)) end
end
local function sh(cmd) return hl.dsp.exec_cmd(cmd) end
-- What each recognised gesture did, to tell "never arrived" from "arrived and did nothing"
-- (like the Yoga's gesture.log). Capped at 64 KB.
local glog_file = state_dir .. "/gesture.log"
local function glog(msg)
    if os.execute then pcall(os.execute, "mkdir -p '" .. state_dir .. "'") end
    local f = io.open(glog_file, "a")
    if not f then return end
    if f:seek("end") > 65536 then f:close(); f = io.open(glog_file, "w") end
    if f then f:write(os.date("%H:%M:%S "), msg, "\n"); f:close() end
end
local function tablet_ws()
    for _, mon in ipairs(hl.get_monitors() or {}) do
        if (mon.name or ""):find("^INKWIRE%-") then
            local w = mon.active_workspace or mon.activeWorkspace
            local ok, id = pcall(function() return w.id end)
            return tostring(ok and id or w)
        end
    end
    return "?"
end

local ctl = "'" .. home .. "/.config/hypr/inkwire-touch.sh'"
-- (if the script is missing, the bind still sets the switch and unloads by hand)
hl.bind("SUPER + CTRL + SHIFT + Escape",
        sh("if [ -x " .. ctl .. " ]; then " .. ctl .. " recover; else "
           .. "mkdir -p '" .. state_dir .. "' && touch '" .. off_file .. "'; "
           .. "for p in /var/cache/hyprpm/\"$USER\"/*/*.so; "
           .. "do hyprctl plugin unload \"$p\"; done; hyprctl reload; fi"),
        { locked = true, description = "Unload touch plugins and keep them off" })

hl.on("hyprland.start", function()
    if exists(off_file) then return end
    hl.exec_cmd(ctl .. " load")
end)

local hg = hl.plugin.hyprgrass
if not hg or exists(off_file) then return end

try("config", function()
    hl.config({
        plugin = {
            hyprgrass = {
                -- Thresholds are in logical px divided by this: a swipe needs 150/s px of
                -- travel and is cancelled if any finger strays 100/s px off its line. The
                -- Yoga's 4.0 is at scale 2 (~5 px/mm); this monitor is scale 1, ~9 px/mm, so
                -- 4.0 here meant 4 mm to swipe and under 3 mm of sideways slip: horizontal
                -- swipes (the hand arcs) were mostly cancelled or read as pinches. 2.2 gives
                -- the Yoga's millimetres (7.5 mm, 5 mm slip; pinch 7.5 mm of spread).
                sensitivity = 2.2,
                long_press_delay = 400,
                resize_on_border_long_press = true,
                hold_touches = false,       -- see the top of this file
            },
        },
        gestures = { workspace_swipe_cancel_ratio = 0.15 },
    })
end)

-- The window a gesture acts on: the focused one, on the tablet. A touch focuses the
-- window under it, but make sure the tablet's monitor is the focused one.
local function focus_tablet()
    local m = hl.get_active_monitor()
    if m and (m.name or ""):find("^INKWIRE%-") then return end
    for _, mon in ipairs(hl.get_monitors() or {}) do
        if (mon.name or ""):find("^INKWIRE%-") then
            pcall(hl.dispatch, hl.dsp.focus({ monitor = mon.name }))
            return
        end
    end
end

-- A swipe's fingers drift together as they lift, which reads as a pinch: ignore a pinch
-- within 1.5 s after a swipe, 1 s after a workspace change, or 0.3 s before either
-- (touch.lua's guard and timings).
-- Two windows, each with its own timer, so a workspace change just after a swipe
-- doesn't cut the swipe's window short. epoch counts both (for "just after").
local epoch = 0
local windows = { swipe = { n = 0, on = false }, ws = { n = 0, on = false } }
local function open_window(w, ms)
    epoch = epoch + 1
    w.n = w.n + 1
    w.on = true
    local armed = w.n
    hl.timer(function() if w.n == armed then w.on = false end end, { timeout = ms, type = "oneshot" })
end
local function mark() open_window(windows.swipe, 1500) end
local function recent() return windows.swipe.on or windows.ws.on end
hl.on("workspace.active", function() open_window(windows.ws, 1000) end)

-- Run from the gestures as `hyprctl eval '...'`: plain Lua function actions of hg.bind are
-- not validated, a command is the proven way (touch.lua)
function inkwire_win_swipe(dir)
    mark()
    glog("4-finger swipe " .. dir)
    focus_tablet()
    if dir == "up" then
        hl.dispatch(hl.dsp.window.move({ monitor = "u" }))
    else
        host.ws_step(dir == "left" and 1 or -1, true)
    end
end
function inkwire_ws_swipe(dir)
    mark()
    focus_tablet()
    local before = tablet_ws()
    host.ws_step(dir == "left" and 1 or -1, false)
    glog("3-finger swipe " .. dir .. ": workspace " .. before .. " -> " .. tablet_ws())
end
function inkwire_pinch(dir)
    local e, early = epoch, recent()
    hl.timer(function()
        if early or e ~= epoch then
            glog("pinch " .. dir .. ": ignored, a swipe or workspace change " .. (early and "just before" or "just after"))
            return
        end
        focus_tablet()
        local w = hl.get_active_window()
        if not w then glog("pinch " .. dir .. ": no active window"); return end
        glog("pinch " .. dir .. ": " .. tostring(w.class) .. " fullscreen=" .. tostring(w.fullscreen))
        if dir == "out" then
            if w.fullscreen == 0 then hl.dispatch(hl.dsp.window.fullscreen()) end
        elseif w.fullscreen ~= 0 then
            hl.dispatch(hl.dsp.window.fullscreen())
        else
            hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
        end
    end, { timeout = 300, type = "oneshot" })
end

-- Sideways: a drag gesture with Lua callbacks (like the Yoga's book-pose swipe), not
-- Hyprland's live swipe (never switched on the tablet) and not left/right binds. Measured
-- on a recording of 19 swipes (2026-12-14): a bound swipe only fires if the swipe's first
-- 7.5 mm read as exactly "left" or "right" (a slightly diagonal start, "left+down", has
-- no bind and the gesture fell through to a pinch), and even clean ones mostly came out as
-- pinches. A "horizontal" drag gesture takes any start with a sideways part, and while it
-- runs hyprgrass completes no pinch; the drift pinch after it is the guard's job. The
-- step is hyprland.lua's ws_step (CTRL+arrows) on the tablet, by the swipe's distance.
local WS_SWIPE_MIN = 30   -- summed delta, the plugin's units (the Yoga's BOOK_SWIPE_MIN)
local ws_dx = 0
try("3-finger swipe", function()
    hg.gesture({
        pattern = { kind = "swipe", fingers = 3, direction = "horizontal" },
        action = {
            start = function(e) ws_dx = 0; mark() end,
            update = function(e) ws_dx = ws_dx + ((e.delta and e.delta.x) or 0) end,
            finish = function(e)
                local dx = ws_dx
                ws_dx = 0
                mark()
                if e.cancelled or math.abs(dx) < WS_SWIPE_MIN then
                    glog(string.format("3-finger swipe dropped: dx=%.1f cancelled=%s", dx, tostring(e.cancelled)))
                    return
                end
                inkwire_ws_swipe(dx < 0 and "left" or "right")
            end,
        },
    })
end)
try("window drag", function()
    hg.bind({ pattern = { kind = "longpress", fingers = 3 }, action = hl.dsp.window.drag(), mouse = true })
end)
-- hyprgrass's "pinchin" is the fingers moving apart (found on the Yoga, touch.lua)
try("pinch out", function()
    hg.bind({ pattern = { kind = "pinch", fingers = 3, direction = "pinchin" },
              action = sh("hyprctl eval 'inkwire_pinch(\"out\")'") })
end)
try("pinch in", function()
    hg.bind({ pattern = { kind = "pinch", fingers = 3, direction = "pinchout" },
              action = sh("hyprctl eval 'inkwire_pinch(\"in\")'") })
end)
for _, dir in ipairs({ "left", "right", "up" }) do
    try("4-finger swipe " .. dir, function()
        hg.bind({ pattern = { kind = "swipe", fingers = 4, direction = dir },
                  action = sh("hyprctl eval 'inkwire_win_swipe(\"" .. dir .. "\")'") })
    end)
end
