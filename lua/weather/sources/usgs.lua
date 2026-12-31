local http = require("weather.http")

local M = {}

M.URL = "https://earthquake.usgs.gov/fdsnws/event/1/query"

local function utc_iso(epoch)
	return os.date("!%Y-%m-%dT%H:%M:%SZ", epoch)
end

--- Build the USGS query parameters.
---@param location table
---@param config table
---@param last_time number|nil epoch seconds
---@param now number|nil epoch seconds
---@return table
function M.build_params(location, config, last_time, now)
	now = now or os.time()
	local start_time = last_time or now
	if start_time >= now then
		start_time = now - 1
	end
	local quake = config.alerts.earthquakes
	return {
		format = "geojson",
		orderby = "time",
		starttime = utc_iso(start_time),
		endtime = utc_iso(now),
		minmagnitude = quake.minimum_magnitude,
		latitude = location.lat,
		longitude = location.lon,
		maxradiuskm = quake.radius_km,
	}
end

--- Parse a USGS GeoJSON response into a list of earthquake events.
---@param payload table|nil
---@return table[]|nil events
---@return string|nil err
function M.parse(payload)
	if type(payload) ~= "table" then
		return nil, "Invalid earthquake response"
	end
	if payload.error then
		return nil, payload.reason or "Earthquake API error"
	end

	local features = payload.features
	if type(features) ~= "table" then
		return {}, nil
	end

	local events = {}
	for _, feature in ipairs(features) do
		local properties = type(feature.properties) == "table" and feature.properties or {}
		local geometry = type(feature.geometry) == "table" and feature.geometry or {}
		local coordinates = type(geometry.coordinates) == "table" and geometry.coordinates or {}
		local magnitude = tonumber(properties.mag)
		local time = tonumber(properties.time)
		if magnitude and time then
			events[#events + 1] = {
				id = feature.id or tostring(time) .. ":" .. tostring(magnitude),
				magnitude = magnitude,
				place = properties.place or "Unknown location",
				time = time,
				url = properties.url,
				latitude = tonumber(coordinates[2]),
				longitude = tonumber(coordinates[1]),
				depth = tonumber(coordinates[3]),
				tsunami = properties.tsunami == 1,
			}
		end
	end

	return events, nil
end

--- Fetch and parse earthquakes for a location.
---@param args { location: table, config: table, last_query_time: number|nil, callback: fun(result: table) }
function M.fetch(args)
	local params = M.build_params(args.location, args.config, args.last_query_time)
	http.get_json(M.URL, params, { timeout = args.config.timeout }, function(err, payload)
		if err then
			args.callback({ ok = false, error = err })
			return
		end
		local ok, events, parse_err = pcall(M.parse, payload)
		if not ok then
			args.callback({ ok = false, error = "Failed to parse earthquake data: " .. tostring(events) })
			return
		end
		if not events then
			args.callback({ ok = false, error = parse_err or "Failed to parse earthquake data" })
			return
		end
		args.callback({ ok = true, data = events })
	end)
end

return M
