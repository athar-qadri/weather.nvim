local weather = require("weather")

local M = {}

local next_id = 0

local function default_formatter(data)
	if not data then
		return nil
	end
	return (data.condition_icon or "🌡️") .. " " .. (data.temp or "--")
end

--- Create a lualine component fed by weather.nvim.
---@param formatter fun(weather: table): string|nil
---@param alt_icons table|nil Override `pending` and/or `error` icons.
---@return fun(): string component
function M.custom(formatter, alt_icons)
	local icons = vim.tbl_extend("force", {
		pending = "⏳",
		error = "❌",
	}, alt_icons or {})

	next_id = next_id + 1
	local subscription_id = "lualine:" .. tostring(next_id)
	local text = icons.pending
	local subscribed = false

	local function subscribe()
		if subscribed then
			return
		end
		subscribed = true
		weather:ensure_started()
		weather:subscribe(subscription_id, function(state)
			if state.errors and (state.errors.meteo or state.errors.location) then
				text = icons.error
			elseif state.weather then
				local ok, output = pcall(formatter, state.weather)
				if ok and type(output) == "string" then
					text = output
				end
			end
			vim.schedule(function()
				pcall(vim.cmd, "redrawstatus")
			end)
		end)
	end

	return function()
		subscribe()
		return text
	end
end

--- Default component: condition icon + current temperature.
---@param alt_icons table|nil
---@return fun(): string
function M.default_c(alt_icons)
	return M.custom(default_formatter, alt_icons)
end

return M
