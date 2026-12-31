local M = {}

--- :checkhealth weather
function M.check()
	vim.health.start("weather.nvim")

	if vim.fn.has("nvim-0.10") == 1 then
		vim.health.ok("Neovim " .. tostring(vim.version()))
	else
		vim.health.error("Neovim 0.10+ is required")
	end

	if vim.fn.executable("curl") == 1 then
		vim.health.ok("curl executable found")
	else
		vim.health.error("curl executable not found", "Install curl and restart Neovim")
	end

	local notify_loaded = package.loaded["notify"]
	local notify_available = #vim.api.nvim_get_runtime_file("lua/notify/init.lua", false) > 0
	if notify_loaded and vim.notify == notify_loaded then
		vim.health.ok("Popup notifications: nvim-notify is assigned to vim.notify")
	elseif notify_available then
		vim.health.info("nvim-notify is installed but not assigned; set vim.notify = require('notify') for popups")
	else
		vim.health.info("No popup notifier detected; alerts use default vim.notify (command line)")
	end

	local ok, weather = pcall(require, "weather")
	if not ok then
		vim.health.error("weather.nvim failed to load: " .. tostring(weather))
		return
	end

	local config = weather.config
	if type(config) ~= "table" then
		vim.health.error("weather.nvim is not configured")
		return
	end

	if config.location then
		vim.health.ok(string.format(
			"Location: fixed (%.4f, %.4f)",
			config.location.lat,
			config.location.lon
		))
	else
		vim.health.info("Location: IP-based detection via ipwho.is (HTTPS)")
	end

	vim.health.info("Update interval: " .. tostring(config.update_interval) .. " ms")
	vim.health.info(string.format(
		"Sources: weather=%s, earthquakes=%s",
		tostring(config.sources.weather),
		tostring(config.sources.earthquakes)
	))

	local data = weather._data
	if data and data.path then
		vim.health.info("State file: " .. data.path)
	end

	local state = weather.get()
	if type(state) ~= "table" then
		vim.health.warn("No state available")
		return
	end

	if type(state.weather) == "table" then
		local fetched = state.weather.fetched_at
		if type(fetched) == "number" then
			local age_min = math.floor((os.time() - fetched) / 60)
			vim.health.ok(string.format(
				"Last weather update: %s (%d min ago)",
				os.date("%Y-%m-%d %H:%M:%S", fetched),
				age_min
			))
		else
			vim.health.info("Cached weather data found")
		end
	else
		vim.health.warn("No weather data yet", "Run :Weather or :WeatherNow")
	end

	if type(state.errors) == "table" then
		for source, err in pairs(state.errors) do
			vim.health.warn(string.format("%s error: %s", source, tostring(err)))
		end
	end
end

return M
