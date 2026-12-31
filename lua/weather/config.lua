local wmo = require("weather.wmo")

local M = {}

local DEFAULTS = {
	--- Fixed coordinates. nil means detect from IP.
	location = nil,
	--- Fetch interval in milliseconds.
	update_interval = 15 * 60 * 1000,
	--- Number of forecast days (1-16).
	forecast_days = 5,
	--- HTTP timeout in milliseconds.
	timeout = 10000,
	units = {
		temperature = "celsius", -- celsius | fahrenheit
		wind_speed = "kmh", -- kmh | ms | mph | kn
		precipitation = "mm", -- mm | inch
	},
	sources = {
		weather = true,
		earthquakes = true,
	},
	alerts = {
		weather = {
			enabled = false,
			min_severity = 2, -- 2 = notable, 3 = severe
		},
		earthquakes = {
			enabled = true,
			minimum_magnitude = 5.0,
			radius_km = 500,
		},
		errors = {
			enabled = false, -- background errors stay in the panel/statusline
		},
	},
	icons = wmo.icons,
}

local VALID_TEMP_UNITS = { celsius = true, fahrenheit = true }
local VALID_WIND_UNITS = { kmh = true, ms = true, mph = true, kn = true }
local VALID_PRECIP_UNITS = { mm = true, inch = true }

-- v1 icon names mapped to the v2 condition keys.
local LEGACY_ICON_ALIASES = {
	clear = "clear",
	fog = "fog",
	haze = "fog",
	lightning = "thunderstorm",
	tornado = "severe_thunderstorm",
	snow = "snow",
	cloudy_partly = "partly_cloudy",
	cloudy_cloudy = "cloudy",
	rain_sprinkle = "drizzle",
	rain_wind = "rain",
	rain_showers = "showers",
	rain_rain = "rain",
	rain_thunderstorm = "thunderstorm",
	hail = "severe_thunderstorm",
	wind_light = "cloudy",
	wind_windy = "cloudy",
}

local function translate_legacy_icons(icons)
	if type(icons) ~= "table" then
		return icons
	end
	local out = {}
	for _, period in ipairs({ "day", "night" }) do
		local source = icons[period]
		if type(source) == "table" then
			local translated = {}
			-- First map old names, then let new condition keys override them.
			for key, value in pairs(source) do
				local mapped = LEGACY_ICON_ALIASES[key]
				if mapped then
					translated[mapped] = value
				end
			end
			for key, value in pairs(source) do
				if not LEGACY_ICON_ALIASES[key] then
					translated[key] = value
				end
			end
			out[period] = translated
		end
	end
	return out
end

local function deep_copy(value)
	return vim.deepcopy(value)
end

local function contains(list, needle)
	if type(list) ~= "table" then
		return false
	end
	for _, item in ipairs(list) do
		if item == needle then
			return true
		end
	end
	return false
end

--- Translate the old `settings`/`default` config shape into the new flat shape.
--- New keys always win over legacy keys.
local function normalize(partial)
	if type(partial) ~= "table" then
		return {}
	end

	local out = deep_copy(partial)
	local legacy_interval
	local legacy_temp_unit
	local legacy_location
	local legacy_min_mag
	local legacy_min_radius
	local legacy_sources
	local legacy_icons

	if type(out.settings) == "table" then
		local s = out.settings
		legacy_interval = s.update_interval
		legacy_temp_unit = s.temperature_unit
		if s.location ~= nil then
			legacy_location = s.location
		end
		legacy_min_mag = s.minimum_magnitude
		out.settings = nil
	end

	if type(out.default) == "table" then
		local d = out.default
		legacy_min_mag = legacy_min_mag or d.minimum_magnitude
		legacy_min_radius = d.minimum_radius
		legacy_sources = d.default_sources
		legacy_icons = d.weather_icons
		legacy_interval = d.update_interval or legacy_interval
		out.default = nil
	end

	if out.update_interval == nil and legacy_interval ~= nil then
		out.update_interval = legacy_interval
	end
	if legacy_temp_unit ~= nil then
		out.units = vim.tbl_deep_extend("force", { temperature = legacy_temp_unit }, out.units or {})
	end
	if out.location == nil and legacy_location ~= nil then
		out.location = legacy_location
	end
	if legacy_min_mag ~= nil or legacy_min_radius ~= nil then
		local eq = {}
		if legacy_min_mag ~= nil then
			eq.minimum_magnitude = legacy_min_mag
		end
		if legacy_min_radius ~= nil then
			eq.radius_km = legacy_min_radius
		end
		out.alerts = vim.tbl_deep_extend("force", out.alerts or {}, { earthquakes = eq })
	end
	if legacy_sources ~= nil and out.sources == nil then
		out.sources = {
			weather = contains(legacy_sources, "meteo"),
			earthquakes = contains(legacy_sources, "usgs"),
		}
	end
	if legacy_icons ~= nil and out.icons == nil then
		out.icons = translate_legacy_icons(legacy_icons)
	end

	return out
