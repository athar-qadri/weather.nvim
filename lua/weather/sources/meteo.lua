local http = require("weather.http")
local wmo = require("weather.wmo")

local M = {}

M.URL = "https://api.open-meteo.com/v1/forecast"

local function num(value)
	local n = tonumber(value)
	return n
end

local function format_temp(value, unit)
	if not value then
		return "--"
	end
	return string.format("%.1f%s", value, unit)
end

local function at(list, index)
	if type(list) ~= "table" then
		return nil
	end
	return list[index]
end

--- Build the Open-Meteo query parameters.
---@param location table
---@param config table
---@return table
function M.build_params(location, config)
	return {
		latitude = location.lat,
		longitude = location.lon,
		current = "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m",
		hourly = "temperature_2m,weather_code,precipitation_probability,is_day",
		daily = "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset",
		timezone = "auto",
		forecast_days = config.forecast_days or 5,
		temperature_unit = config.units.temperature,
		wind_speed_unit = config.units.wind_speed,
		precipitation_unit = config.units.precipitation,
	}
end

--- Parse an Open-Meteo forecast response into the plugin's weather model.
---@param payload table|nil
---@param opts { icons?: table, units?: table, location?: table }|nil
---@return table|nil weather
---@return string|nil err
function M.parse(payload, opts)
	opts = opts or {}
	if type(payload) ~= "table" then
		return nil, "Invalid weather response"
	end
	if payload.error then
		return nil, payload.reason or "Weather API error"
	end
	local current = payload.current
	if type(current) ~= "table" then
		return nil, "Weather response missing current conditions"
	end

	local icons = opts.icons or wmo.icons
	local current_units = type(payload.current_units) == "table" and payload.current_units or {}
	local temp_unit = current_units.temperature_2m or "°C"
	local wind_unit = current_units.wind_speed_10m or "km/h"
	local precip_unit = current_units.precipitation or "mm"

	local code = num(current.weather_code)
	local is_day = current.is_day
	local meta = wmo.get(code)
	local icon, condition = wmo.icon(code, is_day, icons)

	local temp = num(current.temperature_2m)
	local apparent = num(current.apparent_temperature)
	local humidity = num(current.relative_humidity_2m)
	local precipitation = num(current.precipitation)
	local wind_speed = num(current.wind_speed_10m)

	local daily = type(payload.daily) == "table" and payload.daily or {}
	local high = num(at(daily.temperature_2m_max, 1))
	local low = num(at(daily.temperature_2m_min, 1))
	local precip_probability = num(at(daily.precipitation_probability_max, 1))
	local sunrise = at(daily.sunrise, 1)
	local sunset = at(daily.sunset, 1)

	-- Forecast rows. Daily icons always use the day icon set.
	local daily_rows = {}
	local daily_times = type(daily.time) == "table" and daily.time or {}
	local daily_codes = type(daily.weather_code) == "table" and daily.weather_code or {}
	for index = 1, #daily_times do
		local day_code = num(at(daily_codes, index))
		local day_meta = wmo.get(day_code)
		local day_icon = wmo.icon(day_code, 1, icons)
		daily_rows[#daily_rows + 1] = {
			date = daily_times[index],
			weather_code = day_code,
			description = day_meta.label,
			condition = day_meta.condition,
			severity = day_meta.severity,
			icon = day_icon,
			high = num(at(daily.temperature_2m_max, index)),
			low = num(at(daily.temperature_2m_min, index)),
			precip_probability = num(at(daily.precipitation_probability_max, index)),
			sunrise = at(daily.sunrise, index),
			sunset = at(daily.sunset, index),
		}
	end

	-- Next 12 hourly entries starting at the current hour.
	local hourly = type(payload.hourly) == "table" and payload.hourly or {}
	local hourly_times = type(hourly.time) == "table" and hourly.time or {}
	local hourly_rows = {}
	if #hourly_times > 0 then
		local current_time = type(current.time) == "string" and current.time or nil
		local current_hour = current_time and current_time:sub(1, 13) or nil
		local start_index = 1
		if current_hour then
			for index, time_value in ipairs(hourly_times) do
				if type(time_value) == "string" and time_value:sub(1, 13) >= current_hour then
					start_index = index
					break
				end
			end
		end
		local last_index = math.min(#hourly_times, start_index + 11)
		for index = start_index, last_index do
			local hour_code = num(at(hourly.weather_code, index))
			local hour_meta = wmo.get(hour_code)
			local hour_is_day = at(hourly.is_day, index)
			if hour_is_day == nil then
				hour_is_day = is_day
			end
			local hour_icon = wmo.icon(hour_code, hour_is_day, icons)
			hourly_rows[#hourly_rows + 1] = {
				time = hourly_times[index],
				temperature = num(at(hourly.temperature_2m, index)),
				weather_code = hour_code,
				description = hour_meta.label,
				icon = hour_icon,
				precip_probability = num(at(hourly.precipitation_probability, index)),
			}
		end
	end

	local location = opts.location or {}
	local city = location.city or location.name

	local weather = {
		city = city,
		country = location.country,
		latitude = location.lat,
		longitude = location.lon,
		temperature = temp,
		temp = format_temp(temp, temp_unit),
		unit = temp_unit,
		apparent_temperature = apparent,
		apparent_temp = format_temp(apparent, temp_unit),
		humidity = humidity,
		precipitation = precipitation,
		precipitation_unit = precip_unit,
		wind_speed = wind_speed,
		wind_unit = wind_unit,
		weather_code = code,
		is_day = is_day == 1 or is_day == true,
		description = meta.label,
		condition = condition,
		severity = meta.severity,
		condition_icon = icon,
		high = high,
		low = low,
		precip_probability = precip_probability,
		sunrise = sunrise,
		sunset = sunset,
		timezone = payload.timezone,
		current_time = current.time,
		hourly = hourly_rows,
		daily = daily_rows,
	}

	return weather, nil
end

--- Fetch and parse weather for a location.
---@param args { location: table, config: table, callback: fun(result: table) }
function M.fetch(args)
	local params = M.build_params(args.location, args.config)
	http.get_json(M.URL, params, { timeout = args.config.timeout }, function(err, payload)
		if err then
			args.callback({ ok = false, error = err })
			return
		end
		local ok, weather, parse_err = pcall(M.parse, payload, {
			icons = args.config.icons,
			units = args.config.units,
			location = args.location,
		})
		if not ok then
			args.callback({ ok = false, error = "Failed to parse weather data: " .. tostring(weather) })
			return
		end
		if not weather then
			args.callback({ ok = false, error = parse_err or "Failed to parse weather data" })
			return
		end
		args.callback({ ok = true, data = weather })
	end)
end

return M
