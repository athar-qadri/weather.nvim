local Core = require("weather.core")

local core = Core.new()

--- Public weather.nvim module. Methods work with both `module.method()` and
--- `module:method()` call styles for backwards compatibility.
local M = {}

M._core = core

--- Configure the plugin and start updates. Safe to call again to merge config.
---@param a table|nil
---@param b table|nil
---@return table M
function M.setup(a, b)
	local opts
	if a == M then
		opts = b
	else
		opts = a
	end
	core:setup(opts or {})
	return M
end

--- Start with defaults if setup was not called yet.
---@return table M
function M.ensure_started()
	core:ensure_started()
	return M
end

--- Trigger a manual refresh.
---@param a table|nil
---@param b table|nil
---@return boolean started
function M.refresh(a, b)
	local opts = a == M and b or a
	return core:refresh(opts)
end

--- Backwards-compatible alias for refresh().
function M.update_source_data()
	return core:refresh()
end

--- Stop timers and background updates.
function M.stop()
	core:stop()
end

--- Latest state snapshot: { weather, earthquakes, location, errors }.
---@return table
function M.get()
	return core:get()
end

--- Copy of active config.
---@return table
function M.get_config()
	return core:get_config()
end

--- Subscribe to state updates.
---@param a string
---@param b function
---@param c function|nil
function M.subscribe(a, b, c)
	if a == M then
		core:subscribe(b, c)
	else
		core:subscribe(a, b)
	end
end

--- Remove a subscription.
---@param a string
---@param b string|nil
function M.unsubscribe(a, b)
	if a == M then
		core:unsubscribe(b)
	else
		core:unsubscribe(a)
	end
end

--- Set a fixed location for this session.
---@param a number
---@param b number
---@param c number|nil
---@return boolean ok
---@return string|nil err
function M.set_location(a, b, c)
	local lat, lon
	if a == M then
		lat, lon = b, c
	else
		lat, lon = a, b
	end
	return core:set_location(lat, lon)
end

--- Switch back to IP-based location detection.
function M.use_ip_location()
	core:use_ip_location()
end

M.version = "2.0.0"

return setmetatable(M, {
	__index = function(_, key)
		return core[key]
	end,
})
