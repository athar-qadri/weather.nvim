local Config = require("weather.config")
local Data = require("weather.data")
local location = require("weather.location")

local Core = {}
Core.__index = Core

local IP_LOCATION_TTL = 6 * 60 * 60 -- 6 hours

--- Create a new weather core instance.
---@param opts { _state_path?: string }|nil
---@return table
function Core.new(opts)
	opts = opts or {}
	local self = setmetatable({
		config = Config.defaults(),
		_data = Data.new(opts._state_path),
		state = {
			weather = nil,
			earthquakes = {},
			location = nil,
			errors = {},
		},
		subscribers = {},
		_timer = nil,
		_started = false,
		_refreshing = false,
		_queued = false,
		_complete_callbacks = {},
		_queued_callbacks = {},
		_warnings_shown = {},
	}, Core)

	-- Show the last successful weather immediately on startup.
	local cached_weather = self._data:get_cache("last_weather")
	if type(cached_weather) == "table" then
		self.state.weather = cached_weather
	end
	local cached_quakes = self._data:get_cache("last_earthquakes")
	if type(cached_quakes) == "table" then
		self.state.earthquakes = cached_quakes
	end

	return self
end

function Core:_warn(warnings)
	for _, warning in ipairs(warnings or {}) do
		if not self._warnings_shown[warning] then
			self._warnings_shown[warning] = true
			vim.schedule(function()
				vim.notify("weather.nvim: " .. warning, vim.log.levels.WARN)
			end)
		end
	end
end

--- Configure the plugin and start periodic updates. Safe to call again to merge config.
---@param partial table|nil
---@return table self
function Core:setup(partial)
	local config, warnings = Config.merge(self.config, partial or {})
	self.config = config
	self:_warn(warnings)
	self:_attach_notifier()
	self._started = true
	self:_restart_timer()
	self:refresh()
	return self
end

--- Start with defaults if setup has not been called yet.
---@return table self
function Core:ensure_started()
	if not self._started then
		self:setup({})
	end
	return self
end

--- Stop timers and background updates.
function Core:stop()
	self._started = false
	if self._timer then
		pcall(self._timer.stop, self._timer)
		pcall(self._timer.close, self._timer)
		self._timer = nil
	end
end

function Core:_restart_timer()
	local interval = self.config.update_interval
	if not self._timer then
		local uv = vim.uv or vim.loop
		self._timer = uv.new_timer()
	end
	self._timer:stop()
	self._timer:start(interval, interval, function()
		vim.schedule(function()
			if self._started then
				self:refresh()
			end
		end)
	end)
end

function Core:_attach_notifier()
	local ok, notifier = pcall(require, "weather.notify")
	if ok and type(notifier.attach) == "function" then
		notifier.attach(self)
	end
end

--- Subscribe to state updates. Calling with an existing id replaces it.
---@param id string
---@param callback fun(state: table)
function Core:subscribe(id, callback)
	assert(type(id) == "string" and id ~= "", "Subscription id must be a non-empty string")
	assert(type(callback) == "function", "Callback must be a function")
	self.subscribers[id] = callback
	local state = self.state
	if state.weather or state.location or next(state.earthquakes) or next(state.errors) then
		pcall(callback, state)
	end
end

---@param id string
function Core:unsubscribe(id)
	self.subscribers[id] = nil
end

--- Return the latest state snapshot.
---@return table
function Core:get()
	return self.state
end

--- Return a copy of the active config.
---@return table
function Core:get_config()
	return vim.deepcopy(self.config)
end

function Core:_publish()
	for id, callback in pairs(self.subscribers) do
		local ok, err = pcall(callback, self.state)
		if not ok then
			vim.schedule(function()
				vim.notify(
					"weather.nvim: subscriber '" .. tostring(id) .. "' failed: " .. tostring(err),
					vim.log.levels.ERROR
				)
			end)
		end
	end
end

function Core:_last_query_time(source)
	local last = self._data:get_last_query_time(source)
	if not last then
		last = os.time()
		self._data:set_last_query_time(source, last)
	end
	return last
end

function Core:_resolve_location(callback)
	local config = self.config

	if config.location then
		local explicit = config.location
		local cache_key = string.format("revgeo:%s,%s", tostring(explicit.lat), tostring(explicit.lon))
		local cached = self._data:get_cache(cache_key)
		local resolved = {
			lat = explicit.lat,
			lon = explicit.lon,
			source = "manual",
		}
		if type(cached) == "table" then
			resolved.city = cached.city
			resolved.name = cached.name or cached.city
			resolved.suburb = cached.suburb
			resolved.country = cached.country
			callback(resolved)
			return
		end

		-- Never block weather data on reverse geocoding. Resolve place name in the
		-- background and update subscribers when it arrives.
		callback(resolved)
		location.reverse(explicit.lat, explicit.lon, { timeout = config.timeout }, function(err, place)
			if err or not place then
				return
			end
			self._data:set_cache(cache_key, place)

			local current = self.config.location
			if not current or current.lat ~= explicit.lat or current.lon ~= explicit.lon then
				return
			end

			resolved.city = place.city
			resolved.name = place.name or place.city
			resolved.suburb = place.suburb
			resolved.country = place.country

			local current_location = self.state.location
			if current_location and current_location.lat == explicit.lat and current_location.lon == explicit.lon then
				current_location.city = place.city
				current_location.name = place.name or place.city
				current_location.suburb = place.suburb
				current_location.country = place.country
			end

			local weather = self.state.weather
			if weather and weather.latitude == explicit.lat and weather.longitude == explicit.lon then
				weather.city = place.city
				weather.country = place.country
				self:_publish()
			end
		end)
		return
	end

	local cached_ip = self._data:get_cache("ip_location")
	if
		type(cached_ip) == "table"
		and type(cached_ip.location) == "table"
		and type(cached_ip.fetched_at) == "number"
		and os.time() - cached_ip.fetched_at < IP_LOCATION_TTL
	then
		callback(cached_ip.location)
		return
	end

	location.ip_lookup({ timeout = config.timeout }, function(err, resolved)
		if not err and resolved then
			self._data:set_cache("ip_location", {
				fetched_at = os.time(),
				location = resolved,
			})
			callback(resolved)
			return
		end
		-- Fall back to a stale cached IP location if one exists.
		if type(cached_ip) == "table" and type(cached_ip.location) == "table" then
			callback(cached_ip.location)
			return
		end
		callback(nil, err or "Could not determine location")
	end)
