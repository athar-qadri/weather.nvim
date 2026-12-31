if vim.g.loaded_weather_nvim then
	return
end
vim.g.loaded_weather_nvim = 1

local function weather()
	return require("weather")
end

local echo_generation = 0
local function echo(message, highlight, clear_after_ms)
	echo_generation = echo_generation + 1
	local generation = echo_generation
	vim.api.nvim_echo({ { message, highlight or "MoreMsg" } }, false, {})
	if clear_after_ms then
		vim.defer_fn(function()
			if generation == echo_generation then
				vim.api.nvim_echo({ { "" } }, false, {})
			end
		end, clear_after_ms)
	end
end

vim.api.nvim_create_user_command("Weather", function()
	local w = weather()
	w:ensure_started()
	require("weather.ui").open(w)
end, { desc = "Show the weather panel" })

vim.api.nvim_create_user_command("WeatherNow", function()
	local w = weather()
	w:ensure_started()
	echo("Refreshing weather...", "Comment", 1500)
	w:refresh({
		on_complete = function(state)
			local message = require("weather.notify").format_errors(state.errors)
			if message then
				vim.notify(message, vim.log.levels.ERROR, { title = "Weather Refresh Failed" })
			end
		end,
	})
end, { desc = "Refresh weather and earthquake data now" })

vim.api.nvim_create_user_command("WeatherSetLocation", function(opts)
	local args = opts.fargs
	if #args ~= 2 then
		echo("Usage: :WeatherSetLocation <latitude> <longitude>", "ErrorMsg")
		return
	end
	local ok, err = weather():set_location(tonumber(args[1]), tonumber(args[2]))
	if not ok then
		echo(err or "Invalid coordinates", "ErrorMsg")
		return
	end
	echo(string.format("Location set to: %.4f, %.4f", tonumber(args[1]), tonumber(args[2])), "MoreMsg", 2000)
end, { nargs = "*", desc = "Set a fixed location for this session" })

vim.api.nvim_create_user_command("WeatherUseIPLocation", function()
	weather():use_ip_location()
	echo("Switched to IP-based location detection", "MoreMsg", 2000)
end, { desc = "Switch back to automatic IP-based location detection" })
