-- Circles: named groups that outlast a single scene.
--
-- A free circle is invite-based. Every member holds the whole record (name,
-- description, members and who the organizers are) and copies converge the
-- same way scene details do: each member entry and the details carry a stamp,
-- and the later stamp wins. Changes travel as hidden whispers:
--
--   cinv   invitation to a circle        cdec   invitation declined
--   cmeta  the record, or the part of it that changed
--
-- A guild circle belongs to a guild. Its members are the guild roster and its
-- organizers are the guild's upper ranks, so only a description and a few
-- settings are stored. Those travel over the guild's hidden addon channel and
-- reach everyone online at once:
--
--   ghi    "I use Persona" and how recent my copy of the settings is
--   gc     the settings
--   gh     a whispered answer to someone who has just logged in

local _, ns = ...

local Store, Comm, P = ns.Store, ns.Comm, ns.Proto

local C = {}
ns.Circles = C

-- Extension points for Events.lua.
C.guildHello = {} -- fn(packet): adds to what is said on the guild channel
C.guildHeard = {} -- fn(sender, packet): reads what a guildmate said

local MAX_MEMBERS = 80
local STATES = { ["in"] = true, inv = true, out = true }

local limits = {}
local function allow(key, seconds)
	local now = GetTime()
	local last = limits[key]
	if last and now - last < seconds then
		return false
	end
	limits[key] = now
	return true
end

local function isStamp(value)
	return type(value) == "number" and value > 0 and value < 1e14
end

function C.Get(id)
	return id and ns.db.circles[id] or nil
end

-- ---------------------------------------------------------------------------
-- The guild: who is in it, and their ranks
-- ---------------------------------------------------------------------------

local roster = { names = {}, count = 0, at = -1000 }
local guildSeen = {} -- guild member -> when they last said they use Persona

-- Guild name, this character's rank (0 is the guild master) and the guild's
-- realm; nil when not in a guild.
local function guildInfo()
	if not (IsInGuild and GetGuildInfo) or not IsInGuild() then
		return nil
	end
	local ok, name, _, rank, realm = pcall(GetGuildInfo, "player")
	if not ok or type(name) ~= "string" or name == "" then
		return nil
	end
	return name, tonumber(rank) or 99, realm
end

-- The id of the guild's circle. It is worked out from the guild's name so
-- that every member arrives at the same one without asking anybody.
local function guildId()
	local name, _, realm = guildInfo()
	if not name then
		return nil
	end
	if ns.regional then
		realm = ""
	elseif type(realm) ~= "string" or realm == "" then
		realm = ns.realm or ""
	else
		realm = realm:gsub("[%s%-]", "")
	end
	return "g" .. ("%.0f"):format(Store.Hash(name .. "\1" .. realm)), name
end

local function readRoster()
	local names, count = {}, 0
	if guildInfo() and GetNumGuildMembers and GetGuildRosterInfo then
		local ok, total = pcall(GetNumGuildMembers)
		for i = 1, ok and tonumber(total) or 0 do
			local okInfo, name, rankName, rankIndex, _, _, _, _, _, online = pcall(GetGuildRosterInfo, i)
			if okInfo and type(name) == "string" and not (issecretvalue and issecretvalue(name)) then
				local full = ns.Full(name)
				if full and ns.IsId(full) then
					names[full] = {
						rank = tonumber(rankIndex) or 99,
						rankName = type(rankName) == "string" and rankName or nil,
						online = online and true or false,
					}
					count = count + 1
				end
			end
		end
	end
	roster = { names = names, count = count, at = GetTime() }
end

local function getRoster()
	if GetTime() - roster.at > 30 then
		readRoster()
	end
	return roster
end

local function rankOf(full)
	if full == ns.me then
		local _, rank = guildInfo()
		return rank
	end
	local entry = getRoster().names[full]
	return entry and entry.rank or nil
end

-- The names of the guild's ranks, from the guild master down.
function C.RankNames()
	local out = {}
	if GuildControlGetNumRanks and GuildControlGetRankName then
		local ok, count = pcall(GuildControlGetNumRanks)
		for i = 1, ok and tonumber(count) or 0 do
			local okName, name = pcall(GuildControlGetRankName, i)
			out[i] = okName and type(name) == "string" and name ~= "" and name or ("Rank " .. i)
		end
	end
	if #out == 0 then
		for _, entry in pairs(getRoster().names) do
			if entry.rankName and entry.rank < 20 then
				out[entry.rank + 1] = entry.rankName
			end
		end
		for i = 1, 10 do
			if out[i] == nil then
				for j = i, 10 do
					out[j] = nil
				end
				break
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------------------
-- Membership
-- ---------------------------------------------------------------------------

