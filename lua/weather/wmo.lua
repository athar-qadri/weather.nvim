--- WMO weather interpretation codes used by Open-Meteo.
--- Single source of truth for labels, conditions, severity and default icons.
local M = {}

M.icons = {
	day = {
		clear = "☀️",
		partly_cloudy = "🌤️",
		cloudy = "☁️",
		fog = "🌫️",
		drizzle = "🌦️",
		freezing_rain = "🌧️",
		rain = "🌧️",
		snow = "🌨️",
		showers = "🌦️",
		snow_showers = "🌨️",
		thunderstorm = "⛈️",
		severe_thunderstorm = "⛈️",
		unknown = "🌡️",
	},
	night = {
		clear = "🌙",
		partly_cloudy = "☁️",
		cloudy = "☁️",
		fog = "🌫️",
		drizzle = "🌧️",
		freezing_rain = "🌧️",
		rain = "🌧️",
		snow = "🌨️",
		showers = "🌧️",
		snow_showers = "🌨️",
		thunderstorm = "⛈️",
		severe_thunderstorm = "⛈️",
		unknown = "🌡️",
	},
}

-- severity: 1 = normal, 2 = notable, 3 = severe
local descriptions = {
	[0] = { label = "Clear sky", condition = "clear", severity = 1 },
	[1] = { label = "Mainly clear", condition = "partly_cloudy", severity = 1 },
	[2] = { label = "Partly cloudy", condition = "partly_cloudy", severity = 1 },
	[3] = { label = "Overcast", condition = "cloudy", severity = 1 },
	[45] = { label = "Fog", condition = "fog", severity = 2 },
	[48] = { label = "Depositing rime fog", condition = "fog", severity = 2 },
	[51] = { label = "Light drizzle", condition = "drizzle", severity = 1 },
	[53] = { label = "Moderate drizzle", condition = "drizzle", severity = 1 },
	[55] = { label = "Dense drizzle", condition = "drizzle", severity = 2 },
	[56] = { label = "Light freezing drizzle", condition = "freezing_rain", severity = 2 },
	[57] = { label = "Dense freezing drizzle", condition = "freezing_rain", severity = 2 },
	[61] = { label = "Slight rain", condition = "rain", severity = 1 },
	[63] = { label = "Moderate rain", condition = "rain", severity = 1 },
	[65] = { label = "Heavy rain", condition = "rain", severity = 2 },
	[66] = { label = "Light freezing rain", condition = "freezing_rain", severity = 2 },
	[67] = { label = "Heavy freezing rain", condition = "freezing_rain", severity = 3 },
	[71] = { label = "Slight snowfall", condition = "snow", severity = 1 },
	[73] = { label = "Moderate snowfall", condition = "snow", severity = 1 },
	[75] = { label = "Heavy snowfall", condition = "snow", severity = 2 },
	[77] = { label = "Snow grains", condition = "snow", severity = 1 },
	[80] = { label = "Slight rain showers", condition = "showers", severity = 1 },
	[81] = { label = "Moderate rain showers", condition = "showers", severity = 1 },
	[82] = { label = "Violent rain showers", condition = "showers", severity = 3 },
	[85] = { label = "Slight snow showers", condition = "snow_showers", severity = 1 },
	[86] = { label = "Heavy snow showers", condition = "snow_showers", severity = 2 },
	[95] = { label = "Thunderstorm", condition = "thunderstorm", severity = 2 },
	[96] = { label = "Thunderstorm with slight hail", condition = "severe_thunderstorm", severity = 3 },
	[99] = { label = "Thunderstorm with heavy hail", condition = "severe_thunderstorm", severity = 3 },
}

local unknown = { label = "Unknown", condition = "unknown", severity = 1 }

--- Get metadata for a WMO weather code.
---@param code number|nil
---@return { label: string, condition: string, severity: number }
function M.get(code)
	local entry = descriptions[tonumber(code) or -1]
	if not entry then
		return { label = unknown.label, condition = unknown.condition, severity = unknown.severity }
	end
	return { label = entry.label, condition = entry.condition, severity = entry.severity }
end

--- Resolve the icon for a weather code and time of day.
---@param code number|nil
---@param is_day boolean|number|nil
---@param icons table|nil Custom icons table with `day` and `night` maps.
---@return string icon
---@return string condition
function M.icon(code, is_day, icons)
	local meta = M.get(code)
	local set = icons or M.icons
	local day = is_day == 1 or is_day == true
	local selected = day and set.day or set.night
	local icon = selected and selected[meta.condition]
	if not icon then
		icon = meta.condition == "unknown" and "?" or meta.condition
	end
	return icon, meta.condition
end

return M
