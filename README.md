# weather.nvim

[![tests](https://github.com/athar-qadri/weather.nvim/actions/workflows/tests.yml/badge.svg)](https://github.com/athar-qadri/weather.nvim/actions/workflows/tests.yml)

Weather in Neovim without API keys. Current conditions, hourly and 5-day forecast, statusline support, and optional severe-weather and earthquake alerts.

- **No API key, no plugin dependencies**: uses Open-Meteo for weather and USGS for earthquakes. Only Neovim 0.10+ and `curl` are required.
- **Auto location**: detects your approximate location from your IP over HTTPS, or set fixed coordinates.
- **Panel**: `:Weather` opens a floating panel with current conditions, next hours, and a 5-day forecast.
- **Statusline**: ready-made lualine component; `get()` and `subscribe()` for custom statuslines.
- **Alerts**: earthquake alerts for M5+ within 500 km by default; optional weather alerts for notable/severe conditions. Multiple new quakes are combined into one summary.
- **Fast startup**: caches the last successful weather so the statusline has data immediately.
- **Private by default**: no telemetry; state is stored locally in `stdpath("data")/weather/state.json`.

## Preview

```text
Srinagar, India
🌙  Clear sky
-5.9°C  ·  Feels like -9.0°C
Humidity 86%  ·  Wind 0 km/h  ·  Rain 8%
H -0.2°C  ·  L -9.4°C  ·  ↑ 07:35  ·  ↓ 17:31
Forecast
Today     🌫️ Fog                    -0°/-9°   8%
Tomorrow  🌫️ Fog                    0°/-14°   0%
Sat       🌨️ Slight snowfall        0°/-9°  41%
Sun       🌨️ Heavy snow showers     1°/-5°  92%
Mon       🌨️ Heavy snow showers     1°/-10° 86%
Next hours
22:00 🌙 -6°   23:00 🌙 -7°   00:00 🌙 -8°
01:00 🌙 -9°   02:00 🌫️ -11°  03:00 🌫️ -12°
Updated 22:23 · r refresh · q close
```

## Installation

Requires Neovim 0.10+ and `curl` on your `PATH`. No Lua plugin dependencies.

### lazy.nvim

```lua
{
  "athar-qadri/weather.nvim",
  event = "VeryLazy", -- background updates + alerts
  opts = {},
}
```

With `opts = {}`, the plugin starts with defaults: IP-based location, 15-minute updates, earthquake alerts on for M5+, weather alerts off, and background error popups off.

If you only need the panel and commands, lazy-load on command instead:

```lua
{
  "athar-qadri/weather.nvim",
  cmd = { "Weather", "WeatherNow", "WeatherSetLocation", "WeatherUseIPLocation" },
  opts = {
    location = { lat = 34.0787, lon = 74.7659 },
    units = { temperature = "celsius" },
  },
}
```

### Manual setup

```lua
require("weather").setup({
  location = { lat = 34.0787, lon = 74.7659 }, -- optional; omit for IP detection
  update_interval = 15 * 60 * 1000,           -- milliseconds
  forecast_days = 5,
  units = {
    temperature = "celsius",                  -- celsius | fahrenheit
    wind_speed = "kmh",                       -- kmh | ms | mph | kn
    precipitation = "mm",                     -- mm | inch
  },
  sources = {
    weather = true,
    earthquakes = true,
  },
  alerts = {
    weather = {
      enabled = false,
      min_severity = 2,                       -- 1 normal, 2 notable, 3 severe
    },
    earthquakes = {
      enabled = true,
      minimum_magnitude = 5.0,
      radius_km = 500,
    },
    errors = {
      enabled = false,                        -- true: popup for background fetch errors
    },
  },
  -- icons deep-merge over defaults; override any day/night icon:
  -- icons = { day = { clear = "☀" }, night = { clear = "☾" } },
})
```

Calls to `setup()` merge with the current config. The old `settings` / `default` config shape from v1 is still accepted and translated.

### Configuration reference

| Option | Default | Description |
| --- | --- | --- |
| `location` | `nil` | Fixed `{ lat = ..., lon = ... }`; `nil` uses IP detection |
| `update_interval` | `900000` | Fetch interval in milliseconds |
| `forecast_days` | `5` | Forecast days, 1–16 |
| `timeout` | `10000` | HTTP timeout in milliseconds |
| `units.temperature` | `"celsius"` | `"celsius"` or `"fahrenheit"` |
| `units.wind_speed` | `"kmh"` | `"kmh"`, `"ms"`, `"mph"`, or `"kn"` |
| `units.precipitation` | `"mm"` | `"mm"` or `"inch"` |
| `sources.weather` | `true` | Fetch weather data |
| `sources.earthquakes` | `true` | Fetch earthquake data |
| `alerts.weather.enabled` | `false` | Notify when conditions reach `min_severity` |
| `alerts.weather.min_severity` | `2` | `1` normal (testing only), `2` notable, `3` severe |
| `alerts.earthquakes.enabled` | `true` | Notify on new earthquakes |
| `alerts.earthquakes.minimum_magnitude` | `5.0` | USGS minimum magnitude |
| `alerts.earthquakes.radius_km` | `500` | USGS search radius in km |
| `alerts.errors.enabled` | `false` | Background fetch errors pop up; errors always show in panel/statusline |
| `icons.day` / `icons.night` | built-in | Per-condition emoji/strings, deep-merged with defaults |

Valid condition keys: `clear`, `partly_cloudy`, `cloudy`, `fog`, `drizzle`, `freezing_rain`, `rain`, `snow`, `showers`, `snow_showers`, `thunderstorm`, `severe_thunderstorm`, `unknown`.

## Usage

| Command | Description |
| --- | --- |
| `:Weather` | Open the floating weather panel |
| `:WeatherNow` | Fetch fresh weather and earthquakes immediately; shows one popup if refresh fails |
| `:WeatherSetLocation <lat> <lon>` | Set a fixed location for this session |
| `:WeatherUseIPLocation` | Switch back to IP-based location detection |
| `:checkhealth weather` | Check Neovim version, `curl`, config, state, and last fetch |

Panel keys: `r` refreshes, `q` or `<Esc>` closes.

`WeatherSetLocation` applies to the current Neovim session. To persist a location, set `location` in your `setup()` config.

## Statusline

### lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      { require("weather.lualine").default_c() },
      -- other components...
    },
  },
})
```

Custom formatter:

```lua
{ require("weather.lualine").custom(function(w)
  return string.format("%s %.0f%s", w.condition_icon, w.temperature, w.unit)
end) }
```

### Any statusline / custom code

```lua
local weather = require("weather")
weather:ensure_started() -- starts with defaults if setup() was not called

