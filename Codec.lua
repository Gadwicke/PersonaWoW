-- Codec: a small, safe serialiser for wire packets.
-- Handles strings, numbers, booleans and nested tables. It never evaluates code.

local _, ns = ...

local Codec = {}
ns.Codec = Codec

local MAX_DEPTH = 8

local function write(value, out, depth)
	local kind = type(value)
	if kind == "string" then
		out[#out + 1] = "s" .. #value .. ":" .. value
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			error("cannot serialise number")
		end
		if value == math.floor(value) and math.abs(value) < 2 ^ 53 then
			out[#out + 1] = string.format("n%.0f;", value)
		else
			out[#out + 1] = string.format("n%.17g;", value)
		end
	elseif kind == "boolean" then
		out[#out + 1] = value and "T" or "F"
	elseif kind == "table" then
		if depth > MAX_DEPTH then
			error("table too deep")
		end
		out[#out + 1] = "{"
		for k, v in pairs(value) do
			local keyKind = type(k)
			if keyKind == "string" or keyKind == "number" then
				write(k, out, depth + 1)
				write(v, out, depth + 1)
			end
		end
		out[#out + 1] = "}"
	else
		error("cannot serialise " .. kind)
	end
end

function Codec.Serialize(value)
	local out = {}
	write(value, out, 0)
	return table.concat(out)
end

local function read(data, pos, depth)
	local tag = data:sub(pos, pos)
	if tag == "s" then
		local colon = data:find(":", pos + 1, true)
		if not colon then error("bad string") end
		local length = tonumber(data:sub(pos + 1, colon - 1))
		if not length or length < 0 or length ~= math.floor(length) then error("bad length") end
		local finish = colon + length
		if finish > #data then error("short string") end
		return data:sub(colon + 1, finish), finish + 1
	elseif tag == "n" then
		local semi = data:find(";", pos + 1, true)
		if not semi then error("bad number") end
		local value = tonumber(data:sub(pos + 1, semi - 1))
		if not value or value ~= value or value == math.huge or value == -math.huge then
			error("bad number")
		end
		return value, semi + 1
	elseif tag == "T" then
		return true, pos + 1
	elseif tag == "F" then
		return false, pos + 1
	elseif tag == "{" then
		if depth > MAX_DEPTH then error("too deep") end
		local result = {}
		pos = pos + 1
		while true do
			if pos > #data then error("unterminated table") end
			if data:sub(pos, pos) == "}" then
				return result, pos + 1
			end
			local key, value
			key, pos = read(data, pos, depth + 1)
			local keyKind = type(key)
			if keyKind ~= "string" and keyKind ~= "number" then error("bad key") end
			value, pos = read(data, pos, depth + 1)
			result[key] = value
		end
	end
	error("bad tag")
end

-- Returns the decoded value, or nil when the data is malformed.
function Codec.Deserialize(data)
	if type(data) ~= "string" or data == "" then
		return nil
	end
	local ok, value, pos = pcall(read, data, 1, 0)
	if not ok or pos ~= #data + 1 then
		return nil
	end
	return value
end
