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

-- When one of a member's other characters is sitting in for them, what is
-- meant for the member travels to that character instead:
-- member -> { via = the character online, at = time }.
local routes = {}

local function sibHash(seat, name)
	name = name:lower()
	return ("%.0f%.0f"):format(ns.Store.Hash(seat .. "\1" .. name), ns.Store.Hash(name .. "\2" .. seat))
end

-- What a character tells the people it shares scenes with so that they can
-- recognise its player's other characters without learning their names.
-- `seat` is the character the list is given for: this one, or one of the
-- player's others it is sitting in for.
function Comm.Siblings(seat)
	seat = seat or ns.me
	local out = {}
	for full in pairs(ns.account.mine) do
		if full ~= seat and ns.IsId(full) and #out < 24 then
			out[#out + 1] = sibHash(seat, full)
		end
	end
	table.sort(out)
	return out
end

-- Remembers what `seat` said about its player's other characters.
function Comm.NoteSiblings(seat, list)
	if type(list) ~= "table" then
		return
	end
	local set, count = {}, 0
	for _, value in pairs(list) do
		if type(value) == "string" and #value <= 24 and count < 24 then
			set[value] = true
			count = count + 1
		end
	end
	ns.account.siblings = ns.account.siblings or {}
	ns.account.siblings[seat] = count > 0 and set or nil
end

-- A character may sit in for a member who named it, or for a member whose
-- player is known to be the same as that of one who did: two members who
-- each named the other.
local function mayStandIn(seat, sender)
	local all = ns.account.siblings
	local known = all and all[seat]
	if not known then
		return false
	end
	if known[sibHash(seat, sender)] then
		return true
	end
	for other, theirs in pairs(all) do
		if other ~= seat and theirs[sibHash(other, sender)] and theirs[sibHash(other, seat)] and known[sibHash(seat, other)] then
			return true
		end
	end
	return false
end

-- The character answering for `full` right now, if it is not `full` itself.
function Comm.Route(full)
	local route = routes[full]
	return route and route.via or nil
end

function Comm.Unroute(full)
	routes[full] = nil
end

-- Marks a packet about a scene as sent on behalf of the member this
-- character is sitting in for.
local function sign(packet)
	if packet.as ~= nil then
		return
	end
	local id = packet.s
	if type(id) == "table" then
		id = id.id
	end
	local scene = type(id) == "string" and ns.Store.Get(id) or nil
	if scene then
		local me = ns.Store.Me(scene)
		if me ~= ns.me then
			packet.as = me
		end
	end
end

-- Where a packet for `target` really goes, and the packet to send there.
local function address(target, packet)
	sign(packet)
	local via = Comm.Route(target)
	if not via then
		return target, packet
	end
	local copy = {}
	for key, value in pairs(packet) do
		copy[key] = value
	end
	copy.to = target
	return via, copy
end

local function noteWhisper(full, via)
	local key = ns.Short(via or full):lower()
	local entry = whispered[key]
	if not entry then
		entry = {}
		whispered[key] = entry
	end
	entry.full = full
	entry.at = GetTime()
end

-- Counters for /persona net: what left, what the game refused, what came in.
local stats = { sent = {}, got = 0, gotGuild = 0, unreachable = 0 }
local resultNames

local function countSend(didSend, result)
	local key = "ok"
	if didSend == false then
		if not resultNames then
			resultNames = {}
			for name, value in pairs(Enum and Enum.SendAddonMessageResult or {}) do
				resultNames[value] = name
			end
		end
		key = resultNames[result] or tostring(result)
	end
	stats.sent[key] = (stats.sent[key] or 0) + 1
end

local function onPartSent(arg, didSend, result)
	countSend(didSend, result)
	if not arg.target then
		return
	end
	noteWhisper(arg.target, arg.via)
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
	if not target or ns.Store.IsOwn(target) then
		return
	end
	local via
	via, packet = address(target, packet)
	local body = encode(packet)
	local whisperTarget = ns.WhisperTarget(via)
	prio = prio or "NORMAL"
	noteWhisper(target, via)

	if #body <= 255 then
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, body, "WHISPER", whisperTarget, target,
			onPartSent, { target = target, via = via, callback = callback })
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
			onPartSent, { target = target, via = via, callback = finish and callback or nil })
	end
end

-- Sends a packet to everyone online in the guild, over the guild's hidden
-- addon channel.
function Comm.Broadcast(packet, prio)
	local body = encode(packet)
	prio = prio or "NORMAL"
	if #body <= 255 then
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, body, "GUILD", nil, nil, onPartSent, {})
		return
	end
	local sid = nextStreamId()
	local pos, length = 1, #body
	while pos <= length do
		local chunk = body:sub(pos, pos + PART - 1)
		local finish = pos + PART > length
		local control = (pos == 1) and FIRST or (finish and LAST or MIDDLE)
		pos = pos + PART
		ChatThrottleLib:SendAddonMessage(prio, PREFIX, control .. sid .. chunk, "GUILD", nil, nil, onPartSent, {})
	end
