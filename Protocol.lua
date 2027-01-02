-- Protocol: everything members say to each other.
--
--   hi    presence and a fingerprint of each shared scene (heartbeat)
--   bye   going offline
--   inv   invitation to a scene          dec   invitation declined
--   meta  scene details and member list
--   msg   a message or a newer revision  ack   the author's copy arrived
--   dig   per-day fingerprints           ivl   the ids held for one day
--   want  ids the sender is missing
--   typ   typing indicator               pres  which character someone plays
--
-- Live posts go to every member who is online and are acknowledged. Anything a
-- member missed (offline, disconnected, joined late) is repaired by comparing
-- fingerprints: dig -> ivl -> msg/want -> msg. Message ids make all of this
-- idempotent, so nothing is ever duplicated however often it is resent.

local _, ns = ...

local Store, Comm, Chars = ns.Store, ns.Comm, ns.Chars

local P = {}
ns.Proto = P

local DAY = 86400000
local floor = math.floor

local peers = {} -- full name -> { online, last, sent, probe, chars = {}, typing = {} }
local pending = {} -- message id -> { scene, deadline }
local locks = {} -- scene id -> { peer, at, out }
local limits = {}
local handlers = {}
local quiet = {} -- packet kinds that say nothing about scenes or presence

-- Extension points for Circles.lua.
P.hiBuilders = {} -- fn(to, packet): adds to an outgoing hi
P.hiReaders = {} -- fn(sender, packet): reads an incoming hi
P.contactProviders = {} -- fn(known): adds people worth keeping in touch with

-- Registers the handler for a kind of packet. A `quiet` kind only notes
-- that the sender uses Persona.
function P.On(kind, fn, isQuiet)
	handlers[kind] = fn
	quiet[kind] = isQuiet and true or nil
end

ns.peers = peers

local function allow(key, seconds)
	local now = GetTime()
	local last = limits[key]
	if last and now - last < seconds then
		return false
	end
	limits[key] = now
	return true
end

-- Counts of what the history exchange did in each scene this session, for
-- "/persona sync" (bug reports).
local trace = {}
local function note(sceneId, what, amount)
	local t = trace[sceneId]
	if not t then
		t = {}
		trace[sceneId] = t
	end
	t[what] = (t[what] or 0) + (amount or 1)
end

-- How far the exchange of history with each member has got, for the member
-- list: scene id -> member -> { queued, sent, wanted, got, at }.
local progress = {}
local function progressOf(sceneId, full)
	local scene = progress[sceneId]
	if not scene then
		scene = {}
		progress[sceneId] = scene
	end
	local pr = scene[full]
	if not pr then
		pr = { queued = 0, sent = 0, wanted = 0, got = 0, at = 0 }
		scene[full] = pr
	end
	return pr
end

local function peer(full)
	local p = peers[full]
	if not p then
		p = { online = false, last = 0, chars = {}, typing = {} }
		peers[full] = p
	end
	return p
end

-- ---------------------------------------------------------------------------
-- Presence
-- ---------------------------------------------------------------------------

-- The player's other characters whose place this one is taking in some
-- scene: to this client they are as present as the character itself.
local seats, seatsAt = {}, -1

local function seated(full)
	local now = GetTime()
	if now ~= seatsAt then
		seats, seatsAt = {}, now
		for _, scene in pairs(Store.Scenes()) do
			local me = Store.Me(scene)
			if me ~= ns.me then
				seats[me] = true
			end
		end
	end
	return seats[full] or false
end

function P.IsOnline(full)
	if full == ns.me then
		return true
	end
	if Store.IsOwn(full) then
		return seated(full)
	end
	local p = peers[full]
	return p and p.online or false
end

-- The character a member is playing in a scene: { name, color, icon, bio } or nil.
function P.CharOf(scene, full)
	if full == Store.Me(scene) then
		return Chars.Resolve(Chars.KeyFor(scene))
	end
	local p = peers[full]
	return p and p.chars[scene.id] or nil
end

local function recheckPending()
	for id, entry in pairs(pending) do
		local scene = Store.Get(entry.scene)
		local anyone = false
		if scene then
			for full, member in pairs(scene.members) do
				if not Store.IsOwn(full) and member.s == "in" and P.IsOnline(full) then
					anyone = true
					break
				end
			end
		end
		if not anyone then
			pending[id] = nil
			if scene then
				ns:Fire("MSG", scene.id, scene.msgs[id], "state", false)
			end
		end
	end
end

local function setOnline(full)
	local p = peer(full)
	p.last = GetTime()
	if not p.online then
		p.online = true
		ns:Fire("PRESENCE", full)
	end
end

local function setOffline(full)
	local p = peers[full]
	Comm.Unroute(full)
	if p and p.online then
		p.online = false
		p.typing = {}
		recheckPending()
		ns:Fire("PRESENCE", full)
	end
end

