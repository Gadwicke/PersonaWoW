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

-- ---------------------------------------------------------------------------
-- SHA-256, for proving that two characters belong to the same player.
-- ---------------------------------------------------------------------------

local band, bor, bxor, bnot = bit.band, bit.bor, bit.bxor, bit.bnot
local rshift, lshift = bit.rshift, bit.lshift

local K256 = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rotr(x, n)
	return bor(rshift(x, n), lshift(x, 32 - n))
end

local function add(a, b)
	return (a % 4294967296 + b % 4294967296) % 4294967296
end

local function sha256(text)
	local length = #text
	local padding = (55 - length) % 64
	local bits = length * 8
	text = text .. "\128" .. ("\0"):rep(padding) .. string.char(
		0, 0, 0, math.floor(bits / 4294967296) % 256,
		math.floor(bits / 16777216) % 256, math.floor(bits / 65536) % 256, math.floor(bits / 256) % 256, bits % 256)
	local h = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	local w = {}
	for block = 1, #text, 64 do
		for i = 1, 16 do
			local a, b, c, d = text:byte(block + (i - 1) * 4, block + i * 4 - 1)
			w[i] = a * 16777216 + b * 65536 + c * 256 + d
		end
		for i = 17, 64 do
			local x, y = w[i - 15], w[i - 2]
			local s0 = bxor(rotr(x, 7), rotr(x, 18), rshift(x, 3))
			local s1 = bxor(rotr(y, 17), rotr(y, 19), rshift(y, 10))
			w[i] = add(add(w[i - 16], s0), add(w[i - 7], s1))
		end
		local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
		for i = 1, 64 do
			local s1 = bxor(rotr(e, 6), rotr(e, 11), rotr(e, 25))
			local ch = bxor(band(e, f), band(bnot(e), g))
			local t1 = add(add(add(hh, s1), add(ch, K256[i])), w[i])
			local s0 = bxor(rotr(a, 2), rotr(a, 13), rotr(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local t2 = add(s0, maj)
			hh, g, f, e, d, c, b, a = g, f, e, add(d, t1), c, b, a, add(t1, t2)
		end
		h[1], h[2], h[3], h[4] = add(h[1], a), add(h[2], b), add(h[3], c), add(h[4], d)
		h[5], h[6], h[7], h[8] = add(h[5], e), add(h[6], f), add(h[7], g), add(h[8], hh)
	end
	return ("%08x%08x%08x%08x%08x%08x%08x%08x"):format(h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8])
end
Comm.Sha256 = sha256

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

Comm.MayStandIn = mayStandIn

-- A new character cannot have been named beforehand, so there is a second
-- way in. Every player has a secret kept with the account's saved data. A
-- member gives each person it shares scenes with a check value made from
-- that secret, the member's name and the other person's name. A character
-- that holds the same secret can then show the value the check was made
-- from. What one person is shown is of no use with anyone else.
local function accountKey()
	local key = ns.account.key
	if type(key) ~= "string" or #key ~= 64 then
		local seed = { tostring(ns.me), tostring(GetServerTime()), tostring(GetTime()), tostring(time()) }
		for i = 1, 16 do
			seed[#seed + 1] = tostring(math.random(0, 2147483646))
		end
		if debugprofilestop then
			seed[#seed + 1] = tostring(debugprofilestop())
		end
		key = sha256(table.concat(seed, "|"))
		ns.account.key = key
	end
	return key
end

-- What shows `whom` that this player is also the player of `seat`.
function Comm.Proof(seat, whom)
	return sha256(accountKey() .. "\1" .. seat:lower() .. "\1" .. whom:lower()):sub(1, 32)
end

local function checkOf(proof)
	return sha256("persona-check\1" .. proof):sub(1, 32)
end

-- What `seat` hands `whom` to test such a proof against later.
function Comm.Check(seat, whom)
	return checkOf(Comm.Proof(seat, whom))
end

-- Remembers the check `seat` gave to `whom`, one of this player's characters.
function Comm.NoteCheck(seat, whom, value)
	if type(value) ~= "string" or #value ~= 32 then
		return
	end
	ns.account.seatChecks = ns.account.seatChecks or {}
	local mine = ns.account.seatChecks[seat] or {}
	ns.account.seatChecks[seat] = mine
	mine[whom:lower()] = value
end

local function proves(seat, whom, proof)
	local all = ns.account.seatChecks
	local value = all and all[seat] and all[seat][whom:lower()]
	return value ~= nil and type(proof) == "string" and #proof == 32 and checkOf(proof) == value
end

-- The character answering for `full` right now, if it is not `full` itself.
function Comm.Route(full)
	local route = routes[full]
	return route and route.via or nil
end

function Comm.Unroute(full)
	routes[full] = nil
end

-- The characters that have sat in for `seat` before, most recent first.
-- When the member is not on their own character, these are tried too.
local KEEP_STANDINS = 4

function Comm.StandIns(seat)
	local known = ns.account.standIns and ns.account.standIns[seat]
	local out = {}
	for via in pairs(known or {}) do
		out[#out + 1] = via
	end
	table.sort(out, function(a, b)
		if known[a] ~= known[b] then
			return known[a] > known[b]
		end
		return a < b
	end)
	return out
end

local function noteStandIn(seat, via)
	ns.account.standIns = ns.account.standIns or {}
	local known = ns.account.standIns[seat] or {}
	ns.account.standIns[seat] = known
	known[via] = GetServerTime()
	local list = Comm.StandIns(seat)
	for i = KEEP_STANDINS + 1, #list do
		known[list[i]] = nil
	end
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
local function address(target, packet, through)
	sign(packet)
	local via = through or Comm.Route(target)
	if not via or via == target then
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
	entry.via = via ~= full and via or nil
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
-- has left the throttle queue. `through` sends it to that character instead,
-- marked as meant for `target`: a guess at who is sitting in for them.
function Comm.Send(target, packet, prio, callback, through)
	if not target or ns.Store.IsOwn(target) or (through and ns.Store.IsOwn(through)) then
		return
	end
	local via
	via, packet = address(target, packet, through)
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
		if not ns.IsId(seat) or seat == sender or ns.Store.IsOwn(seat) then
			return
		end
		if not mayStandIn(seat, sender) then
			local whom = type(packet.to) == "string" and packet.to or ns.me
			if packet.k ~= "hi" or not ns.Store.IsOwn(whom) or not proves(seat, whom, packet.pf) then
				return
			end
			-- Proven by the player's secret: known from here on.
			ns.account.siblings = ns.account.siblings or {}
			ns.account.siblings[seat] = ns.account.siblings[seat] or {}
			ns.account.siblings[seat][sibHash(seat, sender)] = true
		end
		routes[seat] = { via = sender, at = GetTime() }
		noteStandIn(seat, sender)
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
		-- A guess at a stand-in that turned out to be offline says nothing
		-- about the member.
		if entry.via and entry.via ~= Comm.Route(entry.full) then
			return entry.full, true
		end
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
			local full, guess = offlineTarget((...))
			if full and not guess then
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
