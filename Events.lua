-- Events: a time and a place to meet, with signups, owned by a circle or a
-- scene.
--
-- Everyone in the circle or scene holds the events and copies converge the
-- way scene details do: an event's details carry a stamp, each person's
-- answer carries its own, and the later stamp wins. A cancelled event stays
-- as a marker so that the cancellation spreads.
--
--   evs   one or more events, whole, with every answer
--
-- It travels as a hidden whisper to the members who are online, or over the
-- guild's addon channel for a guild's circle. Greetings carry a fingerprint
-- of the events of each circle and scene two people share, so whoever was
-- away is brought up to date.

local _, ns = ...

local Store, Comm, P, C = ns.Store, ns.Comm, ns.Proto, ns.Circles

local E = {}
ns.Events = E

local MAX_PER_OWNER = 40
local KEEP = 30 * 86400000 -- how long a past or cancelled event is kept
local ANSWERS = { y = true, m = true, n = true }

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

local function all()
	return ns.account.events
end

function E.Get(id)
	return id and all()[id] or nil
end

-- ---------------------------------------------------------------------------
-- Who an event belongs to
-- ---------------------------------------------------------------------------

-- The scene or circle an event is for, or nil if this character has no copy.
function E.Owner(event)
	if event.o == "s" then
		return Store.Get(event.oi)
	end
	local circle = C.Get(event.oi)
	if not circle then
		local guild = C.Guild()
		if guild and guild.id == event.oi then
			circle = guild
		end
	end
	return circle
end

local function ownerOpen(kind, owner)
	if not owner then
		return false
	end
	if kind == "s" then
		return Store.Mine(owner) == "in"
	end
	if owner.kind == "guild" and not owner.on then
		return false
	end
	return C.Mine(owner) == "in"
end

-- True when this character is part of the circle or scene the event is for.
function E.Access(event)
	return ownerOpen(event.o, E.Owner(event))
end

-- Who this player is to the event: in a scene, the character they write as.
function E.Me(event)
	if event.o == "s" then
		local scene = Store.Get(event.oi)
		return scene and Store.Me(scene) or ns.me
	end
	return ns.me
end

function E.OwnerName(event)
	local owner = E.Owner(event)
	if not owner then
		return "?"
	end
	return event.o == "s" and owner.title or owner.name
end

local function memberOf(kind, owner, full)
	if kind == "s" then
		return Store.State(owner, full) == "in"
	end
	return C.State(owner, full) == "in"
end

-- Whether this character may add an event to a scene ("s") or circle ("c").
-- Any member of a scene may; in a circle, its organizers.
function E.CanCreate(kind, owner)
	if not ownerOpen(kind, owner) then
		return false
	end
	if kind == "s" then
		return not owner.archived
	end
	return C.IsOrganizer(owner, ns.me)
end

-- Whether this character may change or cancel an event: in a circle its
-- organizers, in a scene whoever made the event or owns the scene.
function E.CanEdit(event)
	local owner = E.Owner(event)
	if event.x or not ownerOpen(event.o, owner) then
		return false
	end
	if event.o == "s" then
		local me = Store.Me(owner)
		return event.by == me or owner.owner == me
	end
	return C.IsOrganizer(owner, ns.me)
end

-- ---------------------------------------------------------------------------
-- The record
-- ---------------------------------------------------------------------------

local function wire(event)
	local answers = {}
	for full, entry in pairs(event.rsvp) do
		answers[full] = { s = entry.s, t = entry.t }
	end
	return {
		id = event.id, o = event.o, oi = event.oi, ti = event.title, de = event.desc, wh = event.where,
		at = event.at, du = event.dur, by = event.by, cr = event.created, mt = event.metaTs,
		x = event.x and true or nil, rs = answers,
	}
end

local function cleanText(text, limit)
	if type(text) ~= "string" then
		return ""
	end
	return ns.Clip(ns.Trim((text:gsub("[|%z]", ""))), limit)
end

