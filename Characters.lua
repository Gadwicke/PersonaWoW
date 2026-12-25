-- Characters: who you post as.
-- The default identity is your current Total RP 3 profile (or your WoW
-- character when Total RP 3 is absent). You can also keep extra characters and
-- NPCs of your own; these are shared by every character on the account.

local _, ns = ...

local Chars = {}
ns.Chars = Chars

Chars.DEFAULT = "trp" -- follow the Total RP 3 profile / WoW character
Chars.NONE = "none" -- present out of character only

Chars.PALETTE = {
	"e06c75", "e5946b", "e5c07b", "b5cc6a", "7fc98f", "56b6c2",
	"61afef", "8f9bff", "c678dd", "e58fc4", "c9a86a", "b8b0a0",
}

local function classColor()
	local _, class = UnitClass("player")
	local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if color then
		return string.format("%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
	end
	return "c9a86a"
end

local function trpProfile()
	local api = TRP3_API
	if not api or not api.profile or not api.profile.getData then
		return nil
	end
	local ok, data = pcall(api.profile.getData, "player/characteristics")
	if ok and type(data) == "table" then
		return data
	end
	return nil
end

function Chars.HasTRP()
	return trpProfile() ~= nil
end

-- Name, colour and icon from a Total RP 3 "characteristics" table.
local function readCharacteristics(data)
	local name, color, icon
	local first = type(data.FN) == "string" and data.FN or ""
	local last = type(data.LN) == "string" and data.LN or ""
	local full = ns.Trim((first .. " " .. last):gsub("[|%c]", ""))
	if full ~= "" then
		name = full
	end
	color = ns.Store.CleanColor(data.CH)
	if type(data.IC) == "string" and data.IC ~= "" then
		icon = "Interface\\Icons\\" .. data.IC
	elseif type(data.IC) == "number" then
		icon = data.IC
	end
	return name, color, icon
end

local TRP_KEY = "^trp:(.+)$"

-- ---------------------------------------------------------------------------
-- Portraits chosen in Persona for identities that Total RP 3 owns
-- ---------------------------------------------------------------------------

local function currentProfileID()
	local api = TRP3_API
	if api and api.profile and api.profile.getPlayerCurrentProfileID then
		local ok, id = pcall(api.profile.getPlayerCurrentProfileID)
		if ok and type(id) == "string" then
			return id
		end
	end
	return nil
end

-- Where the portrait for a linked identity is kept: per Total RP 3 profile,
-- or per WoW character when Total RP 3 is absent.
function Chars.PortraitSlot(key)
	local profileID = type(key) == "string" and key:match(TRP_KEY)
	if profileID then
		return "trp:" .. profileID
	end
	local current = currentProfileID()
	if current then
		return "trp:" .. current
	end
	return "char:" .. tostring(ns.me)
end

function Chars.PortraitFor(key)
	local portraits = ns.account and ns.account.portraits
	return portraits and ns.Store.CleanIcon(portraits[Chars.PortraitSlot(key)]) or nil
end

function Chars.SetPortrait(key, icon)
	ns.account.portraits[Chars.PortraitSlot(key)] = ns.Store.CleanIcon(icon)
	ns:Fire("CHARACTERS")
end

local function trpProfiles()
	local api = TRP3_API
	if not api or not api.profile or not api.profile.getProfiles then
		return nil
	end
	local ok, profiles = pcall(api.profile.getProfiles)
	if ok and type(profiles) == "table" then
		return profiles
	end
	return nil
end

local function trpIdentity(profileID)
	local profiles = trpProfiles()
	local profile = profiles and profiles[profileID]
	if type(profile) ~= "table" then
		return nil
	end
	local data = type(profile.player) == "table" and profile.player.characteristics
	local name, color, icon
	if type(data) == "table" then
		name, color, icon = readCharacteristics(data)
	end
	if not name and type(profile.profileName) == "string" then
		name = ns.Trim((profile.profileName:gsub("[|%c]", "")))
	end
	if not name or name == "" then
		return nil
	end
	icon = Chars.PortraitFor("trp:" .. profileID) or icon
	return { name = ns.Clip(name, ns.LIMITS.name), color = color or "c9a86a", icon = icon }
end

-- Your other Total RP 3 profiles (every profile except the active one), as
-- { key, name, color, icon, profileName }. They stay linked: editing the
-- profile in Total RP 3 changes what future posts look like.
function Chars.TRPProfiles()
	local out = {}
	local profiles = trpProfiles()
	if not profiles then
		return out
	end
	local current
	if TRP3_API.profile.getPlayerCurrentProfileID then
		local ok, id = pcall(TRP3_API.profile.getPlayerCurrentProfileID)
		current = ok and id or nil
	end
	for id, profile in pairs(profiles) do
		if id ~= current and type(id) == "string" then
			local identity = trpIdentity(id)
			if identity then
				identity.key = "trp:" .. id
				identity.profileName = type(profile.profileName) == "string" and profile.profileName or identity.name
				out[#out + 1] = identity
			end
		end
	end
	table.sort(out, function(a, b)
		return a.name:lower() < b.name:lower()
	end)
	return out
end

-- The icon Total RP 3 itself gives a linked identity (ignoring Persona's own
-- portrait for it).
function Chars.BaseIcon(key)
	local profileID = type(key) == "string" and key:match(TRP_KEY)
	local data
	if profileID then
		local profiles = trpProfiles()
		local profile = profiles and profiles[profileID]
		data = type(profile) == "table" and type(profile.player) == "table" and profile.player.characteristics
	else
		data = trpProfile()
	end
	if type(data) == "table" then
		local _, _, icon = readCharacteristics(data)
		return icon
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Where your own details come from
-- ---------------------------------------------------------------------------
--
-- In order of preference:
--   1. Total RP 3, read through its own interface (it has the most detail);
--   2. any addon that publishes a profile in the shared roleplay-profile
--      format (MyRolePlay, XRP and others), read from the common `msp` table;
--   3. the simple profile kept by Persona itself.

local function mspFields()
	local shared = rawget(_G, "msp")
	local mine = type(shared) == "table" and shared.my
	if type(mine) ~= "table" or type(mine.NA) ~= "string" or ns.Trim(mine.NA) == "" then
		return nil
	end
	return mine
end

-- "trp", "msp" or nil when Persona's own profile is in use.
function Chars.Source()
	if trpProfile() then
		return "trp"
	elseif mspFields() then
		return "msp"
	end
	return nil
end

local MSP_ADDONS = { { "MyRolePlay", "MyRolePlay" }, { "XRP", "XRP" }, { "totalRP3", "Total RP 3" } }

-- A display name for the addon your profile comes from.
function Chars.SourceName()
	local source = Chars.Source()
	if source == "trp" then
		return "Total RP 3"
	elseif source == "msp" then
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		for _, entry in ipairs(MSP_ADDONS) do
			if loaded and loaded(entry[1]) then
				return entry[2]
			end
		end
		return "your profile addon"
	end
	return nil
end

-- A name in the shared format may be wrapped in a colour code.
local function mspName(field)
	local color = field:match("|c%x%x(%x%x%x%x%x%x)")
	local name = field:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[|%c]", "")
	name = ns.Trim(name)
	return name ~= "" and name or nil, color and color:lower() or nil
end

-- Persona's own details for this WoW character:
-- { name, color, bio, profile = { title, race, class, age, currently } }.
function Chars.Self()
	local selves = ns.account.selves
	return selves and selves["char:" .. tostring(ns.me)] or nil
end

local PROFILE_KEYS = { "title", "race", "class", "age", "currently" }
Chars.PROFILE_KEYS = PROFILE_KEYS

local function cleanOwnProfile(profile)
	local out
	if type(profile) == "table" then
		for _, key in ipairs(PROFILE_KEYS) do
			local value = profile[key]
			if type(value) == "string" then
				value = ns.Trim((value:gsub("[|%c]", " "):gsub("%s+", " ")))
				if value ~= "" then
					out = out or {}
					out[key] = ns.Clip(value, key == "currently" and 200 or ns.LIMITS.field)
				end
			end
		end
	end
	return out
end

-- Saves Persona's own details for this WoW character. An empty name or colour
-- goes back to the character's real name and class colour.
function Chars.SaveSelf(data)
	ns.account.selves = ns.account.selves or {}
	local name = ns.Clip(ns.Trim((data.name or ""):gsub("[|%c]", "")), ns.LIMITS.name)
	local entry = {
		name = name ~= "" and name ~= ns.Short(ns.me) and name or nil,
		color = ns.Store.CleanColor(data.color),
		bio = ns.Clip(ns.Trim(data.bio or ""), ns.LIMITS.bio),
		profile = cleanOwnProfile(data.profile),
	}
	if entry.bio == "" then
		entry.bio = nil
	end
	ns.account.selves["char:" .. tostring(ns.me)] = entry
	ns:Fire("CHARACTERS")
end

-- The identity that "trp" resolves to right now.
function Chars.DefaultIdentity()
	local name = ns.Short(ns.me)
	local color = classColor()
	local icon, bio
	local data = trpProfile()
	if data then
		local trpName, trpColor, trpIcon = readCharacteristics(data)
		name = trpName or name
		color = trpColor or color
		icon = trpIcon
	else
		local shared = mspFields()
		if shared then
			local sharedName, sharedColor = mspName(shared.NA)
			name = sharedName or name
			color = sharedColor or color
			if type(shared.IC) == "string" and shared.IC ~= "" and not shared.IC:find("[|%c]") then
				icon = shared.IC:find("[\\/]") and shared.IC or ("Interface\\Icons\\" .. shared.IC)
			end
		else
			local own = Chars.Self()
			if own then
				name = own.name or name
				color = own.color or color
				bio = own.bio
			end
		end
	end
	icon = Chars.PortraitFor(Chars.DEFAULT) or icon
	-- Race and sex let other members draw a portrait when no icon is chosen;
	-- `own` marks this as the player's actual character, whose face can be
	-- rendered live by anyone grouped with them.
	local _, race = UnitRace("player")
	local sex = UnitSex and UnitSex("player") or nil
	return { name = name, color = color, icon = icon, bio = bio, race = race, sex = sex, own = true }
end

function Chars.List()
	local out = {}
	for _, char in pairs(ns.account.chars) do
		out[#out + 1] = char
	end
	table.sort(out, function(a, b)
		return a.name:lower() < b.name:lower()
	end)
	return out
end

function Chars.Get(id)
	return ns.account.chars[id]
end

function Chars.Save(char)
	char.id = char.id or ns.NewId(8)
	char.name = ns.Clip(ns.Trim((char.name or ""):gsub("[|%c]", "")), ns.LIMITS.name)
	if char.name == "" then
		char.name = "Unnamed"
	end
	char.color = ns.Store.CleanColor(char.color) or "c9a86a"
	char.icon = ns.Store.CleanIcon(char.icon)
	char.bio = ns.Clip(char.bio or "", ns.LIMITS.bio)
	char.profile = cleanOwnProfile(char.profile)
	char.npc = char.npc and true or false
	ns.account.chars[char.id] = char
	ns:Fire("CHARACTERS")
	return char
end

function Chars.Delete(id)
	ns.account.chars[id] = nil
	ns:Fire("CHARACTERS")
end

-- Resolves a character key to { name, color, icon, bio }, or nil for "none".
function Chars.Resolve(key)
	if key == Chars.NONE then
		return nil
	end
	local own = key and ns.account.chars[key]
	if own then
		return { name = own.name, color = own.color, icon = own.icon, bio = own.bio }
	end
	local profileID = type(key) == "string" and key:match(TRP_KEY)
	if profileID then
		local identity = trpIdentity(profileID)
		if identity then
			return identity
		end
	end
	return Chars.DefaultIdentity()
end

-- The character key in use for a scene (falls back to the default identity if
-- the chosen character was deleted).
function Chars.KeyFor(scene)
	local key = ns.Store.Local(scene).myChar
	if key == Chars.NONE or (key and ns.account.chars[key]) then
		return key
	end
	local profileID = type(key) == "string" and key:match(TRP_KEY)
	if profileID and trpIdentity(profileID) then
		return key
	end
	return Chars.DEFAULT
end

-- Presence form sent to other members: { n, c, i, b } or false.
function Chars.Presence(scene)
	local identity = Chars.Resolve(Chars.KeyFor(scene))
	if not identity then
		return false
	end
	return { n = identity.name, c = identity.color, i = identity.icon, b = identity.bio }
end

-- Validates a presence entry received from another member.
function Chars.CleanPresence(w)
	if type(w) ~= "table" or type(w.n) ~= "string" then
		return nil
	end
	local name = ns.Trim((w.n:gsub("[|%c]", "")))
	if name == "" then
		return nil
	end
	return {
		name = ns.Clip(name, ns.LIMITS.name),
		color = ns.Store.CleanColor(w.c) or "c9a86a",
		icon = ns.Store.CleanIcon(w.i),
		bio = type(w.b) == "string" and ns.Clip(w.b, ns.LIMITS.bio) or nil,
	}
end

-- ---------------------------------------------------------------------------
-- Profiles: what the character card shows
-- ---------------------------------------------------------------------------

local function clean(text, limit)
	if type(text) == "number" then
		text = tostring(text)
	end
	if type(text) ~= "string" then
		return nil
	end
	text = ns.Trim((text:gsub("[|%c]", " "):gsub("%s+", " ")))
	if text == "" then
		return nil
	end
	return ns.Clip(text, limit)
end

-- Total RP 3 "about" text carries its own markup ({h1}, {img:...}, {link*..}).
-- The card shows plain text, so headings become lines and the rest is dropped.
local function plain(text, limit)
	if type(text) ~= "string" then
		return nil
	end
	text = text:gsub("\r", "")
	text = text:gsub("{link%*[^*}]*%*([^}]*)}", "%1")
	text = text:gsub("{/?h%d[^}]*}", "\n")
	text = text:gsub("{/?p[^}]*}", "\n")
	text = text:gsub("{[^}\n]*}", "")
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|[Tt][^|]*|[Tt]", ""):gsub("|[Hh][^|]*|[Hh]", ""):gsub("|[rRhHnN]", "")
	text = text:gsub("|", ""):gsub("[%z\1-\9\11-\31]", "")
	text = text:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
	text = ns.Trim(text)
	if text == "" then
		return nil
	end
	return ns.Clip(text, limit)
end

local FIELDS = {
	{ "RA", "Race" }, { "CL", "Class" }, { "AG", "Age" }, { "EC", "Eyes" },
	{ "HE", "Height" }, { "WE", "Build" }, { "RE", "Residence" }, { "BP", "Birthplace" },
}

-- A profile from the three Total RP 3 tables (any of which may be missing).
local function trpProfileSummary(characteristics, about, character)
	local out = { f = {} }
	if type(characteristics) == "table" then
		out.t = clean(characteristics.FT, ns.LIMITS.field)
		for _, spec in ipairs(FIELDS) do
			local value = clean(characteristics[spec[1]], ns.LIMITS.field)
			if value then
				out.f[#out.f + 1] = { spec[2], value }
			end
		end
		if type(characteristics.MI) == "table" then
			for _, entry in ipairs(characteristics.MI) do
				if #out.f >= 14 then
					break
				end
				local label = type(entry) == "table" and clean(entry.NA, 30)
				local value = type(entry) == "table" and clean(entry.VA, ns.LIMITS.field)
				if label and value then
					out.f[#out.f + 1] = { label, value }
				end
			end
		end
	end
	if type(character) == "table" then
		out.cu = clean(character.CU, 200)
		out.co = clean(character.CO, 200)
	end
	if type(about) == "table" then
		local template = about.TE or 1
		local parts = {}
		if template == 1 and type(about.T1) == "table" then
			parts[1] = plain(about.T1.TX, ns.LIMITS.about)
		elseif template == 2 and type(about.T2) == "table" then
			for _, frame in ipairs(about.T2) do
				parts[#parts + 1] = type(frame) == "table" and plain(frame.TX, ns.LIMITS.about) or nil
			end
		elseif template == 3 and type(about.T3) == "table" then
			for _, spec in ipairs({ { "PH", "Appearance" }, { "PS", "Personality" }, { "HI", "History" } }) do
				local section = about.T3[spec[1]]
				local text = type(section) == "table" and plain(section.TX, ns.LIMITS.about)
				if text then
					parts[#parts + 1] = spec[2] .. "\n" .. text
				end
			end
		end
		if #parts > 0 then
			out.a = ns.Clip(table.concat(parts, "\n\n"), ns.LIMITS.about)
		end
	end
	if not out.t and not out.a and not out.cu and not out.co and #out.f == 0 then
		return nil
	end
	return out
end

-- A profile from the shared roleplay-profile format.
local MSP_FIELDS = {
	{ "RA", "Race" }, { "RC", "Class" }, { "AG", "Age" }, { "PN", "Pronouns" }, { "AE", "Eyes" },
	{ "AH", "Height" }, { "AW", "Build" }, { "HH", "Residence" }, { "HB", "Birthplace" },
	{ "NI", "Nickname" }, { "NH", "House" }, { "MO", "Motto" },
}

local function mspProfileSummary(fields)
	local out = { f = {} }
	out.t = clean(plain(fields.NT, ns.LIMITS.field), ns.LIMITS.field)
	for _, spec in ipairs(MSP_FIELDS) do
		local value = clean(plain(fields[spec[1]], ns.LIMITS.field), ns.LIMITS.field)
		if value then
			out.f[#out.f + 1] = { spec[2], value }
		end
	end
	out.cu = clean(plain(fields.CU, 200), 200)
	out.co = clean(plain(fields.CO, 200), 200)
	local parts = {}
	local description = plain(fields.DE, ns.LIMITS.about)
	if description then
		parts[#parts + 1] = description
	end
	local history = plain(fields.HI, ns.LIMITS.about)
	if history then
		parts[#parts + 1] = "History\n" .. history
	end
	if #parts > 0 then
		out.a = ns.Clip(table.concat(parts, "\n\n"), ns.LIMITS.about)
	end
	if not out.t and not out.a and not out.cu and not out.co and #out.f == 0 then
		return nil
	end
	return out
end

-- A profile from Persona's own fields.
local OWN_FIELDS = { { "race", "Race" }, { "class", "Class" }, { "age", "Age" } }

local function ownProfileSummary(profile, bio)
	local out = { f = {} }
	if type(profile) == "table" then
		out.t = clean(profile.title, ns.LIMITS.field)
		out.cu = clean(profile.currently, 200)
		for _, spec in ipairs(OWN_FIELDS) do
			local value = clean(profile[spec[1]], ns.LIMITS.field)
			if value then
				out.f[#out.f + 1] = { spec[2], value }
			end
		end
	end
	out.a = plain(bio, ns.LIMITS.about)
	if not out.t and not out.a and not out.cu and #out.f == 0 then
		return nil
	end
	return out
end

local function trpData(path)
	local api = TRP3_API
	if not api or not api.profile or not api.profile.getData then
		return nil
	end
	local ok, data = pcall(api.profile.getData, path)
	return ok and type(data) == "table" and data or nil
end

-- The profile for one of your own identities, found by the name it posts
-- under: { t = title, f = { {label, value}, ... }, cu, co, a = about }, or nil.
function Chars.ProfileByName(name)
	if type(name) ~= "string" then
		return nil
	end
	for _, char in pairs(ns.account.chars) do
		if char.name == name then
			return ownProfileSummary(char.profile, char.bio)
		end
	end
	local default = Chars.DefaultIdentity()
	if default.name == name then
		local source = Chars.Source()
		if source == "trp" then
			return trpProfileSummary(trpProfile(), trpData("player/about"), trpData("player/character"))
		elseif source == "msp" then
			return mspProfileSummary(mspFields())
		end
		local own = Chars.Self()
		return own and ownProfileSummary(own.profile, own.bio) or nil
	end
	local profiles = trpProfiles()
	if profiles then
		for id, profile in pairs(profiles) do
			local identity = type(id) == "string" and trpIdentity(id)
			if identity and identity.name == name and type(profile.player) == "table" then
				return trpProfileSummary(profile.player.characteristics, profile.player.about, nil)
			end
		end
	end
	return nil
end

-- Validates a profile received from another member.
function Chars.CleanProfile(w)
	if type(w) ~= "table" then
		return nil
	end
	local out = { f = {} }
	out.t = clean(w.t, ns.LIMITS.field)
	out.cu = clean(w.cu, 200)
	out.co = clean(w.co, 200)
	out.a = plain(w.a, ns.LIMITS.about)
	if type(w.f) == "table" then
		for i = 1, math.min(#w.f, 14) do
			local entry = w.f[i]
			local label = type(entry) == "table" and clean(entry[1], 30)
			local value = type(entry) == "table" and clean(entry[2], ns.LIMITS.field)
			if label and value then
				out.f[#out.f + 1] = { label, value }
			end
		end
	end
	return out
end

-- A stable pastel colour for a player name, used in the OOC stream.
function Chars.PlayerColor(full)
	local index = ns.Store.Hash(full) % #Chars.PALETTE + 1
	return Chars.PALETTE[index]
end
