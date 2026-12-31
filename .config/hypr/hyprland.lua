-- Hyprland config, ported from ~/.config/sway/config.
--
-- Hyprland 0.57. Reference: the stubs in share/hypr/stubs/hl.meta.lua of the
-- Hyprland install (~/.nix-profile or /usr) and https://wiki.hypr.land.
-- Check this file without a running session:
--   Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
-- Hyprland reloads it on save. `hyprctl eval '<lua>'` runs code in this file's
-- Lua state, which is how the scripts and bars call the functions below.
--
-- Hypr apps rather than the Sway ones: hyprpaper (wallpapers), hypridle and
-- hyprlock (idle and lock; lock.sh), hyprpolkitagent (admin prompts),
-- xdg-desktop-portal-hyprland (screen sharing) and grimblast (screenshots).
-- Their configs are next to this file. fuzzel (.config/fuzzel) is the launcher
-- for apps, commands and windows, replacing wofi and Sway's kitty + fzf
-- launcher; the clipboard history (cliphist, replacing CopyQ) is fzf in kitty.
-- Noctalia replaces Waybar, hyprpaper, mako and the polkit agent where it's
-- installed (see AUTOSTART); kitty and the rest stay as on Sway.
--
-- Tiling is left to Hyprland's own layouts (dwindle, or master/scrolling per
-- workspace with $mod+m) rather than Sway's manual splits, so splith/splitv/
-- toggle split ($mod+m/v/period on Sway), focus parent ($mod+Escape), stacking
-- ($mod+o) and equalize_split.py ($mod+=) aren't carried over, nor the
-- "[XWayland]" title prefix. autotiling.py isn't needed; center_single.py is built in
-- (layout.single_window_aspect_ratio).

local home = os.getenv("HOME")
local mod = "SUPER"
-- Dvorak home row, like vim's hjkl
local left, down, up, right = "h", "t", "n", "s"
local term = "kitty"
local swaydir = home .. "/.config/sway"
local hyprdir = home .. "/.config/hypr"


------------------
---- MONITORS ----
------------------

-- Same layout as kanshi's "default" profile. Monitors are matched by
-- description (make, model, serial) rather than by port.
local G95C = "desc:Samsung Electric Company Odyssey G95C HNTY301994"
local AOC  = "desc:AOC 24G15N AP15338Z04043"
-- The TV's serial changes with its HDMI input, so match make and model only
local TV   = "desc:Samsung Electric Company SAMSUNG "

-- HDR: the G95C is the only real HDR panel (HDR10, ~1000 nits), and it stays in SDR.
-- Tried 2026-12-19: cm = "hdr" / "hdredid" with 10 bit, kept on permanently. SDR
-- content came out with lifted blacks, shifted hues (the pink accent turned orange)
-- and more see-through translucent windows, and sdr_eotf / sdr_min_luminance /
-- sdr_max_luminance did not fix it, so it was backed out. The AOC's EDID declares HDR
-- but the panel peaks near 250 nits, so it stays SDR too.
-- VRR: vrr = 2 is fullscreen windows only, so the desktop stays at a fixed rate
-- (adaptive sync flickers on these VA panels). The driver reports the G95C as not VRR
-- capable (though its EDID has a FreeSync block, 96-240 Hz), so its setting does nothing
-- until that changes.
hl.monitor({ output = G95C, mode = "5120x1440@239.76", position = "0x100", scale = 1, vrr = 2 })
hl.monitor({ output = AOC,  mode = "1920x1080@180",    position = "5120x0", scale = 1, transform = 3,
             vrr = 2 })

-- Give the desk outputs their workspaces as Hyprland creates them at login.
hl.workspace_rule({ workspace = "1", monitor = G95C, default = true })
hl.workspace_rule({ workspace = "9", monitor = AOC, default = true })
hl.workspace_rule({ workspace = "10", monitor = TV, default = true })

-- Machine-specific modules. The Lenovo Yoga Book 9i's lives in its own tree, yoga/
-- (README.md there): the panels' monitor rules, postures, docked layout, lid
-- handling, the screen reserved for the keyboard, touch mapping, bar lists. It is
-- loaded only on a Yoga (yoga/hypr/config.lua says how to tell), in a pcall, and
-- fills the global `yoga`; the shared code below calls its hooks through
-- yoga_hook() and `yoga`, and works whole without it. It is loaded here, between
-- the desk's monitor rules above and the catch-all below, so its rules sit where
-- they always did.
local function is_tv(m)
    return (m.description or ""):find("^Samsung Electric Company SAMSUNG ") ~= nil
end

local function is_laptop(m)
    return (m.name or ""):find("^eDP") ~= nil
end

-- Inkwire's virtual monitor for a pen tablet (github.com/BlaiseRideout/inkwire):
-- a headless output the host creates while the tablet is connected. It isn't a
-- desk monitor, so workspace placement leaves it out and it keeps whatever
-- workspace Hyprland gives it (past 10, shown as a dot).
local function is_tablet(m)
    return (m.name or ""):find("^INKWIRE%-") ~= nil
end