-- Returns a sanitised copy of a received event, or nil if malformed.
local function clean(w)
	if type(w) ~= "table" then return nil end
	if type(w.id) ~= "string" or not w.id:match("^%w+$") or #w.id < 6 or #w.id > 24 then return nil end
	if w.o ~= "s" and w.o ~= "c" then return nil end
	if type(w.oi) ~= "string" or not w.oi:match("^%w+$") or #w.oi < 2 or #w.oi > 24 then return nil end
	if not isStamp(w.at) or not isStamp(w.cr) or not isStamp(w.mt) or not ns.IsId(w.by) then return nil end
	local title = cleanText(w.ti, ns.LIMITS.title):gsub("%c", " ")
	if title == "" then return nil end
	local dur = tonumber(w.du)
	if dur and (dur < 0 or dur > 1440) then dur = nil end
	local answers, count = {}, 0
	if type(w.rs) == "table" then
		for full, entry in pairs(w.rs) do
			if not ns.IsId(full) or type(entry) ~= "table" or not isStamp(entry.t) then return nil end
			if entry.s ~= nil and not ANSWERS[entry.s] then return nil end
			answers[full] = { s = entry.s, t = entry.t }
			ns.Witness(entry.t)
			count = count + 1
			if count > 400 then return nil end
		end
	end
	ns.Witness(w.mt)
	return {
		id = w.id, o = w.o, oi = w.oi, title = title, desc = cleanText(w.de, ns.LIMITS.desc),
		where = cleanText(w.wh, ns.LIMITS.title):gsub("%c", " "), at = math.floor(w.at), dur = dur and math.floor(dur) or nil,
		by = w.by, created = w.cr, metaTs = w.mt, x = w.x and true or nil, rsvp = answers,
	}
end

local function latest(event)
	local stamp = event.metaTs
	for _, entry in pairs(event.rsvp) do
		if entry.t > stamp then
			stamp = entry.t
		end
	end
	return stamp
end

-- Merges a received event into the copy held. Returns true if anything
-- changed, and true again if the details did.
local function merge(event, incoming)
	local changed, details = false, false
	if incoming.metaTs > event.metaTs then
		event.title, event.desc, event.where = incoming.title, incoming.desc, incoming.where
		event.at, event.dur, event.x, event.metaTs = incoming.at, incoming.dur, incoming.x, incoming.metaTs
		changed, details = true, true
	end
	for full, entry in pairs(incoming.rsvp) do
		local mine = event.rsvp[full]
		if not mine or entry.t > mine.t then
			event.rsvp[full] = entry
			changed = true
		end
	end
	return changed, details
end

-- Events are no longer exchanged once they are well in the past.
local function current(event)
	return event.at > ns.Stamp() - KEEP
end

local function ownerKey(kind, id)
	return kind .. ":" .. id
end