function C.IsGuild(circle)
	return circle.kind == "guild"
end

function C.State(circle, full)
	if circle.kind == "guild" then
		if circle.id ~= guildId() then
			return nil
		end
		if full == ns.me or getRoster().names[full] then
			return "in"
		end
		return nil
	end
	local entry = circle.members[full]
	return entry and entry.s or nil
end

function C.Mine(circle)
	return C.State(circle, ns.me)
end

function C.IsOrganizer(circle, full)
	if circle.kind == "guild" then
		if circle.id ~= guildId() then
			return false
		end
		local rank = rankOf(full)
		return rank ~= nil and rank <= (circle.orank or 1)
	end
	local entry = circle.members[full]
	return entry ~= nil and entry.s == "in" and entry.r == "org"
end

local function bothIn(circle, full)
	return circle.kind ~= "guild" and C.State(circle, ns.me) == "in" and C.State(circle, full) == "in"
end

local function setMember(circle, full, state, role)
	local old = circle.members[full]
	-- Always later than the entry it replaces, whatever clock wrote that one.
	local stamp = ns.Stamp()
	if old and old.t >= stamp then
		stamp = old.t + 1
	end
	local joined = old and old.j or nil
	if state == "in" and not (old and old.s == "in") then
		joined = stamp
	end
	local r = old and old.r or nil
	if role ~= nil then
		r = role or nil
	end
	if state ~= "in" then
		r = nil
	end
	circle.members[full] = { s = state, t = stamp, j = joined, r = r }
end

local function active(circle)
	local count = 0
	for _, entry in pairs(circle.members) do
		if entry.s ~= "out" then
			count = count + 1
		end
	end
	return count
end

