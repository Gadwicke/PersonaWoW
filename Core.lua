-- Persona: collaborative prose roleplay scenes.
-- Core: namespace, identity, ids and timestamps, internal events, saved variables.

local ADDON, ns = ...
_G.Persona = ns

-- The addon's version comes from the TOC; a copy that was not packaged for
-- release still carries the packager's placeholder and counts as "dev".
do
	local read = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	local version = read and read(ADDON, "Version")
	if type(version) ~= "string" or version == "" or version:find("@", 1, true) then
		version = "dev"
	end
	ns.VERSION = version
end

-- Protocol versions (see PROTOCOL.md).
--   PROTO:     what this copy speaks.
--   PROTO_MIN: the oldest version it can still share scenes with.
-- Version 2 added the rule that unknown extra fields on messages and scene
-- details are kept and passed on, so later versions can add to them.
-- Version 3 added circles; older copies ignore everything about them.
-- Version 4 added sitting in for one of your own characters.
-- Version 5 added events.
ns.PROTO = 5
ns.PROTO_CIRCLES = 3
ns.PROTO_EVENTS = 5
ns.PROTO_MIN = 1
ns.PREFIX = "PersonaRP"

-- Where to get the addon; whispered to people invited without it.
ns.LINK = "https://www.curseforge.com/wow/addons/personarp"

ns.LIMITS = {
	title = 80,
	desc = 500,
	text = 24000, -- bytes; the composer caps at 6000 characters
	chars = 6000,
	name = 60,
	bio = 400,
	about = 1600, -- profile text pulled from Total RP 3
	field = 90,
	circle = 60,
}

-- ---------------------------------------------------------------------------
-- Internal events
-- ---------------------------------------------------------------------------

local handlers = {}

