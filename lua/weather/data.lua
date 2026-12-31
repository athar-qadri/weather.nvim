local M = {}

local Data = {}
Data.__index = Data

local function default_path()
	return vim.fn.stdpath("data") .. "/weather/state.json"
end

local function empty_state()
	return {
		version = 2,
		sources = {},
		cache = {},
	}
end

local function file_exists(path)
	local stat = vim.uv.fs_stat(path)
	return stat ~= nil
end

local function ensure_dir(path)
	local dir = vim.fn.fnamemodify(path, ":h")
	if dir and dir ~= "" then
		pcall(vim.fn.mkdir, dir, "p")
	end
end

--- Create a new persisted state store.
---@param path string|nil Override state file path (used by tests).
---@return WeatherData
function M.new(path)
	local self = setmetatable({
		path = path or default_path(),
		data = nil,
	}, Data)
	self.data = self:_load()
	return self
end

function Data:_load()
	if not file_exists(self.path) then
		return empty_state()
	end

	local file = io.open(self.path, "r")
	if not file then
		return empty_state()
	end
	local content = file:read("*a")
	file:close()
	if not content or content == "" then
		return empty_state()
	end

	local ok, decoded = pcall(vim.json.decode, content)
	if not ok or type(decoded) ~= "table" then
		return empty_state()
	end

	if type(decoded.sources) == "table" or type(decoded.cache) == "table" then
		return {
			version = 2,
			sources = type(decoded.sources) == "table" and decoded.sources or {},
			cache = type(decoded.cache) == "table" and decoded.cache or {},
		}
	end

	-- Migrate v1 state: { context = { meteo = { last_query_time = ... }, usgs = ... } }
	local migrated = empty_state()
	if type(decoded.context) == "table" then
		for _, source in ipairs({ "meteo", "usgs" }) do
			local entry = decoded.context[source]
			if type(entry) == "table" and type(entry.last_query_time) == "number" then
				migrated.sources[source] = { last_query_time = entry.last_query_time }
			end
		end
	end
	return migrated
end

--- Persist the state file. Writes atomically via a temp file when possible.
---@return boolean ok
function Data:save()
	ensure_dir(self.path)
	local encoded = vim.json.encode(self.data)
	local tmp = self.path .. ".tmp"

	local file = io.open(tmp, "w")
	if not file then
		return false
	end
	file:write(encoded)
	file:close()

	local ok, renamed = pcall(vim.uv.fs_rename, tmp, self.path)
	if not ok or not renamed then
		local direct = io.open(self.path, "w")
		if not direct then
			pcall(os.remove, tmp)
			return false
		end
		direct:write(encoded)
		direct:close()
		pcall(os.remove, tmp)
	end
	return true
end

---@param source string
---@return number|nil epoch
function Data:get_last_query_time(source)
	local entry = self.data.sources[source]
	if type(entry) == "table" then
		return tonumber(entry.last_query_time)
	end
	return nil
end

---@param source string
---@param epoch number
function Data:set_last_query_time(source, epoch, skip_save)
	self.data.sources[source] = self.data.sources[source] or {}
	self.data.sources[source].last_query_time = epoch
	if not skip_save then
		self:save()
	end
end

---@param key string
---@return any
function Data:get_cache(key)
	return self.data.cache[key]
end

---@param key string
---@param value any nil removes the key
function Data:set_cache(key, value, skip_save)
	self.data.cache[key] = value
	if not skip_save then
		self:save()
	end
end

M.Data = Data
return M