local function render()
  local w = weather:get().weather
  if not w then
    return "..."
  end
  return w.condition_icon .. " " .. w.temp
end

weather:subscribe("my-statusline", function(state)
  -- state = { weather = ..., earthquakes = ..., location = ..., errors = ... }
  vim.cmd("redrawstatus")
end)
```

Weather fields include `temp`, `temperature`, `unit`, `description`, `condition`, `condition_icon`, `severity`, `apparent_temp`, `apparent_temperature`, `humidity`, `wind_speed`, `wind_unit`, `precipitation`, `high`, `low`, `precip_probability`, `sunrise`, `sunset`, `city`, `country`, `daily`, and `hourly`.

## API

```lua
local weather = require("weather")

weather.setup(opts)              -- configure, start/restart timer, fetch now
weather.ensure_started()         -- start with defaults if not configured
weather.get()                    -- latest state snapshot
weather.refresh(opts)            -- fetch now; optional { on_complete = function(state) end }
weather.subscribe(id, callback)  -- receive state updates; existing id replaced
weather.unsubscribe(id)
weather.set_location(lat, lon)   -- returns ok, err
weather.use_ip_location()
weather.stop()                   -- stop timers
```

Methods also work with colon syntax (`weather:setup(opts)`) for compatibility with v1.

## Data and privacy

- Weather: [Open-Meteo](https://open-meteo.com/) (HTTPS, no key)
- Earthquakes: [USGS Earthquake API](https://earthquake.usgs.gov/fdsnws/event/1/) (HTTPS, no key)
- IP location: [ipwho.is](https://ipwho.is/) (HTTPS, no key), cached for 6 hours
- Reverse geocoding for fixed coordinates: [Nominatim](https://nominatim.openstreetmap.org/) with a project User-Agent; cached locally
- State and cached weather: `stdpath("data")/weather/state.json`

Routine weather stays in the panel and statusline. Popups are reserved for rare, time-sensitive events:

- **Weather alerts** are off by default. When enabled, a popup fires only when the condition reaches `alerts.weather.min_severity` (default `2`: notable/severe) and changes. `min_severity = 1` is for testing only; it alerts on clear/cloudy weather.
- **Earthquake alerts** are on by default for new events at or above `minimum_magnitude` (default `5.0`). Multiple new quakes from one fetch are combined into one summary with the count and strongest event.
- **Errors** do not pop up in the background by default. They appear in `:Weather` and the statusline error icon. A manual `:WeatherNow` refresh shows one popup if it fails. Set `alerts.errors.enabled = true` to opt into background error popups.

By default `vim.notify` prints messages to the command line; Neovim does not show popups out of the box. For popup notifications, install a notification UI, configure it, and assign `vim.notify` (weather.nvim does not override your notification setup):

```lua
{
  "rcarriga/nvim-notify",
  config = function()
    local notify = require("notify")
    notify.setup({
      background_colour = "#000000", -- match your Normal background
      render = "minimal",
      max_width = 60,
      timeout = 5000,
    })
    vim.notify = notify
  end,
}
```

## Development

Run the test suite with Neovim 0.10+:

```bash
bash tests/run_tests.sh
```

Tests cover WMO code mapping, config migration/validation, HTTP URL/error handling, meteo and USGS parsing, location parsing, persistence, alert deduplication, UI rendering, and lualine components. No network access is required.

## License

GPL-3.0. See [LICENSE](LICENSE).