end

-- Sends immediately, bypassing the throttle. Only for the farewell at logout,
-- when queued messages would never leave.
function Comm.SendNow(target, packet)
	local via
	via, packet = address(target, packet)
	local body = encode(packet)
	if #body <= 255 and C_ChatInfo and C_ChatInfo.SendAddonMessage then
		pcall(C_ChatInfo.SendAddonMessage, PREFIX, body, "WHISPER", ns.WhisperTarget(via))
	end
end

-- Packets from the guild channel are announced separately: only the few
-- kinds meant for it are ever acted on.
local function deliver(sender, body, guild)
	local packet = decode(body)
	if type(packet) ~= "table" or type(packet.k) ~= "string" then
		return
	end
	if guild then
		ns:Fire("PACKET_GUILD", sender, packet)
		return
	end
	if packet.as ~= nil then
		-- Sent by a member's other character on the member's behalf. It is
		-- believed only if the member named that character beforehand.
		local seat = packet.as
		if not ns.IsId(seat) or seat == sender or ns.Store.IsOwn(seat) or not mayStandIn(seat, sender) then
			return
		end
		routes[seat] = { via = sender, at = GetTime() }
		sender = seat
	elseif routes[sender] then
		routes[sender] = nil -- the member is on that character again
	end
	if packet.to ~= nil and (packet.to == ns.me or not ns.Store.IsOwn(packet.to)) then
		if packet.to ~= ns.me then
			return -- meant for a character that is not this player's
		end
		packet.to = nil
	end
	ns:Fire("PACKET", sender, packet)
end

local function onAddonMessage(prefix, text, channel, sender)
	if prefix ~= PREFIX or (channel ~= "WHISPER" and channel ~= "GUILD") or type(text) ~= "string" or text == "" then
		return
	end
	local guild = channel == "GUILD"
	stats.lastRaw = tostring(sender)
	sender = ns.Full(sender)
	if not sender or sender == ns.me then
		stats.own = (stats.own or 0) + 1
		return
	end
	if guild then
		stats.gotGuild = stats.gotGuild + 1
	else
		stats.got = stats.got + 1
	end
	stats.lastFrom, stats.lastAt = sender, GetTime()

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
				stats.unreachable = stats.unreachable + 1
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

-- What the connection has been doing since login, for /persona net.
function Comm.Report()
	local now = GetTime()
	local lines = {}
	local function add(text)
		lines[#lines + 1] = text
	end
	local given, family = UnitName("player")
	add(("Persona %s, protocol %d. I am \"%s\" (game says \"%s\" / \"%s\"), names %s.")
		:format(tostring(ns.VERSION), ns.PROTO, tostring(ns.me), tostring(given), tostring(family), ns.regional and "regional" or "realm"))
	local registered = "unknown"
	if C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered then
		local ok, value = pcall(C_ChatInfo.IsAddonMessagePrefixRegistered, PREFIX)
		registered = ok and tostring(value) or "error"
	end
	local queued = 0
	for _, prio in pairs(ChatThrottleLib and ChatThrottleLib.Prio or {}) do
		for _ in pairs(prio.ByName or {}) do
			queued = queued + 1
		end
	end
	add(("Prefix registered: %s. Lockdown: %s. Throttle library %s, %d queue(s) waiting, choking: %s.")
		:format(registered, tostring(Comm.Locked()), tostring(ChatThrottleLib and ChatThrottleLib.version), queued,
			tostring(ChatThrottleLib and ChatThrottleLib.bChoking)))
	local sent = {}
	for key, count in pairs(stats.sent) do
		sent[#sent + 1] = key .. " " .. count
	end
	table.sort(sent)
	add("Sent: " .. (#sent > 0 and table.concat(sent, ", ") or "nothing") .. ".")
	add(("Received: %d whispered, %d guild, %d of my own. Last from %s (%s). Last raw sender \"%s\". Not-found replies: %d.")
		:format(stats.got, stats.gotGuild, stats.own or 0, tostring(stats.lastFrom),
			stats.lastAt and ("%.0f s ago"):format(now - stats.lastAt) or "never", tostring(stats.lastRaw), stats.unreachable))
	local names = {}
	for full in pairs(ns.peers or {}) do
		names[#names + 1] = full
	end
	table.sort(names)
	for _, full in ipairs(names) do
		local p = ns.peers[full]
		local function ago(value)
			return value and value > 0 and ("%.0f s"):format(now - value) or "never"
		end
		add(("  %s: %s, heard %s, greeted %s, probed %s, not found %s")
			:format(full, p.online and "online" or "offline", ago(p.last), ago(p.sent), ago(p.probe), ago(p.gone)))
	end
	return lines
end
