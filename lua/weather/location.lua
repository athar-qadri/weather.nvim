local http = require("weather.http")

local M = {}

-- ipwho.is is free and HTTPS; no API key needed.
M.IP_URL = "https://ipwho.is/"
M.REVERSE_URL = "https://nominatim.openstreetmap.org/reverse"

--- Extract a location from an ipwho.is payload.
---@param payload table|nil
---@return table|nil location
---@return string|nil err
function M.parse_ip(payload)
	if type(payload) ~= "table" then
		return nil, "Invalid location response"
	end
	if payload.success == false then
		return nil, tostring(payload.message or "IP location lookup failed")
	end
	local lat = tonumber(payload.latitude)
	local lon = tonumber(payload.longitude)
	if not lat or not lon or lat < -90 or lat > 90 or lon < -180 or lon > 180 then
		return nil, "IP location response did not include valid coordinates"
	end
	local city = vim.trim(tostring(payload.city or ""))
	if city == "" then
		city = vim.trim(tostring(payload.region or payload.country or ""))
	end
	if city == "" then
		city = nil
	end
	return {
		lat = lat,
		lon = lon,
		city = city,
		region = payload.region,
		country = payload.country,
		name = city,
		source = "ip",
	}, nil
end

--- Extract a place name from a Nominatim reverse geocode payload.
---@param payload table|nil
---@return table|nil place
function M.parse_reverse(payload)
	if type(payload) ~= "table" or type(payload.address) ~= "table" then
		return nil
	end
	local address = payload.address
	local function clean(value)
		if type(value) ~= "string" then
			return nil
		end
		value = vim.trim(value)
		return value ~= "" and value or nil
	end
	local city = clean(address.city)
		or clean(address.town)
		or clean(address.village)
		or clean(address.municipality)
		or clean(address.county)
		or clean(address.state)
		or clean(address.country)
	return {
		name = city,
		city = city,
		suburb = clean(address.suburb),
		country = clean(address.country),
	}
end

--- Look up approximate location from the current IP address.
---@param opts table|nil
---@param callback fun(err: string|nil, location: table|nil)
function M.ip_lookup(opts, callback)
	opts = opts or {}
	http.get_json(M.IP_URL, nil, opts, function(err, data)
		if err then
			callback(err, nil)
			return
		end
		local location, parse_err = M.parse_ip(data)
		callback(parse_err, location)
	end)
end

--- Reverse geocode coordinates to a place name. Best-effort; failures are non-fatal.
---@param lat number
---@param lon number
---@param opts table|nil
---@param callback fun(err: string|nil, place: table|nil)
function M.reverse(lat, lon, opts, callback)
	opts = opts or {}
	http.get_json(M.REVERSE_URL, {
		format = "json",
		lat = lat,
		lon = lon,
		zoom = 10,
		addressdetails = 1,
		["accept-language"] = "en",
	}, opts, function(err, data)
		if err then
			callback(err, nil)
			return
		end
		callback(nil, M.parse_reverse(data))
	end)
end

return M
