local passed = 0
local failed = 0

local function test(name, fn)
	local ok, err = xpcall(fn, debug.traceback)
	if ok then
		passed = passed + 1
		print("  ok   " .. name)
	else
		failed = failed + 1
		print("  FAIL " .. name .. "\n       " .. tostring(err):gsub("\n", "\n       "))
	end
end

local function eq(actual, expected, message)
	if not vim.deep_equal(actual, expected) then
		error(
			string.format(
				"%s\n       expected: %s\n       actual:   %s",
				message or "values differ",
				vim.inspect(expected),
				vim.inspect(actual)
			),
			2
		)
	end
end

local function truthy(value, message)
	if not value then
		error(message or "expected truthy value", 2)
	end
end

local function contains(value, needle, message)
	if type(value) == "string" then
		if not value:find(needle, 1, true) then
			error(string.format("%s: %q does not contain %q", message or "missing substring", value, needle), 2)
		end
		return
	end
	for _, item in ipairs(value) do
		if item == needle then
			return
		end
	end
	error(string.format("%s: list does not contain %s", message or "missing item", vim.inspect(needle)), 2)
end

local meteo_payload = {
	latitude = 34.06,
	longitude = 74.81,
	timezone = "Asia/Kolkata",
	current_units = {
		temperature_2m = "°C",
		wind_speed_10m = "km/h",
		precipitation = "mm",
	},
	current = {
		time = "2026-12-31T22:15",
		temperature_2m = -5.9,
		relative_humidity_2m = 78,
		apparent_temperature = -9.2,
		is_day = 0,
		precipitation = 0.0,
		weather_code = 0,
		wind_speed_10m = 4.3,
	},
	hourly = {
		time = {
			"2026-12-31T21:00",
			"2026-12-31T22:00",
			"2026-12-31T23:00",
			"2027-01-01T00:00",
		},
		temperature_2m = { -6.2, -6.0, -5.5, -5.7 },
		weather_code = { 0, 0, 3, 61 },
		precipitation_probability = { 0, 0, 10, 35 },
	},
	daily = {
		time = { "2026-12-31", "2027-01-01" },
		weather_code = { 0, 61 },
		temperature_2m_max = { -0.2, 4.1 },
		temperature_2m_min = { -9.4, -2.5 },
		precipitation_probability_max = { 5, 70 },
		sunrise = { "2026-12-31T07:30", "2027-01-01T07:31" },
		sunset = { "2026-12-31T17:34", "2027-01-01T17:35" },
	},
}

local function weather_fixture()
	local meteo = require("weather.sources.meteo")
	local weather = meteo.parse(meteo_payload, {
		icons = require("weather.wmo").icons,
		units = { temperature = "celsius" },
		location = { lat = 34.0787, lon = 74.7659, city = "Srinagar", country = "India" },
	})
	assert(weather, "fixture failed to parse")
	weather.fetched_at = 1767225000
	return weather
end

print("weather.nvim tests")
print("------------------")

test("wmo: rain is rain, not snow", function()
	local wmo = require("weather.wmo")
	local meta = wmo.get(61)
	eq(meta.label, "Slight rain")
	eq(meta.condition, "rain")
	eq(meta.severity, 1)
	eq(wmo.get(71).label, "Slight snowfall")
	eq(wmo.get(71).condition, "snow")
end)

test("wmo: heavy and severe codes", function()
	local wmo = require("weather.wmo")
	eq(wmo.get(99).condition, "severe_thunderstorm")
	eq(wmo.get(99).severity, 3)
	eq(wmo.get(82).severity, 3)
	eq(wmo.get(95).condition, "thunderstorm")
end)

test("wmo: unknown code falls back safely", function()
	local wmo = require("weather.wmo")
	local meta = wmo.get(1234)
	eq(meta.label, "Unknown")
	eq(meta.condition, "unknown")
	eq(meta.severity, 1)
	local icon, condition = wmo.icon(nil, 1, wmo.icons)
	eq(condition, "unknown")
	truthy(type(icon) == "string" and icon ~= "")
end)