-- Everyone to show for a circle, as rows:
--   { full, online, user (runs Persona, as far as is known), org, invited, rank }
-- Organizers first, then people who are online, then by name.
function C.Roster(circle)
	local rows = {}
	if circle.kind == "guild" then
		local now = GetTime()
		local orank = circle.orank or 1
		local mine = false
		for full, entry in pairs(getRoster().names) do
			local me = full == ns.me
			mine = mine or me
			rows[#rows + 1] = {
				full = full,
				online = me or entry.online,
				user = me or P.User(full) ~= nil or (guildSeen[full] ~= nil and now - guildSeen[full] < 900),
				org = entry.rank <= orank,
				rank = entry.rankName,
			}
		end
		if not mine and circle.id == guildId() then
			rows[#rows + 1] = { full = ns.me, online = true, user = true, org = C.IsOrganizer(circle, ns.me) }
		end
	else
		for full, entry in pairs(circle.members) do
			if entry.s ~= "out" then
				local me = full == ns.me
				rows[#rows + 1] = {
					full = full,
					online = me or P.IsOnline(full),
					user = me or P.User(full) ~= nil,
					org = entry.s == "in" and entry.r == "org",
					invited = entry.s == "inv",
				}
			end
		end
	end
	local function weight(row)
		if row.invited then return 4 end
		if not row.online then return 3 end
		return row.org and 1 or 2
	end
	table.sort(rows, function(a, b)
		local wa, wb = weight(a), weight(b)
		if wa ~= wb then
			return wa < wb
		end
		return a.full < b.full
	end)
	return rows
end

-- Who a scene started for this circle would invite: its members, or for a
-- guild the members who are online with Persona. A scene holds 40 people.
function C.SceneInvitees(circle)
	local out = {}
	for _, row in ipairs(C.Roster(circle)) do
		if row.full ~= ns.me and not row.invited and #out < 39 then
			if circle.kind ~= "guild" or (row.online and row.user) then
				out[#out + 1] = row.full
			end
		end
	end
	return out
end

-- The circles to show: the guild's (once set up), then the others by name.
function C.List()
	local out = {}
	local id = guildId()
	for _, circle in pairs(ns.db.circles) do
		if circle.kind == "guild" then
			if circle.on and circle.id == id then
				out[#out + 1] = circle
			end
		elseif C.Mine(circle) == "in" then
			out[#out + 1] = circle
		end
	end
	table.sort(out, function(a, b)
		if (a.kind == "guild") ~= (b.kind == "guild") then
			return a.kind == "guild"
		end
		local na, nb = a.name:lower(), b.name:lower()
		if na ~= nb then
			return na < nb
		end
		return a.id < b.id
	end)
	return out
end

-- Circles of mine that `full` could be invited to.
function C.InviteTargets(full)
	local out = {}
	for _, circle in ipairs(C.List()) do
		if circle.kind ~= "guild" and C.CanInvite(circle, full) then
			out[#out + 1] = circle
		end
	end
	return out
end

-- ---------------------------------------------------------------------------
-- Free circles: the record on the wire
-- ---------------------------------------------------------------------------

-- The whole record, or with `only` (a list of names) just those members;
-- `details` adds the name and description to a partial record.
local function wire(circle, only, details)
	local members = {}
	if only then
		for _, full in ipairs(only) do
			local entry = circle.members[full]
			if entry then
				members[full] = { s = entry.s, t = entry.t, j = entry.j, r = entry.r }
			end
		end
	else
		for full, entry in pairs(circle.members) do
			members[full] = { s = entry.s, t = entry.t, j = entry.j, r = entry.r }
		end
	end
	local w = { id = circle.id, mb = members }
	if not only or details then
		w.ti, w.de, w.cr, w.mt, w.z = circle.name, circle.desc, circle.created, circle.metaTs, circle.extra
	end
	return w
end

-- Returns a sanitised copy of a received record, or nil if malformed.
-- `whole` is set when it carries the details as well as members.
local function clean(w)
	if type(w) ~= "table" then return nil end
	if type(w.id) ~= "string" or not w.id:match("^%w+$") or #w.id < 6 or #w.id > 24 then return nil end
	if type(w.mb) ~= "table" then return nil end
	local members, count = {}, 0
	for full, entry in pairs(w.mb) do
		if not ns.IsId(full) or type(entry) ~= "table" then return nil end
		if not STATES[entry.s] or not isStamp(entry.t) then return nil end
		if entry.j ~= nil and not isStamp(entry.j) then return nil end
		members[full] = { s = entry.s, t = entry.t, j = entry.j, r = entry.s == "in" and entry.r == "org" and "org" or nil }
		ns.Witness(entry.t)
		count = count + 1
		if count > 240 then return nil end
	end
	local out = { id = w.id, mb = members }
	if w.mt ~= nil then
		if type(w.ti) ~= "string" or type(w.de) ~= "string" or not isStamp(w.cr) or not isStamp(w.mt) then return nil end
		local name = ns.Trim((w.ti:gsub("[|%c]", "")))
		if name == "" then return nil end
		out.ti = ns.Clip(name, ns.LIMITS.circle)
		out.de = ns.Clip(w.de, ns.LIMITS.desc)
		out.cr, out.mt = w.cr, w.mt
		out.z = Store.CleanExtras(w.z)
		out.whole = true
		ns.Witness(w.mt)
	end
	return out
end

local function merge(circle, meta)
	local changed = false
	if meta.whole and meta.mt > circle.metaTs then
		circle.name, circle.desc, circle.metaTs, circle.extra = meta.ti, meta.de, meta.mt, meta.z
		changed = true
	end
	for full, entry in pairs(meta.mb) do
		local mine = circle.members[full]
		if not mine or entry.t > mine.t then
			circle.members[full] = entry
			changed = true
		end
	end
	return changed
end

local function fingerprint(circle)
	local names = {}
	for full in pairs(circle.members) do
		names[#names + 1] = full
	end
	table.sort(names)
	local parts = { circle.name, circle.desc, ("%.0f"):format(circle.metaTs) }
	for _, full in ipairs(names) do
		local entry = circle.members[full]
		parts[#parts + 1] = full .. ":" .. entry.s .. ":" .. (entry.r or "") .. ":" .. ("%.0f"):format(entry.t)
	end
	return Store.Hash(table.concat(parts, "\1"))
end

-- The stamp of the most recent change this copy holds.
local function latest(circle)
	local stamp = circle.metaTs
	for _, entry in pairs(circle.members) do
		if entry.t > stamp then
			stamp = entry.t
		end
	end
	return stamp
end

-- Other current members who are online.
local function audience(circle)
	local out = {}
	for full, entry in pairs(circle.members) do
		if full ~= ns.me and entry.s == "in" and P.IsOnline(full) then
			out[#out + 1] = full
		end
	end
	return out
end

-- Tells the members who are online about a change: `names` are the member
-- entries that changed, `details` whether the name or description did.
local function announce(circle, names, details, extra, list)
	local packet = { k = "cmeta", c = wire(circle, names, details) }
	for _, full in ipairs(list or audience(circle)) do
		if full ~= extra then
			Comm.Send(full, packet, "NORMAL")
		end
	end
	if extra then
		Comm.Send(extra, packet, "NORMAL")
	end
end

-- ---------------------------------------------------------------------------
-- Free circles: creating, inviting, joining and leaving
-- ---------------------------------------------------------------------------

function C.Create(name, desc)
	local stamp = ns.Stamp()
	local circle = {
		id = ns.NewId(12),
		kind = "free",
		name = ns.Clip(name, ns.LIMITS.circle),
		desc = ns.Clip(desc or "", ns.LIMITS.desc),
		created = stamp,
		metaTs = stamp,
		members = { [ns.me] = { s = "in", t = stamp, j = stamp, r = "org" } },
	}
	ns.db.circles[circle.id] = circle
	ns:Fire("CIRCLE", circle.id)
	return circle
end

function C.CanInvite(circle, full)
	if circle.kind == "guild" then
		return false, "A guild circle follows the guild's roster."
	end
	if C.Mine(circle) ~= "in" then
		return false, "You are not a member of this circle."
	end
	if not C.IsOrganizer(circle, ns.me) then
		return false, "Only a circle's organizers can invite people."
	end
	if full == ns.me or C.State(circle, full) == "in" then
		return false, ns.Short(full) .. " is already in this circle."
	end
	if C.State(circle, full) ~= "inv" and active(circle) >= MAX_MEMBERS then
		return false, "This circle is full."
	end
	local user = P.User(full)
	if user and user.v and user.v < ns.PROTO_CIRCLES then
		return false, ns.Short(full) .. " needs a newer version of Persona to join a circle."
	end
	return true
end

local function sendInvite(circle, full)
	Comm.Send(full, { k = "cinv", c = wire(circle), v = ns.PROTO, mv = ns.PROTO_MIN }, "NORMAL")
	limits["cinv:" .. circle.id .. full] = GetTime()
end

function C.Invite(circle, full)
	local ok, err = C.CanInvite(circle, full)
	if not ok then
		return false, err
	end
	setMember(circle, full, "inv")
	announce(circle, { full })
	sendInvite(circle, full)
	P.Hello(full, true) -- their reply says whether they are online, and which version they run
	local circleId = circle.id
	C_Timer.After(8, function()
		local current = C.Get(circleId)
		local user = P.User(full)
		if current and C.State(current, full) == "inv" and user and user.v and user.v < ns.PROTO_CIRCLES then
			ns.Print(ns.Short(full) .. " has an older version of Persona. They will see the invitation to \""
				.. current.name .. "\" once they update.")
		end
	end)
	ns:Fire("CIRCLE", circle.id)
	return true
end

local function offer(sender, meta)
	if not meta.whole then
		return
	end
	local mine, theirs = meta.mb[ns.me], meta.mb[sender]
	if not mine or mine.s == "out" or not theirs or theirs.s ~= "in" then
		return
	end
	local circle = C.Get(meta.id)
	if circle then
		local entry = circle.members and circle.members[ns.me]
		if entry and (entry.s == "in" or entry.t >= mine.t) then
			return
		end
	end
	local declined = ns.db.circleDeclined[meta.id]
	if declined and declined >= mine.t then
		return
	end
	if not ns.Social.AllowsInvite(sender) then
		return
	end
	local isNew = ns.db.circleInvites[meta.id] == nil
	ns.db.circleInvites[meta.id] = { meta = meta, from = sender, at = GetServerTime() }
	if isNew then
		ns:Fire("CIRCLE_INVITE", meta.id, sender, meta)
	end
	ns:Fire("CIRCLE_INVITES")
end

function C.Accept(id)
	local invite = ns.db.circleInvites[id]
	if not invite then
		return nil
	end
	ns.db.circleInvites[id] = nil
	ns.db.circleDeclined[id] = nil
	local meta = invite.meta
	local circle = C.Get(id)
	if circle and circle.kind ~= "guild" then
		merge(circle, meta)
	else
		circle = { id = meta.id, kind = "free", name = meta.ti, desc = meta.de, created = meta.cr,
			metaTs = meta.mt, extra = meta.z, members = meta.mb }
		ns.db.circles[id] = circle
	end
	setMember(circle, ns.me, "in")
	-- The inviter hears straight away. Everyone else is greeted, and the
	-- comparison that follows a greeting passes the news on.
	Comm.Send(invite.from, { k = "cmeta", c = wire(circle, { ns.me }) }, "NORMAL")
	for full, entry in pairs(circle.members) do
		if full ~= ns.me and entry.s == "in" then
			P.Hello(full, true)
		end
	end
	ns:Fire("CIRCLE_INVITES")
	ns:Fire("CIRCLE", id)
	return circle
end

function C.Decline(id)
	local invite = ns.db.circleInvites[id]
	if not invite then
		return
	end
	ns.db.circleInvites[id] = nil
	local mine = invite.meta.mb[ns.me]
	ns.db.circleDeclined[id] = mine and mine.t or ns.Stamp()
	Comm.Send(invite.from, { k = "cdec", c = id }, "NORMAL")
	ns:Fire("CIRCLE_INVITES")
end

-- Drops this character's copy of a circle it is no longer part of.
local function forget(circle)
	local entry = circle.members[ns.me]
	ns.db.circleDeclined[circle.id] = entry and entry.t or ns.Stamp()
	ns.db.circles[circle.id] = nil
	ns:Fire("CIRCLE", circle.id)
end

function C.Leave(circle)
	if circle.kind == "guild" or C.Mine(circle) ~= "in" then
		return
	end
	local list = audience(circle)
	local changed = { ns.me }
	-- A circle is never left without an organizer: the longest-standing
	-- member takes over if the last one goes.
	if C.IsOrganizer(circle, ns.me) then
		local heir, another
		for full, entry in pairs(circle.members) do
			if full ~= ns.me and entry.s == "in" then
				if entry.r == "org" then
					another = true
				elseif not heir or (entry.j or entry.t) < (circle.members[heir].j or circle.members[heir].t) then
					heir = full
				end
			end
		end
		if not another and heir then
			setMember(circle, heir, "in", "org")
			changed[#changed + 1] = heir
		end
	end
	setMember(circle, ns.me, "out")
	announce(circle, changed, false, nil, list)
	forget(circle)
end

function C.Remove(circle, full)
	if circle.kind == "guild" or full == ns.me or not C.IsOrganizer(circle, ns.me) then
		return
	end
	local state = C.State(circle, full)
	if state ~= "in" and state ~= "inv" then
		return
	end
	setMember(circle, full, "out")
	announce(circle, { full }, false, full)
	ns:Fire("CIRCLE", circle.id)
end

-- Makes a member an organizer, or an ordinary member again.
function C.SetOrganizer(circle, full, organizer)
	if circle.kind == "guild" or not C.IsOrganizer(circle, ns.me) or C.State(circle, full) ~= "in" then
		return false
	end
	if not organizer then
		local others = false
		for other, entry in pairs(circle.members) do
			if other ~= full and entry.s == "in" and entry.r == "org" then
				others = true
				break
			end
		end
		if not others then
			return false, "A circle needs at least one organizer."
		end
	end
	setMember(circle, full, "in", organizer and "org" or false)
	announce(circle, { full })
	ns:Fire("CIRCLE", circle.id)
	return true
end

function C.SetDetails(circle, name, desc)
	if circle.kind == "guild" or not C.IsOrganizer(circle, ns.me) then
		return
	end
	if name ~= nil then circle.name = ns.Clip(name, ns.LIMITS.circle) end
	if desc ~= nil then circle.desc = ns.Clip(desc, ns.LIMITS.desc) end
	circle.metaTs = math.max(ns.Stamp(), circle.metaTs + 1)
	announce(circle, {}, true)
	ns:Fire("CIRCLE", circle.id)
end

-- ---------------------------------------------------------------------------
-- Free circles: packets
-- ---------------------------------------------------------------------------

P.On("cinv", function(sender, t)
	local meta = clean(t.c)
	if meta then
		offer(sender, meta)
	end
end)

P.On("cdec", function(sender, t)
	local circle = C.Get(t.c)
	if circle and circle.kind ~= "guild" and C.Mine(circle) == "in" and C.State(circle, sender) == "inv" then
		setMember(circle, sender, "out")
		announce(circle, { sender })
		ns:Fire("CIRCLE", circle.id)
	end
end)

P.On("cmeta", function(sender, t)
	local meta = clean(t.c)
	if not meta then
		return
	end
	local circle = C.Get(meta.id)
	if not circle or circle.kind == "guild" or C.Mine(circle) ~= "in" then
		-- Someone still counts us as a member of a circle we left: say so.
		local left = ns.db.circleDeclined[meta.id]
		local mine = meta.mb[ns.me]
		if left and mine and mine.s ~= "out" and left >= mine.t then
			if allow("cgone:" .. meta.id .. sender, 60) then
				Comm.Send(sender, { k = "cmeta", c = { id = meta.id, mb = { [ns.me] = { s = "out", t = left } } } }, "NORMAL")
			end
			return
		end
		offer(sender, meta)
		return
	end
	local state = C.State(circle, sender)
	if state ~= "in" and state ~= "inv" then
		return
	end
	-- Someone we invited says they have joined; that counts even if their
	-- clock put the acceptance before the invitation.
	local theirs, ours = meta.mb[sender], circle.members[sender]
	if state == "inv" and theirs and theirs.s == "in" and theirs.t <= ours.t then
		theirs.t = ours.t + 1
	end
	if not merge(circle, meta) then
		return
	end
	if C.Mine(circle) ~= "in" then
		ns.Print("You are no longer a member of the circle \"" .. circle.name .. "\".")
		forget(circle)
		return
	end
	ns:Fire("CIRCLE", circle.id)
	-- Compare notes again soon, in case either side still lacks something.
	if C.State(circle, sender) == "in" and allow("chello:" .. sender, 20) then
		P.Hello(sender, true, true)
	end
end)

-- Each greeting carries a fingerprint of every circle the two share, and the
-- stamp of the latest change the sender knows of.
P.hiBuilders[#P.hiBuilders + 1] = function(to, packet)
	local circles
	for id, circle in pairs(ns.db.circles) do
		if bothIn(circle, to) then
			circles = circles or {}
			circles[id] = { h = fingerprint(circle), t = latest(circle) }
		end
	end
	packet.ci = circles
	local invites
	for id in pairs(ns.db.circleInvites) do
		invites = invites or {}
		invites[#invites + 1] = id
	end
	packet.pc = invites
end

P.hiReaders[#P.hiReaders + 1] = function(sender, t)
	local listed = type(t.ci) == "table" and t.ci or {}
	local theirInvites = {}
	if type(t.pc) == "table" then
		for _, id in pairs(t.pc) do
			theirInvites[id] = true
		end
	end
	local user = P.User(sender)
	local capable = user ~= nil and user.v ~= nil and user.v >= ns.PROTO_CIRCLES
	for id, circle in pairs(ns.db.circles) do
		if circle.kind ~= "guild" and C.Mine(circle) == "in" then
			local state = C.State(circle, sender)
			local entry = listed[id]
			if state == "in" and type(entry) == "table" then
				if entry.h ~= fingerprint(circle) then
					local mine, theirs = latest(circle), tonumber(entry.t) or 0
					if mine > theirs then
						-- Usually they are only missing what happened lately.
						if allow("cdelta:" .. id .. sender, 20) then
							local names = {}
							for full, member in pairs(circle.members) do
								if member.t > theirs then
									names[#names + 1] = full
								end
							end
							Comm.Send(sender, { k = "cmeta", c = wire(circle, names, circle.metaTs > theirs) }, "NORMAL")
						end
					elseif mine == theirs and allow("cfull:" .. id .. sender, 60) then
						Comm.Send(sender, { k = "cmeta", c = wire(circle) }, "NORMAL")
					end
				end
			elseif state == "in" then
				-- They do not list a circle we share: their copy is behind or gone.
				if capable and allow("cfull:" .. id .. sender, 60) then
					Comm.Send(sender, { k = "cmeta", c = wire(circle) }, "NORMAL")
				end
			elseif state == "inv" and capable and not theirInvites[id] and allow("cinv:" .. id .. sender, 120) then
				sendInvite(circle, sender) -- the invitation never reached them
			elseif state == "out" and entry ~= nil and allow("cout:" .. id .. sender, 60) then
				-- They were removed while offline and have not heard.
				Comm.Send(sender, { k = "cmeta", c = wire(circle, { sender }) }, "NORMAL")
			end
		end
	end
	ns:Fire("CIRCLE_PRESENCE", sender)
end

-- Members of a circle are kept in touch with, though less often than people
-- sharing a scene.
P.contactProviders[#P.contactProviders + 1] = function(known)
	for _, circle in pairs(ns.db.circles) do
		if circle.kind ~= "guild" and C.Mine(circle) == "in" then
			for full, entry in pairs(circle.members) do
				if full ~= ns.me and entry.s ~= "out" and not known[full] then
					known[full] = "slow"
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Guild circles
-- ---------------------------------------------------------------------------

local stub -- the guild's circle before anyone has set it up; not saved
local heardTs = 0 -- the newest settings anyone has announced lately
local announcing = false

-- The circle of this character's guild (possibly not set up yet), or nil.
function C.Guild()
	local id, name = guildId()
	if not id then
		return nil
	end
	local circle = ns.db.circles[id]
	if circle then
		circle.name = name
		return circle
	end
	if not stub or stub.id ~= id then
		stub = { id = id, kind = "guild", name = name, desc = "", orank = 1, metaTs = 0, on = false }
	end
	return stub
end

-- Whether this character may set the guild's circle up: the guild master and
-- the rank below.
function C.CanSetUpGuild()
	local circle = C.Guild()
	local _, rank = guildInfo()
	return circle ~= nil and not circle.on and rank ~= nil and rank <= 1
end

local function guildWire(circle)
	return { id = circle.id, de = circle.desc, o = circle.orank, on = circle.on and true or false, mt = circle.metaTs, by = circle.by }
end

-- The stamp this copy advertises: what it holds, or a change it has seen
-- and turned down (so others stop offering it).
local function guildStamp(circle)
	return math.max(circle.metaTs or 0, circle.seenTs or 0)
end

local function sayHello(wantReply)
	local circle = C.Guild()
	if not circle or Comm.Locked() then
		return
	end
	local packet = { k = "ghi", v = ns.PROTO, mv = ns.PROTO_MIN, av = ns.VERSION, g = circle.id,
		mt = guildStamp(circle), q = wantReply and true or nil }
	for _, add in ipairs(C.guildHello) do
		add(packet)
	end
	Comm.Broadcast(packet, "BULK")
end

local function broadcastGuild(circle)
	heardTs = math.max(heardTs, circle.metaTs)
	Comm.Broadcast({ k = "gc", c = guildWire(circle) }, "NORMAL")
end

-- Someone's copy of the settings is older than ours. One of the people who
-- notice should announce them, not all: wait a random moment and stay quiet
-- if somebody else got there first.
local function offerGuild(theirStamp)
	local circle = C.Guild()
	if not circle or circle.metaTs <= 0 or theirStamp >= circle.metaTs or announcing then
		return
	end
	announcing = true
	heardTs = 0
	C_Timer.After(2 + math.random() * 6, function()
		announcing = false
		local current = C.Guild()
		if current and current.metaTs > 0 and heardTs < current.metaTs then
			broadcastGuild(current)
		end
	end)
end

-- Changes the guild circle's settings. `values` may hold desc, orank (the
-- lowest rank that counts as an organizer) and on.
function C.SetGuild(values)
	local circle = C.Guild()
	local _, rank = guildInfo()
	if not circle or not rank then
		return false, "You are not in a guild."
	end
	if circle.on then
		if not C.IsOrganizer(circle, ns.me) then
			return false, "Only the guild's organizers can change its circle."
		end
	elseif rank > 1 then
		return false, "Only the guild master or the rank below can set up the guild's circle."
	end
	if rank ~= 0 and ((values.orank ~= nil and values.orank ~= circle.orank) or values.on == false) then
		return false, "Only the guild master can change that."
	end
	if values.desc ~= nil then circle.desc = ns.Clip(values.desc, ns.LIMITS.desc) end
	if values.orank ~= nil then circle.orank = math.max(0, math.min(9, math.floor(values.orank))) end
	if values.on ~= nil then circle.on = values.on and true or false end
	circle.by = ns.me
	circle.metaTs = math.max(ns.Stamp(), guildStamp(circle) + 1)
	ns.db.circles[circle.id] = circle
	broadcastGuild(circle)
	ns:Fire("CIRCLE", circle.id)
	return true
end

local function mergeGuild(w)
	local circle = C.Guild()
	if not circle or type(w) ~= "table" or w.id ~= circle.id then
		return
	end
	if not isStamp(w.mt) or type(w.de) ~= "string" or type(w.o) ~= "number" or not ns.IsId(w.by) then
		return
	end
	heardTs = math.max(heardTs, w.mt)
	if w.mt <= guildStamp(circle) then
		return
	end
	local orank = math.max(0, math.min(9, math.floor(w.o)))
	local on = w.on and true or false
	-- The change must come from someone the roster says may make it. With no
	-- roster to check against yet, it is taken on trust.
	local known = getRoster()
	if known.count > 0 then
		local rank = rankOf(w.by)
		local allowed = rank ~= nil and rank <= (circle.on and (circle.orank or 1) or 1)
		if allowed and rank ~= 0 and (orank ~= (circle.orank or 1) or (circle.on and not on)) then
			allowed = false
		end
		if not allowed then
			circle.seenTs = w.mt
			return
		end
	end
	ns.Witness(w.mt)
	circle.desc = ns.Clip(w.de, ns.LIMITS.desc)
	circle.orank, circle.on, circle.metaTs, circle.by = orank, on, w.mt, w.by
	ns.db.circles[circle.id] = circle
	ns:Fire("CIRCLE", circle.id)
end

local function noteGuildUser(sender)
	local fresh = guildSeen[sender] == nil
	guildSeen[sender] = GetTime()
	if fresh then
		local circle = C.Guild()
		if circle then
			ns:Fire("CIRCLE", circle.id)
		end
	end
end

ns:On("PACKET_GUILD", function(sender, t)
	local circle = C.Guild()
	if not circle then
		return
	end
	if t.k == "ghi" then
		P.NoteUser(sender, t.v, t.mv)
		if not P.Compatible(sender) then
			return
		end
		noteGuildUser(sender)
		if t.g ~= circle.id then
			return
		end
		offerGuild(tonumber(t.mt) or 0)
		for _, read in ipairs(C.guildHeard) do
			read(sender, t)
		end
		if t.q then
			-- Answer privately, so a login does not set the whole guild talking.
			C_Timer.After(1 + math.random() * 9, function()
				local current = C.Guild()
				if current and current.id == t.g then
					local answer = { k = "gh", v = ns.PROTO, mv = ns.PROTO_MIN, g = current.id, mt = guildStamp(current) }
					for _, add in ipairs(C.guildHello) do
						add(answer)
					end
					Comm.Send(sender, answer, "BULK")
				end
			end)
		end
	elseif t.k == "gc" and P.Compatible(sender) then
		mergeGuild(t.c)
	end
end)

P.On("gh", function(sender, t)
	local circle = C.Guild()
	if not circle or t.g ~= circle.id then
		return
	end
	local known = getRoster()
	if known.count > 0 and not known.names[sender] then
		return
	end
	noteGuildUser(sender)
	offerGuild(tonumber(t.mt) or 0)
	for _, read in ipairs(C.guildHeard) do
		read(sender, t)
	end
end, true)

-- ---------------------------------------------------------------------------
-- Startup
-- ---------------------------------------------------------------------------

ns:On("LOGIN", function()
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("GUILD_ROSTER_UPDATE")
	frame:RegisterEvent("PLAYER_GUILD_UPDATE")
	frame:SetScript("OnEvent", function()
		roster.at = -1000
		if allow("roster", 2) then
			local circle = C.Guild()
			ns:Fire("CIRCLE", circle and circle.id or nil)
		end
	end)

	-- The guild's name is not known the instant the game starts.
	C_Timer.After(10 + math.random() * 10, function()
		local id = guildId()
		if id then
			-- Settings kept from a guild this character has since left.
			for other, circle in pairs(ns.db.circles) do
				if circle.kind == "guild" and other ~= id then
					ns.db.circles[other] = nil
				end
			end
		end
		sayHello(true)
	end)
	C_Timer.NewTicker(300, function()
		sayHello(false)
	end)
end)