-- A monitor with a rule of its own above (the desk's), which layouts leave alone
local function is_desk_monitor(m)
    local d = m.description or ""
    return d == G95C:sub(6) or d == AOC:sub(6) or is_tv(m)
end

yoga = nil
local yoga_hook_warned = {}   -- each failing hook says so once, not on every key press
local function yoga_hook(name, ...)
    local fn = yoga and yoga[name]
    if not fn then return end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        if not yoga_hook_warned[name] then
            yoga_hook_warned[name] = true
            pcall(hl.notification.create, { text = "yoga." .. name .. ": " .. tostring(a), timeout = 8000 })
        end
        return
    end
    return a, b
end

-- Handed to the module (yoga.lua documents it); the functions defined further
-- down are filled in as they appear.
local yoga_host = {
    is_laptop = is_laptop, is_tv = is_tv, is_desk_monitor = is_desk_monitor,
    place_workspaces = function(keep_view) return place_workspaces(keep_view) end,
}

do
    local function warn(text)
        pcall(hl.notification.create, { text = text, timeout = 8000 })
    end
    -- Is this a Yoga Book 9i? The DMI strings work at the first config load, when
    -- Hyprland has not created its monitors or opened its input devices yet; the
    -- panels and the digitiser cover later reloads.
    local function is_yoga(cfg)
        if os.getenv("YOGA_FORCE") or os.getenv("YOGA_TOUCH_FORCE") then return true end
        local d = cfg.detect or {}
        for file, names in pairs(d.dmi or {}) do
            local f = io.open("/sys/class/dmi/id/" .. file, "r")
            if f then
                local v = f:read("*l")
                f:close()
                for _, name in ipairs(names) do
                    if v == name then return true end
                end
            end
        end
        if d.panels then
            local seen = 0
            for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
                if m.description == cfg.panels.top.desc or m.description == cfg.panels.bottom.desc then
                    seen = seen + 1
                end
            end
            if seen == 2 then return true end
        end
        if d.touch then
            local ok, devices = pcall(hl.get_devices)
            if ok then
                local want = cfg.touch.device_prefix .. "touchscreen"
                for _, dev in ipairs(devices or {}) do
                    if dev.type == "touch" and dev.name and dev.name:sub(1, #want) == want then return true end
                end
            end
        end
        return false
    end

    -- The checkout's yoga/ tree (home/lib.nix links the dotfiles from ~/.dotfiles)
    local dir = os.getenv("YOGA_DIR") or (home .. "/.dotfiles/yoga")
    local f = io.open(dir .. "/hypr/config.lua", "r")
    if f then   -- a checkout without the tree: nothing to do, nothing to report
        f:close()
        local ok, cfg = pcall(dofile, dir .. "/hypr/config.lua")
        if not ok or type(cfg) ~= "table" then
            warn("yoga/hypr/config.lua: " .. tostring(cfg))
        elseif is_yoga(cfg) then
            yoga_host.dir, yoga_host.config = dir, cfg
            local loaded, setup = pcall(dofile, dir .. "/hypr/yoga.lua")
            if loaded then loaded, setup = pcall(setup, yoga_host) end
            if loaded then yoga = setup else warn("yoga/hypr/yoga.lua: " .. tostring(setup)) end
        end
    end
end

-- Anything else (other desks, oeuhnt's PG278QR): its native resolution at the highest
-- refresh rate it offers there. "preferred" is the EDID's pick, often 60Hz (the PG278QR's,
-- though it does 165). Placed to the right.
hl.monitor({ output = "", mode = "highres", position = "auto", scale = "auto" })

-- Inkwire's tablet monitor: flush under the bottom-right of the G95C (5120x1440 at 0x100,
-- so 5120 - 2200 = 2920 across and 1540 down), keeping the G95C's centred dock clear and
-- meeting the AOC's left edge at 5120. The host sets the mode and position (`position =
-- below-right` in ~/.config/inkwire/host.conf) and keeps them across reloads; this matches
-- it on the desk before the host's rule lands.
if not yoga then
    hl.monitor({ output = "INKWIRE-1", position = "2920x1540" })
else
    hl.monitor({ output = "INKWIRE-1", position = "auto-center-down" })
end

-- The TV starts off so the G95C gets its 240Hz mode first (the driver rejects
-- 240Hz while the TV is lit); tv-autotoggle.sh turns it on through tv_set()
-- once the TV answers on the network. A config reload keeps its current state.
local tv_on = false
for _, m in ipairs(hl.get_monitors() or {}) do
    if is_tv(m) then tv_on = true end
end
local function tv_rule(output, on)
    hl.monitor({ output = output, mode = "1920x1080@60", position = "6200x0", scale = 1, disabled = not on })
end
tv_rule(TV, tv_on)

-- A TV that's off at login sends no EDID: it shows up as an HDMI port with no
-- description, lit at 1024x768 but never drawing a frame, which hangs anything
-- waiting on every output (grim). Keep that port off too, by name, until
-- tv-autotoggle.sh sees the TV on the network.
local tv_port = nil
local tv_wanted = tv_on   -- last tv_set(); a port it turned on stays on
local function catch_blind_tv()
    if tv_wanted then return end
    for _, m in ipairs(hl.get_monitors() or {}) do
        if (m.name or ""):find("^HDMI%-A%-") and (m.description or "") == "" then
            tv_port = m.name
            tv_rule(tv_port, false)
        end
    end
end
catch_blind_tv()
hl.on("monitor.added", catch_blind_tv)

function tv_set(on)
    tv_wanted = on
    tv_rule(TV, on)
    if tv_port then tv_rule(tv_port, on) end
end

-- Laptop lid: suspend on close, as on any laptop, unless the Yoga module (yoga/)
-- has the panels to look after: there, with a monitor connected, the lid just turns
-- the panels off or on, and folded back in a stand it does nothing.
local function lid_changed(closed)
    if yoga_hook("lid_changed", closed) then return end
    if closed then
        hl.exec_cmd("systemctl suspend")
    end
end


--------------------
---- WORKSPACES ----
--------------------

-- Workspaces by role, as in kanshi/move_workspaces.sh:
--   primary   (largest external monitor): 1-8
--   secondary (next external monitor):    9
--   tertiary  (laptop panel, else TV):    10
-- A missing role falls through (9 to the tertiary or primary, 10 to the
-- secondary or primary). Re-run whenever a monitor comes or goes.
-- keep_view: put back what each monitor was showing; otherwise end on 1 with
-- 9 and 10 visible, as at login.
local function focus_ws(id)
    hl.dispatch(hl.dsp.focus({ workspace = id }))
end
yoga_host.focus_ws = focus_ws
yoga_host.place_workspaces = function(...) return place_workspaces(...) end   -- defined further down

-- Noctalia uses workspace names for its icon labels; numeric IDs and binds stay the same.
local workspace_icons = { "", "", "", "", "", "", "", "", "", "" }

-- Workspaces past 10 (opened by stepping past the last workspace, or by Hyprland for a bare
-- monitor) have no icon above and would show their number in the bar; they get the same dot as 4-8
local function name_extra_workspaces()
    for _, ws in ipairs(hl.get_workspaces() or {}) do
        if ws.id and ws.id > 10 and ws.name ~= workspace_icons[4] then
            hl.dispatch(hl.dsp.workspace.rename({ workspace = ws.id, name = workspace_icons[4] }))
        end
    end
end
-- (events fire before the state changes: look again once it has settled)
local name_timer
for _, ev in ipairs({ "workspace.active", "window.open", "window.move_to_workspace", "monitor.focused",
                      "workspace.move_to_monitor" }) do
    hl.on(ev, function()
        if name_timer then return end
        name_timer = hl.timer(function() name_timer = nil; name_extra_workspaces() end,
                              { timeout = 50, type = "oneshot" })
    end)
end

-- Noctalia shows the full bar only on the primary monitor (noctalia/dotfiles/
-- bar.toml). It includes this file, which names that monitor, and reloads when
-- it changes, like Waybar's launch.sh following kanshi/primary_output.sh.
-- Only rewritten when the primary changes, since every write reloads the bar.
local bar_primary_file = home .. "/.cache/noctalia/primary.toml"

local bar_primary   -- the last primary handed to set_bar_primary (yoga_host.refresh_bar)
local function set_bar_primary(monitor)
    bar_primary = monitor
    local name = monitor.name
    local width = (monitor.transform % 2 == 1 and monitor.height or monitor.width) / monitor.scale
    local text = "# Written by hypr/hyprland.lua: the primary monitor, which gets the full bar\n"
        .. "[bar.default.monitor.primary]\nmatch = \"" .. name .. "\"\n"
    -- At this width the full bar has room for a longer centered title and its end widgets.
    if width >= 3200 then
        text = text .. 'center = [ "active_window_wide" ]\n'
    end
    text = text .. (yoga_hook("bar_extra", name) or "")
    local f = io.open(bar_primary_file, "r")
    local old = f and f:read("a")
    if f then f:close() end
    if old == text then return end
    os.execute("mkdir -p " .. home .. "/.cache/noctalia")
    f = io.open(bar_primary_file, "w")
    if not f then return end
    f:write(text)
    f:close()
end

-- Rewrite primary.toml for the current primary (the Yoga module calls this when the
-- posture changes: the bar lists depend on it); a no-op if nothing changed
yoga_host.refresh_bar = function()
    if bar_primary then set_bar_primary(bar_primary) end
end

local ws_target = {}   -- workspace 1-10 -> the monitor it is placed on, as of the last place_workspaces

function place_workspaces(keep_view)
    local mons = hl.get_monitors() or {}
    local externals, tertiaries, laptops = {}, {}, {}
    for _, m in ipairs(mons) do
        if is_tablet(m) then
            -- not given a role (see is_tablet)
        elseif is_laptop(m) then
            table.insert(laptops, m)
        elseif is_tv(m) then
            table.insert(tertiaries, m)
        else
            table.insert(externals, m)
        end
    end
    table.sort(externals, function(a, b) return a.width * a.height > b.width * b.height end)
    -- Laptop panels before the TV, the Yoga's top panel first (its main screen)
    table.sort(laptops, function(a, b) return (yoga_hook("rank", a) or 0) < (yoga_hook("rank", b) or 0) end)
    for i, m in ipairs(laptops) do table.insert(tertiaries, i, m) end

    local primary = externals[1] or tertiaries[1]
    if not primary then return end
    local secondary = externals[2]
    local others = {}   -- laptop panels and TV, minus the primary
    for _, m in ipairs(tertiaries) do
        if m ~= primary then table.insert(others, m) end
    end
    local tertiary = others[1]

    set_bar_primary(primary)

    local target = {}
    for i = 1, 8 do target[i] = primary end
    target[9]  = secondary or tertiary or primary
    -- With one external monitor and both Yoga panels: 9 on the top panel, 10 on
    -- the bottom one (one more output than there are roles)
    target[10] = (yoga and not secondary and others[2]) or tertiary or secondary or primary

    -- Yoga: while the bottom panel is reserved for the keyboard (yoga_set_reserved),
    -- whatever would live on it lives on the top panel instead
    yoga_hook("retarget", target)
    local previous_target = ws_target
    ws_target = target

    local shown, focused = {}, nil
    if keep_view then
        for _, m in ipairs(mons) do
            local id = m.active_workspace and m.active_workspace.id
            local preferred
            for _, n in ipairs({ 1, 9, 10 }) do
                if target[n].name == m.name then preferred = n; break end
            end
            -- A newly enabled display can start on a spare workspace. A display
            -- whose visible workspace is moving away needs a replacement too.
            if preferred and ((previous_target[preferred] and previous_target[preferred].name ~= m.name)
                    or (id and target[id] and target[id].name ~= m.name)) then
                id = preferred
            end
            if m.focused then focused = id
            elseif id then table.insert(shown, id) end
        end
    end

    for i = 1, 10 do
        -- Repeating a rule for the same workspace replaces its monitor
        local t = target[i]
        hl.workspace_rule({
            workspace = tostring(i), monitor = t.name, default_name = workspace_icons[i],
            default = i == 1 or (i == 9 and t.name ~= target[1].name)
                or (i == 10 and t.name ~= target[1].name and t.name ~= target[9].name),
        })
        local ws = hl.get_workspace(i)
        if ws then
            hl.dispatch(hl.dsp.workspace.rename({ workspace = i, name = workspace_icons[i] }))
        end
        if ws and ws.monitor and ws.monitor.name ~= target[i].name then
            hl.dispatch(hl.dsp.workspace.move({ workspace = i, monitor = target[i].name }))
        end
    end

    if keep_view == "none" then return end   -- the caller restores the view itself
    if keep_view then
        for _, id in ipairs(shown) do focus_ws(id) end
        if focused then focus_ws(focused) end
    else
        -- At login Hyprland has given the first monitor it made (DP-2) workspace 1 and
        -- the G95C 2. The moves above have not landed yet, so focusing straight away
        -- shows 1 on DP-2, it then moves behind 2 on the G95C and disappears, and DP-2
        -- is left with a bare 11. Focus once the moves have settled, moving any
        -- straggler again first.
        hl.timer(function()
            for _, i in ipairs({ 10, 9, 1 }) do
                local ws, t = hl.get_workspace(i), ws_target[i]
                if ws and ws.monitor and t and ws.monitor.name ~= t.name then
                    hl.dispatch(hl.dsp.workspace.move({ workspace = i, monitor = t.name }))
                end
            end
            focus_ws(10)
            focus_ws(9)
            focus_ws(1)
        end, { timeout = 100, type = "oneshot" })
    end
end

-- A lone tiled window on an ultrawide is at most 2:1 and centered (like
-- center_single.py on Sway). Hyprland's single_window_aspect_ratio is global,
-- so it stays off (vertical monitors fill the screen) and the cap is made with
-- side gaps on the workspace instead, added while it has exactly one tiled window.
local GAP = 5
local lone_gaps = {}   -- workspace id -> side gap currently applied

local function workspace_gaps(id)
    local side = lone_gaps[id] or GAP
    return { top = GAP, bottom = GAP, left = side, right = side }
end

local function update_lone_windows()
    local top = 10   -- the workspaces past 10 that stepping opens get the same treatment
    for _, w in ipairs(hl.get_workspaces() or {}) do
        if w.id and w.id > top then top = w.id end
    end
    for id = 1, top do
        local ws = hl.get_workspace(id)
        local m = ws and ws.monitor
        local want = GAP
        if m and m.width >= 2 * m.height then
            local tiled
            local n = 0
            for _, w in ipairs(ws:get_windows() or {}) do
                if w.mapped and not w.floating and not w.hidden then
                    n = n + 1
                    tiled = w
                end
            end
            if n == 1 and tiled.fullscreen == 0 then
                -- Window width is the monitor's, less the side gaps and borders
                local h = tiled.size.y
                local border = 5
                want = math.max(GAP, math.floor((m.width - 2 * h) / 2) - border)
            end
        end
        if (lone_gaps[id] or GAP) ~= want then
            lone_gaps[id] = want
            hl.workspace_rule({ workspace = tostring(id), gaps_out = workspace_gaps(id) })
        end
    end
end

-- Events fire before the state changes, so look again once it has settled
local lone_timer
local function schedule_lone_update()
    if lone_timer then return end
    lone_timer = hl.timer(function() lone_timer = nil; update_lone_windows() end,
                          { timeout = 50, type = "oneshot" })
end
for _, ev in ipairs({ "window.open", "window.close", "window.move_to_workspace",
                      "window.update_state", "workspace.active", "monitor.focused",
                      "workspace.move_to_monitor" }) do
    hl.on(ev, schedule_lone_update)
end
-- A reload clears the workspace rules, gaps included
hl.on("config.reloaded", function() lone_gaps = {}; schedule_lone_update() end)

hl.on("monitor.added",   function() place_workspaces(true) end)
hl.on("monitor.removed", function() place_workspaces(true) end)
-- A reload clears the workspace rules; put them back
hl.on("config.reloaded", function() place_workspaces(true) end)

-- Previous/next workspace (swayworkspace.sh), within the focused monitor. The stops are the
-- workspaces on this monitor that have windows, in number order, and the one you are on. A gap between two of them gets one stop, next to
-- the side you come from, so no workspace in between is lost and none is walked through: with
-- windows on 1 and 4, "next" goes 1, 2, 4 and "previous" 4, 3, 1. The number keys go anywhere.
-- "Next" on the last populated workspace opens the next free number rather than wrapping, so
-- there is no upper limit, and "previous" on the first one steps to the empty workspace before
-- it, if there is one (a window sent to 2 leaves 1 to go back to); a workspace you leave empty
-- disappears, which keeps things packed.
-- Where 9 and 10 are placed on another screen than this one they are never stopped on as an
-- empty one, so after 8 comes 11; with one screen (the Yoga with the keyboard docked too) they
-- are numbers like the others. Past either end of the stops that cannot grow it wraps.
-- yoga.ws_skip(ws) leaves a workspace out (the Yoga's bottom screen while it carries the
-- keyboard); it does nothing on a machine without the module. With move, the focused window
-- goes along (even a lone one: the workspace it leaves disappears).
local function ws_step(delta, move)
    local cur = hl.get_active_workspace()
    local id = (cur and cur.id and cur.id > 0) and cur.id or 1
    local windows = cur and cur.get_windows and #(cur:get_windows() or {}) or 0
    local home = cur and cur.monitor and cur.monitor.name
    -- pop: the populated workspaces on this monitor (sorted); taken: every numbered one that
    -- exists on any monitor. Stepping stays on the focused monitor.
    local pop, taken = {}, {}
    for _, w in ipairs(hl.get_workspaces() or {}) do
        if w.id and w.id > 0 then
            taken[w.id] = true
            if w.id ~= id and (w.monitor and w.monitor.name) == home
                    and #(w:get_windows() or {}) > 0 and not yoga_hook("ws_skip", w) then
                pop[#pop + 1] = w.id
            end
        end
    end
    table.sort(pop)
    local function free(n)
        local t = ws_target[n]
        return n > 0 and not taken[n] and not (t and t.name ~= home)
    end
    local before, after   -- the nearest populated workspaces either side of this one
    for _, v in ipairs(pop) do
        if v < id then before = v elseif v > id and not after then after = v end
    end

    local n
    if delta > 0 then
        if after then
            -- Populated here and a gap ahead: its first workspace, then the next populated one
            -- (the first free number in the gap: id + 1 may be pinned to another screen, like 9
            -- and 10 from the top panel, and the step must not then jump over the whole gap)
            n = after
            if windows > 0 then
                for c = id + 1, after - 1 do
                    if free(c) then n = c; break end
                end
            end
        elseif windows > 0 then
            n = id + 1
            while not free(n) do n = n + 1 end
        else
            n = pop[1] or id
        end
    else
        if before then
            n = before
            if windows > 0 then
                for c = id - 1, before + 1, -1 do
                    if free(c) then n = c; break end
                end
            end
        else
            n = nil
            if windows > 0 then   -- before the first populated workspace: the empty one next to it
                for c = id - 1, 1, -1 do
                    if free(c) then n = c; break end
                end
            end
            n = n or pop[#pop] or id
        end
    end
    if n == id then return end
    if move then
        hl.dispatch(hl.dsp.window.move({ workspace = n }))   -- and follow it
    else
        focus_ws(n)
    end
end
yoga_host.ws_step = ws_step


-------------------
---- SCRATCHPAD ---
-------------------

-- FSearch and T3 Code, kept running and shown or hidden from a key or Waybar's
-- buttons (sway/scratchpad-app.sh on Sway). FSearch lives in its own special
-- workspace, which shows over the current one; T3 Code is hidden in one and
-- brought back tiled. scratch_toggle() does nothing where an app isn't installed.
-- Whether a shell command succeeds. Not os.execute: Hyprland reaps its child
-- processes itself, so os.execute never gets the exit status and always fails
local function succeeds(cmd)
    local p = io.popen(cmd .. " >/dev/null 2>&1 && echo ok")
    if not p then return false end
    local out = p:read("*l")
    p:close()
    return out == "ok"
end

local apps = {
    t3code = {
        class   = "com.t3tools.T3Code",
        title   = "",
        launch  = home .. "/.local/bin/t3code",
        overlay = false,
        installed = function()
            return succeeds("test -x " .. home .. "/.local/bin/t3code")
        end,
    },
}
local pending_show = {}   -- apps launched by a toggle, to show once their window opens
local pending_hide = {}   -- apps started at login, to hide once their window opens

local function app_matches(app, w)
    if not app or not app.class then return false end
    return w.class == app.class and (w.title or ""):find(app.title) ~= nil
end

local function find_window(app)
    for _, w in ipairs(hl.get_windows() or {}) do
        if app_matches(app, w) then return w end
    end
end

local function sel(w) return "address:" .. w.address end

-- Size an overlay window to fit the focused monitor (the G95C is 5120 wide, the AOC 1080)
local function fit_overlay(w)
    local m = hl.get_active_monitor()
    if not m then return end
    local mw, mh = m.width / m.scale, m.height / m.scale
    if m.transform % 2 == 1 then mw, mh = mh, mw end
    hl.dispatch(hl.dsp.window.resize({ x = math.min(1600, math.floor(mw * 0.9)),
                                       y = math.min(1000, math.floor(mh * 0.8)), window = sel(w) }))
    hl.dispatch(hl.dsp.window.center({ window = sel(w) }))
end

local function hide(name, w)
    hl.dispatch(hl.dsp.window.move({ workspace = "special:" .. name, follow = false, window = sel(w) }))
end

local function show(name, w, monitor)
    local app = apps[name]
    if app.overlay then
        local special = hl.get_active_special_workspace()
        if not (special and special.name == "special:" .. name) then
            hl.dispatch(hl.dsp.workspace.toggle_special(name))
        end
        fit_overlay(w)
    else
        local ws = (monitor and hl.get_active_workspace(monitor)) or hl.get_active_workspace()
        if ws then
            hl.dispatch(hl.dsp.window.move({ workspace = tostring(ws.id), window = sel(w) }))
        end
    end
    hl.dispatch(hl.dsp.focus({ window = sel(w) }))
end

function scratch_toggle(name)
    local app = apps[name]
    if not app or not app.installed() then return end
    local w = find_window(app)
    if not w then
        pending_show[name] = true
        hl.exec_cmd(app.launch)
    elseif w.workspace and w.workspace.name == "special:" .. name then
        if app.overlay and w.workspace.visible and w.active then
            hl.dispatch(hl.dsp.workspace.toggle_special(name))   -- shown and focused: hide
        else
            show(name, w)
        end
    elseif w.active or (not app.overlay and w.visible and w.workspace
            and hl.get_active_workspace()
            and w.workspace.name == hl.get_active_workspace().name) then
        -- Moving to the bar can move keyboard focus away from T3. A tiled
        -- scratchpad app already visible here should still toggle closed.
        hide(name, w)
    else
        hl.dispatch(hl.dsp.focus({ window = sel(w) }))
    end
end

-- For the tray icon (t3code-tray.py): show or focus, never hide
function scratch_show(name)
    local app = apps[name]
    if not app or not app.installed() then return end
    local w = find_window(app)
    if not w then
        pending_show[name] = true
        hl.exec_cmd(app.launch)
    elseif w.workspace and w.workspace.name == "special:" .. name then
        show(name, w)
    else
        hl.dispatch(hl.dsp.focus({ window = sel(w) }))
    end
end

-- Hide T3 Code if it is the focused window; false if it isn't
function hide_active_t3code()
    local w = hl.get_active_window()
    if not w or w.class ~= apps.t3code.class then return false end
    hide("t3code", w)
    return true
end

function scratch_close(name)
    local w = find_window(apps[name])
    if w then hl.dispatch(hl.dsp.window.close({ window = sel(w) })) end
end

hl.on("window.open", function(w)
    for name, app in pairs(apps) do
        if pending_show[name] and app_matches(app, w) then
            pending_show[name] = nil
            pending_hide[name] = nil
            show(name, w)
        elseif pending_hide[name] and app_matches(app, w) then
            pending_hide[name] = nil
            hide(name, w)
        end
    end

    -- Another app's window opening while an overlay is shown (FSearch's "Open
    -- folder" starting Nemo) lands on the overlay's special workspace, tiled
    -- under it. Put it on the workspace underneath and hide the overlay.
    -- The app's own dialogs and its file chooser (the GTK portal) stay with it.
    local ws = w.workspace and w.workspace.name or ""
    for name, app in pairs(apps) do
        if app.overlay and ws == "special:" .. name and w.class ~= app.class
            and w.class ~= "xdg-desktop-portal-gtk" then
            local below = hl.get_active_workspace()
            if below then
                hl.dispatch(hl.dsp.window.move({ workspace = below.id, follow = false, window = sel(w) }))
            end
            hl.dispatch(hl.dsp.workspace.toggle_special(name))
            hl.dispatch(hl.dsp.focus({ window = sel(w) }))
        end
    end
end)

-- Hide T3 Code on a minimize request from a taskbar. Its own minimize button never
-- gets here: Hyprland drops that request (xdg_toplevel.set_minimized)
hl.on("window.minimize", function(w, minimized)
    if w and minimized and w.class == apps.t3code.class then
        hide("t3code", w)
    end
end)

-- nwg-dock (and anything else that focuses a window in special:t3code) opens
-- the special workspace as an overlay. For non-overlay scratch apps, move the
-- window onto the monitor's active workspace and close the overlay instead,
-- matching the tray icon's scratch_show().
hl.on("workspace.special_active", function(ws, monitor)
    if not ws then return end
    local name = ws.name:match("^special:(.+)$")
    local app = name and apps[name]
    if not app or app.overlay then return end
    local w = find_window(app)
    if not (w and w.workspace and w.workspace.name == ws.name) then return end
    show(name, w, monitor)
    local active_special = (monitor and hl.get_active_special_workspace(monitor)) or hl.get_active_special_workspace()
    if active_special and active_special.name == ws.name then
        hl.dispatch(hl.dsp.workspace.toggle_special(name))
        hl.dispatch(hl.dsp.focus({ window = sel(w) }))
    end
end)

---------------------
---- AUTOSTART ------
---------------------

-- Distro login sessions need not inherit systemd's environment.d variables.
-- Set this before launching any applications so they share the user agent.
local runtime_dir = os.getenv("XDG_RUNTIME_DIR")
if runtime_dir then
    hl.env("SSH_AUTH_SOCK", runtime_dir .. "/ssh-agent.socket")
end

-- Qt apps draw with Kvantum (the OrchisPinkDark theme in ~/.config/Kvantum), as
-- .config/environment.d/qt-theme.conf says, for the same reason as above.
hl.env("QT_STYLE_OVERRIDE", "kvantum")

-- Apps with native Wayland support use it, with X11 as the fallback, as
-- .config/environment.d/wayland-native.conf says, for the same reason as above
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

local function exec(cmd) hl.exec_cmd(cmd) end

hl.on("hyprland.start", function()
    exec("systemctl --user start ssh-agent.service")
    -- Portals and D-Bus-started apps read these; the systemd user session can
    -- outlive a Sway or Cinnamon login and keep their values
    exec("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE;"
         .. " dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE;"
         .. " systemctl --user unset-environment SWAYSOCK I3SOCK")   -- left from a Sway login

    place_workspaces(false)

    -- XWayland's resource database starts empty; nvim's xresources theme reads
    -- its colors from it
    exec("xrdb -merge " .. home .. "/.Xresources")

    -- Noctalia (CachyOS's shell, .config/noctalia) is the bar, and also draws
    -- the wallpapers (wallpaper.toml), shows notifications and asks for admin
    -- passwords. Without it: hyprpaper, the distro's Hypr polkit agent, and mako,
    -- which D-Bus starts on the first notification. No bar there.
    if yoga and succeeds("command -v noctalia") then
        exec([["$HOME/.dotfiles/build/nwg-dock/start-yoga.sh"]])
    elseif succeeds("command -v noctalia") then
        exec("noctalia")
    else
        exec("hyprpaper")
        exec("for a in " .. home .. "/.local/libexec/hyprpolkitagent /usr/lib/hyprpolkitagent/hyprpolkitagent"
             .. " /usr/libexec/hyprpolkitagent; do [ -x \"$a\" ] && exec \"$a\"; done")
    end
    -- The patched dock is installed by build/nwg-dock/build.sh (Ansible). The Yoga's is started above, by start-yoga.sh.
    if succeeds([[case "$(hostname)" in nhuto|oeuhnt) test -x "$HOME/.local/bin/nwg-dock";; *) false;; esac]]) then
        -- Visible whenever the focused screen's workspace is empty, as Noctalia's smart
        -- dock was: dock-empty-reveal.py feeds the dock's peek file (session-control.patch).
        exec([[d="${XDG_RUNTIME_DIR}/nwg-dock-nhuto"; mkdir -p "$d"; export NWG_DOCK_CONTROL_DIR="$d"; ]]
             .. [["$HOME/.dotfiles/.config/hypr/dock-empty-reveal.py" & ]]
             .. [[exec "$HOME/.local/bin/nwg-dock" -d -i 48 --mb 0 --hide-timeout 400 --launch-animation]]
             .. [[ -s "$HOME/.dotfiles/.config/nwg-dock-hyprland/style.css"]])
    end
    exec("hypridle")
    -- Holds an idle inhibitor during video calls, so they don't lock or blank the screens
    exec(hyprdir .. "/call-inhibit.sh")
    -- Clipboard history for $mod+v (clipboard.sh). CopyQ stays Sway's: its
    -- autostart entry has NotShowIn=Hyprland
    exec("wl-paste --type text --watch cliphist store")
    exec("wl-paste --type image --watch cliphist store")
    -- The TV stays "connected" when off, so follow its network state instead
    exec(swaydir .. "/tv-autotoggle.sh")

    exec("dex --autostart --environment Hyprland")
    exec("command -v mintupdate-launcher >/dev/null && exec mintupdate-launcher")   -- Mint's updates
    exec("udiskie --no-tray")
    exec(swaydir .. "/selection-to-clipboard.sh")
    -- T3 Code starts hidden; its tray icon brings it up
    if apps.t3code.installed() then
        pending_hide.t3code = true
        exec(apps.t3code.launch)
        exec(hyprdir .. "/t3code-tray.py")
    end
end)


-----------------------
---- LOOK AND FEEL ----
-----------------------

-- The cursor GTK apps use (gsettings' cursor-theme and cursor-size), for
-- Hyprland's own cursor and the apps started from here (XWayland, Qt). Without
-- XCURSOR_THEME Hyprland falls back to its built-in cursor. Re-read on every
-- reload ($mod+Shift+r, or saving this file), so after changing the cursor in
-- the GTK settings a reload applies it; apps already open keep the old one.
local function gsetting(key)
    local p = io.popen("gsettings get org.gnome.desktop.interface " .. key .. " 2>/dev/null")
    if not p then return "" end
    local value = p:read("*l") or ""
    p:close()
    return (value:gsub("^'(.*)'$", "%1"))
end
local cursor_theme, cursor_size = gsetting("cursor-theme"), gsetting("cursor-size")
if cursor_theme ~= "" then
    hl.env("XCURSOR_THEME", cursor_theme)
    hl.env("XCURSOR_SIZE", cursor_size ~= "" and cursor_size or "24")
    local function apply_cursor()
        hl.exec_cmd("hyprctl setcursor '" .. cursor_theme .. "' " .. (cursor_size ~= "" and cursor_size or "24"))
    end
    hl.on("hyprland.start", apply_cursor)
    hl.on("config.reloaded", apply_cursor)
end

-- Sway's colours: pink focused border, dark grey otherwise; 5px borders and gaps.
-- Rounded corners, unlike Sway
hl.config({
    general = {
        gaps_in     = 5,
        gaps_out    = 5,
        border_size = 5,
        col = {
            active_border   = "rgb(d18ea6)",
            inactive_border = "rgb(222222)",
        },
        layout = "dwindle",
    },
    decoration = {
        rounding = 6,   -- like the GTK theme's, and hyprtoolkit.conf's rounding_large
        shadow   = { enabled = false },
        blur     = { enabled = false },
    },
    group = {
        col = {
            border_active   = "rgb(d18ea6)",
            border_inactive = "rgb(222222)",
        },
        groupbar = {
            font_size = 11,
            col = { active = "rgb(ce3e60)", inactive = "rgb(5f676a)" },
        },
    },
    animations = { enabled = true },
    -- Splits follow the window's shape (wider than tall: side by side), and are
    -- worked out again when windows come and go
    dwindle = { preserve_split = false },
    -- Lone windows on ultrawides are capped with gaps instead (update_lone_windows)
    render = {
        -- Don't tell the monitor a fullscreen window's content type (game,
        -- video...): changing it takes a modeset, and the screens went blank
        -- and came back whenever T3 Code (or anything) went fullscreen
        send_content_type = false,
        -- Don't switch the output to HDR when a fullscreen window looks like HDR
        -- content: that, too, is a modeset. With it on (the default), every fullscreen
        -- enter and leave on the Yoga's top panel redid the mode set (checked by
        -- counting aquamarine's "Modesetting" lines in `hyprctl rollinglog`: one per
        -- toggle on, none off), T3 Code's own F11 included. On nhuto it made the
        -- kernel fire DRM hotplug uevents (two per toggle, seen with
        -- `udevadm monitor -s drm`), so Hyprland rescanned and the screens
        -- reinitialised; it regressed there when this was Yoga-only.
        cm_auto_hdr = 0,
    },
    misc = {
        -- If hyprlock ever dies, a new one can take over the lock (e.g. from a
        -- TTY: hyprctl --instance 0 dispatch 'hl.dsp.exec_cmd("hyprlock")')
        allow_session_lock_restore = true,
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        disable_splash_rendering = true,
    },
    binds = {
        -- Focus left/right moves between tabs first, like Sway's tabbed layout
        movefocus_cycles_groupfirst = true,
    },
    input = {
        kb_layout  = "us",
        kb_variant = "dvorak",
        repeat_delay = 200,
        repeat_rate  = 50,
        follow_mouse = 1,
    },
})

-- Yoga Book touch and pen: bind each digitizer node to its panel (the module does
-- nothing on other machines)
yoga_hook("apply_devices")

-- Hyprland's default animations
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1} } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1} } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}    } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1} } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}  } })
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

hl.animation({ leaf = "global",        enabled = true, speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true, speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true, speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true, speed = 4.1,  spring = "easy",   style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true, speed = 1.49, bezier = "linear", style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true, speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true, speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true, speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true, speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true, speed = 4,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true, speed = 1.5,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true, speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.39, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces",    enabled = true, speed = 1.94, bezier = "almostLinear", style = "slide" })
hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 1.21, bezier = "almostLinear", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.94, bezier = "almostLinear", style = "slide" })
hl.animation({ leaf = "zoomFactor",    enabled = true, speed = 7,    bezier = "quick" })

hl.layer_rule({
    name = "nwg-dock-slide",
    match = { namespace = "^nwg-dock-hyprland$" },
    animation = "slide bottom",
})


----------------------
---- WINDOW RULES ----
----------------------

hl.window_rule({
    -- Ignore apps asking to be maximized (Hyprland's recommended default)
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    -- Fix some dragging issues with XWayland (Hyprland's default config)
    name  = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

-- Wine's menus, drop-downs and tooltips (Clip Studio Paint's, run from its
-- Bottles bottle) reach Hyprland as ordinary floating XWayland windows with
-- no title, so each got its own border, shadow and blur, a frame around every
-- menu. Dialogs and the main window have titles and keep theirs.
hl.window_rule({
    name  = "wine-popups-undecorated",
    match = { class = ".*\\.exe", title = "^$", xwayland = true, float = true },
    border_size = 0,
    rounding = 0,
    no_shadow = true,
    no_blur = true,
    no_anim = true,
    -- Wine closes a menu when its window loses keyboard focus. These popups are
    -- managed windows (not override-redirect), so Hyprland focused each one as it
    -- opened, then moved focus back to the editor as the pointer left it (follow_mouse),
    -- and the menu vanished. Never focusing them keeps the editor focused.
    no_focus = true,
})

-- CSP (Wine) opens a lot of untitled windows, and the rule above can't tell them
-- apart (a rule can't match on size), so this runs as each one opens, once its size
-- is known:
--  * Keep them all on the editor's workspace. Hyprland puts a new window on whichever
--    workspace is active, so switching away while CSP loads split its windows across
--    workspaces (the start-up window on one, its dialogs on another).
--  * Give the real dialogs focus back: the start-up/activation window and its login
--    pages must take focus so they can be typed into and closed from the keyboard.
--    Menus and drop-downs are narrow (<450) and stay unfocusable.
-- Only focuses a dialog already on the workspace you're looking at, so it never
-- pulls you across workspaces.
--
-- CSP's web pages (the sign-up panel, the welcome dialog) are WebView2 pages that
-- CSP draws into its own window. WebView2 keeps the browser's real windows open
-- but fully transparent, which Wine passes on as _NET_WM_WINDOW_OPACITY = 0 and
-- Hyprland ignores, so they covered the page as black boxes and took its clicks.
-- Those go to a special workspace that is never shown. x-all-transparent.sh tells
-- them from a real browser window (a pop-up), which stays.
-- CSP also exposes its own default-size WebView hosts as untitled white windows.
local function is_csp_webview_host(w)
    local class = (w.class or ""):lower()
    return w.mapped and w.xwayland and w.floating and (w.title or "") == ""
        and (class == "clipstudiopaint.exe" or class == "clipstudio.exe")
        and w.size and w.size.x == 640 and w.size.y == 400
end

local function hide_csp_webview_host(w)
    local window = "address:" .. w.address
    hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "true", window = window }))
    if not w.workspace or w.workspace.name ~= "special:wine-hidden" then
        hl.dispatch(hl.dsp.window.move({ workspace = "special:wine-hidden", follow = false, window = window }))
    end
end

hl.on("config.reloaded", function()
    for _, w in ipairs(hl.get_windows() or {}) do
        if is_csp_webview_host(w) then hide_csp_webview_host(w) end
    end
end)

hl.on("window.open", function(w)
    if not (w.xwayland and (w.class or ""):lower():match("%.exe$")) then return end
    if is_csp_webview_host(w) then
        local address = w.address
        -- A healthy WebView moves or shrinks its temporary host during startup.
        hl.timer(function()
            for _, current in ipairs(hl.get_windows() or {}) do
                if current.address == address and is_csp_webview_host(current) then
                    hide_csp_webview_host(current)
                    break
                end
            end
        end, { timeout = 750, type = "oneshot" })
        return
    end

    if (w.class or ""):lower() == "msedgewebview2.exe" then
        if succeeds(home .. "/.config/hypr/x-all-transparent.sh msedgewebview2.exe") then
            hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "true", window = "address:" .. w.address }))
            hl.dispatch(hl.dsp.window.move({ workspace = "special:wine-hidden", follow = false,
                                             window = "address:" .. w.address }))
        end
        return
    end

    local editor
    for _, o in ipairs(hl.get_windows() or {}) do
        if o.address ~= w.address and o.xwayland and o.mapped and not o.floating
            and (o.class or ""):lower() == (w.class or ""):lower() then
            editor = o
            break
        end
    end
    if editor and editor.workspace and w.workspace and editor.workspace.id ~= w.workspace.id then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(editor.workspace.id), follow = false,
                                         window = "address:" .. w.address }))
    end

    if (w.title or "") == "" and w.size and w.size.x >= 450 then
        hl.dispatch(hl.dsp.window.set_prop({ prop = "no_focus", value = "false", window = "address:" .. w.address }))
        local active = hl.get_active_workspace()
        local ws = (editor and editor.workspace) or w.workspace
        if active and ws and active.id == ws.id then
            hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address }))
        end
    end
end)

-- clipboard.sh's picker: centered over everything, rounded like fuzzel
hl.window_rule({
    name  = "clipboard-picker",
    match = { class = "^clipboard-picker$" },
    float = true,
    size = "1400 800",
    center = true,
    rounding = 12,
})

-- File pickers for Flatpak apps (FSearch's "add folder") come from the GTK
-- portal, a separate app, so Hyprland doesn't float them as dialogs. Tiled,
-- they'd open under the floating app that asked for them. No size: each
-- dialog picks its own (GTK remembers the file chooser's); a fixed one also
-- hit the other portal dialogs, like "Open with", which drew at the wrong size.
-- The remembered size can come from a bigger screen (dconf's file-chooser
-- window-size was taller than the Yoga's 900 logical pixels), so cap it: a
-- maximum leaves smaller dialogs alone.
hl.window_rule({
    name  = "portal-file-chooser",
    match = { class = "^xdg-desktop-portal-gtk$" },
    float = true,
    center = true,
    max_size = "1200 760",
})

-- Zoom runs as a native Wayland client (xwayland=false in zoomus.conf), so
-- its screen-share toolbar takes clicks, but Hyprland tiles the toolbar and the
-- self-view window unless told to float them (XWayland ones floated on their own).
hl.window_rule({
    name  = "zoom-share-overlay",
    match = { class = "^[Zz]oom$", title = "^(as_toolbar|as_preview|zoom_linux_float_video_window)$" },
    float = true,
    pin = true,
    border_size = 0,
    rounding = 0,
    no_shadow = true,
    no_blur = true,
})

-- Both the startup home window and the audio toast are "Zoom Workplace".
-- Decorations can match that title, but floating/pinning requires a separate
-- home window to exist (checked below), otherwise startup floats the home too.
hl.window_rule({
    name = "zoom-audio-notification",
    match = { class = "^[Zz]oom$", title = "^Zoom Workplace$" },
    border_size = 0,
    rounding = 0,
    no_shadow = true,
    no_blur = true,
})

-- Use monitor-local logical dimensions and the actual reserved panel area.
-- Recheck after Zoom resizes its surfaces, panel changes and monitor hotplug.
local zoom_position = dofile(hyprdir .. "/zoom-overlay-position.lua")
local function place_zoom_overlays()
    local windows = hl.get_windows() or {}
    local toolbars = {}
    local homes = {}
    for _, w in ipairs(windows) do
        if w.mapped and w.class:lower() == "zoom" and w.title:match("^Zoom Workplace .+") then
            homes[w.pid] = w.address
        end
    end
    for _, w in ipairs(windows) do
        if w.mapped and w.class:lower() == "zoom" and w.title == "Zoom Workplace"
            and homes[w.pid] and homes[w.pid] ~= w.address then
            if not w.floating then
                hl.dispatch(hl.dsp.window.float({ window = sel(w), action = "enable" }))
            end
            if not w.pinned then
                hl.dispatch(hl.dsp.window.pin({ window = sel(w), action = "enable" }))
            end
        end
    end
    for _, w in ipairs(windows) do
        if w.mapped and w.floating and w.class:lower() == "zoom"
            and w.title == "as_toolbar" and w.monitor then
            toolbars[w.monitor.name] = w.size
        end
    end
    for _, w in ipairs(windows) do
        if w.mapped and w.floating and w.class:lower() == "zoom" and w.monitor then
            local kind = ({ as_toolbar = "toolbar", as_preview = "preview",
                zoom_linux_float_video_window = "preview" })[w.title]
            if w.title == "Zoom Workplace" and homes[w.pid] ~= nil and homes[w.pid] ~= w.address then
                kind = "toast"
            end
            if kind then
                local x, y = zoom_position(w.monitor, w.size, kind, toolbars[w.monitor.name])
                if math.abs(w.at.x - x) >= 1 or math.abs(w.at.y - y) >= 1 then
                    hl.dispatch(hl.dsp.window.move({ window = sel(w), x = x, y = y }))
                end
            end
        end
    end
end
hl.timer(place_zoom_overlays, { timeout = 500, type = "repeat" })
hl.on("config.reloaded", place_zoom_overlays)

hl.window_rule({
    name  = "spotify",
    match = { class = "^Spotify$" },
    workspace = "10",
})


---------------------
---- KEYBINDINGS ----
---------------------

local function bind(keys, action, opts)
    if not yoga then return hl.bind(mod .. " + " .. keys, action, opts) end
    local act = function()
        yoga_hook("before_bind")   -- Yoga: act on the monitor you were on, not the reserved bottom screen
        if type(action) == "function" then return action() end
        hl.dispatch(action)
    end
    hl.bind(mod .. " + " .. keys, act, opts)
end
local function run(cmd) return hl.dsp.exec_cmd(cmd) end

-- Basics
bind("Return", run(term))
hl.bind("CTRL + SHIFT + Escape", run(term .. " btop"))   -- task manager, like Windows
-- x-www-browser is Debian's; elsewhere the default browser's .desktop entry
bind("w", run([[command -v x-www-browser >/dev/null && exec x-www-browser; exec gtk-launch "$(xdg-settings get default-web-browser)"]]))
bind("e", run("xdg-open ~"))   -- default folder handler (Nemo)
bind("k", run("keepassxc"))
-- T3 Code quits when its window closes, so these hide it instead (its tray icon's
-- Quit and its own close button still quit)
local function close_window()
    if not hide_active_t3code() then hl.dispatch(hl.dsp.window.close()) end
end
bind("q", close_window)
bind("x", close_window)
-- Noctalia's launcher panel (apps; the same key again closes it) and run-launcher.sh (fuzzel) for commands
local function fuzzel(cmd) return run("pkill -x fuzzel || " .. cmd) end
-- yoga.launcher_cmd is set by the Yoga module on the Yoga Book (a launcher the on-screen
-- keyboard can type into); everywhere else it is Noctalia's panel
local function launcher_cmd() return yoga and yoga.launcher_cmd end
bind("d", function()
    hl.dispatch(run(launcher_cmd() or "noctalia msg panel-toggle launcher"))
end)
bind("u", run("fsearch"))

-- Escape dismisses FSearch's main window. Disable the binding everywhere
-- else so other apps and FSearch dialogs keep their normal Escape handling.
local fsearch_escape = hl.bind("Escape", function()
    scratch_toggle("fsearch")
end, { description = "Hide FSearch" })
local function update_fsearch_escape()
    local w = hl.get_active_window()
    fsearch_escape:set_enabled(w ~= nil and app_matches(apps.fsearch, w))
end
hl.on("window.active", update_fsearch_escape)
hl.on("window.title", update_fsearch_escape)
hl.on("window.class", update_fsearch_escape)
update_fsearch_escape()
bind("r", fuzzel(hyprdir .. "/run-launcher.sh"))
-- Clipboard history: Noctalia's clipboard panel
bind("v", function()
    hl.dispatch(run(launcher_cmd() and (launcher_cmd() .. " clipboard") or "noctalia msg panel-toggle clipboard"))
end)
-- Noctalia can only dismiss them all
bind("BackSpace", run("makoctl dismiss || noctalia msg notification-clear-active"))
bind("SHIFT + BackSpace", run("makoctl dismiss -a || noctalia msg notification-clear-active"))
-- Also while locked: pressing it again replaces a lock screen that is stuck
bind("l", run("~/scripts/lock.sh --relock"), { locked = true })
bind("SHIFT + r", hl.dsp.reload_config())
bind("SHIFT + q", run("noctalia msg panel-toggle session"))   -- same dialog as the bar's power icon

-- Drag windows with $mod + left mouse button, resize with $mod + right
bind("mouse:272", hl.dsp.window.drag(),   { mouse = true })
bind("mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Focus, move and resize, with the home row or the arrow keys
for _, keys in ipairs({ { left, down, up, right }, { "left", "down", "up", "right" } }) do
    local dirs = { "left", "down", "up", "right" }
    local grow = { { -10, 0 }, { 0, 10 }, { 0, -10 }, { 10, 0 } }
    for i, key in ipairs(keys) do
        bind(key,             hl.dsp.focus({ direction = dirs[i] }))
        bind("SHIFT + " .. key, hl.dsp.window.move({ direction = dirs[i] }))
        if keys[1] == left then
            bind("ALT + " .. key, hl.dsp.window.resize({ x = grow[i][1], y = grow[i][2], relative = true }), { repeating = true })
        end
    end
end

-- Workspaces
for i = 1, 10 do
    local key = i % 10   -- 10 is on the 0 key
    bind(key,              hl.dsp.focus({ workspace = i }))
    bind("SHIFT + " .. key, hl.dsp.window.move({ workspace = i, follow = false }))
end
for _, k in ipairs({ { left, "left" }, { right, "right" } }) do
    local delta = k[2] == "left" and -1 or 1
    for _, key in ipairs(k) do
        bind("CTRL + " .. key,         function() ws_step(delta, false) end)
        bind("CTRL + SHIFT + " .. key, function() ws_step(delta, true) end)
    end
end
bind("SHIFT + greater", hl.dsp.workspace.move({ monitor = "r" }))
bind("SHIFT + less",    hl.dsp.workspace.move({ monitor = "l" }))

-- Layout. Hyprland tiles on its own (no manual splits as on Sway): dwindle by
-- default, and $mod+m switches the current workspace between Hyprland's
-- layouts. $mod+comma groups windows into tabs.
local layouts = { "dwindle", "master", "scrolling" }
local ws_layout = {}   -- workspace id -> layout picked with $mod+m
bind("m", function()
    local ws = hl.get_active_workspace()
    if not ws or not ws.id then return end
    local current = ws_layout[ws.id] or ws.tiled_layout or layouts[1]
    local nxt = layouts[1]
    for i, name in ipairs(layouts) do
        if name == current then nxt = layouts[i % #layouts + 1] end
    end
    ws_layout[ws.id] = nxt
    hl.workspace_rule({ workspace = tostring(ws.id), layout = nxt })
    hl.notification.create({ text = "Layout: " .. nxt, timeout = 1500 })
end)
bind("comma",  hl.dsp.group.toggle())
bind("f",      hl.dsp.window.fullscreen())
bind("SHIFT + space", hl.dsp.window.float({ action = "toggle" }))
-- Swap focus between tiled and floating windows
bind("space", function()
    local w = hl.get_active_window()
    if w and w.floating then
        hl.dispatch(hl.dsp.window.cycle_next({ tiled = true }))
    else
        hl.dispatch(hl.dsp.window.cycle_next({ floating = true }))
    end
end)

-- Scratchpad: a special workspace shown over the current one
-- Toggles: a window in the scratchpad comes back to the workspace underneath, any other goes in
-- T3 Code goes to its own special workspace, where its tray icon and button look for it
local scratchpad_move = run([[
  if [ "$(hyprctl -j activewindow | jq -r '.workspace.name')" = "special:scratchpad" ]; then
    ws=$(hyprctl -j monitors | jq '.[] | select(.focused) | .activeWorkspace.id')
    hyprctl -q dispatch "hl.dsp.window.move({ workspace = $ws })"
  else
    hyprctl -q dispatch 'hl.dsp.window.move({ workspace = "special:scratchpad", follow = false })'
  fi]])
bind("SHIFT + minus", function()
    if not hide_active_t3code() then hl.dispatch(scratchpad_move) end
end)
bind("CTRL + minus",  hl.dsp.workspace.toggle_special("scratchpad"))
-- Pick any window (scratchpad included) from a list
bind("minus", function()   -- Noctalia's launcher, windows provider (fuzzel's list on the Yoga while its keyboard is up)
    hl.dispatch(run(launcher_cmd() and (launcher_cmd() .. " winlist") or "noctalia msg panel-toggle launcher /win"))
end)
bind("Tab", function()   -- Noctalia's switcher overlay (fuzzel's list on the Yoga while its keyboard is up)
    hl.dispatch(run(launcher_cmd() and (launcher_cmd() .. " windows") or "noctalia msg window-switcher"))
end)

-- Media and brightness keys, also while locked
local media = {
    XF86AudioRaiseVolume  = "pactl set-sink-volume @DEFAULT_SINK@ +5%",
    XF86AudioLowerVolume  = "pactl set-sink-volume @DEFAULT_SINK@ -5%",
    XF86AudioMute         = "pactl set-sink-mute @DEFAULT_SINK@ toggle",
    XF86AudioMicMute      = "pactl set-source-mute @DEFAULT_SOURCE@ toggle",
    -- On the Yoga: every backlight at once (one per panel), through brightness.sh
    XF86MonBrightnessUp   = yoga and (hyprdir .. "/brightness.sh up") or "brightnessctl set +5%",
    XF86MonBrightnessDown = yoga and (hyprdir .. "/brightness.sh down") or "brightnessctl set 5%-",
    XF86AudioPlay         = "playerctl play-pause",
    XF86AudioNext         = "playerctl next",
    XF86AudioPrev         = "playerctl previous",
}
for key, cmd in pairs(media) do
    local repeating = key:find("Volume") ~= nil or key:find("Brightness") ~= nil
    hl.bind(key, run(cmd), { locked = true, repeating = repeating })
end

-- Screenshots (area, window, screen) to ~/images/screenshots and the clipboard
local shot = [[grimblast copysave %s "$(xdg-user-dir PICTURES)/screenshots/Screenshot_from_$(date +%%Y-%%m-%%d_%%H-%%M-%%S).png"]]
hl.bind("Print",         run(shot:format("area")))
hl.bind("SHIFT + Print", run(shot:format("active")))
hl.bind("CTRL + Print",  run(shot:format("output")))

-- Record a region (press again to stop) and copy a region's text (scripts/capture.sh)
hl.bind("SUPER + Print",         run("~/scripts/capture.sh record"))
hl.bind("SUPER + SHIFT + Print", run("~/scripts/capture.sh ocr"))

-- Laptop lid (lid_changed, MONITORS)
hl.bind("switch:on:Lid Switch",  function() lid_changed(true) end,  { locked = true })
hl.bind("switch:off:Lid Switch", function() lid_changed(false) end, { locked = true })

-- Yoga Book touch UX: hyprgrass gestures (a plugin built with hyprpm), the
-- on-screen keyboard and the rescue bind (SUPER+CTRL+SHIFT+Escape unloads
-- every plugin and reloads). The Yoga module loads yoga/hypr/touch.lua here, last,
-- once everything it binds to exists, in a pcall so a mistake there can't break
-- this file; it does nothing without the Yoga's touchscreen. Notes:
-- yoga/docs/touch-ux.md.
yoga_hook("start")

-- Elsewhere (the desk): hyprgrass gestures on Inkwire's tablet touchscreen, in a pcall
-- like the Yoga's. Notes at the top of inkwire-touch.lua.
if not yoga then
    local ok, err = pcall(function()
        assert(loadfile(hyprdir .. "/inkwire-touch.lua"))({ ws_step = ws_step })
    end)
    if not ok then pcall(hl.notification.create, { text = "inkwire-touch.lua: " .. tostring(err), timeout = 8000 }) end
end