function ns:On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
	end
	list[#list + 1] = fn
end

local function onError(err)
	local handler = geterrorhandler and geterrorhandler()
	if handler then
		handler(err)
	end
end

function ns:Fire(event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	for i = 1, #list do
		xpcall(list[i], onError, ...)
	end
end

function ns.Print(msg)
	local frame = DEFAULT_CHAT_FRAME
	if frame then
		frame:AddMessage("|cffc9a86aPersona|r: " .. tostring(msg))
	end
end

-- ---------------------------------------------------------------------------
-- Identity
-- ---------------------------------------------------------------------------

-- Two naming schemes exist. Most clients identify a character as "Name-Realm".
-- Clients with regional unique names (this one) have no realm in the name:
-- a character is "Given Family", with a space, and that is the whole identity.

local function legacyIdentity()
	local name, realm = UnitFullName("player")
	if not realm or realm == "" then
		realm = GetNormalizedRealmName and GetNormalizedRealmName()
	end
	if not realm or realm == "" then
		realm = (GetRealmName() or ""):gsub("[%s%-]", "")
	end
	return name, realm
end

-- Joins the two values a unit-name function returns into one identity.
local function compose(first, second)
	-- Some clients hide unit names from addons in certain situations.
	if issecretvalue and (issecretvalue(first) or issecretvalue(second)) then
		return nil
	end
	if type(first) ~= "string" or first == "" then
		return nil
	end
	if ns.regional then
		if first:find(ns.SEP, 1, true) then
			return first
		end
		if type(second) == "string" and second ~= "" then
			return first .. ns.SEP .. second
		end
		return nil
	end
	if type(second) == "string" and second ~= "" then
		return first .. "-" .. (second:gsub("[%s%-]", ""))
	end
	return first .. "-" .. ns.realm
end

-- The identity of a unit such as "player" or "target", or nil.
function ns.UnitId(unit)
	local getName = UnitNameUnmodified or UnitName
	return compose(getName(unit))
end

-- The identity of the player a right-click menu was opened on, or nil. The
-- game describes them by unit, or by name with a realm or a family name.
function ns.ContextId(context)
	if type(context) ~= "table" then
		return nil
	end
	local unit = context.unit
	if type(unit) == "string" and UnitExists and UnitExists(unit) then
		if UnitIsPlayer and not UnitIsPlayer(unit) then
			return nil
		end
		local id = ns.UnitId(unit)
		if id then
			return id
		end
	end
	local id
	if context.bnetIDAccount or context.accountInfo then
		-- A Battle.net friend: `name` is the account, so only the character
		-- they are playing right now will do.
		local game = type(context.accountInfo) == "table" and context.accountInfo.gameAccountInfo
		if type(game) ~= "table" or (BNET_CLIENT_WOW and game.clientProgram ~= BNET_CLIENT_WOW)
			or (game.wowProjectID and WOW_PROJECT_ID and game.wowProjectID ~= WOW_PROJECT_ID)
			or game.isInCurrentRegion == false then
			return nil
		end
		if ns.regional then
			id = compose(game.characterName)
			if not id and game.playerGuid and GetPlayerInfoByGUID then
				local ok, _, _, _, _, _, name = pcall(GetPlayerInfoByGUID, game.playerGuid)
				id = ok and compose(name) or nil
			end
		elseif type(game.realmName) == "string" and game.realmName ~= "" then
			id = compose(game.characterName, game.realmName)
		end
	else
		id = compose(context.name, context.server or context.surname)
	end
	return id and ns.IsId(id) and id or nil
end

function ns.InitIdentity()
	local separators = Constants and Constants.CharacterNameSeparatorConsts
	ns.SEP = separators and separators.CHARACTERNAME_SURNAME_SEPARATOR or " "
	ns.regional = (RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()) and true or false

	local name, realm = legacyIdentity()
	ns.realm = realm
	ns.legacyId = name .. "-" .. realm
	if ns.regional then
		ns.me = ns.UnitId("player") or compose(name) or name
	else
		ns.me = ns.legacyId
	end
end

-- A name as the game reports it (for example a message sender) to an identity.
function ns.Full(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	if ns.regional then
		return name
	end
	if not name:find("-", 1, true) then
		name = name .. "-" .. ns.realm
	end
	return name
end

-- Display form: the realm is dropped when it is our own.
function ns.Short(full)
	if not full then
		return "?"
	end
	if ns.regional then
		return full
	end
	local name, realm = full:match("^([^%-]+)%-(.+)$")
	if name and realm == ns.realm then
		return name
	end
	return full
end

-- The form the chat system wants as a whisper target.
function ns.WhisperTarget(full)
	return ns.Short(full)
end

-- True if the value has the shape of a character identity.
function ns.IsId(value)
	if type(value) ~= "string" or #value < 3 or #value > 80 or value:find("[|%c]") then
		return false
	end
	return value:find(ns.regional and ns.SEP or "-", 1, true) ~= nil
end

local function capitalise(word)
	local first = word:sub(1, 1)
	if first:byte() < 128 then
		return first:upper() .. word:sub(2)
	end
	return word
end

-- Normalises a name the user typed. Returns nil if it cannot be an identity.
function ns.CleanName(input)
	if type(input) ~= "string" then
		return nil
	end
	input = ns.Trim(input)
	if input == "" then
		return nil
	end
	if ns.regional then
		local words = {}
		for word in input:gmatch("%S+") do
			words[#words + 1] = capitalise(word)
		end
		if #words < 2 then
			return nil -- a given name and a family name are both needed
		end
		return table.concat(words, ns.SEP)
	end
	input = input:gsub("%s+", "")
	local name, realm = input:match("^([^%-]+)%-(.+)$")
	name = name or input
	name = capitalise(name:sub(1, 1) .. name:sub(2):lower())
	if realm and realm ~= "" then
		return name .. "-" .. realm
	end
	return name .. "-" .. ns.realm
end

-- ---------------------------------------------------------------------------
-- Ids and timestamps
-- ---------------------------------------------------------------------------

-- Splits "v1.2.3-beta1" into its numbers. Returns nil for anything else.
local function versionParts(version)
	if type(version) ~= "string" or #version > 24 then
		return nil
	end
	local major, minor, patch = version:match("^v?(%d+)%.(%d+)%.?(%d*)")
	if not major then
		return nil
	end
	return tonumber(major), tonumber(minor), tonumber(patch) or 0
end

-- True if version `a` is newer than version `b`. Pre-release suffixes are
-- ignored; unreadable versions are never newer.
function ns.IsNewer(a, b)
	local a1, a2, a3 = versionParts(a)
	local b1, b2, b3 = versionParts(b)
	if not a1 or not b1 then
		return false
	end
	if a1 ~= b1 then return a1 > b1 end
	if a2 ~= b2 then return a2 > b2 end
	return a3 > b3
end

local ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"

function ns.NewId(length)
	length = length or 10
	local out = {}
	for i = 1, length do
		local n = math.random(1, #ALPHABET)
		out[i] = ALPHABET:sub(n, n)
	end
	return table.concat(out)
end

local lastStamp = 0

-- Milliseconds on the server clock, strictly increasing on this client.
-- Clients agree on the clock only to within a few seconds, so a stamp is
-- also always later than any stamp this client has seen from someone else
-- (ns.Witness): something done in answer to a change never sorts before it.
local function clock()
	return GetServerTime() * 1000 + math.floor((GetTime() % 1) * 1000)
end

function ns.Stamp()
	local stamp = clock()
	if stamp <= lastStamp then
		stamp = lastStamp + 1
	end
	lastStamp = stamp
	return stamp
end

-- Notes a stamp received from another player. Stamps far in the future are
-- not followed, so one badly wrong clock cannot drag everyone along.
function ns.Witness(stamp)
	if type(stamp) == "number" and stamp > lastStamp and stamp < clock() + 600000 then
		lastStamp = stamp
	end
end

function ns.Trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Truncates on a UTF-8 character boundary.
function ns.Clip(text, maxBytes)
	if #text <= maxBytes then
		return text
	end
	local cut = maxBytes
	while cut > 0 do
		local byte = text:byte(cut + 1)
		if not byte or byte < 128 or byte >= 192 then
			break
		end
		cut = cut - 1
	end
	return text:sub(1, cut)
end

-- ---------------------------------------------------------------------------
-- Saved variables and startup
-- ---------------------------------------------------------------------------

local function initDB()
	PersonaDB = PersonaDB or {}
	PersonaCharDB = PersonaCharDB or {}

	local account = PersonaDB
	account.chars = account.chars or {}
	account.portraits = account.portraits or {}
	account.selves = account.selves or {}
	account.settings = account.settings or {}
	-- Scenes are kept once for the whole account, so every character of
	-- yours sees them. `mine` lists your characters; `sceneState` holds what
	-- differs per character (what has been read, who they write as).
	account.scenes = account.scenes or {}
	account.mine = account.mine or {}
	account.sceneState = account.sceneState or {}
	account.events = account.events or {}
	local settings = account.settings
	if settings.sound == nil then settings.sound = true end
	if settings.toast == nil then settings.toast = true end
	settings.fontSize = settings.fontSize or 13
	settings.theme = settings.theme or "persona"
	settings.opacity = settings.opacity or 100
	if settings.badge == nil then settings.badge = true end
	if settings.unitMenu == nil then settings.unitMenu = true end
	if settings.shareScenes == nil then settings.shareScenes = true end

	local char = PersonaCharDB
	char.invites = char.invites or {}
	char.drafts = char.drafts or {}
	char.linked = char.linked or {}
	char.circles = char.circles or {}
	char.circleInvites = char.circleInvites or {}
	char.circleDeclined = char.circleDeclined or {}
	char.ui = char.ui or {}

	ns.account = account
	ns.db = char
	ns.settings = settings
end

-- Scenes saved before this character's identity was worked out correctly (or
-- before a rename) are re-keyed to the current identity.
local function migrateIdentity()
	local db = ns.db
	local old = db.identity or ns.legacyId
	db.identity = ns.me
	if old == ns.me then
		return
	end
	local account = ns.account
	if account.mine[old] and not account.mine[ns.me] then
		account.mine[ns.me], account.mine[old] = account.mine[old], nil
	end
	if account.sceneState[old] and not account.sceneState[ns.me] then
		account.sceneState[ns.me], account.sceneState[old] = account.sceneState[old], nil
	end
	local scenes = {}
	for _, scene in pairs(db.scenes or {}) do
		scenes[#scenes + 1] = scene
	end
	for _, scene in pairs(account.scenes) do
		scenes[#scenes + 1] = scene
	end
	for _, scene in ipairs(scenes) do
		if scene.members[old] and not scene.members[ns.me] then
			scene.members[ns.me] = scene.members[old]
			scene.members[old] = nil
		end
		if scene.owner == old then
			scene.owner = ns.me
		end
		for _, msg in pairs(scene.msgs) do
			if msg.a == old then
				msg.a = ns.me
			end
		end
	end
	for _, circle in pairs(db.circles) do
		local members = circle.members
		if members and members[old] and not members[ns.me] then
			members[ns.me] = members[old]
			members[old] = nil
		end
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			initDB()
		end
	elseif event == "PLAYER_LOGIN" then
		ns.InitIdentity()
		migrateIdentity()
		local _, class = UnitClass("player")
		ns.account.mine[ns.me] = { class = class, at = GetServerTime() }
		-- Scenes this character saved before they were shared by the account.
		-- Each is merged with whatever copy another character already
		-- brought. One that cannot be moved stays where it was.
		if ns.db.scenes then
			for id, scene in pairs(ns.db.scenes) do
				local ok, moved = pcall(ns.Store.Adopt, scene)
				if ok and moved then
					ns.db.scenes[id] = nil
				end
			end
			if next(ns.db.scenes) == nil then
				ns.db.scenes = nil
			end
		end
		ns:Fire("LOGIN")
	elseif event == "PLAYER_LOGOUT" then
		ns:Fire("LOGOUT")
	end
end)