-- The events of one circle or scene.
local function eventsOf(kind, id)
	local out = {}
	for _, event in pairs(all()) do
		if event.o == kind and event.oi == id and current(event) then
			out[#out + 1] = event
		end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- A fingerprint of a list of events and the stamp of the latest change.
local function summary(list)
	local parts, newest = {}, 0
	for _, event in ipairs(list) do
		local names = {}
		for full in pairs(event.rsvp) do
			names[#names + 1] = full
		end
		table.sort(names)
		parts[#parts + 1] = event.id .. ":" .. ("%.0f"):format(event.metaTs)
		for _, full in ipairs(names) do
			local entry = event.rsvp[full]
			parts[#parts + 1] = full .. ":" .. (entry.s or "") .. ":" .. ("%.0f"):format(entry.t)
		end
		newest = math.max(newest, latest(event))
	end
	if #parts == 0 then
		return 0, 0
	end
	return Store.Hash(table.concat(parts, "\1")), newest
end

-- ---------------------------------------------------------------------------
-- Telling the others
-- ---------------------------------------------------------------------------

local function packetFor(kind, id, list)
	local events = {}
	for _, event in ipairs(list) do
		events[#events + 1] = wire(event)
	end
	return { k = "evs", o = kind, oi = id, s = kind == "s" and id or nil, e = events }
end

-- The other members who are online, or "guild" for a guild's circle.
local function audience(kind, owner)
	if kind == "c" and owner.kind == "guild" then
		return "guild"
	end
	local out = {}
	for full, entry in pairs(owner.members) do
		if entry.s == "in" and not Store.IsOwn(full) and P.IsOnline(full) then
			out[#out + 1] = full
		end
	end
	return out
end

local heardGuild = 0 -- the newest guild event anyone has announced lately

local function announce(event)
	local owner = E.Owner(event)
	if not owner then
		return
	end
	local packet = packetFor(event.o, event.oi, { event })
	local to = audience(event.o, owner)
	if to == "guild" then
		heardGuild = math.max(heardGuild, latest(event))
		Comm.Broadcast(packet, "NORMAL")
		return
	end
	for _, full in ipairs(to) do
		Comm.Send(full, packet, "NORMAL")
	end
end

-- ---------------------------------------------------------------------------
-- Making and changing events
-- ---------------------------------------------------------------------------

local function nextStamp(old)
	local stamp = ns.Stamp()
	if old and old >= stamp then
		stamp = old + 1
	end
	return stamp
end

local function applyFields(event, fields)
	if fields.title ~= nil then
		local title = cleanText(fields.title, ns.LIMITS.title):gsub("%c", " ")
		if title ~= "" then
			event.title = title
		end
	end
	if fields.desc ~= nil then event.desc = cleanText(fields.desc, ns.LIMITS.desc) end
	if fields.where ~= nil then event.where = cleanText(fields.where, ns.LIMITS.title):gsub("%c", " ") end
	if fields.at ~= nil and isStamp(fields.at) then event.at = math.floor(fields.at) end
	if fields.dur ~= nil then
		local dur = tonumber(fields.dur)
		event.dur = dur and dur > 0 and dur <= 1440 and math.floor(dur) or nil
	end
end

-- Creates an event for a scene ("s") or circle ("c"). `fields` holds title,
-- at (a stamp), and optionally desc, where and dur (minutes). Whoever makes
-- it is signed up as going.
function E.Create(kind, owner, fields)
	if not E.CanCreate(kind, owner) then
		return nil, kind == "s" and "You are not in this scene." or "Only a circle's organizers can add events."
	end
	if type(fields) ~= "table" or not isStamp(fields.at) or cleanText(fields.title, ns.LIMITS.title) == "" then
		return nil, "An event needs a name and a time."
	end
	if #eventsOf(kind, owner.id) >= MAX_PER_OWNER then
		return nil, "There are too many events here already."
	end
	local stamp = ns.Stamp()
	local me = kind == "s" and Store.Me(owner) or ns.me
	local event = {
		id = ns.NewId(12), o = kind, oi = owner.id, title = "", desc = "", where = "",
		at = 0, by = me, created = stamp, metaTs = stamp,
		rsvp = { [me] = { s = "y", t = stamp } },
	}
	applyFields(event, fields)
	all()[event.id] = event
	announce(event)
	ns:Fire("EVENTS", event.id)
	return event
end

function E.Update(event, fields)
	if not E.CanEdit(event) then
		return false, "You cannot change this event."
	end
	applyFields(event, fields)
	event.metaTs = nextStamp(event.metaTs)
	announce(event)
	ns:Fire("EVENTS", event.id)
	return true
end

function E.Cancel(event)
	if not E.CanEdit(event) then
		return false, "You cannot cancel this event."
	end
	event.x = true
	event.metaTs = nextStamp(event.metaTs)
	announce(event)
	ns:Fire("EVENTS", event.id)
	return true
end

-- This player's answer: "y" (going), "m" (maybe), "n" (cannot), or nil.
function E.Mine(event)
	local entry = event.rsvp[E.Me(event)]
	return entry and entry.s or nil
end

-- Signs up, or with nil takes the answer back.
function E.Answer(event, answer)
	if event.x or not E.Access(event) or (answer ~= nil and not ANSWERS[answer]) then
		return false
	end
	local me = E.Me(event)
	local old = event.rsvp[me]
	if old and old.s == answer then
		return true
	end
	event.rsvp[me] = { s = answer, t = nextStamp(old and old.t) }
	announce(event)
	ns:Fire("EVENTS", event.id)
	return true
end

-- Who answered what: { y = { names }, m = { names }, n = { names } }, each
-- in the order they answered. Only current members are counted.
function E.Attendees(event)
	local out = { y = {}, m = {}, n = {} }
	local owner = E.Owner(event)
	for full, entry in pairs(event.rsvp) do
		if entry.s and out[entry.s] and (not owner or memberOf(event.o, owner, full)) then
			table.insert(out[entry.s], full)
		end
	end
	for _, list in pairs(out) do
		table.sort(list, function(a, b)
			local ta, tb = event.rsvp[a].t, event.rsvp[b].t
			if ta ~= tb then
				return ta < tb
			end
			return a < b
		end)
	end
	return out
end

-- The events this character can see that have not finished: soonest first.
-- An event counts as running for its length, or three hours if none is set.
function E.List(kind, id)
	local now = ns.Stamp()
	local out = {}
	for _, event in pairs(all()) do
		if not event.x and (not kind or (event.o == kind and event.oi == id)) then
			local finish = event.at + (event.dur or 180) * 60000
			if finish > now and E.Access(event) then
				out[#out + 1] = event
			end
		end
	end
	table.sort(out, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.id < b.id
	end)
	return out
end

-- Events nobody has answered yet that this player could go to.
function E.Unanswered()
	local count = 0
	for _, event in ipairs(E.List()) do
		if E.Mine(event) == nil then
			count = count + 1
		end
	end
	return count
end

-- ---------------------------------------------------------------------------
-- Groups and the calendar
-- ---------------------------------------------------------------------------

-- Invites everyone who is going to a party or raid. Returns how many
-- invitations went out, and a note when a raid is needed first.
function E.InviteGroup(event)
	local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
	if not invite then
		return 0, "Group invitations are not available."
	end
	local names = {}
	for _, full in ipairs(E.Attendees(event).y) do
		if not Store.IsOwn(full) then
			names[#names + 1] = full
		end
	end
	if #names == 0 then
		return 0, "Nobody else is signed up as going."
	end
	local note
	if #names > 4 and not (IsInRaid and IsInRaid()) then
		if IsInGroup and IsInGroup() and C_PartyInfo and C_PartyInfo.ConvertToRaid then
			pcall(C_PartyInfo.ConvertToRaid)
		else
			note = "A party holds five. Once someone has joined, press this again to make it a raid and invite the rest."
		end
	end
	local sent = 0
	for _, full in ipairs(names) do
		if pcall(invite, ns.WhisperTarget(full)) then
			sent = sent + 1
		end
	end
	return sent, note
end

-- Adds the event to the game's own calendar, for this character only. The
-- game allows this only from a click.
function E.AddToCalendar(event)
	local cal = C_Calendar
	if not (cal and cal.CreatePlayerEvent and cal.AddEvent and cal.EventSetTitle and cal.EventSetDate and cal.EventSetTime) then
		return false, "This game has no calendar."
	end
	if cal.CanAddEvent and not cal.CanAddEvent() then
		return false, "The calendar is not accepting new events right now."
	end
	-- The calendar keeps realm time, which may differ from this computer's.
	local offset = 0
	local realm = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
	if type(realm) == "table" and realm.year and realm.month and realm.monthDay then
		local asLocal = time({ year = realm.year, month = realm.month, day = realm.monthDay, hour = realm.hour or 0, min = realm.minute or 0, sec = 0 })
		offset = math.floor((asLocal - time()) / 900 + 0.5) * 900
	end
	local when = date("*t", math.floor(event.at / 1000) + offset)
	local ok, err = pcall(function()
		if cal.OpenCalendar then cal.OpenCalendar() end
		if cal.CloseEvent then cal.CloseEvent() end
		cal.CreatePlayerEvent()
		cal.EventSetTitle(ns.Clip(event.title, 31))
		local text = event.desc
		if event.where ~= "" then
			text = "At " .. event.where .. ". " .. text
		end
		if cal.EventSetDescription then cal.EventSetDescription(ns.Clip(text .. " (" .. E.OwnerName(event) .. ", via Persona)", 255)) end
		if cal.EventSetType and Enum and Enum.CalendarEventType then cal.EventSetType(Enum.CalendarEventType.Other) end
		cal.EventSetDate(when.month, when.day, when.year)
		cal.EventSetTime(when.hour, when.min)
		cal.AddEvent()
	end)
	if not ok then
		return false, "The calendar refused the event: " .. tostring(err)
	end
	ns.db.calendared = ns.db.calendared or {}
	ns.db.calendared[event.id] = event.at
	return true
end

-- True if this character has put the event, at its current time, in the
-- calendar.
function E.InCalendar(event)
	return ns.db.calendared ~= nil and ns.db.calendared[event.id] == event.at
end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------

local function take(sender, t, viaGuild)
	if (t.o ~= "s" and t.o ~= "c") or type(t.oi) ~= "string" or type(t.e) ~= "table" then
		return
	end
	local owner
	if t.o == "s" then
		owner = Store.Get(t.oi)
		if not owner or not Store.BothIn(owner, sender) then
			return
		end
	else
		owner = C.Get(t.oi)
		if viaGuild then
			owner = C.Guild()
			if not owner or owner.id ~= t.oi then
				return
			end
		elseif not owner or owner.kind == "guild" then
			return
		end
		if C.Mine(owner) ~= "in" or C.State(owner, sender) ~= "in" then
			return
		end
	end
	local held = #eventsOf(t.o, t.oi)
	local count = 0
	for _, w in pairs(t.e) do
		count = count + 1
		if count > MAX_PER_OWNER then
			break
		end
		local incoming = clean(w)
		if incoming and incoming.o == t.o and incoming.oi == t.oi then
			if viaGuild then
				heardGuild = math.max(heardGuild, latest(incoming))
			end
			local event = all()[incoming.id]
			if not event then
				if held < MAX_PER_OWNER and incoming.at > ns.Stamp() - KEEP then
					held = held + 1
					all()[incoming.id] = incoming
					ns:Fire("EVENTS", incoming.id)
					if not incoming.x and incoming.at > ns.Stamp() and not Store.IsOwn(incoming.by) then
						ns:Fire("EVENT_NEW", incoming, sender)
					end
				end
			elseif event.o == incoming.o and event.oi == incoming.oi then
				local was, wasCancelled = event.at, event.x
				local changed, details = merge(event, incoming)
				if changed then
					ns:Fire("EVENTS", event.id)
					if details and not wasCancelled and E.Mine(event) ~= "n" and event.at > ns.Stamp() then
						if event.x then
							ns:Fire("EVENT_CHANGED", event, "cancelled")
						elseif event.at ~= was then
							ns:Fire("EVENT_CHANGED", event, "moved")
						end
					end
				end
			end
		end
	end
end

P.On("evs", function(sender, t)
	take(sender, t, false)
end, true)

-- Greetings: a fingerprint of the events of everything the two share.
local function shared(to)
	local out = {}
	for id, scene in pairs(Store.Scenes()) do
		if Store.BothIn(scene, to) and Store.Me(scene) == ns.me then
			out[#out + 1] = { "s", id }
		end
	end
	for id, circle in pairs(ns.db.circles) do
		if circle.kind ~= "guild" and C.Mine(circle) == "in" and C.State(circle, to) == "in" then
			out[#out + 1] = { "c", id }
		end
	end
	return out
end

P.hiBuilders[#P.hiBuilders + 1] = function(to, packet)
	local listed
	for _, owner in ipairs(shared(to)) do
		local hash, newest = summary(eventsOf(owner[1], owner[2]))
		if newest > 0 then
			listed = listed or {}
			listed[ownerKey(owner[1], owner[2])] = { h = hash, t = newest }
		end
	end
	packet.ev = listed
end

P.hiReaders[#P.hiReaders + 1] = function(sender, t)
	local user = P.User(sender)
	if not (user and user.v and user.v >= ns.PROTO_EVENTS) then
		return -- an older version would not know what to do with them
	end
	local listed = type(t.ev) == "table" and t.ev or {}
	for _, owner in ipairs(shared(sender)) do
		local list = eventsOf(owner[1], owner[2])
		local hash, newest = summary(list)
		local entry = listed[ownerKey(owner[1], owner[2])]
		local theirHash = type(entry) == "table" and entry.h or 0
		local theirs = type(entry) == "table" and tonumber(entry.t) or 0
		if newest > 0 and hash ~= theirHash and newest >= theirs then
			local send = {}
			for _, event in ipairs(list) do
				-- Usually they are only missing what happened lately.
				if newest == theirs or latest(event) > theirs then
					send[#send + 1] = event
				end
			end
			if #send > 0 and allow("evs:" .. ownerKey(owner[1], owner[2]) .. sender, 20) then
				Comm.Send(sender, packetFor(owner[1], owner[2], send), "NORMAL")
			end
		end
	end
end

-- A guild's events: each "I use Persona" on the guild channel says how
-- recent the sender's events are, and whoever holds newer ones announces
-- them, after a random wait so that only one person does.
local announcing = false

local function guildEvents()
	local circle = C.Guild()
	if not circle or not circle.on then
		return nil
	end
	return circle, eventsOf("c", circle.id)
end

C.guildHello[#C.guildHello + 1] = function(packet)
	-- Said even before this copy has the guild's settings, so that someone
	-- who has just logged in is sent the events along with them.
	local circle = C.Guild()
	if circle then
		local hash, newest = summary(eventsOf("c", circle.id))
		packet.eh, packet.et = hash, newest
	end
end

C.guildHeard[#C.guildHeard + 1] = function(_, t)
	local circle, list = guildEvents()
	if not circle or t.et == nil or #list == 0 or announcing then
		return
	end
	local hash, newest = summary(list)
	local theirs = tonumber(t.et) or 0
	if hash == t.eh or newest < theirs then
		return
	end
	announcing = true
	heardGuild = 0
	C_Timer.After(2 + math.random() * 6, function()
		announcing = false
		local current, events = guildEvents()
		if not current then
			return
		end
		local send = {}
		for _, event in ipairs(events) do
			if (newest == theirs or latest(event) > theirs) and latest(event) > heardGuild then
				send[#send + 1] = event
			end
		end
		if #send > 0 then
			Comm.Broadcast(packetFor("c", current.id, send), "BULK")
		end
	end)
end

ns:On("PACKET_GUILD", function(sender, t)
	if t.k == "evs" and P.Compatible(sender) then
		take(sender, t, true)
	end
end)

-- ---------------------------------------------------------------------------
-- Reminders and housekeeping
-- ---------------------------------------------------------------------------

local function check()
	local now = ns.Stamp()
	ns.db.eventNotes = ns.db.eventNotes or {}
	local notes = ns.db.eventNotes
	for _, event in ipairs(E.List()) do
		local answer = E.Mine(event)
		if answer == "y" or answer == "m" then
			local left = event.at - now
			local soon, started = event.id .. ":s:" .. event.at, event.id .. ":n:" .. event.at
			if left <= 0 and left > -600000 and not notes[started] then
				notes[started], notes[soon] = now, now
				ns:Fire("EVENT_NOW", event)
			elseif left > 0 and left <= 900000 and not notes[soon] then
				notes[soon] = now
				ns:Fire("EVENT_SOON", event, math.max(1, math.floor(left / 60000 + 0.5)))
			end
		end
	end
end

local function prune()
	local now = ns.Stamp()
	for id, event in pairs(all()) do
		if event.at < now - KEEP then
			all()[id] = nil
		end
	end
	for key, at in pairs(ns.db.eventNotes or {}) do
		if at < now - KEEP then
			ns.db.eventNotes[key] = nil
		end
	end
end

ns:On("LOGIN", function()
	prune()
	C_Timer.After(8, function()
		check()
		ns:Fire("EVENTS_LOGIN")
	end)
	C_Timer.NewTicker(20, check)
end)