-- Other current members of a scene; only those online unless `everyone`.
local function targets(scene, everyone)
	local out = {}
	for full, entry in pairs(scene.members) do
		if not Store.IsOwn(full) and entry.s == "in" and (everyone or P.IsOnline(full)) then
			out[#out + 1] = full
		end
	end
	return out
end

function P.OnlineCount(scene)
	return #targets(scene, false)
end

-- ---------------------------------------------------------------------------
-- Heartbeat
-- ---------------------------------------------------------------------------

-- The characters this player speaks as to `to`: this one, and any of their
-- others it is sitting in for in a scene shared with `to`. A character that
-- only sits in never greets under its own name.
local function identities(to)
	local out, seen = {}, {}
	for _, scene in pairs(Store.Scenes()) do
		local state = Store.State(scene, to)
		if Store.Mine(scene) == "in" and (state == "in" or state == "inv") then
			local me = Store.Me(scene)
			if not seen[me] then
				seen[me] = true
				out[#out + 1] = me
			end
		end
	end
	if #out == 0 then
		out[1] = ns.me
	end
	return out
end

local function buildHi(to, wantReply, light, as)
	as = as or ns.me
	local scenes = {}
	for id, scene in pairs(Store.Scenes()) do
		if Store.BothIn(scene, to) and Store.Me(scene) == as then
			local entry = { h = Store.TotalHash(scene), m = Store.MetaHash(scene), n = Store.Count(scene) }
			if not light then
				entry.c = Chars.Presence(scene)
			end
			scenes[id] = entry
		end
	end
	local packet = { k = "hi", v = ns.PROTO, mv = ns.PROTO_MIN, av = ns.VERSION, q = wantReply and true or nil, sc = scenes }
	if as ~= ns.me then
		packet.as = as
		packet.sb = Comm.Siblings(as)
		packet.pf = Comm.Proof(as, to)
		packet.sk = Comm.Check(as, to)
		return packet
	end
	local invites = {}
	for id in pairs(ns.db.invites) do
		invites[#invites + 1] = id
	end
	packet.pi = invites
	if ns.settings.shareScenes ~= false then
		local siblings = Comm.Siblings()
		packet.sb = #siblings > 0 and siblings or nil
		packet.sk = Comm.Check(as, to)
	end
	for _, build in ipairs(P.hiBuilders) do
		build(to, packet)
	end
	return packet
end

-- Greets someone, as `as` or else as every character this player is to them.
function P.Hello(to, wantReply, light, as)
	peer(to).sent = GetTime()
	if as then
		Comm.Send(to, buildHi(to, wantReply, light, as), "NORMAL")
		return
	end
	local mine = identities(to)
	for _, me in ipairs(mine) do
		Comm.Send(to, buildHi(to, wantReply, light, me), "NORMAL")
	end
	-- Not known to be online: they may be on another of their characters,
	-- whose name only shows once it writes. Try those seen before.
	if wantReply and not light and not P.IsOnline(to) and not Comm.Route(to) then
		local tried = {}
		local function try(via)
			if not tried[via] and via ~= to then
				tried[via] = true
				for _, me in ipairs(mine) do
					Comm.Send(to, buildHi(to, true, true, me), "NORMAL", nil, via)
				end
			end
		end
		-- Someone online under their own name whom `to` named as another
		-- of their characters.
		for other, p in pairs(peers) do
			if p.online and not Comm.Route(other) and not Store.IsOwn(other) and Comm.MayStandIn(to, other) then
				try(other)
			end
		end
		for _, via in ipairs(Comm.StandIns(to)) do
			try(via)
		end
	end
end

-- Two members who are both on characters outside the scene cannot find each
-- other: each writes to a name that is offline. A third member who hears
-- from both tells each where the other is.
local function shares(a, b)
	for _, scene in pairs(Store.Scenes()) do
		if Store.State(scene, a) == "in" and Store.State(scene, b) == "in" then
			return true
		end
	end
	return false
end

local function introduce(seat)
	local via = Comm.Route(seat)
	if not via then
		return
	end
	for other, p in pairs(peers) do
		local theirs = other ~= seat and p.online and Comm.Route(other)
		if theirs and shares(seat, other) and allow("rt:" .. seat .. other, 120) then
			limits["rt:" .. other .. seat] = GetTime()
			Comm.Send(seat, { k = "rt", m = other, via = theirs, as = identities(seat)[1] ~= ns.me and identities(seat)[1] or nil }, "NORMAL")
			Comm.Send(other, { k = "rt", m = seat, via = via, as = identities(other)[1] ~= ns.me and identities(other)[1] or nil }, "NORMAL")
		end
	end
end

handlers.rt = function(sender, t)
	local acting = t.to or ns.me
	local member, via = t.m, t.via
	if not ns.IsId(member) or not ns.IsId(via) or Store.IsOwn(member) or Store.IsOwn(via) or member == via then
		return
	end
	if P.IsOnline(member) or Comm.Route(member) or not allow("rtin:" .. member .. via, 60) then
		return
	end
	-- Only for someone this character writes with, from someone who does too.
	for _, scene in pairs(Store.Scenes()) do
		if Store.Mine(scene) == "in" and Store.Me(scene) == acting and Store.State(scene, member) == "in"
			and Store.State(scene, sender) == "in" then
			Comm.Send(member, buildHi(member, true, nil, acting), "NORMAL", nil, via)
			return
		end
	end
end

function P.SendMeta(scene, to)
	Comm.Send(to, { k = "meta", s = Store.Meta(scene) }, "NORMAL")
end

local function broadcastMeta(scene, everyone, extra)
	local meta = { k = "meta", s = Store.Meta(scene) }
	for _, full in ipairs(targets(scene, everyone)) do
		Comm.Send(full, meta, "NORMAL")
	end
	if extra then
		Comm.Send(extra, meta, "NORMAL")
	end
end

handlers.hi = function(sender, t)
	local p = peer(sender)
	-- Which of this player's characters the greeting is for.
	local acting = t.to or ns.me
	if acting ~= ns.me and not seated(acting) then
		return -- asked for a character of this player's that it is not sitting in for
	end
	if t.sb ~= nil then
		-- From the member, or from a character already accepted in their place.
		Comm.NoteSiblings(sender, t.sb)
	end
	if t.sk ~= nil and Store.IsOwn(acting) then
		Comm.NoteCheck(sender, acting, t.sk)
	end
	local listed = type(t.sc) == "table" and t.sc or {}
	local theirInvites = {}
	if type(t.pi) == "table" then
		for _, id in pairs(t.pi) do
			theirInvites[id] = true
		end
	end

	local presenceChanged = false
	for id, scene in pairs(Store.Scenes()) do
		if Store.Mine(scene) == "in" and Store.Me(scene) == acting then
			if not scene.members[sender] then
				-- An invitation typed with different capitalisation than the
				-- character's real name: move it to the real name.
				local lower = sender:lower()
				for full, entry in pairs(scene.members) do
					if entry.s == "inv" and full ~= sender and full:lower() == lower then
						Store.SetMember(scene, full, "out")
						Store.SetMember(scene, sender, "inv")
						broadcastMeta(scene, false)
						ns:Fire("SCENE", id)
						break
					end
				end
			end
			local state = Store.State(scene, sender)
			local entry = listed[id]
			p.seen = p.seen or {}
			p.seen[id] = { h = type(entry) == "table" and entry.h or nil, listed = entry ~= nil, at = GetTime(),
				n = type(entry) == "table" and type(entry.n) == "number" and entry.n or nil }
			if allow("syncnote:" .. id, 0.5) then
				ns:Fire("SYNC", id)
			end
			if state == "in" then
				if type(entry) == "table" then
					if entry.c ~= nil then
						p.chars[id] = Chars.CleanPresence(entry.c)
						presenceChanged = true
					end
					if entry.m ~= Store.MetaHash(scene) and allow("meta:" .. id .. sender, 8) then
						P.SendMeta(scene, sender)
					end
					if entry.h ~= Store.TotalHash(scene) then
						P.StartSync(scene, sender)
					end
				elseif allow("meta:" .. id .. sender, 60) then
					-- They do not list a scene we share: their member list is behind.
					P.SendMeta(scene, sender)
				end
			elseif state == "inv" and not theirInvites[id] and allow("inv:" .. id .. sender, 120) then
				-- The invitation never reached them (they were offline).
				Comm.Send(sender, { k = "inv", s = Store.Meta(scene), v = ns.PROTO, mv = ns.PROTO_MIN }, "NORMAL")
			elseif state == "out" and entry ~= nil and allow("meta:" .. id .. sender, 60) then
				-- They were removed while offline and have not heard.
				P.SendMeta(scene, sender)
			end
		end
	end
	if presenceChanged then
		ns:Fire("PRESENCE", sender)
	end
	if t.as == nil and acting == ns.me then
		for _, read in ipairs(P.hiReaders) do
			read(sender, t)
		end
	end
	if t.q then
		P.Hello(sender, false, nil, acting)
	end
	introduce(sender)
	-- Someone heard from under their own name may also be the one sitting
	-- in for a member who looks offline.
	if t.as == nil and not Comm.Route(sender) then
		for _, scene in pairs(Store.Scenes()) do
			if Store.Mine(scene) == "in" then
				for full, entry in pairs(scene.members) do
					if entry.s == "in" and full ~= sender and not Store.IsOwn(full) and not P.IsOnline(full)
						and Comm.MayStandIn(full, sender) and allow("alt:" .. full .. sender, 60) then
						P.Hello(full, true)
					end
				end
			end
		end
	end
end

handlers.bye = function(sender)
	setOffline(sender)
end

local function heartbeat()
	local now = GetTime()
	local known = {}
	for _, scene in pairs(Store.Scenes()) do
		if Store.Mine(scene) == "in" then
			for full, entry in pairs(scene.members) do
				if full ~= ns.me and (entry.s == "in" or entry.s == "inv") then
					known[full] = true
				end
			end
		end
	end
	-- People known only through a circle are kept in touch with less often
	-- than scene partners: "slow".
	for _, provide in ipairs(P.contactProviders) do
		provide(known)
	end
	for full, pace in pairs(known) do
		local p = peer(full)
		local slow = pace == "slow"
		if p.online then
			if now - p.last > (slow and 420 or 150) then
				setOffline(full)
			elseif now - (p.sent or 0) > (slow and 180 or 60) then
				P.Hello(full, true, true)
			end
		elseif now - (p.probe or -1000) > (slow and 900 or 300) then
			p.probe = now
			P.Hello(full, true)
		end
	end
end

-- Looks again for members of one scene who appear offline (used when the
-- scene is opened).
function P.Refresh(scene)
	if Store.Mine(scene) ~= "in" then
		return
	end
	for full, entry in pairs(scene.members) do
		if not Store.IsOwn(full) and (entry.s == "in" or entry.s == "inv") and not P.IsOnline(full) then
			if allow("probe:" .. full, 60) then
				peer(full).probe = GetTime()
				P.Hello(full, true)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Scenes, invitations and membership
-- ---------------------------------------------------------------------------

local function sendInvite(scene, full)
	Comm.Send(full, { k = "inv", s = Store.Meta(scene), v = ns.PROTO, mv = ns.PROTO_MIN }, "NORMAL")
	P.Hello(full, true) -- their reply tells us they are online, and their exact name
	peer(full).probe = GetTime()
	limits["inv:" .. scene.id .. full] = GetTime()
end

local function canInvite(scene, full)
	if Store.Mine(scene) ~= "in" then
		return false, "You are not a member of this scene."
	end
	if scene.archived then
		return false, "This scene is archived."
	end
	if full == Store.Me(scene) then
		return false, "You are already in this scene."
	end
	if Store.State(scene, full) == "in" then
		return false, ns.Short(full) .. " is already in this scene."
	end
	local count = 0
	for _, entry in pairs(scene.members) do
		if entry.s ~= "out" then
			count = count + 1
		end
	end
	if count >= 40 then
		return false, "This scene is full."
	end
	return true
end

-- One of the player's own characters goes straight in: there is nobody to
-- ask. They start with the story so far marked as read.
local function addOwn(scene, full)
	Store.SetMember(scene, full, "in")
	Store.MarkRead(scene, "ic", full)
	Store.MarkRead(scene, "ooc", full)
end

-- What became of an invitation a few seconds on: "yes" (they run Persona),
-- "offline", or "none" (online, but nothing answered: probably no addon).
function P.Answered(full)
	if P.User(full) then
		return "yes"
	end
	local p = peers[full]
	if p and p.gone and GetTime() - p.gone < 30 then
		return "offline"
	end
	return "none"
end

local function watchAnswer(scene, full)
	if P.User(full) then
		return
	end
	local sceneId = scene.id
	C_Timer.After(8, function()
		local current = Store.Get(sceneId)
		local answer = P.Answered(full)
		if answer ~= "yes" and current and Store.State(current, full) == "inv" then
			ns:Fire("INVITE_ANSWER", full, sceneId, answer)
		end
	end)
end

function P.Invite(scene, full)
	local ok, err = canInvite(scene, full)
	if not ok then
		return false, err
	end
	if Store.IsOwn(full) then
		addOwn(scene, full)
		broadcastMeta(scene, false)
		ns:Fire("SCENE", scene.id)
		return true, nil, "own"
	end
	Store.SetMember(scene, full, "inv")
	broadcastMeta(scene, false)
	sendInvite(scene, full)
	watchAnswer(scene, full)
	ns:Fire("SCENE", scene.id)
	return true
end

-- Chooses which of the player's member characters this one writes as in a
-- scene, when more than one of them is in it.
function P.SetSeat(scene, full)
	local old = Store.Me(scene)
	if old == ns.me or old == full or Store.State(scene, full) ~= "in" or not Store.IsOwn(full) or full == ns.me then
		return false
	end
	local others = targets(scene, false)
	ns.db.seats = ns.db.seats or {}
	ns.db.seats[scene.id] = full
	seatsAt = -1
	if not P.IsOnline(old) then
		-- Nothing else is using the old one: it goes offline for the others.
		for _, to in ipairs(others) do
			Comm.SendNow(to, { k = "bye", as = old })
		end
	end
	for _, to in ipairs(targets(scene, true)) do
		P.Hello(to, true, nil, full)
	end
	ns:Fire("SCENE", scene.id)
	ns:Fire("PRESENCE", full)
	return true
end

-- Whether this character can step into a scene that another character of
-- the player's is in. Returns true and that character.
function P.CanJoinOwn(scene)
	if Store.State(scene, ns.me) == "in" or scene.archived then
		return false
	end
	local other = Store.OwnIn(scene)
	if not other then
		return false
	end
	local count = 0
	for _, entry in pairs(scene.members) do
		if entry.s ~= "out" then
			count = count + 1
		end
	end
	if count >= 40 then
		return false
	end
	return true, other
end

-- Joins a scene on the strength of another of the player's characters
-- being in it: no invitation is needed between your own characters.
function P.JoinOwn(scene)
	if not P.CanJoinOwn(scene) then
		return false
	end
	addOwn(scene, ns.me)
	broadcastMeta(scene, true)
	for _, full in ipairs(targets(scene, true)) do
		P.Hello(full, true)
	end
	ns:Fire("SCENE", scene.id)
	return true
end

-- Creates a scene. `options.invite` lists people to invite straight away;
-- `options.from` is the scene this one continues, recorded so both can link
-- to each other; `options.circle` is the circle the scene is for.
function P.CreateScene(title, desc, options)
	local scene = Store.Create(title, desc)
	local from = options and options.from
	if from then
		scene.extra = { sf = from.id, sn = from.title }
	end
	local circle = options and options.circle
	if circle then
		scene.extra = scene.extra or {}
		scene.extra.ci, scene.extra.cn = circle.id, circle.name
	end
	local invited = {}
	for _, full in ipairs(options and options.invite or {}) do
		if canInvite(scene, full) and Store.State(scene, full) ~= "inv" then
			if Store.IsOwn(full) then
				addOwn(scene, full)
			else
				Store.SetMember(scene, full, "inv")
				invited[#invited + 1] = full
			end
		end
	end
	-- Everyone is listed before the first invitation leaves, so each person
	-- sees who else was asked.
	for _, full in ipairs(invited) do
		sendInvite(scene, full)
		if not from and not circle then
			watchAnswer(scene, full)
		end
	end
	ns:Fire("SCENE", scene.id)
	return scene, #invited
end

-- The other current members of a scene: who a spinoff would invite.
function P.Others(scene)
	local out = {}
	for _, full in ipairs(Store.Members(scene, "in")) do
		if full ~= Store.Me(scene) then
			out[#out + 1] = full
		end
	end
	return out
end

-- The scene this one continues (or nil), and the scenes that continue it.
-- Only scenes this character has a copy of are returned; the second value
-- is the earlier scene's title when its copy is gone.
function P.Lineage(scene)
	local extra = scene.extra
	local parent, parentTitle
	if type(extra) == "table" and type(extra.sf) == "string" then
		parent = Store.Get(extra.sf)
		parentTitle = parent and parent.title or (type(extra.sn) == "string" and extra.sn or nil)
	end
	local children = {}
	for _, other in pairs(Store.Scenes()) do
		if type(other.extra) == "table" and other.extra.sf == scene.id then
			children[#children + 1] = other
		end
	end
	table.sort(children, function(a, b) return a.created < b.created end)
	return parent, parentTitle, children
end

-- Scenes of mine that `full` could be invited to, most recent first.
function P.InviteTargets(full)
	local out = {}
	for _, scene in pairs(Store.Scenes()) do
		if canInvite(scene, full) then
			out[#out + 1] = scene
		end
	end
	table.sort(out, function(a, b)
		if a.metaTs ~= b.metaTs then
			return a.metaTs > b.metaTs
		end
		return a.id < b.id
	end)
	return out
end

-- A plain whisper telling someone where to get the addon. Only ever sent
-- when the player asks for it.
function P.LinkText()
	return "I invited you to a shared roleplay scene with the Persona addon. You can get it on CurseForge: " .. ns.LINK
end

function P.SendLink(full)
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	if not send or not full or full == ns.me then
		return false
	end
	local ok = pcall(send, P.LinkText(), "WHISPER", nil, ns.WhisperTarget(full))
	if ok then
		ns.db.linked[full] = GetServerTime()
	end
	return ok
end

local function offerInvite(sender, meta)
	local mine = meta.mb[ns.me]
	local theirs = meta.mb[sender]
	if not mine or mine.s == "out" or not theirs or theirs.s ~= "in" then
		return
	end
	local scene = Store.Get(meta.id)
	if scene then
		local entry = scene.members[ns.me]
		if entry and (entry.s == "in" or entry.t >= mine.t) then
			return -- already a member, or we left after this invitation was made
		end
	end
	local declined = ns.db.declined and ns.db.declined[meta.id]
	if declined and declined >= mine.t then
		return
	end
	-- Ignored players, and strangers when only known people may invite, get
	-- no answer at all: nothing tells them the invitation was held back.
	if not ns.Social.AllowsInvite(sender) then
		return
	end
	local isNew = ns.db.invites[meta.id] == nil
	ns.db.invites[meta.id] = { meta = meta, from = sender, at = GetServerTime() }
	if isNew then
		ns:Fire("INVITE", meta.id, sender, meta)
	end
	ns:Fire("INVITES")
end

handlers.inv = function(sender, t)
	local meta = Store.CleanMeta(t.s)
	if meta then
		offerInvite(sender, meta)
	end
end

handlers.meta = function(sender, t)
	local meta = Store.CleanMeta(t.s)
	if not meta then
		return
	end
	local scene = Store.Get(meta.id)
	if not scene or Store.Mine(scene) ~= "in" then
		offerInvite(sender, meta)
		return
	end
	local state = Store.State(scene, sender)
	local newcomer = false
	if scene.members[sender] == nil then
		-- Someone this copy has never heard of: they may have joined while we
		-- were away, with everyone who could have told us offline since. They
		-- are believed if their list has them in the scene and holds our own
		-- entry exactly as we do, which only a member's copy would.
		local self = Store.Me(scene)
		local theirs, mine, me = meta.mb[sender], meta.mb[self], scene.members[self]
		if not (theirs and theirs.s == "in" and mine and mine.s == "in" and mine.t == me.t) then
			return
		end
		newcomer = true
	elseif state ~= "in" and state ~= "inv" then
		return
	end
	-- Someone we invited says they have joined. That always counts, even if
	-- their clock put the acceptance before our invitation: otherwise they
	-- would stay "invited" here for good and never be sent the story.
	local theirs, ours = meta.mb[sender], scene.members[sender]
	if state == "inv" and theirs and theirs.s == "in" and theirs.t <= ours.t then
		theirs.t = ours.t + 1
	end
	if Store.MergeMeta(scene, meta) then
		if Store.Mine(scene) ~= "in" then
			locks[scene.id] = nil
		end
		ns:Fire("SCENE", scene.id)
		ns:Fire("PRESENCE", sender)
	end
	if newcomer and Store.State(scene, sender) == "in" then
		-- Now that we know them, compare stories.
		P.Hello(sender, true)
	end
end

handlers.dec = function(sender, t)
	local scene = Store.Get(t.s)
	if scene and Store.Mine(scene) == "in" and Store.State(scene, sender) == "inv" then
		Store.SetMember(scene, sender, "out")
		broadcastMeta(scene, false)
		ns:Fire("SCENE", scene.id)
	end
end

function P.Accept(sceneId)
	local invite = ns.db.invites[sceneId]
	if not invite then
		return nil
	end
	ns.db.invites[sceneId] = nil
	local scene = Store.Get(sceneId)
	if scene then
		Store.MergeMeta(scene, invite.meta)
	else
		scene = Store.CreateFromMeta(invite.meta)
	end
	Store.SetMember(scene, ns.me, "in")
	broadcastMeta(scene, true)
	for _, full in ipairs(targets(scene, true)) do
		P.Hello(full, true)
	end
	ns:Fire("INVITES")
	ns:Fire("SCENE", scene.id)
	return scene
end

function P.Decline(sceneId)
	local invite = ns.db.invites[sceneId]
	if not invite then
		return
	end
	ns.db.invites[sceneId] = nil
	ns.db.declined = ns.db.declined or {}
	local mine = invite.meta.mb[ns.me]
	ns.db.declined[sceneId] = mine and mine.t or ns.Stamp()
	Comm.Send(invite.from, { k = "dec", s = sceneId }, "NORMAL")
	ns:Fire("INVITES")
end

function P.Leave(scene)
	if Store.Mine(scene) ~= "in" then
		return
	end
	local others = targets(scene, true)
	local me = Store.Me(scene)
	if scene.owner == me then
		-- Hand the scene to the longest-standing remaining member.
		for _, full in ipairs(Store.Members(scene, "in")) do
			if full ~= me then
				Store.SetDetails(scene, nil, nil, nil, full)
				break
			end
		end
	end
	Store.SetMember(scene, me, "out")
	local meta = { k = "meta", s = Store.Meta(scene) }
	for _, full in ipairs(others) do
		Comm.Send(full, meta, "NORMAL")
	end
	locks[scene.id] = nil
	ns:Fire("SCENE", scene.id)
end

function P.Kick(scene, full)
	if scene.owner ~= Store.Me(scene) or full == Store.Me(scene) then
		return
	end
	local state = Store.State(scene, full)
	if state ~= "in" and state ~= "inv" then
		return
	end
	Store.SetMember(scene, full, "out")
	broadcastMeta(scene, true, full)
	ns:Fire("SCENE", scene.id)
end

function P.SetDetails(scene, title, desc, archived)
	if scene.owner ~= Store.Me(scene) or Store.Mine(scene) ~= "in" then
		return
	end
	Store.SetDetails(scene, title, desc, archived)
	broadcastMeta(scene, false)
	ns:Fire("SCENE", scene.id)
end

function P.DeleteLocal(sceneId)
	local scene = Store.Get(sceneId)
	if scene and Store.OwnIn(scene) then
		return false -- another of the player's characters still uses this copy
	end
	if scene and Store.Mine(scene) == "in" then
		P.Leave(scene)
	end
	Store.Delete(sceneId)
	locks[sceneId] = nil
	ns:Fire("SCENE", sceneId)
end

-- ---------------------------------------------------------------------------
-- Posting
-- ---------------------------------------------------------------------------

local function deliver(scene, msg)
	msg.ok, msg.fail = nil, nil
	local list = targets(scene, false)
	if #list == 0 then
		-- Nobody to hand it to yet. It is saved, and the catch-up exchange
		-- delivers it as soon as another member appears.
		pending[msg.id] = nil
		return
	end
	-- The game limits how fast addon messages leave, so a long post to several
	-- people can sit in the queue for a while. The wait for an acknowledgement
	-- only starts once the post has actually been sent to everyone.
	local entry = { scene = scene.id, left = #list, deadline = GetTime() + 600 }
	pending[msg.id] = entry
	local packet = { k = "msg", s = scene.id, m = Store.Wire(msg) }
	local function sent()
		entry.left = entry.left - 1
		if entry.left <= 0 and pending[msg.id] == entry then
			entry.deadline = GetTime() + 20
		end
	end
	for _, full in ipairs(list) do
		Comm.Send(full, packet, "NORMAL", sent)
	end
end

function P.Post(scene, mode, text, charKey)
	if Store.Mine(scene) ~= "in" or scene.archived then
		return nil
	end
	local msg = { id = ns.NewId(10), m = mode, a = Store.Me(scene), t = ns.Stamp(), r = 0, x = text }
	if mode == "ic" then
		local identity = Chars.Resolve(charKey)
		if identity then
			-- Attribution is frozen on the message at write time.
			msg.cn, msg.cc, msg.ci = identity.name, identity.color, identity.icon
			msg.cr, msg.cs, msg.cu = identity.race, identity.sex, identity.own
		end
	end
	Store.Merge(scene, msg)
	deliver(scene, msg)
	ns:Fire("MSG", scene.id, msg, "new", false)
	return msg
end

local function revise(scene, id, change)
	local current = scene.msgs[id]
	if not current or current.a ~= Store.Me(scene) or current.d then
		return
	end
	if Store.Mine(scene) ~= "in" or scene.archived then
		return
	end
	local revision = Store.Wire(current)
	revision.r = (current.r or 0) + 1
	revision.e = ns.Stamp()
	change(revision)
	local _, msg = Store.Merge(scene, revision)
	deliver(scene, msg)
	ns:Fire("MSG", scene.id, msg, "upd", false)
end

function P.Edit(scene, id, text)
	revise(scene, id, function(m)
		m.x = text
	end)
end

function P.Reattribute(scene, id, charKey)
	local current = scene.msgs[id]
	if not current or current.m ~= "ic" then
		return
	end
	revise(scene, id, function(m)
		local identity = Chars.Resolve(charKey)
		if identity then
			m.cn, m.cc, m.ci = identity.name, identity.color, identity.icon
			m.cr, m.cs, m.cu = identity.race, identity.sex, identity.own
		else
			m.cn, m.cc, m.ci = nil, nil, nil
			m.cr, m.cs, m.cu = nil, nil, nil
		end
	end)
end

function P.Delete(scene, id)
	revise(scene, id, function(m)
		m.d = true
		m.x, m.cn, m.cc, m.ci = nil, nil, nil, nil
		m.cr, m.cs, m.cu = nil, nil, nil
	end)
end

function P.Retry(scene, id)
	local msg = scene.msgs[id]
	if msg and msg.a == Store.Me(scene) and not msg.ok then
		deliver(scene, msg)
		ns:Fire("MSG", scene.id, msg, "state", false)
	end
end

-- nil (delivered or not ours), "sending", "failed" or "queued".
function P.DeliveryState(msg)
	if not Store.IsOwn(msg.a) or msg.ok then
		return nil
	end
	if pending[msg.id] then
		return "sending"
	end
	if msg.fail then
		return "failed"
	end
	return "queued"
end

local function touchLock(sceneId, sender)
	local lock = locks[sceneId]
	if lock and lock.peer == sender then
		lock.at = GetTime()
	end
end

handlers.msg = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) then
		return
	end
	local incoming = Store.CleanMessage(t.m)
	if not incoming then
		note(scene.id, "posts refused as malformed")
		return
	end
	local bulk = t.b and true or false
	if bulk then
		note(scene.id, "posts received")
		local pr = progressOf(scene.id, sender)
		pr.got = pr.got + 1
		pr.at = GetTime()
		if pr.wanted > 0 and pr.got >= pr.wanted and allow("recheck:" .. scene.id .. sender, 5) then
			P.Hello(sender, true, true)
		end
	end
	if not bulk and incoming.a ~= sender then
		return -- live posts come from their author; relays only happen in catch-up
	end
	if bulk then
		touchLock(scene.id, sender)
	end
	local result, msg = Store.Merge(scene, incoming)
	if msg.a == sender then
		Comm.Send(sender, { k = "ack", s = scene.id, i = msg.id, r = msg.r or 0 }, "NORMAL")
		local p = peers[sender]
		if p and p.typing[scene.id] then
			p.typing[scene.id] = nil
			ns:Fire("TYPING", scene.id)
		end
	end
	if result then
		ns:Fire("MSG", scene.id, msg, result, not bulk)
	end
end

handlers.ack = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or Store.State(scene, sender) ~= "in" or type(t.i) ~= "string" then
		return
	end
	local msg = scene.msgs[t.i]
	if msg and msg.a == Store.Me(scene) and type(t.r) == "number" and t.r >= (msg.r or 0) then
		if not msg.ok or pending[msg.id] then
			msg.ok, msg.fail = true, nil
			pending[msg.id] = nil
			ns:Fire("MSG", scene.id, msg, "state", false)
		end
	end
end

local function checkPending()
	local now = GetTime()
	for id, entry in pairs(pending) do
		if now > entry.deadline then
			pending[id] = nil
			local scene = Store.Get(entry.scene)
			local msg = scene and scene.msgs[id]
			if msg and not msg.ok then
				msg.fail = true
				ns:Fire("MSG", scene.id, msg, "state", false)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Catch-up
-- ---------------------------------------------------------------------------

local function lockActive(lock)
	if not lock then
		return false
	end
	local idle = GetTime() - lock.at
	if lock.out > 0 then
		return idle < 600
	end
	return idle < 25
end

-- Of two members, the one whose name sorts first asks; this keeps both sides
-- from starting the same exchange at once. One exchange runs per scene at a
-- time so a late joiner is not sent the whole history by everyone.
function P.StartSync(scene, to)
	if Store.Me(scene) > to then
		return
	end
	if lockActive(locks[scene.id]) then
		note(scene.id, "start held: busy")
		return
	end
	if not allow("sync:" .. scene.id .. to, 15) then
		note(scene.id, "start held: too soon")
		return
	end
	note(scene.id, "dig sent")
	locks[scene.id] = { peer = to, at = GetTime(), out = 0 }
	local buckets = Store.Buckets(scene)
	local copy = {}
	for day, h in pairs(buckets) do
		copy[day] = h
	end
	Comm.Send(to, { k = "dig", s = scene.id, b = copy }, "NORMAL")
end

local function sendBulk(scene, to, msg)
	local lock = locks[scene.id]
	if lock and lock.peer == to then
		lock.out = lock.out + 1
	else
		lock = nil
	end
	note(scene.id, "posts queued")
	local pr = progressOf(scene.id, to)
	if pr.sent >= pr.queued then
		pr.queued, pr.sent = 0, 0 -- the last batch is done: count this one afresh
	end
	pr.queued = pr.queued + 1
	local sceneId = scene.id
	Comm.Send(to, { k = "msg", s = sceneId, b = true, m = Store.Wire(msg) }, "BULK", function()
		note(sceneId, "posts sent")
		pr.sent = pr.sent + 1
		pr.at = GetTime()
		if lock then
			lock.out = lock.out - 1
			lock.at = GetTime()
		end
		local finished = pr.sent >= pr.queued
		if finished and allow("recheck:" .. sceneId .. to, 5) then
			P.Hello(to, true, true) -- their answer says whether anything is still missing
		end
		if finished or allow("syncnote:" .. sceneId, 0.5) then
			ns:Fire("SYNC", sceneId)
		end
	end)
end

handlers.dig = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) or type(t.b) ~= "table" then
		if scene then
			note(scene.id, "dig refused")
		end
		return
	end
	note(scene.id, "dig received")
	local lock = locks[scene.id]
	if lockActive(lock) and lock.peer ~= sender then
		note(scene.id, "dig held: busy")
		return -- busy with someone else; the next heartbeat retries
	end
	if not (lock and lock.peer == sender and lockActive(lock)) then
		lock = { peer = sender, at = GetTime(), out = 0 }
		locks[scene.id] = lock
	end
	lock.at = GetTime()

	local mine = Store.Buckets(scene)
	local differing, seen = {}, {}
	for day, h in pairs(mine) do
		seen[day] = true
		if (t.b[day] or 0) ~= h then
			differing[#differing + 1] = day
		end
	end
	for day, h in pairs(t.b) do
		if type(day) == "number" and not seen[day] and h ~= 0 then
			differing[#differing + 1] = day
		end
	end
	if #differing == 0 then
		note(scene.id, "dig: nothing differs")
		locks[scene.id] = nil
		return
	end
	note(scene.id, "day lists sent", math.min(#differing, 730))

	-- Newest days first, so recent history arrives before old history.
	table.sort(differing, function(a, b) return a > b end)
	local inventories = {}
	for i = 1, math.min(#differing, 730) do
		inventories[differing[i]] = {}
	end
	for id, msg in pairs(scene.msgs) do
		local inventory = inventories[floor(msg.t / DAY)]
		if inventory then
			inventory[id] = msg.r or 0
		end
	end
	for i = 1, math.min(#differing, 730) do
		local day = differing[i]
		Comm.Send(sender, { k = "ivl", s = scene.id, d = day, i = inventories[day] }, "BULK")
	end
end

handlers.ivl = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) then
		return
	end
	if type(t.d) ~= "number" or type(t.i) ~= "table" then
		note(scene.id, "day list malformed")
		return
	end
	note(scene.id, "day lists received")
	local lock = locks[scene.id]
	if lockActive(lock) and lock.peer ~= sender then
		note(scene.id, "day list held: busy")
		return
	end
	if not (lock and lock.peer == sender) then
		locks[scene.id] = { peer = sender, at = GetTime(), out = 0 }
	end
	touchLock(scene.id, sender)

	local theirs = t.i
	local want = {}
	for id, rev in pairs(theirs) do
		if type(id) == "string" and type(rev) == "number" then
			local mine = scene.msgs[id]
			if not mine or (mine.r or 0) < rev then
				want[#want + 1] = id
			elseif mine.a == Store.Me(scene) and (mine.r or 0) == rev and not mine.ok then
				mine.ok, mine.fail = true, nil
				pending[id] = nil
				ns:Fire("MSG", scene.id, mine, "state", false)
			end
		end
	end

	local give = {}
	for id, msg in pairs(scene.msgs) do
		if floor(msg.t / DAY) == t.d then
			local rev = theirs[id]
			if type(rev) ~= "number" or rev < (msg.r or 0) then
				give[#give + 1] = msg
			end
		end
	end
	table.sort(give, function(a, b) return a.t < b.t end)
	for _, msg in ipairs(give) do
		sendBulk(scene, sender, msg)
	end

	note(scene.id, "posts asked for", #want)
	local pr = progressOf(scene.id, sender)
	if pr.got >= pr.wanted then
		pr.wanted, pr.got = 0, 0
	end
	pr.wanted = pr.wanted + #want
	pr.at = GetTime()
	ns:Fire("SYNC", scene.id)
	local index = 1
	while index <= #want do
		local batch = {}
		for i = index, math.min(index + 149, #want) do
			batch[#batch + 1] = want[i]
		end
		index = index + 150
		Comm.Send(sender, { k = "want", s = scene.id, i = batch }, "NORMAL")
	end
end

handlers.want = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) or type(t.i) ~= "table" then
		return
	end
	touchLock(scene.id, sender)
	note(scene.id, "requests received")
	local give = {}
	for _, id in pairs(t.i) do
		local msg = type(id) == "string" and scene.msgs[id]
		if msg then
			give[#give + 1] = msg
			if #give >= 200 then
				break
			end
		end
	end
	table.sort(give, function(a, b) return a.t < b.t end)
	for _, msg in ipairs(give) do
		sendBulk(scene, sender, msg)
	end
end

-- What the history exchange for a scene has done this session, as lines of
-- text for a bug report.
function P.SyncReport(scene)
	local lines = {}
	local n = 0
	for _ in pairs(scene.msgs) do
		n = n + 1
	end
	lines[#lines + 1] = ("%s: %d posts, sum %s, version %s"):format(scene.title, n, tostring(Store.TotalHash(scene)), ns.VERSION)
	local lock = locks[scene.id]
	if lock then
		lines[#lines + 1] = ("exchange with %s: %s, %d waiting to send, idle %ds"):format(ns.Short(lock.peer),
			lockActive(lock) and "running" or "finished", lock.out, GetTime() - lock.at)
	else
		lines[#lines + 1] = "no exchange running"
	end
	for _, full in ipairs(Store.Members(scene, "in")) do
		if not Store.IsOwn(full) then
			local p = peers[full]
			local seen = p and p.seen and p.seen[scene.id]
			local theirs = "not heard from"
			if seen then
				theirs = (seen.listed and ("sum " .. tostring(seen.h)) or "does not list this scene") .. (", %ds ago"):format(GetTime() - seen.at)
			end
			local user = P.User(full)
			lines[#lines + 1] = ("%s: %s, %s, %s asks, protocol %s"):format(ns.Short(full), P.IsOnline(full) and "online" or "offline",
				theirs, Store.Me(scene) < full and "I" or "they", user and tostring(user.v) or "?")
		end
	end
	local keys = {}
	for key in pairs(trace[scene.id] or {}) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	for i, key in ipairs(keys) do
		keys[i] = key .. " " .. trace[scene.id][key]
	end
	lines[#lines + 1] = #keys > 0 and table.concat(keys, "; ") or "nothing exchanged this session"
	local queue = ChatThrottleLib and ChatThrottleLib.Prio
	local ok, queued = pcall(function()
		if not queue then
			return nil
		end
		local parts = {}
		for _, prio in ipairs({ "ALERT", "NORMAL", "BULK" }) do
			local count = 0
			local ring = queue[prio] and queue[prio].Ring
			local pipe = ring and ring.pos
			if pipe then
				repeat
					count = count + #pipe
					pipe = pipe.next
				until pipe == ring.pos
			end
			parts[#parts + 1] = prio:lower() .. " " .. count
		end
		return table.concat(parts, ", ")
	end)
	if ok and queued then
		lines[#lines + 1] = "send queue: " .. queued
	end
	return lines
end

-- Whether a member's copy of the scene matches ours. Returns nil when it
-- does (or nothing is known), otherwise a table:
--   kind  "sending" (we are sending them posts), "receiving", or "differs"
--   done, total   progress of the exchange, for the first two
--   theirs, mine  post counts, when their copy reports one
function P.SyncState(scene, full)
	if Store.IsOwn(full) or not P.IsOnline(full) or Store.Mine(scene) ~= "in" then
		return nil
	end
	local pr = progress[scene.id] and progress[scene.id][full]
	local now = GetTime()
	if pr and pr.sent < pr.queued then
		return { kind = "sending", done = pr.sent, total = pr.queued }
	end
	if pr and pr.got < pr.wanted and now - pr.at < 45 then
		return { kind = "receiving", done = pr.got, total = pr.wanted }
	end
	local p = peers[full]
	local seen = p and p.seen and p.seen[scene.id]
	if not seen or not seen.listed or seen.h == Store.TotalHash(scene) then
		return nil
	end
	return { kind = "differs", theirs = seen.n, mine = Store.Count(scene) }
end

-- True while history for this scene is still being exchanged.
function P.Syncing(scene)
	return lockActive(locks[scene.id])
end

-- ---------------------------------------------------------------------------
-- Typing, characters and turn order
-- ---------------------------------------------------------------------------

function P.SendTyping(scene, mode)
	if Store.Mine(scene) ~= "in" or scene.archived then
		return
	end
	-- Typing notices are a nicety: never let them delay real posts.
	if ChatThrottleLib.bQueueing or not allow("typ:" .. scene.id .. mode, 6) then
		return
	end
	local packet = { k = "typ", s = scene.id, m = mode }
	for _, full in ipairs(targets(scene, false)) do
		Comm.Send(full, packet, "NORMAL")
	end
end

handlers.typ = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) then
		return
	end
	if t.m ~= "ic" and t.m ~= "ooc" then
		return
	end
	peer(sender).typing[scene.id] = { m = t.m, till = GetTime() + 9 }
	ns:Fire("TYPING", scene.id)
end

-- Display names of the members typing in one stream of a scene.
function P.TypingIn(scene, mode)
	local out = {}
	local now = GetTime()
	for full, p in pairs(peers) do
		local entry = p.typing[scene.id]
		if entry and entry.m == mode and entry.till > now and p.online then
			local char = mode == "ic" and p.chars[scene.id]
			out[#out + 1] = char and char.name or ns.Short(full)
		end
	end
	table.sort(out)
	return out
end

function P.SetChar(scene, key)
	Store.Local(scene).myChar = key
	if Store.Mine(scene) == "in" then
		local packet = { k = "pres", s = scene.id, c = Chars.Presence(scene) }
		for _, full in ipairs(targets(scene, false)) do
			Comm.Send(full, packet, "NORMAL")
		end
	end
	ns:Fire("PRESENCE", ns.me)
end

handlers.pres = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) then
		return
	end
	peer(sender).chars[scene.id] = t.c and Chars.CleanPresence(t.c) or nil
	ns:Fire("PRESENCE", sender)
end

-- Profiles for the character card. They are fetched from the author when a
-- card is opened rather than sent with every post, since they can be long.
local profiles = {} -- author .. "\1" .. character name -> { p = profile|false, at }

local function profileKey(author, name)
	return author .. "\1" .. name
end

-- Returns profile, state. State is "ready", "waiting" (asked, no answer yet),
-- "offline" (cannot ask) or "none" (they have nothing to show).
function P.Profile(scene, author, name)
	if not name then
		return nil, "none"
	end
	if author == Store.Me(scene) then
		local own = Chars.ProfileByName(name)
		return own, own and "ready" or "none"
	end
	local key = profileKey(author, name)
	local entry = profiles[key]
	local now = GetTime()
	local fresh = entry and entry.at and now - entry.at < 120
	if not fresh and scene and Store.BothIn(scene, author) and P.IsOnline(author) then
		if not entry then
			entry = {}
			profiles[key] = entry
		end
		if not entry.asked or now - entry.asked > 10 then
			entry.asked = now
			Comm.Send(author, { k = "pq", s = scene.id, n = name }, "NORMAL")
		end
	end
	if entry and entry.p then
		return entry.p, "ready"
	elseif entry and entry.p == false then
		return nil, "none"
	elseif entry and entry.asked and P.IsOnline(author) then
		return nil, "waiting"
	end
	return nil, "offline"
end

handlers.pq = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) or type(t.n) ~= "string" or #t.n > ns.LIMITS.name * 2 then
		return
	end
	if not allow("pf:" .. sender, 1) then
		return
	end
	Comm.Send(sender, { k = "pf", s = scene.id, n = t.n, p = Chars.ProfileByName(t.n) or false }, "NORMAL")
end

handlers.pf = function(sender, t)
	local scene = Store.Get(t.s)
	if not scene or not Store.BothIn(scene, sender) or type(t.n) ~= "string" then
		return
	end
	local entry = profiles[profileKey(sender, t.n)]
	if not entry or not entry.asked then
		return -- unsolicited
	end
	entry.p = t.p and Chars.CleanProfile(t.p) or false
	entry.at = GetTime()
	ns:Fire("PROFILE", sender, t.n)
end

-- Advisory turn order: a round-robin in join order, starting after whoever
-- posted the last in-character message. Returns the member whose turn it is,
-- or nil when fewer than two members are online.
function P.Turn(scene)
	if Store.Mine(scene) ~= "in" or scene.archived then
		return nil
	end
	local order = Store.Members(scene, "in")
	local online = 0
	for _, full in ipairs(order) do
		if P.IsOnline(full) then
			online = online + 1
		end
	end
	if online < 2 then
		return nil
	end
	local list = Store.List(scene, "ic")
	local start = 0
	for i = #list, 1, -1 do
		local msg = list[i]
		if ns.Trim(msg.x or "") ~= "***" then
			for index, full in ipairs(order) do
				if full == msg.a then
					start = index
					break
				end
			end
			break
		end
	end
	for step = 1, #order do
		local candidate = order[(start + step - 1) % #order + 1]
		if P.IsOnline(candidate) then
			return candidate
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------

-- Everyone seen using Persona this session: id -> { v = protocol version }.
local users = {}

local function noteUser(id, version, minimum)
	local known = users[id]
	if not known then
		known = {}
		users[id] = known
		known.v, known.mv = version, minimum
		ns:Fire("USER", id)
	elseif version then
		known.v, known.mv = version, minimum or known.mv
	end
end

-- Whether scenes can be shared with this player's copy of the addon. Each
-- side says which version it speaks and the oldest it still accepts; either
-- side may refuse. Unknown is treated as compatible.
function P.Compatible(id)
	local known = users[id]
	if not known or not known.v then
		return true
	end
	if known.v < ns.PROTO_MIN then
		return false, "old"
	end
	if known.mv and ns.PROTO < known.mv then
		return false, "new"
	end
	return true
end

local warned = {}
local function warnIncompatible(id, reason)
	if warned[id] then
		return
	end
	warned[id] = true
	if reason == "new" then
		ns.Print(ns.Short(id) .. " uses a newer version of Persona that this one cannot share scenes with. Update Persona to write with them.")
	else
		ns.Print(ns.Short(id) .. " uses an older version of Persona that this one cannot share scenes with. They need to update.")
	end
	ns:Fire("INCOMPATIBLE", id, reason)
end

-- Tells the player once per session when a scene partner has a newer release.
local updateNoticed = false
local function noteRelease(sender, version)
	if updateNoticed or ns.VERSION == "dev" or type(version) ~= "string" then
		return
	end
	if not version:match("^v?%d+%.%d+[%w%.%-]*$") or not ns.IsNewer(version, ns.VERSION) then
		return
	end
	local shared = false
	for _, scene in pairs(Store.Scenes()) do
		if Store.BothIn(scene, sender) then
			shared = true
			break
		end
	end
	if not shared then
		return -- only believe people you already write with
	end
	updateNoticed = true
	ns.Print("A newer version of Persona is available (" .. version .. "; you have " .. ns.VERSION .. ").")
	ns:Fire("UPDATE_AVAILABLE", version)
end

function P.User(id)
	return users[id]
end

-- Records that someone uses Persona, learned outside a whisper.
function P.NoteUser(id, version, minimum)
	noteUser(id, tonumber(version), tonumber(minimum))
end

-- Quietly asks a player whether they run Persona (for the tooltip badge).
-- People without the addon never see anything. Returns true if a question
-- went out. Paced so a crowd cannot hold up real posts.
function P.Probe(id)
	if not ns.settings.badge or id == ns.me or users[id] or Comm.Locked() then
		return false
	end
	local now = GetTime()
	local last = limits["who:" .. id]
	if (last and now - last < 600) or not allow("who", 3) then
		return false
	end
	limits["who:" .. id] = now
	Comm.Send(id, { k = "who", v = ns.PROTO, mv = ns.PROTO_MIN }, "BULK")
	return true
end

ns:On("PACKET", function(sender, packet)
	local announces = packet.k == "hi" or packet.k == "who" or packet.k == "iam" or packet.k == "inv"
		or packet.k == "cinv" or packet.k == "gh"
	noteUser(sender, announces and tonumber(packet.v) or nil, announces and tonumber(packet.mv) or nil)
	if packet.k == "who" then
		if ns.settings.badge and not ns.Social.IsIgnored(sender) and allow("iam:" .. sender, 30) then
			Comm.Send(sender, { k = "iam", v = ns.PROTO, mv = ns.PROTO_MIN }, "BULK")
		end
		return
	elseif packet.k == "iam" then
		return
	elseif quiet[packet.k] then
		if P.Compatible(sender) then
			handlers[packet.k](sender, packet)
		end
		return
	end
	local compatible, reason = P.Compatible(sender)
	if not compatible then
		-- Nothing of theirs is applied; they are told our version in return
		-- so their side can say the same.
		warnIncompatible(sender, reason)
		if packet.k == "hi" and packet.q and allow("hi:" .. sender, 30) then
			Comm.Send(sender, { k = "hi", v = ns.PROTO, mv = ns.PROTO_MIN, av = ns.VERSION }, "NORMAL")
		end
		return
	end
	if packet.k == "hi" then
		noteRelease(sender, packet.av)
	end
	if packet.k ~= "bye" then
		setOnline(sender)
	end
	local handler = handlers[packet.k]
	if handler then
		handler(sender, packet)
	end
end)

ns:On("PEER_UNREACHABLE", function(full)
	peer(full).gone = GetTime()
	setOffline(full)
end)

ns:On("LOGIN", function()
	C_Timer.After(4, heartbeat)
	C_Timer.NewTicker(20, heartbeat)
	C_Timer.NewTicker(2, checkPending)
end)

ns:On("LOGOUT", function()
	for full, p in pairs(peers) do
		if p.online then
			for _, me in ipairs(identities(full)) do
				Comm.SendNow(full, { k = "bye", as = me ~= ns.me and me or nil })
			end
		end
	end
end)
