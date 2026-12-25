-- Store: scenes, members and messages, with the merge rules that keep every
-- member's copy of a scene identical.
--
-- There is no server, so each member holds the full record and copies converge:
--   * a message is keyed by an id its author generates once (posting twice with
--     the same id is a no-op, which is what makes retries safe);
--   * edits, reattributions and deletions raise the message's revision, and the
--     higher revision wins (only the author ever makes one);
--   * a deletion leaves a tombstone so that it propagates;
--   * scene details and each member entry carry a stamp, and the later stamp wins.

local _, ns = ...

local Store = {}
ns.Store = Store

local DAY = 86400000
local MOD = 4294967296
local floor = math.floor

local cache = {} -- scene id -> derived lists and hashes; never saved

-- ---------------------------------------------------------------------------
-- Hashing
-- ---------------------------------------------------------------------------

local function hash(text)
	local h = 5381
	for i = 1, #text do
		h = (h * 33 + text:byte(i)) % MOD
	end
	return h
end
Store.Hash = hash

local function itemHash(msg)
	return hash(msg.id .. ":" .. (msg.r or 0))
end

-- ---------------------------------------------------------------------------
-- Derived per-scene cache: sorted lists per mode and per-day hashes
-- ---------------------------------------------------------------------------

local function before(a, b)
	if a.t ~= b.t then
		return a.t < b.t
	end
	return a.id < b.id
end

