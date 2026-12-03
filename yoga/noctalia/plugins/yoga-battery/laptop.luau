--!nonstrict
-- The laptop's battery as a single glyph, no bar or number (the percentage and state
-- are in the tooltip): the battery outline fills in quarters with the level, shows a
-- bolt while charging, a plain plug while on the charger but not charging (Full, or
-- held at a charge limit; Tabler's battery-plugged draws off-centre), and an
-- exclamation mark at critical_threshold. It goes pink at
-- low_threshold and red at critical_threshold unless it is charging.
-- Click is bound in the host config (opens the control center's Power tab).
-- Hidden on a machine without a battery. Drawn from the poller's "laptop" snapshot.

local SNAPSHOT_KEY = "laptop"

local snapshot = noctalia.state.get(SNAPSHOT_KEY) or {}

-- The outline's fill in quarters: battery-4 above 87%, ..., empty (battery) at 12% or less
local function levelGlyph(level)
	local quarters = math.clamp(math.floor((level + 12) / 25), 0, 4)
	return quarters == 0 and "battery" or `battery-{quarters}`
end

local function render()
	local level = snapshot.level
	if level == nil then
		barWidget.setVisible(false)
		return
	end
	barWidget.setVisible(true)

	local status = snapshot.status or ""
	local charging = status == "Charging"
	local low = tonumber(noctalia.getConfig("low_threshold")) or 20
	local critical = tonumber(noctalia.getConfig("critical_threshold")) or 10
	local isCritical = not charging and level <= critical
	local isLow = not charging and level <= low
	local color = isCritical and "error" or (isLow and "primary" or "#ffffff")

	local glyph
	if charging then
		glyph = "battery-charging"
	elseif status == "Full" or status == "Not charging" then
		glyph = "plug"
	elseif isCritical then
		glyph = "battery-exclamation"
	else
		glyph = levelGlyph(level)
	end
	barWidget.render(ui.glyph({ name = glyph, color = color }))
	barWidget.setTooltip({
		{ key = "Battery", value = `{level}%` },
		{ key = "Status", value = status ~= "" and status or noctalia.tr("tooltip.unknown") },
	})
end

noctalia.state.watch(SNAPSHOT_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

render()
