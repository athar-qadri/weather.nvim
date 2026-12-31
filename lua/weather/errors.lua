local M = {}

local status_messages = {
	[400] = "Bad request",
	[401] = "Unauthorized",
	[403] = "Forbidden",
	[404] = "Not found",
	[408] = "Request timeout",
	[429] = "Rate limited; try again later",
	[500] = "Server error",
	[502] = "Bad gateway",
	[503] = "Service unavailable",
	[504] = "Gateway timeout",
}

--- Build a readable error message from an HTTP response.
---@param status number|nil
---@param body string|nil
---@param default string|nil
---@return string
function M.http_error_message(status, body, default)
	status = tonumber(status)

	if body and body ~= "" then
		local decoded
		local ok = pcall(function()
			decoded = vim.json.decode(body)
		end)
		if ok and type(decoded) == "table" then
			local reason = decoded.reason or decoded.message or decoded.error
			if type(reason) == "string" and reason ~= "" then
				return reason
			end
		end
	end

	if status and status_messages[status] then
		return string.format("%s (HTTP %d)", status_messages[status], status)
	end

	if status and status ~= 0 then
		return string.format("%s (HTTP %d)", default or "Request failed", status)
	end

	return default or "Request failed"
end

--- Whether an HTTP status code is worth retrying.
---@param status number|nil
---@return boolean
function M.is_retryable_error(status)
	status = tonumber(status)
	return status == 408 or status == 429 or (status ~= nil and status >= 500 and status <= 599)
end

--- Build a standard error table.
---@param message string
---@param code number|nil
---@param retryable boolean|nil
---@return { message: string, code: number|nil, retryable: boolean }
function M.create_error(message, code, retryable)
	return {
		message = message,
		code = code,
		retryable = retryable == true,
	}
end

return M