end

--- Get a fresh copy of the default config.
---@return table
function M.defaults()
	return deep_copy(DEFAULTS)
end

--- Validate and clean a full config table.
---@param cfg table
---@return table cfg
---@return string[] warnings
function M.validate(cfg)
	local warnings = {}
	cfg = cfg or {}

	if type(cfg.update_interval) ~= "number" or cfg.update_interval <= 0 then
		table.insert(warnings, "update_interval must be a positive number; using default")
		cfg.update_interval = DEFAULTS.update_interval
	end

	if type(cfg.timeout) ~= "number" or cfg.timeout <= 0 then
		cfg.timeout = DEFAULTS.timeout
	end

	if type(cfg.forecast_days) ~= "number" then
		cfg.forecast_days = DEFAULTS.forecast_days
	end
	cfg.forecast_days = math.max(1, math.min(16, math.floor(cfg.forecast_days)))

	cfg.units = type(cfg.units) == "table" and cfg.units or {}
	if not VALID_TEMP_UNITS[cfg.units.temperature] then
		if cfg.units.temperature ~= nil then
			table.insert(warnings, "invalid temperature unit; using celsius")
		end
		cfg.units.temperature = DEFAULTS.units.temperature
	end
	if not VALID_WIND_UNITS[cfg.units.wind_speed] then
		cfg.units.wind_speed = DEFAULTS.units.wind_speed
	end
	if not VALID_PRECIP_UNITS[cfg.units.precipitation] then
		cfg.units.precipitation = DEFAULTS.units.precipitation
	end

	if cfg.location ~= nil then
		local loc = cfg.location
		local valid = type(loc) == "table"
			and type(loc.lat) == "number"
			and type(loc.lon) == "number"
			and loc.lat >= -90
			and loc.lat <= 90
			and loc.lon >= -180
			and loc.lon <= 180
		if not valid then
			table.insert(warnings, "invalid location; expected { lat = -90..90, lon = -180..180 }. Using IP location")
			cfg.location = nil
		else
			cfg.location = { lat = loc.lat, lon = loc.lon }
		end
	end

	cfg.sources = type(cfg.sources) == "table" and cfg.sources or {}
	cfg.sources.weather = cfg.sources.weather ~= false
	cfg.sources.earthquakes = cfg.sources.earthquakes ~= false

	cfg.alerts = type(cfg.alerts) == "table" and cfg.alerts or {}
	cfg.alerts.weather = type(cfg.alerts.weather) == "table" and cfg.alerts.weather or {}
	if cfg.alerts.weather.enabled == nil then
		cfg.alerts.weather.enabled = DEFAULTS.alerts.weather.enabled
	end
	local sev = tonumber(cfg.alerts.weather.min_severity)
	if not sev then
		sev = DEFAULTS.alerts.weather.min_severity
	end
	cfg.alerts.weather.min_severity = math.max(1, math.min(3, math.floor(sev)))

	cfg.alerts.earthquakes = type(cfg.alerts.earthquakes) == "table" and cfg.alerts.earthquakes or {}
	if cfg.alerts.earthquakes.enabled == nil then
		cfg.alerts.earthquakes.enabled = DEFAULTS.alerts.earthquakes.enabled
	end
	local mag = tonumber(cfg.alerts.earthquakes.minimum_magnitude)
	if not mag then
		mag = DEFAULTS.alerts.earthquakes.minimum_magnitude
	end
	cfg.alerts.earthquakes.minimum_magnitude = math.max(0, math.min(10, mag))
	local radius = tonumber(cfg.alerts.earthquakes.radius_km)
	if not radius or radius <= 0 then
		radius = DEFAULTS.alerts.earthquakes.radius_km
	end
	cfg.alerts.earthquakes.radius_km = radius

	cfg.alerts.errors = type(cfg.alerts.errors) == "table" and cfg.alerts.errors or {}
	if cfg.alerts.errors.enabled == nil then
		cfg.alerts.errors.enabled = DEFAULTS.alerts.errors.enabled
	end
	cfg.alerts.errors.enabled = cfg.alerts.errors.enabled == true

	cfg.icons = vim.tbl_deep_extend("force", {}, DEFAULTS.icons, type(cfg.icons) == "table" and cfg.icons or {})

	return cfg, warnings
end

--- Merge a partial config over a base config and validate the result.
---@param base table|nil
---@param partial table|nil
---@return table config
---@return string[] warnings
function M.merge(base, partial)
	base = base or M.defaults()
	local normalized = normalize(partial)
	local merged = vim.tbl_deep_extend("force", {}, deep_copy(base), normalized)
	return M.validate(merged)
end

return M