test("wmo: day/night icons and custom override", function()
	local wmo = require("weather.wmo")
	eq(wmo.icon(0, 1, wmo.icons), "☀️")
	eq(wmo.icon(0, 0, wmo.icons), "🌙")
	local icons = vim.tbl_deep_extend("force", {}, wmo.icons, { day = { rain = "R" } })
	eq(wmo.icon(61, 1, icons), "R")
	eq(wmo.icon(61, 0, icons), "🌧️")
end)

test("config: defaults have useful values", function()
	local Config = require("weather.config")
	local cfg = Config.defaults()
	eq(cfg.update_interval, 15 * 60 * 1000)
	eq(cfg.forecast_days, 5)
	eq(cfg.units.temperature, "celsius")
	eq(cfg.sources.weather, true)
	eq(cfg.sources.earthquakes, true)
	eq(cfg.alerts.weather.enabled, false)
	eq(cfg.alerts.earthquakes.enabled, true)
	eq(cfg.alerts.earthquakes.minimum_magnitude, 5.0)
	eq(cfg.alerts.earthquakes.radius_km, 500)
	eq(cfg.alerts.errors.enabled, false)
	truthy(cfg.icons.day.rain)
end)

test("config: new flat config merges over base", function()
	local Config = require("weather.config")
	local base = Config.defaults()
	base.forecast_days = 7
	local cfg = Config.merge(base, {
		update_interval = 60000,
		units = { temperature = "fahrenheit", wind_speed = "mph" },
		location = { lat = 34.0787, lon = 74.7659 },
		alerts = { earthquakes = { minimum_magnitude = 5.5, radius_km = 250 } },
		icons = { day = { clear = "SUN" } },
	})
	eq(cfg.update_interval, 60000)
	eq(cfg.forecast_days, 7)
	eq(cfg.units.temperature, "fahrenheit")
	eq(cfg.units.wind_speed, "mph")
	eq(cfg.units.precipitation, "mm")
	eq(cfg.location, { lat = 34.0787, lon = 74.7659 })
	eq(cfg.alerts.earthquakes.minimum_magnitude, 5.5)
	eq(cfg.alerts.earthquakes.radius_km, 250)
	eq(cfg.alerts.earthquakes.enabled, true)
	eq(cfg.icons.day.clear, "SUN")
	truthy(cfg.icons.day.rain, "custom icons must deep-merge defaults")
end)