local function getCache(scene)
	local c = cache[scene.id]
	if c and c.source == scene.msgs then
		return c
	end
	c = { source = scene.msgs, ic = {}, ooc = {}, buckets = {}, total = 0, count = 0 }
	for _, msg in pairs(scene.msgs) do
		c.count = c.count + 1
		local day = floor(msg.t / DAY)
		local h = itemHash(msg)
		c.buckets[day] = ((c.buckets[day] or 0) + h) % MOD
		c.total = (c.total + h) % MOD
		if not msg.d then
			local list = c[msg.m]
			list[#list + 1] = msg
		end
	end
	table.sort(c.ic, before)
	table.sort(c.ooc, before)
	cache[scene.id] = c
	return c
end

local function insertSorted(list, msg)
	local lo, hi = 1, #list + 1
	while lo < hi do
		local mid = floor((lo + hi) / 2)
		if before(list[mid], msg) then
			lo = mid + 1
		else
			hi = mid
		end
	end
	table.insert(list, lo, msg)
end

local function removeFrom(list, msg)
	for i = #list, 1, -1 do
		if list[i] == msg then
			table.remove(list, i)
			return
		end
	end
end

-- ---------------------------------------------------------------------------
-- Scenes
-- ---------------------------------------------------------------------------

-- Scenes belong to the account: every character of the player's sees the
-- same copy, whichever of them is a member.
function Store.Scenes()
	return ns.account.scenes
end

function Store.Get(id)
	return id and ns.account.scenes[id] or nil
end

-- What one character (this one, unless `who` is given) keeps to itself about
-- a scene: { read = { ic, ooc }, myChar }.
function Store.Local(scene, who)
	who = who or Store.Me(scene)
	local all = ns.account.sceneState
	local mine = all[who]
	if not mine then
		mine = {}
		all[who] = mine
	end
	local state = mine[scene.id]
	if not state then
		state = { read = { ic = 0, ooc = 0 } }
		mine[scene.id] = state
	end
	state.read = state.read or { ic = 0, ooc = 0 }
	return state
end

-- True if `full` is one of the player's own characters (this one included).
function Store.IsOwn(full)
	return full == ns.me or ns.account.mine[full] ~= nil
end

-- The player's other characters, by name.
function Store.OwnCharacters()
	local out = {}
	for full in pairs(ns.account.mine) do
		if full ~= ns.me and ns.IsId(full) then
			out[#out + 1] = full
		end
	end
	table.sort(out)
	return out
end

-- Another character of the player's who is in the scene, or nil.
-- If several are, the one chosen for this scene on this character, or else
-- the one played most recently.
function Store.OwnIn(scene)
	local chosen = ns.db.seats and ns.db.seats[scene.id]
	if chosen and chosen ~= ns.me and ns.account.mine[chosen] and Store.State(scene, chosen) == "in" then
		return chosen
	end
	local found, foundAt
	for full, info in pairs(ns.account.mine) do
		if full ~= ns.me and Store.State(scene, full) == "in" then
			local at = type(info) == "table" and tonumber(info.at) or 0
			if not found or at > foundAt or (at == foundAt and full < found) then
				found, foundAt = full, at
			end
		end
	end
	return found
end

-- Every other character of the player's who is in the scene.
function Store.OwnMembers(scene)
	local out = {}
	for _, full in ipairs(Store.OwnCharacters()) do
		if Store.State(scene, full) == "in" then
			out[#out + 1] = full
		end
	end
	return out
end

-- Takes in a scene as one character saved it before scenes were shared by
-- the account, merging it with the copy another character brought.
function Store.Adopt(old)
	if type(old) ~= "table" or type(old.id) ~= "string" or type(old.members) ~= "table" or type(old.msgs) ~= "table" then
		return false
	end
	local state = { read = type(old.read) == "table" and old.read or { ic = 0, ooc = 0 }, myChar = old.myChar }
	old.read, old.myChar = nil, nil
	ns.account.sceneState[ns.me] = ns.account.sceneState[ns.me] or {}
	ns.account.sceneState[ns.me][old.id] = state
	local scene = ns.account.scenes[old.id]
	if not scene then
		ns.account.scenes[old.id] = old
		return true
	end
	if (old.metaTs or 0) > (scene.metaTs or 0) then
		scene.title, scene.desc, scene.archived, scene.metaTs = old.title, old.desc, old.archived, old.metaTs
		scene.owner, scene.extra = old.owner, old.extra
	end
	for full, entry in pairs(old.members) do
		local mine = scene.members[full]
		if not mine or entry.t > mine.t then
			scene.members[full] = entry
		end
	end
	for id, msg in pairs(old.msgs) do
		local current = scene.msgs[id]
		if not current or (msg.r or 0) > (current.r or 0) then
			scene.msgs[id] = msg
		end
	end
	-- A fresh table, so the lists worked out from the old one are dropped.
	local msgs = {}
	for id, msg in pairs(scene.msgs) do
		msgs[id] = msg
	end
	scene.msgs = msgs
	return true
end

function Store.Create(title, desc)
	local stamp = ns.Stamp()
	local scene = {
		id = ns.NewId(12),
		title = ns.Clip(title, ns.LIMITS.title),
		desc = ns.Clip(desc or "", ns.LIMITS.desc),
		owner = ns.me,
		created = stamp,
		metaTs = stamp,
		archived = false,
		members = { [ns.me] = { s = "in", t = stamp, j = stamp } },
		msgs = {},
	}
	ns.account.scenes[scene.id] = scene
	return scene
end

function Store.Delete(id)
	ns.account.scenes[id] = nil
	for _, states in pairs(ns.account.sceneState) do
		states[id] = nil
	end
	ns.db.drafts[id] = nil
	cache[id] = nil
end

-- Sets the title, description, archived flag or owner, stamping the change.
function Store.SetDetails(scene, title, desc, archived, owner)
	if owner ~= nil then scene.owner = owner end
	if title ~= nil then scene.title = ns.Clip(title, ns.LIMITS.title) end
	if desc ~= nil then scene.desc = ns.Clip(desc, ns.LIMITS.desc) end
	if archived ~= nil then scene.archived = archived and true or false end
	scene.metaTs = math.max(ns.Stamp(), scene.metaTs + 1)
end

-- ---------------------------------------------------------------------------
-- Members
-- ---------------------------------------------------------------------------

function Store.State(scene, full)
	local entry = scene.members[full]
	return entry and entry.s or nil
end

-- Who this player is in a scene: the character they are on if it is a
-- member, otherwise one of their other characters who is. On a character
-- that is not in the scene, the player reads and writes as the one that is.
function Store.Me(scene)
	if Store.State(scene, ns.me) ~= "in" and ns.settings.shareScenes ~= false then
		local other = Store.OwnIn(scene)
		if other then
			return other
		end
	end
	return ns.me
end

function Store.Mine(scene)
	return Store.State(scene, Store.Me(scene))
end

-- True when we are a current member and the scene accepts posts from `full`.
function Store.BothIn(scene, full)
	return Store.Mine(scene) == "in" and Store.State(scene, full) == "in" and not Store.IsOwn(full)
end

function Store.SetMember(scene, full, state)
	local old = scene.members[full]
	-- Always later than the entry it replaces, whatever clock wrote that one.
	local stamp = ns.Stamp()
	if old and old.t >= stamp then
		stamp = old.t + 1
	end
	local joined = old and old.j or nil
	if state == "in" and not (old and old.s == "in") then
		joined = stamp
	end
	scene.members[full] = { s = state, t = stamp, j = joined }
end

local function memberOrder(scene)
	return function(a, b)
		local ja = scene.members[a].j or scene.members[a].t
		local jb = scene.members[b].j or scene.members[b].t
		if ja ~= jb then
			return ja < jb
		end
		return a < b
	end
end

-- Members in the given state, in join order.
function Store.Members(scene, state)
	local out = {}
	for full, entry in pairs(scene.members) do
		if entry.s == state then
			out[#out + 1] = full
		end
	end
	table.sort(out, memberOrder(scene))
	return out
end

-- ---------------------------------------------------------------------------
-- Scene details on the wire
-- ---------------------------------------------------------------------------

function Store.Meta(scene)
	local members = {}
	for full, entry in pairs(scene.members) do
		members[full] = { s = entry.s, t = entry.t, j = entry.j }
	end
	return {
		id = scene.id,
		ti = scene.title,
		de = scene.desc,
		ow = scene.owner,
		cr = scene.created,
		mt = scene.metaTs,
		ar = scene.archived and true or false,
		mb = members,
		z = scene.extra,
	}
end

local function isStamp(value)
	return type(value) == "number" and value > 0 and value < 1e14
end

local function isName(value)
	return ns.IsId(value)
end

local STATES = { ["in"] = true, inv = true, out = true }

-- Extra fields. A message or a scene's details may carry a table `z` of
-- fields this version does not know. It is kept and passed on unchanged so
-- that members on a newer version do not lose what they added when an older
-- copy relays it. Only plain values are allowed, one level of nesting, and a
-- modest size.
local function plainValue(value)
	local kind = type(value)
	if kind == "boolean" then
		return true, 1
	elseif kind == "number" then
		return value == value and value > -1e15 and value < 1e15, 8
	elseif kind == "string" then
		return #value <= 512 and not value:find("%z"), #value
	end
	return false, 0
end

local function plainKey(key)
	return (type(key) == "string" and #key >= 1 and #key <= 16 and key:match("^[%w_]+$") ~= nil)
		or (type(key) == "number" and key >= 1 and key <= 64 and key == floor(key))
end

function Store.CleanExtras(z)
	if type(z) ~= "table" then
		return nil
	end
	local out, size, count = {}, 0, 0
	for key, value in pairs(z) do
		if not plainKey(key) then return nil end
		count = count + 1
		if count > 24 then return nil end
		if type(value) == "table" then
			local inner, innerCount = {}, 0
			for k, v in pairs(value) do
				local ok, bytes = plainValue(v)
				if not plainKey(k) or not ok then return nil end
				innerCount = innerCount + 1
				if innerCount > 24 then return nil end
				inner[k] = v
				size = size + bytes + 4
			end
			out[key] = inner
		else
			local ok, bytes = plainValue(value)
			if not ok then return nil end
			out[key] = value
			size = size + bytes + 4
		end
		if size > 2048 then return nil end
	end
	if count == 0 then
		return nil
	end
	return out
end

-- Returns a sanitised copy of received scene details, or nil if malformed.
function Store.CleanMeta(w)
	if type(w) ~= "table" then return nil end
	if type(w.id) ~= "string" or not w.id:match("^%w+$") or #w.id < 6 or #w.id > 24 then return nil end
	if type(w.ti) ~= "string" or type(w.de) ~= "string" then return nil end
	if not isName(w.ow) or not isStamp(w.cr) or not isStamp(w.mt) then return nil end
	if type(w.mb) ~= "table" then return nil end
	local members, count = {}, 0
	for full, entry in pairs(w.mb) do
		if not isName(full) or type(entry) ~= "table" then return nil end
		if not STATES[entry.s] or not isStamp(entry.t) then return nil end
		if entry.j ~= nil and not isStamp(entry.j) then return nil end
		members[full] = { s = entry.s, t = entry.t, j = entry.j }
		ns.Witness(entry.t)
		count = count + 1
		if count > 80 then return nil end
	end
	ns.Witness(w.mt)
	return {
		id = w.id,
		ti = ns.Clip(w.ti, ns.LIMITS.title),
		de = ns.Clip(w.de, ns.LIMITS.desc),
		ow = w.ow,
		cr = w.cr,
		mt = w.mt,
		ar = w.ar and true or false,
		mb = members,
		z = Store.CleanExtras(w.z),
	}
end

function Store.CreateFromMeta(meta)
	local scene = {
		id = meta.id,
		title = meta.ti,
		desc = meta.de,
		owner = meta.ow,
		created = meta.cr,
		metaTs = meta.mt,
		archived = meta.ar,
		extra = meta.z,
		members = meta.mb,
		msgs = {},
	}
	ns.account.scenes[scene.id] = scene
	return scene
end

-- Merges received details into a scene. Returns true if anything changed.
function Store.MergeMeta(scene, meta)
	local changed = false
	if meta.mt > scene.metaTs then
		scene.title, scene.desc, scene.archived, scene.metaTs = meta.ti, meta.de, meta.ar, meta.mt
		scene.owner = meta.ow
		scene.extra = meta.z
		changed = true
	end
	for full, entry in pairs(meta.mb) do
		local mine = scene.members[full]
		if not mine or entry.t > mine.t then
			scene.members[full] = entry
			changed = true
		end
	end
	return changed
end

function Store.MetaHash(scene)
	local names = {}
	for full in pairs(scene.members) do
		names[#names + 1] = full
	end
	table.sort(names)
	local parts = { scene.title, scene.desc, scene.owner, string.format("%.0f", scene.metaTs), scene.archived and "1" or "0" }
	for _, full in ipairs(names) do
		local entry = scene.members[full]
		parts[#parts + 1] = full .. ":" .. entry.s .. ":" .. string.format("%.0f", entry.t)
	end
	return hash(table.concat(parts, "\1"))
end

-- ---------------------------------------------------------------------------
-- Messages
-- ---------------------------------------------------------------------------

-- The fields of a message that travel between clients. Delivery flags stay local.
function Store.Wire(msg)
	return {
		id = msg.id, m = msg.m, a = msg.a, t = msg.t, r = msg.r, e = msg.e,
		x = msg.x, d = msg.d, cn = msg.cn, cc = msg.cc, ci = msg.ci,
		cr = msg.cr, cs = msg.cs, cu = msg.cu, z = msg.z,
	}
end

local function cleanIcon(icon)
	if type(icon) == "number" then
		if icon > 0 and icon < 1e9 and icon == floor(icon) then
			return icon
		end
	elseif type(icon) == "string" then
		if #icon > 0 and #icon <= 160 and not icon:find("[|%c]") then
			return icon
		end
	end
	return nil
end
Store.CleanIcon = cleanIcon

local function cleanColor(color)
	if type(color) == "string" and color:match("^%x%x%x%x%x%x$") then
		return color:lower()
	end
	return nil
end
Store.CleanColor = cleanColor

-- Returns a sanitised copy of a received message, or nil if malformed.
function Store.CleanMessage(w)
	if type(w) ~= "table" then return nil end
	if type(w.id) ~= "string" or not w.id:match("^%w+$") or #w.id < 6 or #w.id > 24 then return nil end
	if w.m ~= "ic" and w.m ~= "ooc" then return nil end
	if not isName(w.a) or not isStamp(w.t) then return nil end
	local rev = w.r or 0
	if type(rev) ~= "number" or rev < 0 or rev > 1e6 or rev ~= floor(rev) then return nil end
	if w.e ~= nil and not isStamp(w.e) then return nil end
	local msg = { id = w.id, m = w.m, a = w.a, t = floor(w.t), r = rev, e = w.e }
	msg.z = Store.CleanExtras(w.z)
	ns.Witness(msg.t)
	ns.Witness(msg.e)
	if w.d then
		msg.d = true
		return msg
	end
	if type(w.x) ~= "string" or w.x == "" or #w.x > ns.LIMITS.text then return nil end
	msg.x = (w.x:gsub("%z", ""))
	local name = type(w.cn) == "string" and ns.Trim((w.cn:gsub("[|%c]", ""))) or ""
	if name ~= "" then
		msg.cn = ns.Clip(name, ns.LIMITS.name)
		msg.cc = cleanColor(w.cc)
		msg.ci = cleanIcon(w.ci)
		if type(w.cr) == "string" and #w.cr <= 24 and w.cr:match("^%a+$") then
			msg.cr = w.cr
		end
		if w.cs == 2 or w.cs == 3 then
			msg.cs = w.cs
		end
		msg.cu = w.cu and true or nil
	end
	return msg
end

-- Adds a message or applies a newer revision of one.
-- Returns "new" or "upd" plus the stored message, or nil if nothing changed.
function Store.Merge(scene, incoming)
	local c = getCache(scene)
	local current = scene.msgs[incoming.id]
	if not current then
		scene.msgs[incoming.id] = incoming
		c.count = c.count + 1
		local day = floor(incoming.t / DAY)
		local h = itemHash(incoming)
		c.buckets[day] = ((c.buckets[day] or 0) + h) % MOD
		c.total = (c.total + h) % MOD
		if not incoming.d then
			insertSorted(c[incoming.m], incoming)
		end
		c.stats = nil
		return "new", incoming
	end

	if (incoming.r or 0) <= (current.r or 0) then
		return nil, current
	end

	local day = floor(current.t / DAY)
	local oldHash = itemHash(current)
	local wasDeleted = current.d

	-- The id, author, mode and creation time never change: a message cannot
	-- move between the in-character and out-of-character streams.
	current.r = incoming.r
	current.e = incoming.e
	current.x = incoming.x
	current.d = incoming.d
	current.cn, current.cc, current.ci = incoming.cn, incoming.cc, incoming.ci
	current.cr, current.cs, current.cu = incoming.cr, incoming.cs, incoming.cu
	current.z = incoming.z
	current.ok, current.fail = nil, nil

	local newHash = itemHash(current)
	c.buckets[day] = ((c.buckets[day] or 0) - oldHash + newHash) % MOD
	c.total = (c.total - oldHash + newHash) % MOD
	if current.d and not wasDeleted then
		removeFrom(c[current.m], current)
	elseif wasDeleted and not current.d then
		insertSorted(c[current.m], current)
	end
	c.stats = nil
	return "upd", current
end

-- The visible messages of one stream, oldest first. Do not modify the result.
function Store.List(scene, mode)
	return getCache(scene)[mode]
end

function Store.Message(scene, id)
	return scene.msgs[id]
end

-- Per-day hashes and the whole-scene hash, used to find what a peer is missing.
function Store.Buckets(scene)
	local c = getCache(scene)
	return c.buckets, c.total
end

-- How many records the scene holds, deleted posts included.
function Store.Count(scene)
	return getCache(scene).count
end

function Store.TotalHash(scene)
	return getCache(scene).total
end

-- Every message id of one day, with its revision.
function Store.Inventory(scene, day)
	local out = {}
	for id, msg in pairs(scene.msgs) do
		if floor(msg.t / DAY) == day then
			out[id] = msg.r or 0
		end
	end
	return out
end

function Store.LastOwn(scene, mode)
	local list = Store.List(scene, mode)
	local me = Store.Me(scene)
	for i = #list, 1, -1 do
		if list[i].a == me then
			return list[i]
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Stats and unread tracking
-- ---------------------------------------------------------------------------

function Store.Stats(scene)
	local c = getCache(scene)
	if c.stats then
		return c.stats
	end
	local stats = { messages = 0, words = 0, chars = 0 }
	for _, msg in ipairs(c.ic) do
		local text = msg.x or ""
		if ns.Trim(text) ~= "***" then
			stats.messages = stats.messages + 1
			local _, words = text:gsub("%S+", "")
			stats.words = stats.words + words
			-- Count characters, not bytes: skip UTF-8 continuation bytes.
			local _, continuation = text:gsub("[\128-\191]", "")
			stats.chars = stats.chars + #text - continuation
		end
	end
	c.stats = stats
	return stats
end

function Store.Unread(scene, mode)
	if Store.Mine(scene) ~= "in" then
		return 0 -- another character's scene, or one this character left
	end
	local list = Store.List(scene, mode)
	local read = Store.Local(scene).read[mode] or 0
	local count = 0
	for i = #list, 1, -1 do
		local msg = list[i]
		if msg.t <= read then
			break
		end
		if not Store.IsOwn(msg.a) then
			count = count + 1
		end
	end
	return count
end

function Store.MarkRead(scene, mode, who)
	local list = Store.List(scene, mode)
	local last = list[#list]
	local read = Store.Local(scene, who).read
	if last and last.t > (read[mode] or 0) then
		read[mode] = last.t
		return true
	end
	return false
end
