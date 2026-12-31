local errors = require("weather.errors")

local M = {}

M.USER_AGENT = "weather.nvim (+https://github.com/athar-qadri/weather.nvim)"

local function urlencode(value)
	return (tostring(value):gsub("[^%w%-_%.~]", function(char)
		return string.format("%%%02X", string.byte(char))
	end))
end

--- Build a URL with a deterministic, URL-encoded query string.
---@param base string
---@param params table|nil
---@return string
function M.build_url(base, params)
	if type(params) ~= "table" then
		return base
	end

	local keys = {}
	for key, value in pairs(params) do
		if value ~= nil then
			keys[#keys + 1] = key
		end
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)

	local parts = {}
	for _, key in ipairs(keys) do
		parts[#parts + 1] = urlencode(key) .. "=" .. urlencode(params[key])
	end

	if #parts == 0 then
		return base
	end
	return base .. "?" .. table.concat(parts, "&")
end

--- Decode a JSON string.
---@param body string|nil
---@return table|nil data
---@return string|nil err
function M.decode(body)
	if type(body) ~= "string" or body == "" then
		return nil, "Empty response"
	end
	local ok, decoded = pcall(vim.json.decode, body)
	if not ok or type(decoded) ~= "table" then
		return nil, "Invalid JSON response"
	end
	return decoded
end

--- Split curl's stdout from the `-w "\n%{http_code}"` trailer.
---@param stdout string
---@return string body
---@return number status
function M.split_response(stdout)
	local body, status = stdout:match("^(.*)\n(%d%d%d)%s*$")
	if not body then
		return stdout or "", 0
	end
	return body, tonumber(status) or 0
end

--- Perform an async HTTP GET with curl and decode the JSON response.
--- Requires `vim.system` (Neovim 0.10+) and the `curl` executable.
---@param url string
---@param params table|nil
---@param opts { timeout?: number, user_agent?: string }|nil
---@param callback fun(err: string|nil, data: table|nil, status: number|nil)
function M.get_json(url, params, opts, callback)
	opts = opts or {}
	local timeout_ms = tonumber(opts.timeout) or 10000
	local timeout_s = string.format("%.3f", timeout_ms / 1000)
	local full_url = M.build_url(url, params)

	local cmd = {
		"curl",
		"-sS",
		"-L",
		"--max-time",
		timeout_s,
		"-A",
		opts.user_agent or M.USER_AGENT,
		"-H",
		"Accept: application/json",
		"-w",
		"\n%{http_code}",
		full_url,
	}

	local ok, err = pcall(vim.system, cmd, { text = true }, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				local stderr = vim.trim(result.stderr or "")
				if stderr == "" then
					stderr = "curl exited with code " .. tostring(result.code)
				end
				callback("Network error: " .. stderr, nil, nil)
				return
			end

			local body, status = M.split_response(result.stdout or "")
			if status < 200 or status >= 300 then
				callback(errors.http_error_message(status, body, "Request failed"), nil, status)
				return
			end

			local data, decode_err = M.decode(body)
			if not data then
				callback(decode_err, nil, status)
				return
			end
			callback(nil, data, status)
		end)
	end)

	if not ok then
		callback("Failed to start curl: " .. tostring(err), nil, nil)
	end
end

return M