test("config: legacy v1 shape is translated", function()
	local Config = require("weather.config")
	local cfg, warnings = Config.merge(nil, {
		settings = {
			update_interval = 10 * 60 * 1000,
			temperature_unit = "fahrenheit",
			location = { lat = 1, lon = 2 },
			minimum_magnitude = 6,
		},
		default = {
			minimum_radius = 30,
			default_sources = { "meteo" },
			weather_icons = { day = { clear = "OLD", cloudy_partly = "PC" } },
		},
	})
	eq(#warnings, 0)
	eq(cfg.update_interval, 10 * 60 * 1000)
	eq(cfg.units.temperature, "fahrenheit")
	eq(cfg.location, { lat = 1, lon = 2 })
	eq(cfg.alerts.earthquakes.minimum_magnitude, 6)
	eq(cfg.alerts.earthquakes.radius_km, 30)
	eq(cfg.sources.weather, true)
	eq(cfg.sources.earthquakes, false)
	eq(cfg.icons.day.clear, "OLD")
	eq(cfg.icons.day.partly_cloudy, "PC")
	truthy(cfg.icons.day.rain)
end)

test("config: new keys win over legacy keys", function()
	local Config = require("weather.config")
	local cfg = Config.merge(nil, {
		update_interval = 1234,
		settings = { update_interval = 9999, temperature_unit = "fahrenheit" },
		units = { temperature = "celsius" },
	})
	eq(cfg.update_interval, 1234)
	eq(cfg.units.temperature, "celsius")
end)

test("config: invalid values fall back with warnings", function()
	local Config = require("weather.config")
	local cfg, warnings = Config.merge(nil, {
		update_interval = -1,
		location = { lat = 999, lon = 0 },
		forecast_days = 99,
		units = { temperature = "kelvin" },
	})
	eq(cfg.update_interval, 15 * 60 * 1000)
	eq(cfg.location, nil)
	eq(cfg.forecast_days, 16)
	eq(cfg.units.temperature, "celsius")
	truthy(#warnings >= 3)
end)

test("http: build_url sorts and encodes params", function()
	local http = require("weather.http")
	eq(
		http.build_url("https://x.test/a", { b = "hello world", a = 1, ["c d"] = "x/y", skip = nil }),
		"https://x.test/a?a=1&b=hello%20world&c%20d=x%2Fy"
	)
	eq(http.build_url("https://x.test/a", {}), "https://x.test/a")
	eq(http.build_url("https://x.test/a", nil), "https://x.test/a")
end)

test("http: split_response handles empty body and trailing status", function()
	local http = require("weather.http")
	local body, status = http.split_response('{"a":1}\n200')
	eq(body, '{"a":1}')
	eq(status, 200)
	body, status = http.split_response("\n204")
	eq(body, "")
	eq(status, 204)
	body, status = http.split_response("garbage")
	eq(status, 0)
end)

test("http: decode validates JSON", function()
	local http = require("weather.http")
	eq(http.decode('{"a":1}'), { a = 1 })
	local data, err = http.decode("")
	eq(data, nil)
	eq(err, "Empty response")
	data, err = http.decode("not json")
	eq(data, nil)
	eq(err, "Invalid JSON response")
end)

test("errors: HTTP error messages prefer API reason", function()
	local errors = require("weather.errors")
	eq(errors.http_error_message(400, '{"reason":"Latitude out of range"}'), "Latitude out of range")
	eq(errors.http_error_message(429, nil), "Rate limited; try again later (HTTP 429)")
	eq(errors.http_error_message(503, ""), "Service unavailable (HTTP 503)")
	eq(errors.http_error_message(418, "", "Teapot"), "Teapot (HTTP 418)")
	eq(errors.http_error_message(nil, nil, nil), "Request failed")
end)

test("errors: retryable status codes", function()
	local errors = require("weather.errors")
	eq(errors.is_retryable_error(429), true)
	eq(errors.is_retryable_error(500), true)
	eq(errors.is_retryable_error(400), false)
	eq(errors.is_retryable_error(nil), false)
end)

test("meteo: build_params requests current, hourly, daily and units", function()
	local meteo = require("weather.sources.meteo")
	local Config = require("weather.config")
	local cfg = Config.merge(nil, {
		forecast_days = 3,
		units = { temperature = "fahrenheit", wind_speed = "mph", precipitation = "inch" },
	})
	local params = meteo.build_params({ lat = 34.1, lon = 74.8 }, cfg)
	eq(params.latitude, 34.1)
	eq(params.longitude, 74.8)
	eq(params.forecast_days, 3)
	eq(params.temperature_unit, "fahrenheit")
	eq(params.wind_speed_unit, "mph")
	eq(params.precipitation_unit, "inch")
	eq(params.timezone, "auto")
	contains(params.current, "weather_code")
	contains(params.daily, "temperature_2m_max")
	contains(params.hourly, "precipitation_probability")
end)

test("meteo: parse builds the weather model", function()
	local meteo = require("weather.sources.meteo")
	local weather = meteo.parse(meteo_payload, {
		icons = require("weather.wmo").icons,
		location = { lat = 34.0787, lon = 74.7659, city = "Srinagar", country = "India" },
	})
	truthy(weather)
	eq(weather.city, "Srinagar")
	eq(weather.country, "India")
	eq(weather.temperature, -5.9)
	eq(weather.temp, "-5.9°C")
	eq(weather.unit, "°C")
	eq(weather.apparent_temp, "-9.2°C")
	eq(weather.humidity, 78)
	eq(weather.wind_speed, 4.3)
	eq(weather.wind_unit, "km/h")
	eq(weather.description, "Clear sky")
	eq(weather.condition, "clear")
	eq(weather.condition_icon, "🌙")
	eq(weather.high, -0.2)
	eq(weather.low, -9.4)
	eq(weather.precip_probability, 5)
	eq(weather.sunrise, "2026-12-31T07:30")
	eq(#weather.daily, 2)
	eq(weather.daily[2].description, "Slight rain")
	eq(weather.daily[2].condition, "rain")
	eq(weather.daily[2].icon, "🌧️")
	eq(#weather.hourly, 3)
	eq(weather.hourly[1].time, "2026-12-31T22:00")
	eq(weather.hourly[3].time, "2027-01-01T00:00")
end)

test("meteo: parse handles API errors and missing current", function()
	local meteo = require("weather.sources.meteo")
	local weather, err = meteo.parse({ error = true, reason = "Latitude out of range" }, {})
	eq(weather, nil)
	eq(err, "Latitude out of range")
	weather, err = meteo.parse({}, {})
	eq(weather, nil)
	truthy(err and err:find("current", 1, true))
	weather, err = meteo.parse(nil, {})
	eq(weather, nil)
	truthy(err)
end)

test("meteo: unknown weather code does not crash", function()
	local meteo = require("weather.sources.meteo")
	local payload = vim.deepcopy(meteo_payload)
	payload.current.weather_code = 1234
	payload.current.is_day = 1
	local weather = meteo.parse(payload, { icons = require("weather.wmo").icons })
	truthy(weather)
	eq(weather.condition, "unknown")
	eq(weather.description, "Unknown")
	truthy(weather.temp)
end)

test("meteo: custom icons apply", function()
	local meteo = require("weather.sources.meteo")
	local icons = vim.tbl_deep_extend("force", {}, require("weather.wmo").icons, {
		day = { rain = "RAIN" },
		night = { clear = "MOON" },
	})
	local weather = meteo.parse(meteo_payload, { icons = icons })
	eq(weather.condition_icon, "MOON")
	local payload = vim.deepcopy(meteo_payload)
	payload.current.weather_code = 61
	payload.current.is_day = 1
	weather = meteo.parse(payload, { icons = icons })
	eq(weather.condition_icon, "RAIN")
end)

test("usgs: build_params uses configured radius and magnitude", function()
	local usgs = require("weather.sources.usgs")
	local Config = require("weather.config")
	local cfg = Config.merge(nil, {
		alerts = { earthquakes = { minimum_magnitude = 5.2, radius_km = 120 } },
	})
	local now = 1767225600
	local params = usgs.build_params({ lat = 34.1, lon = 74.8 }, cfg, now, now)
	eq(params.format, "geojson")
	eq(params.orderby, "time")
	eq(params.minmagnitude, 5.2)
	eq(params.maxradiuskm, 120)
	eq(params.latitude, 34.1)
	eq(params.longitude, 74.8)
	eq(params.endtime, "2026-01-01T00:00:00Z")
	eq(params.starttime, "2025-12-31T23:59:59Z")
end)

test("usgs: parse extracts event fields", function()
	local usgs = require("weather.sources.usgs")
	local payload = {
		type = "FeatureCollection",
		metadata = { count = 2 },
		features = {
			{
				id = "q1",
				properties = { mag = 4.5, place = "10 km N of Somewhere", time = 1767225600000, tsunami = 0 },
				geometry = { coordinates = { 74.8, 34.1, 10.5 } },
			},
			{
				id = "q2",
				properties = { mag = 5.2, place = "20 km S of Elsewhere", time = 1767229200000, tsunami = 1 },
				geometry = { coordinates = { 74.9, 34.2, 5.0 } },
			},
		},
	}
	local events = usgs.parse(payload)
	eq(#events, 2)
	eq(events[1].id, "q1")
	eq(events[1].magnitude, 4.5)
	eq(events[1].place, "10 km N of Somewhere")
	eq(events[1].latitude, 34.1)
	eq(events[1].longitude, 74.8)
	eq(events[1].depth, 10.5)
	eq(events[1].tsunami, false)
	eq(events[2].tsunami, true)
end)

test("usgs: parse handles empty and error payloads", function()
	local usgs = require("weather.sources.usgs")
	local events, err = usgs.parse({ features = {} })
	eq(events, {})
	eq(err, nil)
	events, err = usgs.parse({ error = true, reason = "bad query" })
	eq(events, nil)
	eq(err, "bad query")
	events, err = usgs.parse(nil)
	eq(events, nil)
	truthy(err)
end)

test("location: parse IP response", function()
	local location = require("weather.location")
	local loc, err = location.parse_ip({
		success = true,
		latitude = 34.0856535,
		longitude = 74.8055478,
		city = "Srinagar",
		region = "Jammu and Kashmir",
		country = "India",
	})
	eq(err, nil)
	eq(loc.lat, 34.0856535)
	eq(loc.lon, 74.8055478)
	eq(loc.city, "Srinagar")
	eq(loc.name, "Srinagar")
	eq(loc.country, "India")
	eq(loc.source, "ip")
	loc, err = location.parse_ip({ success = false, message = "reserved range" })
	eq(loc, nil)
	eq(err, "reserved range")
	loc, err = location.parse_ip({ success = true, latitude = "nope", longitude = 1 })
	eq(loc, nil)
	truthy(err)
end)

test("location: parse reverse geocode priority", function()
	local location = require("weather.location")
	local place = location.parse_reverse({
		address = { city = "Srinagar", town = "Ignored", suburb = " Maisuma ", country = "India" },
	})
	eq(place.city, "Srinagar")
	eq(place.suburb, "Maisuma")
	eq(place.country, "India")
	place = location.parse_reverse({ address = { village = "Pampore", county = "Pulwama" } })
	eq(place.city, "Pampore")
	place = location.parse_reverse({ address = { county = "Pulwama" } })
	eq(place.city, "Pulwama")
	eq(location.parse_reverse({}), nil)
end)

test("data: roundtrip, cache and last query times", function()
	local Data = require("weather.data")
	local dir = vim.fn.tempname() .. "_data"
	vim.fn.mkdir(dir, "p")
	local path = dir .. "/state.json"
	local data = Data.new(path)
	eq(data:get_last_query_time("meteo"), nil)
	data:set_last_query_time("meteo", 111, true)
	data:set_cache("last_weather", { temp = "20°C" }, true)
	eq(data:save(), true)
	local loaded = Data.new(path)
	eq(loaded:get_last_query_time("meteo"), 111)
	eq(loaded:get_cache("last_weather"), { temp = "20°C" })
	loaded:set_cache("last_weather", nil)
	eq(Data.new(path):get_cache("last_weather"), nil)
	vim.fn.delete(dir, "rf")
end)

test("data: migrates v1 state and tolerates corrupt files", function()
	local Data = require("weather.data")
	local dir = vim.fn.tempname() .. "_data_v1"
	vim.fn.mkdir(dir, "p")
	local path = dir .. "/state.json"
	vim.fn.writefile({
		vim.json.encode({
			context = {
				meteo = { last_query_time = 100 },
				usgs = { last_query_time = 200 },
			},
		}),
	}, path)
	local data = Data.new(path)
	eq(data:get_last_query_time("meteo"), 100)
	eq(data:get_last_query_time("usgs"), 200)

	vim.fn.writefile({ "{not json" }, path)
	local corrupt = Data.new(path)
	eq(corrupt:get_last_query_time("meteo"), nil)
	corrupt:set_cache("x", 1)
	eq(Data.new(path):get_cache("x"), 1)
	vim.fn.delete(dir, "rf")
end)

test("core: loads cached weather and persists path", function()
	local Data = require("weather.data")
	local Core = require("weather.core")
	local dir = vim.fn.tempname() .. "_core"
	vim.fn.mkdir(dir, "p")
	local path = dir .. "/state.json"
	local fixture = weather_fixture()
	local data = Data.new(path)
	data:set_cache("last_weather", fixture)
	local core = Core.new({ _state_path = path })
	truthy(core.state.weather)
	eq(core.state.weather.city, "Srinagar")
	eq(core:get().weather.temp, "-5.9°C")
	core:stop()
	vim.fn.delete(dir, "rf")
end)

test("core: refresh completion callbacks run when batch finishes", function()
	local Data = require("weather.data")
	local Core = require("weather.core")
	local Config = require("weather.config")
	local dir = vim.fn.tempname() .. "_core_callback"
	vim.fn.mkdir(dir, "p")
	local path = dir .. "/state.json"
	local data = Data.new(path)
	data:set_cache("revgeo:1,2", { city = "Testville" })
	local core = Core.new({ _state_path = path })
	core.config = Config.merge(nil, {
		location = { lat = 1, lon = 2 },
		sources = { weather = false, earthquakes = false },
	})
	local seen
	local started = core:refresh({
		on_complete = function(state)
			seen = state
		end,
	})
	eq(started, true)
	truthy(seen == core.state)
	eq(seen.errors.location, nil)
	core:stop()
	vim.fn.delete(dir, "rf")
end)

test("core: subscribe, publish and unsubscribe", function()
	local Core = require("weather.core")
	local core = Core.new({ _state_path = vim.fn.tempname() .. "/s.json" })
	local received = 0
	core:subscribe("t", function(state)
		received = received + 1
		truthy(state == core.state)
	end)
	eq(received, 0)
	core.state.weather = { temp = "1°C" }
	core:_publish()
	eq(received, 1)
	core:subscribe("t", function() end)
	truthy(core.subscribers.t)
	core:unsubscribe("t")
	eq(core.subscribers.t, nil)
	core.state.weather = nil
end)

test("notify: formatting", function()
	local Notify = require("weather.notify")
	eq(
		Notify.format_weather({
			condition_icon = "⛈️",
			description = "Thunderstorm",
			temp = "24.1°C",
		}),
		"⛈️ Thunderstorm · 24.1°C"
	)
	local quake = Notify.format_quake({
		magnitude = 4.5,
		place = "10 km N of Somewhere",
		depth = 10,
		time = 1767225600000,
	})
	contains(quake, "M4.5")
	contains(quake, "10 km N of Somewhere")
	contains(quake, "10 km deep")
end)

test("notify: dedupes alerts and errors", function()
	local Notify = require("weather.notify")
	local notifications = {}
	local original_notify = vim.notify
	vim.notify = function(message, level, opts)
		notifications[#notifications + 1] = { message = message, level = level, opts = opts }
	end

	local function make_fake()
		local fake = {
			config = {
				alerts = {
					weather = { enabled = true, min_severity = 2 },
					earthquakes = { enabled = true, minimum_magnitude = 4.0 },
					errors = { enabled = true },
				},
			},
			state = { weather = nil, earthquakes = {}, errors = {} },
		}
		function fake:get()
			return self.state
		end
		function fake:subscribe(_, callback)
			self.callback = callback
			callback(self.state)
		end
		function fake:unsubscribe()
			self.callback = nil
		end
		return fake
	end

	local fake = make_fake()
	Notify.attach(fake)

	fake.state.weather = {
		weather_code = 95,
		severity = 2,
		condition_icon = "⛈️",
		description = "Thunderstorm",
		temp = "20.0°C",
		condition = "thunderstorm",
	}
	fake.callback(fake.state)
	eq(#notifications, 1)
	fake.callback(fake.state)
	eq(#notifications, 1)

	fake.state.weather = {
		weather_code = 0,
		severity = 1,
		condition_icon = "☀️",
		description = "Clear sky",
		temp = "20.0°C",
	}
	fake.callback(fake.state)
	eq(#notifications, 1)

	fake.state.weather = {
		weather_code = 99,
		severity = 3,
		condition_icon = "⛈️",
		description = "Thunderstorm with heavy hail",
		temp = "18.0°C",
	}
	fake.callback(fake.state)
	eq(#notifications, 2)

	fake.state.earthquakes = {
		{ id = "a", magnitude = 4.5, place = "Somewhere", depth = 10, time = 1767225600000 },
	}
	fake.callback(fake.state)
	eq(#notifications, 3)
	contains(notifications[3].message, "M4.5")
	fake.callback(fake.state)
	eq(#notifications, 3)

	fake.state.earthquakes = {
		{ id = "a", magnitude = 4.5, place = "Somewhere", depth = 10, time = 1767225600000 },
		{ id = "b", magnitude = 3.0, place = "Tiny", depth = 5, time = 1767225700000 },
	}
	fake.callback(fake.state)
	eq(#notifications, 3)
	fake.state.earthquakes = {
		{ id = "b", magnitude = 5.0, place = "Larger", depth = 5, time = 1767225700000 },
	}
	fake.callback(fake.state)
	eq(#notifications, 4)

	fake.state.errors = { meteo = "offline" }
	fake.callback(fake.state)
	eq(#notifications, 5)
	eq(notifications[5].level, vim.log.levels.ERROR)
	fake.callback(fake.state)
	eq(#notifications, 5)
	fake.state.errors = {}
	fake.callback(fake.state)
	fake.state.errors = { meteo = "offline" }
	fake.callback(fake.state)
	eq(#notifications, 6)

	vim.notify = original_notify
end)

test("notify: background errors suppressed by default and manual errors format", function()
	local Notify = require("weather.notify")
	local notifications = {}
	local original_notify = vim.notify
	vim.notify = function(message)
		notifications[#notifications + 1] = message
	end

	local fake = {
		config = {
			alerts = {
				weather = { enabled = false },
				earthquakes = { enabled = false },
				errors = { enabled = false },
			},
		},
		state = { weather = nil, earthquakes = {}, errors = {} },
	}
	function fake:get()
		return self.state
	end
	function fake:subscribe(_, callback)
		self.callback = callback
		callback(self.state)
	end
	function fake:unsubscribe() end

	Notify.attach(fake)
	fake.state.errors = { meteo = "offline" }
	fake.callback(fake.state)
	eq(#notifications, 0)

	eq(Notify.format_errors({ meteo = "offline", usgs = "offline" }), "offline")
	eq(Notify.format_errors({ meteo = "weather down", usgs = "quakes down" }), "weather down\nquakes down")
	eq(Notify.format_errors({}), nil)
	vim.notify = original_notify
end)

test("notify: combines multiple new earthquakes into one summary", function()
	local Notify = require("weather.notify")
	local notifications = {}
	local original_notify = vim.notify
	vim.notify = function(message, level, opts)
		notifications[#notifications + 1] = { message = message, level = level, opts = opts }
	end

	local fake = {
		config = {
			alerts = {
				weather = { enabled = false },
				earthquakes = { enabled = true, minimum_magnitude = 4.5 },
				errors = { enabled = false },
			},
		},
		state = { weather = nil, earthquakes = {}, errors = {} },
	}
	function fake:get()
		return self.state
	end
	function fake:subscribe(_, callback)
		self.callback = callback
		callback(self.state)
	end
	function fake:unsubscribe() end

	Notify.attach(fake)
	fake.state.earthquakes = {
		{ id = "a", magnitude = 4.6, place = "Place A", depth = 10, time = 1767225600000 },
		{ id = "b", magnitude = 5.2, place = "Place B", depth = 12, time = 1767225660000 },
		{ id = "c", magnitude = 4.8, place = "Place C", depth = 8, time = 1767225720000 },
	}
	fake.callback(fake.state)
	eq(#notifications, 1)
	contains(notifications[1].message, "3 new earthquakes")
	contains(notifications[1].message, "strongest")
	contains(notifications[1].message, "M5.2")
	contains(notifications[1].message, "Place B")
	eq(notifications[1].level, vim.log.levels.WARN)
	fake.callback(fake.state)
	eq(#notifications, 1)
	vim.notify = original_notify
end)

test("notify: attach seeds cached state without duplicate alerts", function()
	local Notify = require("weather.notify")
	local notifications = {}
	local original_notify = vim.notify
	vim.notify = function(message)
		notifications[#notifications + 1] = message
	end
	local state = {
		weather = {
			weather_code = 95,
			severity = 2,
			condition_icon = "⛈️",
			description = "Thunderstorm",
			temp = "20.0°C",
		},
		earthquakes = { { id = "old", magnitude = 5.0, place = "Old quake", time = 1767225600000 } },
		errors = {},
	}
	local fake = { config = { alerts = { weather = { enabled = true, min_severity = 2 }, earthquakes = { enabled = true, minimum_magnitude = 5.0 } } }, state = state }
	function fake:get()
		return self.state
	end
	function fake:subscribe(_, callback)
		self.callback = callback
		callback(self.state)
	end
	function fake:unsubscribe() end

	Notify.attach(fake)
	eq(#notifications, 0)

	-- First fresh publish with the same condition must alert.
	fake.callback(fake.state)
	eq(#notifications, 1)
	contains(notifications[1], "Thunderstorm")
	fake.callback(fake.state)
	eq(#notifications, 1)
	vim.notify = original_notify
end)

test("ui: renders loading, data, forecast and errors", function()
	local UI = require("weather.ui")
	local loading = UI.render({ errors = {} }, {})
	contains(loading, "Fetching weather data...")

	local fixture = weather_fixture()
	local lines = UI.render({ weather = fixture, errors = {} }, {})
	local text = table.concat(lines, "\n")
	contains(text, "Srinagar, India")
	contains(text, "Clear sky")
	contains(text, "-5.9°C")
	contains(text, "Humidity 78%")
	contains(text, "Forecast")
	contains(text, "Slight rain")
	contains(text, "Next hours")
	contains(text, "Updated ")

	fixture.fetched_at = nil
	local offline = UI.render({
		weather = fixture,
		errors = { meteo = "Network error: offline" },
	}, {})
	contains(table.concat(offline, "\n"), "Network error: offline")
end)

test("lualine: default and custom components", function()
	local weather = require("weather")
	local core = weather._core
	local saved = {
		started = core._started,
		weather = core.state.weather,
		errors = core.state.errors,
		subscribers = core.subscribers,
	}
	core._started = true
	core.subscribers = {}
	core.state.weather = { condition_icon = "☀️", temp = "20.0°C", temperature = 20.0 }
	core.state.errors = {}
	local lualine = require("weather.lualine")
	eq(lualine.default_c()(), "☀️ 20.0°C")
	local custom = lualine.custom(function(w)
		return "T=" .. w.temp
	end)
	eq(custom(), "T=20.0°C")
	core.state.errors = { meteo = "offline" }
	local errored = lualine.default_c({ pending = "...", error = "ERR" })
	eq(errored(), "ERR")

	core._started = saved.started
	core.state.weather = saved.weather
	core.state.errors = saved.errors
	core.subscribers = saved.subscribers
end)

test("public API: dot and colon call styles", function()
	local weather = require("weather")
	local ok, err = weather.set_location("bad", "coords")
	eq(ok, false)
	eq(err, "Latitude and longitude must be numbers")
	ok, err = weather:set_location(91, 0)
	eq(ok, false)
	eq(err, "Latitude must be between -90 and 90")
	ok, err = weather:set_location(0, 181)
	eq(ok, false)
	eq(err, "Longitude must be between -180 and 180")

	truthy(type(weather.get()) == "table")
	truthy(type(weather.config) == "table")
	eq(weather.config.update_interval, 15 * 60 * 1000)
end)

print("------------------")
print(string.format("%d passed, %d failed", passed, failed))
io.stdout:flush()

if failed > 0 then
	vim.cmd("cq")
else
	vim.cmd("qa!")
end
