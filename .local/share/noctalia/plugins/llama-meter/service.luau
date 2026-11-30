--!nonstrict
-- Polls the llama.cpp router once a second and publishes a snapshot under "llama" for
-- the bar widgets. /metrics is read-only on this llama.cpp build. Avoid /slots,
-- which resets the model's idle timer and can wake a sleeping worker.

local SNAPSHOT_KEY = "llama"
local FAILS_BEFORE_HIDING = 3 -- failed polls in a row before the meter disappears
local STALE_MS = 5000 -- noctalia.http has no timeout: give up on a poll after this
local DOWN_POLL_MS = 10000 -- once hidden by failures, retry this often (each failure logs a warning)

-- Poll bookkeeping
local generation = 0 -- bumped per poll; callbacks from an abandoned poll are dropped
local inFlight = false
local startedAt = 0
local fails = 0
local lastSnapshot = nil

-- Rate state
local lastRate = nil -- rate of the last finished request
local lastAt = 0
local idleTok, idleSec -- counters when last seen idle

local function baseUrl()
	local url = noctalia.getConfig("base_url") or "http://127.0.0.1:9931"
	return (url:gsub("/+$", ""))
end

-- The router's API key is read from the file `llama-key` manages (never stored in the plugin or the repo), so
-- every request carries it; re-read on each poll so a rotated key is picked up.
local DEFAULT_KEY_FILE = "~/.local/state/llama-serve/api-key"
local warnedKey = false

local function authHeaders()
	local path = noctalia.getConfig("api_key_file")
	if path == nil or path == "" then
		path = DEFAULT_KEY_FILE
	end
	local ok, body = pcall(function()
		return noctalia.readFile(noctalia.expandPath(path))
	end)
	local key = ok and type(body) == "string" and body:gsub("%s+", "") or ""
	if key == "" then
		if not warnedKey then
			warnedKey = true
			noctalia.warn("llama-meter: could not read the API key from " .. path)
		end
		return nil
	end
	return { "Authorization: Bearer " .. key }
end

local function get(url, callback)
	noctalia.http({ url = url, headers = authHeaders() }, callback)
end

local function publish(snapshot)
	noctalia.state.set(SNAPSHOT_KEY, snapshot)
end

local function hide()
	lastSnapshot = nil
	publish({ visible = false })
end

local function round1(x)
	return math.floor(x * 10 + 0.5) / 10
end

-- Prometheus counters and gauges
local function parseMetrics(body)
	local m = { tok = 0, sec = 0, ptok = 0, psec = 0, busy = 0, rate = 0 }
	for line in (body or ""):gmatch("[^\n]+") do
		local name, value = line:match("^(%S+)%s+(%S+)")
		value = tonumber(value)
		if value ~= nil then
			if name == "llamacpp:tokens_predicted_total" then
				m.tok = value
			elseif name == "llamacpp:tokens_predicted_seconds_total" then
				m.sec = value
			elseif name == "llamacpp:prompt_tokens_total" then
				m.ptok = value
			elseif name == "llamacpp:prompt_seconds_total" then
				m.psec = value
			elseif name == "llamacpp:requests_processing" then
				m.busy = value
			elseif name == "llamacpp:predicted_tokens_seconds" then
				m.rate = value
			end
		end
	end
	return m
end

