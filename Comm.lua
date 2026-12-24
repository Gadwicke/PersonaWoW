-- Comm: packets between players over hidden addon whispers.
-- Handles compression, splitting into 255-byte parts, reassembly, throttling
-- (through ChatThrottleLib) and noticing when a whisper target is offline.

local _, ns = ...

local Comm = {}
ns.Comm = Comm

local PREFIX = ns.PREFIX
local PART = 252 -- 255 minus a control byte and a two-byte stream id
local MAX_PACKET = 96 * 1024

local FIRST, MIDDLE, LAST = "\1", "\2", "\3"

local LibDeflate = LibStub and LibStub("LibDeflate", true)

local streamCounter = 0
local incoming = {} -- sender .. stream id -> { parts, size, at }
local whispered = {} -- lower-case short name -> { full = name, at = time }

local function nextStreamId()
	streamCounter = (streamCounter + 1) % 3600
	return string.char(48 + math.floor(streamCounter / 60), 48 + streamCounter % 60)
end

local function encode(packet)
	local data = ns.Codec.Serialize(packet)
	if LibDeflate and #data > 160 then
		local compressed = LibDeflate:CompressDeflate(data, { level = 6 })
		local encoded = compressed and LibDeflate:EncodeForWoWAddonChannel(compressed)
		if encoded and #encoded + 20 < #data then
			return "Z" .. encoded
		end
	end
	return "P" .. data
end

local function decode(body)
	local kind = body:sub(1, 1)
	local data = body:sub(2)
	if kind == "Z" then
		if not LibDeflate then return nil end
		local decoded = LibDeflate:DecodeForWoWAddonChannel(data)
		if not decoded then return nil end
		data = LibDeflate:DecompressDeflate(decoded)
		if not data or #data > MAX_PACKET * 8 then return nil end
	elseif kind ~= "P" then
		return nil
	end
	return ns.Codec.Deserialize(data)
end

local function noteWhisper(full)
	local key = ns.Short(full):lower()
	local entry = whispered[key]
	if not entry then
		entry = {}
		whispered[key] = entry
	end
	entry.full = full
	entry.at = GetTime()
end

local function onPartSent(arg, didSend)
	noteWhisper(arg.target)
	if arg.callback then
		arg.callback(didSend ~= false)
	end
end

-- True when the game is refusing addon messages (for example in a restricted
-- encounter on clients that have such a lockdown).
function Comm.Locked()
	local info = C_ChatInfo
	if info and info.InChatMessagingLockdown then
		local ok, locked = pcall(info.InChatMessagingLockdown)
		return ok and locked or false
	end
	return false
end

-- Sends a packet (a table) to one player.
-- prio is "ALERT", "NORMAL" or "BULK". callback(sent) runs once the last part
-- has left the throttle queue.
function Comm.Send(target, packet, prio, callback)
	if not target or target == ns.me then
		return
	end
	local body = encode(packet)
	local whisperTarget = ns.WhisperTarget(target)
	prio = prio or "NORMAL"
	noteWhisper(target)

	if #body <= 255 then
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, body, "WHISPER", whisperTarget, target,
			onPartSent, { target = target, callback = callback })
		return
	end

	local sid = nextStreamId()
	local pos, length = 1, #body
	while pos <= length do
		local chunk = body:sub(pos, pos + PART - 1)
		local finish = pos + PART > length
		local control = (pos == 1) and FIRST or (finish and LAST or MIDDLE)
		pos = pos + PART
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, control .. sid .. chunk, "WHISPER", whisperTarget, target,
			onPartSent, { target = target, callback = finish and callback or nil })
	end
end

