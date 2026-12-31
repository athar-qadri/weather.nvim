local M = {}

local function display_width(text)
	return vim.fn.strdisplaywidth(text)
end

local function short_temp(value)
	if type(value) ~= "number" then
		return "--"
	end
	return string.format("%.0f°", value)
end

local function day_label(date, index)
	if index == 1 then
		return "Today"
	end
	if index == 2 then
		return "Tomorrow"
	end
	if type(date) == "string" then
		local year, month, day = date:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)")
		if year then
			local timestamp = os.time({
				year = tonumber(year),
				month = tonumber(month),
				day = tonumber(day),
				hour = 12,
			})
			if timestamp then
				return os.date("%a", timestamp)
			end
		end
	end
	return "Day " .. tostring(index)
end

local function truncate(text, max_len)
	text = tostring(text or "")
	if #text > max_len then
		return text:sub(1, max_len)
	end
	return text
end

--- Render the weather panel as lines of text.
---@param state table|nil
---@param config table|nil
---@return string[]
function M.render(state, config)
	local lines = {}
	state = state or {}
	config = config or {}

	local weather = state.weather
	if type(weather) ~= "table" then
		lines[#lines + 1] = "Fetching weather data..."
		lines[#lines + 1] = ""
		local err = state.errors and (state.errors.location or state.errors.meteo)
		if err then
			lines[#lines + 1] = "! " .. truncate(err, 60)
		end
		lines[#lines + 1] = "Press r to retry · q to close"
		return lines
	end

	local unit = weather.unit or "°C"
	local icon = weather.condition_icon or "?"
	local place = weather.city
	if place and weather.country then
		place = place .. ", " .. weather.country
	end
	if place then
		lines[#lines + 1] = place
	end
	lines[#lines + 1] = string.format("%s  %s", icon, weather.description or "Weather")

	local feels = weather.apparent_temp and ("Feels like " .. weather.apparent_temp) or nil
	lines[#lines + 1] = string.format(
		"%s%s",
		weather.temp or "--",
		feels and ("  ·  " .. feels) or ""
	)

	local details = {}
	if type(weather.humidity) == "number" then
		details[#details + 1] = string.format("Humidity %d%%", math.floor(weather.humidity + 0.5))
	end
	if type(weather.wind_speed) == "number" then
		details[#details + 1] = string.format("Wind %.0f %s", weather.wind_speed, weather.wind_unit or "")
	end
	if type(weather.precip_probability) == "number" then
		details[#details + 1] = string.format("Rain %d%%", math.floor(weather.precip_probability + 0.5))
	end
	if #details > 0 then
		lines[#lines + 1] = table.concat(details, "  ·  ")
	end

	local hilo = {}
	if type(weather.high) == "number" then
		hilo[#hilo + 1] = "H " .. string.format("%.1f%s", weather.high, unit)
	end
	if type(weather.low) == "number" then
		hilo[#hilo + 1] = "L " .. string.format("%.1f%s", weather.low, unit)
	end
	if type(weather.sunrise) == "string" and #weather.sunrise >= 16 then
		hilo[#hilo + 1] = "↑ " .. weather.sunrise:sub(12, 16)
	end
	if type(weather.sunset) == "string" and #weather.sunset >= 16 then
		hilo[#hilo + 1] = "↓ " .. weather.sunset:sub(12, 16)
	end
	if #hilo > 0 then
		lines[#lines + 1] = table.concat(hilo, "  ·  ")
	end

	local daily = type(weather.daily) == "table" and weather.daily or {}
	if #daily > 0 then
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Forecast"
		for index, day in ipairs(daily) do
			local label = day_label(day.date, index)
			local description = truncate(day.description or "", 22)
			local high = short_temp(day.high)
			local low = short_temp(day.low)
			local precip = type(day.precip_probability) == "number"
					and string.format("%3d%%", math.floor(day.precip_probability + 0.5))
				or "   "
			lines[#lines + 1] = string.format(
				"%-9s %s %-22s %3s/%-4s %s",
				label,
				day.icon or " ",
				description,
				high,
				low,
				precip
			)
		end
	end

	local hourly = type(weather.hourly) == "table" and weather.hourly or {}
	if #hourly > 0 then
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Next hours"
		local entries = {}
		for index = 1, math.min(6, #hourly) do
			local hour = hourly[index]
			local time = type(hour.time) == "string" and hour.time:sub(12, 16) or "--:--"
			entries[#entries + 1] = string.format("%s %s %s", time, hour.icon or " ", short_temp(hour.temperature))
		end
		for index = 1, #entries, 3 do
			local row = {}
			local last = math.min(index + 2, #entries)
			for entry_index = index, last do
				row[#row + 1] = entries[entry_index]
			end
			lines[#lines + 1] = table.concat(row, "   ")
		end
	end

	local err = state.errors and (state.errors.location or state.errors.meteo)
	if err then
		lines[#lines + 1] = "! " .. truncate(err, 60)
	end

	local updated = type(weather.fetched_at) == "number" and os.date("%H:%M", weather.fetched_at) or nil
	lines[#lines + 1] = ""
	lines[#lines + 1] = string.format(
		"%s · r refresh · q close",
		updated and ("Updated " .. updated) or "Not updated yet"
	)
	return lines
end

local function layout_for(lines)
	local width = 36
	for _, line in ipairs(lines) do
		width = math.max(width, display_width(line) + 2)
	end
	width = math.min(width, math.max(20, vim.o.columns - 4))
	local max_height = math.max(4, vim.o.lines - 4)
	local height = math.min(#lines, max_height)
	local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
	local col = math.max(0, math.floor((vim.o.columns - width) / 2))
	return {
		relative = "editor",
		width = width,
		height = height,
		row = row,
		col = col,
		style = "minimal",
		border = "rounded",
	}
end

--- Open the floating weather panel.
---@param weather table|nil Public weather module (defaults to require("weather")).
---@return number|nil win Window id
function M.open(weather)
	weather = weather or require("weather")
	weather:ensure_started()

	vim.api.nvim_set_hl(0, "WeatherHeading", { link = "Title", default = true })
	vim.api.nvim_set_hl(0, "WeatherSection", { link = "Statement", default = true })
	vim.api.nvim_set_hl(0, "WeatherMuted", { link = "Comment", default = true })
	vim.api.nvim_set_hl(0, "WeatherWarning", { link = "WarningMsg", default = true })

	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].filetype = "weather"
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false

	local ns = vim.api.nvim_create_namespace("weather_panel")
	local lines = M.render(weather:get(), weather.config)
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false

	local win = vim.api.nvim_open_win(buf, true, layout_for(lines))
	vim.wo[win].wrap = false
	vim.wo[win].cursorline = false
	vim.wo[win].number = false
	vim.wo[win].signcolumn = "no"
	vim.wo[win].foldcolumn = "0"

	local function highlight(current_lines)
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
		for index, line in ipairs(current_lines) do
			local group
			if index == 1 then
				group = "WeatherHeading"
			elseif line == "Forecast" or line == "Next hours" then
				group = "WeatherSection"
			elseif line:match("^Updated ") or line:match("^Not updated") or line:match("^Press ") then
				group = "WeatherMuted"
			elseif line:sub(1, 2) == "! " then
				group = "WeatherWarning"
			end
			if group then
				vim.api.nvim_buf_set_extmark(buf, ns, index - 1, 0, {
					end_col = #line,
					hl_group = group,
				})
			end
		end
	end

	local function apply_lines(new_lines)
		if not vim.api.nvim_buf_is_valid(buf) then
			return
		end
		vim.bo[buf].modifiable = true
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, new_lines)
		vim.bo[buf].modifiable = false
		highlight(new_lines)
		if win and vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_set_config(win, layout_for(new_lines))
		end
	end

	highlight(lines)

	local subscription_id = "ui:" .. tostring(buf)
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		pcall(weather.unsubscribe, weather, subscription_id)
		if win and vim.api.nvim_win_is_valid(win) then
			pcall(vim.api.nvim_win_close, win, true)
		end
	end

	vim.keymap.set("n", "q", close, { buffer = buf, nowait = true, silent = true })
	vim.keymap.set("n", "<Esc>", close, { buffer = buf, nowait = true, silent = true })
	vim.keymap.set("n", "r", function()
		weather:refresh()
	end, { buffer = buf, nowait = true, silent = true })

	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		once = true,
		callback = function()
			pcall(weather.unsubscribe, weather, subscription_id)
		end,
	})

	weather:subscribe(subscription_id, function()
		apply_lines(M.render(weather:get(), weather.config))
	end)

	return win
end

return M