-- All responses for one poll are in: work out the rates and publish
local function compute(loaded, metrics)
	local now = noctalia.nowMs()
	local busy, generationRate = 0, 0
	local tokTotal, secTotal, ptok, psec = 0, 0, 0, 0
	for _, model in ipairs(loaded) do
		local m = metrics[model]
		if m then
			tokTotal += m.tok
			secTotal += m.sec
			ptok += m.ptok
			psec += m.psec
			busy += m.busy
			generationRate += m.rate
		end
	end

	local avg = secTotal > 0 and round1(tokTotal / secTotal) or nil
	local pavg = psec > 0 and round1(ptok / psec) or nil

	local state, rate, nowLine
	if busy > 0 then
		if generationRate > 0 then
			rate = round1(generationRate)
			state = "generating"
			nowLine = `{rate} t/s`
		else
			state = "prefill"
			nowLine = noctalia.tr("tooltip.prefill")
		end
	else
		-- The counters also catch requests that start and finish between polls.
		if idleSec ~= nil and secTotal > idleSec and tokTotal > idleTok then
			lastRate = round1((tokTotal - idleTok) / (secTotal - idleSec))
			lastAt = now
		end
		idleTok, idleSec = tokTotal, secTotal
		nowLine = noctalia.tr("tooltip.idle")
		local hold = (tonumber(noctalia.getConfig("hold_seconds")) or 15) * 1000
		if lastRate ~= nil and now - lastAt < hold then
			state, rate = "last", lastRate
		else
			state, rate = "idle", avg
		end
	end

	local rows = {
		{ key = noctalia.tr("tooltip.models"), value = table.concat(loaded, ", ") },
		{ key = noctalia.tr("tooltip.now"), value = nowLine },
	}
	if lastRate ~= nil then
		table.insert(rows, { key = noctalia.tr("tooltip.last"), value = `{lastRate} t/s` })
	end
	if avg ~= nil then
		table.insert(rows, { key = noctalia.tr("tooltip.average"), value = `{avg} t/s` })
	end
	if pavg ~= nil then
		table.insert(rows, { key = noctalia.tr("tooltip.prompt"), value = `{pavg} t/s` })
	end
	table.insert(rows, { key = noctalia.tr("tooltip.busy"), value = tostring(busy) })

	lastSnapshot = { visible = true, state = state, rate = rate, rows = rows }
	publish(lastSnapshot)
end

local function failed()
	-- A busy server can miss a poll; keep the last reading up on a brief failure, since
	-- hiding the meter shifts everything beside it
	fails += 1
	idleTok, idleSec = nil, nil
	if fails <= FAILS_BEFORE_HIDING and lastSnapshot ~= nil then
		publish(lastSnapshot)
	else
		hide()
	end
end

local function poll()
	local now = noctalia.nowMs()
	if inFlight and now - startedAt < STALE_MS then
		return
	end
	if fails > FAILS_BEFORE_HIDING and now - startedAt < DOWN_POLL_MS then
		return
	end
	generation += 1
	local mine = generation
	inFlight = true
	startedAt = now
	local base = baseUrl()

	get(base .. "/models", function(res)
		if mine ~= generation then
			return
		end
		local data = res.ok and res.status == 200 and noctalia.json.decode(res.body or "") or nil
		if type(data) ~= "table" or type(data.data) ~= "table" then
			inFlight = false
			failed()
			return
		end
		fails = 0

		local loaded, sleeping = {}, {}
		for _, model in ipairs(data.data) do
			local status = type(model.status) == "table" and model.status.value
			if status == "loaded" then
				table.insert(loaded, model.id)
			elseif status == "sleeping" then
				table.insert(sleeping, model.id)
			end
		end
		if #loaded == 0 then
			inFlight = false
			idleTok, idleSec = nil, nil
			lastRate = nil
			local hasSleeping = #sleeping > 0
			lastSnapshot = { visible = true, state = "standby", rows = {
				{ key = noctalia.tr("tooltip.models"), value = hasSleeping and table.concat(sleeping, ", ") or "—" },
				{ key = noctalia.tr("tooltip.now"), value = noctalia.tr(hasSleeping and "tooltip.sleeping" or "tooltip.no_model") },
			} }
			publish(lastSnapshot)
			return
		end

		-- Wait for every loaded model's metrics before publishing.
		local metrics = {}
		local pending = #loaded
		local function done()
			pending -= 1
			if pending == 0 and mine == generation then
				inFlight = false
				compute(loaded, metrics)
			end
		end
		for _, model in ipairs(loaded) do
			local q = `?model={noctalia.string.urlEncode(model)}&autoload=false`
			get(base .. "/metrics" .. q, function(r)
				metrics[model] = parseMetrics(r.ok and r.status == 200 and r.body or "")
				done()
			end)
		end
	end)
end

-- `noctalia msg plugin blaise/llama-meter:poller all dump` logs the current snapshot
function onIpc(event, _payload)
	if event == "dump" then
		noctalia.log("llama-meter: " .. (noctalia.json.encode(lastSnapshot or { visible = false }) or "?"))
	end
end

noctalia.setUpdateInterval(1000)

function update()
	poll()
end

poll()