-- Sends a packet to everyone online in the guild, over the guild's hidden
-- addon channel.
function Comm.Broadcast(packet, prio)
	local body = encode(packet)
	prio = prio or "NORMAL"
	if #body <= 255 then
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, body, "GUILD")
		return
	end
	local sid = nextStreamId()
	local pos, length = 1, #body
	while pos <= length do
		local chunk = body:sub(pos, pos + PART - 1)
		local finish = pos + PART > length
		local control = (pos == 1) and FIRST or (finish and LAST or MIDDLE)
		pos = pos + PART
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, control .. sid .. chunk, "GUILD")
	end
end

-- Sends immediately, bypassing the throttle. Only for the farewell at logout,
-- when queued messages would never leave.
function Comm.SendNow(target, packet)
	local body = encode(packet)
	if #body <= 255 and C_ChatInfo and C_ChatInfo.SendAddonMessage then
		pcall(C_ChatInfo.SendAddonMessage, PREFIX, body, "WHISPER", ns.WhisperTarget(target))
	end
end

-- Packets from the guild channel are announced separately: only the few
-- kinds meant for it are ever acted on.
local function deliver(sender, body, guild)
	local packet = decode(body)
	if type(packet) == "table" and type(packet.k) == "string" then
		ns:Fire(guild and "PACKET_GUILD" or "PACKET", sender, packet)
	end
end

local function onAddonMessage(prefix, text, channel, sender)
	if prefix ~= PREFIX or (channel ~= "WHISPER" and channel ~= "GUILD") or type(text) ~= "string" or text == "" then
		return
	end
	local guild = channel == "GUILD"
	sender = ns.Full(sender)
	if not sender or sender == ns.me then
		return
	end

	local control = text:sub(1, 1)
	if control ~= FIRST and control ~= MIDDLE and control ~= LAST then
		deliver(sender, text, guild)
		return
	end

	local key = (guild and "G\1" or "") .. sender .. text:sub(2, 3)
	local chunk = text:sub(4)
	local stream = incoming[key]
	if control == FIRST then
		stream = { parts = {}, size = 0 }
		incoming[key] = stream
	elseif not stream then
		return -- we missed the start of this packet
	end
	stream.parts[#stream.parts + 1] = chunk
	stream.size = stream.size + #chunk
	stream.at = GetTime()
	if stream.size > MAX_PACKET then
		incoming[key] = nil
		return
	end
	if control == LAST then
		incoming[key] = nil
		deliver(sender, table.concat(stream.parts), guild)
	end
end

-- "No player named 'X' is currently playing." tells us a member went offline.
local notFoundPattern

local function offlineTarget(text)
	if type(text) ~= "string" then
		return nil
	end
	if issecretvalue and issecretvalue(text) then
		return nil
	end
	local name = text:match(notFoundPattern)
	if not name then
		return nil
	end
	local short = name:match("^([^%-]+)") or name
	local entry = whispered[name:lower()] or whispered[short:lower()]
	if entry and GetTime() - entry.at < 12 then
		return entry.full
	end
	return nil
end

local function systemFilter(_, _, text)
	if offlineTarget(text) then
		return true -- hide the error our own hidden whisper caused
	end
	return false
end

ns:On("LOGIN", function()
	local template = ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
	notFoundPattern = "^" .. template:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"

	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	end

	local frame = CreateFrame("Frame")
	frame:RegisterEvent("CHAT_MSG_ADDON")
	frame:RegisterEvent("CHAT_MSG_SYSTEM")
	frame:SetScript("OnEvent", function(_, event, ...)
		if event == "CHAT_MSG_ADDON" then
			onAddonMessage(...)
		else
			local full = offlineTarget((...))
			if full then
				ns:Fire("PEER_UNREACHABLE", full)
			end
		end
	end)

	if ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
		ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", systemFilter)
	elseif ChatFrame_AddMessageEventFilter then
		ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", systemFilter)
	end

	-- Drop half-received packets whose sender went quiet.
	C_Timer.NewTicker(60, function()
		local now = GetTime()
		for key, stream in pairs(incoming) do
			if now - (stream.at or 0) > 120 then
				incoming[key] = nil
			end
		end
	end)
end)
