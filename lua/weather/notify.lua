local M = {}

--- Format a weather alert message.
---@param weather table
---@return string
function M.format_weather(weather)
	local icon = weather.condition_icon and (weather.condition_icon .. " ") or ""
	local description = weather.description or "Weather alert"
	local temp = weather.temp and (" · " .. weather.temp) or ""
	return icon .. description .. temp
end

--- Format an earthquake alert message.
---@param event table
---@return string
function M.format_quake(event)
	local parts = {
		string.format("M%.1f", tonumber(event.magnitude) or 0),
		event.place or "Unknown location",
	}
	if type(event.depth) == "number" then
		parts[#parts + 1] = string.format("%.0f km deep", event.depth)
	end
	if type(event.time) == "number" then
		parts[#parts + 1] = os.date("%H:%M", math.floor(event.time / 1000))
	end
	return table.concat(parts, " · ")
end

local function send(message, level, title)
	vim.notify(message, level or vim.log.levels.WARN, { title = title or "Weather" })
end

--- Format changed errors as one notification body. Identical messages are collapsed.
---@param errors table|nil
---@return string|nil
function M.format_errors(errors)
	if type(errors) ~= "table" then
		return nil
	end
	local sources = {}
	for source, err in pairs(errors) do
		if type(err) == "string" and err ~= "" then
			sources[#sources + 1] = source
		end
	end
	table.sort(sources)
	local seen = {}
	local parts = {}
	for _, source in ipairs(sources) do
		local err = errors[source]
		if not seen[err] then
			seen[err] = true
			parts[#parts + 1] = err
		end
	end
	if #parts == 0 then
		return nil
	end
	return table.concat(parts, "\n")
end

local function state_key(event)
	if type(event.id) == "string" and event.id ~= "" then
		return event.id
	end
	return tostring(event.time) .. ":" .. tostring(event.magnitude) .. ":" .. tostring(event.place)
end

--- Attach alert notifications to a weather core instance.
--- Replaces any previous notification subscription on that instance.
---@param weather table
function M.attach(weather)
	if type(weather) ~= "table" or type(weather.subscribe) ~= "function" then
		return
	end

	if type(weather.unsubscribe) == "function" then
		weather:unsubscribe("weather.notify")
	end

	local config = weather.config or {}
	local alerts = config.alerts or {}
	local weather_alert_cfg = alerts.weather or {}
	local quake_alert_cfg = alerts.earthquakes or {}
	local error_alert_cfg = alerts.errors or {}
	local weather_threshold = tonumber(weather_alert_cfg.min_severity) or 2
	local quake_min_magnitude = tonumber(quake_alert_cfg.minimum_magnitude) or 5.0
	local error_alerts_enabled = error_alert_cfg.enabled == true

	local seen_quakes = {}
	local seen_errors = {}
	local last_weather_key = nil

	local function seed(state)
		if type(state.earthquakes) == "table" then
			for _, event in ipairs(state.earthquakes) do
				seen_quakes[state_key(event)] = true
			end
		end
		if type(state.errors) == "table" then
			for source, err in pairs(state.errors) do
				seen_errors[source] = err
			end
		end
	end

	local current_state = type(weather.get) == "function" and weather:get() or nil
	if type(current_state) == "table" then
		seed(current_state)
	end

	-- subscribe() invokes the callback immediately with cached state. Ignore that
	-- call so stale cached weather does not alert; the next fresh fetch can alert.
	local attaching = true
	weather:subscribe("weather.notify", function(state)
		if attaching then
			return
		end

		-- Errors: background popups are opt-in; the panel and statusline always show them.
		if error_alerts_enabled and type(state.errors) == "table" then
			for _, source in ipairs({ "location", "meteo", "usgs" }) do
				local err = state.errors[source]
				if err == nil then
					seen_errors[source] = nil
				elseif seen_errors[source] ~= err then
					seen_errors[source] = err
					send(tostring(err), vim.log.levels.ERROR, "Weather Error")
				end
			end
		end

		-- Weather alerts: only when enabled and condition becomes notable/severe.
		local current = state.weather
		if weather_alert_cfg.enabled and type(current) == "table" then
			local severity = tonumber(current.severity) or 1
			if severity >= weather_threshold then
				local key = tostring(current.weather_code) .. ":" .. tostring(current.severity)
				if last_weather_key ~= key then
					last_weather_key = key
					local title = current.city and ("Weather Alert — " .. current.city) or "Weather Alert"
					send(M.format_weather(current), vim.log.levels.WARN, title)
				end
			else
				last_weather_key = nil
			end
		end

		-- Earthquake alerts: notify once per event id, combining bursts into one summary.
		if quake_alert_cfg.enabled and type(state.earthquakes) == "table" then
			local new_events = {}
			for _, event in ipairs(state.earthquakes) do
				local key = state_key(event)
				if not seen_quakes[key] then
					local magnitude = tonumber(event.magnitude) or 0
					if magnitude >= quake_min_magnitude then
						seen_quakes[key] = true
						new_events[#new_events + 1] = event
					end
				end
			end
			if #new_events == 1 then
				local event = new_events[1]
				local level = (tonumber(event.magnitude) or 0) >= 6.0 and vim.log.levels.ERROR
					or vim.log.levels.WARN
				send(M.format_quake(event), level, "Earthquake Alert")
			elseif #new_events > 1 then
				local strongest = new_events[1]
				for index = 2, #new_events do
					if (tonumber(new_events[index].magnitude) or 0) > (tonumber(strongest.magnitude) or 0) then
						strongest = new_events[index]
					end
				end
				local level = (tonumber(strongest.magnitude) or 0) >= 6.0 and vim.log.levels.ERROR
					or vim.log.levels.WARN
				local message = string.format(
					"%d new earthquakes · strongest: %s",
					#new_events,
					M.format_quake(strongest)
				)
				send(message, level, string.format("Earthquake Alert — %d new", #new_events))
			end
		end
	end)
	attaching = false
end

--- Compatibility helper from v1. Setup starts notifications automatically now.
---@return table M
function M.start()
	require("weather"):ensure_started()
	return M
end

return M