end

function Core:_fetch_weather(resolved_location, done)
	local last = self:_last_query_time("meteo")
	require("weather.sources.meteo").fetch({
		location = resolved_location,
		config = self.config,
		last_query_time = last,
		callback = function(result)
			if result.ok then
				local now = os.time()
				result.data.fetched_at = now
				self.state.weather = result.data
				self.state.errors.meteo = nil
				self._data:set_last_query_time("meteo", now, true)
				self._data:set_cache("last_weather", result.data, true)
				self._data:save()
			else
				self.state.errors.meteo = result.error or "Weather request failed"
			end
			self:_publish()
			done()
		end,
	})
end

function Core:_fetch_earthquakes(resolved_location, done)
	local last = self:_last_query_time("usgs")
	require("weather.sources.usgs").fetch({
		location = resolved_location,
		config = self.config,
		last_query_time = last,
		callback = function(result)
			if result.ok then
				local now = os.time()
				self.state.earthquakes = result.data or {}
				self.state.earthquakes_at = now
				self.state.errors.usgs = nil
				self._data:set_last_query_time("usgs", now, true)
				self._data:set_cache("last_earthquakes", self.state.earthquakes, true)
				self._data:save()
			else
				self.state.errors.usgs = result.error or "Earthquake request failed"
			end
			self:_publish()
			done()
		end,
	})
end

function Core:_finish_refresh()
	self._refreshing = false

	local callbacks = self._complete_callbacks or {}
	self._complete_callbacks = {}
	for _, callback in ipairs(callbacks) do
		local ok, err = pcall(callback, self.state)
		if not ok then
			vim.schedule(function()
				vim.notify(
					"weather.nvim: refresh callback failed: " .. tostring(err),
					vim.log.levels.ERROR
				)
			end)
		end
	end

	if self._queued then
		self._queued = false
		local queued_callbacks = self._queued_callbacks or {}
		self._queued_callbacks = {}
		if self._refreshing then
			-- A completion callback already started another refresh.
			for _, callback in ipairs(queued_callbacks) do
				self._complete_callbacks[#self._complete_callbacks + 1] = callback
			end
		elseif self._started then
			self:refresh({ _callbacks = queued_callbacks })
		end
	end
end

--- Fetch fresh weather and earthquake data now.
---@param opts { on_complete?: fun(state: table) }|nil
---@return boolean started
function Core:refresh(opts)
	opts = type(opts) == "table" and opts or {}
	local callbacks = {}
	if type(opts.on_complete) == "function" then
		callbacks[#callbacks + 1] = opts.on_complete
	end
	if type(opts._callbacks) == "table" then
		for _, callback in ipairs(opts._callbacks) do
			callbacks[#callbacks + 1] = callback
		end
	end

	if self._refreshing then
		self._queued = true
		for _, callback in ipairs(callbacks) do
			self._queued_callbacks[#self._queued_callbacks + 1] = callback
		end
		return false
	end
	self._refreshing = true
	self._complete_callbacks = callbacks

	self:_resolve_location(function(resolved_location, loc_err)
		if not resolved_location then
			self.state.errors.location = loc_err or "Could not determine location"
			self:_publish()
			self:_finish_refresh()
			return
		end

		self.state.errors.location = nil
		self.state.location = resolved_location

		local pending = 0
		if self.config.sources.weather then
			pending = pending + 1
		end
		if self.config.sources.earthquakes then
			pending = pending + 1
		end
		if pending == 0 then
			self:_finish_refresh()
			return
		end

		local function done()
			pending = pending - 1
			if pending <= 0 then
				self:_finish_refresh()
			end
		end

		if self.config.sources.weather then
			self:_fetch_weather(resolved_location, done)
		end
		if self.config.sources.earthquakes then
			self:_fetch_earthquakes(resolved_location, done)
		end
	end)

	return true
end

--- Set a fixed location (session only; configure `location` for persistence).
---@param lat number
---@param lon number
---@return boolean ok
---@return string|nil err
function Core:set_location(lat, lon)
	lat = tonumber(lat)
	lon = tonumber(lon)
	if not lat or not lon then
		return false, "Latitude and longitude must be numbers"
	end
	if lat < -90 or lat > 90 then
		return false, "Latitude must be between -90 and 90"
	end
	if lon < -180 or lon > 180 then
		return false, "Longitude must be between -180 and 180"
	end
	self.config.location = { lat = lat, lon = lon }
	self:_attach_notifier()
	self._started = true
	self:_restart_timer()
	self:refresh()
	return true, nil
end

--- Switch back to automatic IP-based location detection.
function Core:use_ip_location()
	self.config.location = nil
	self._data:set_cache("ip_location", nil)
	self:_attach_notifier()
	self._started = true
	self:_restart_timer()
	self:refresh()
end

return Core
