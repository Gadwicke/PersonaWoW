-- Social: who the game already says you know, and who you have ignored.
-- Used to decide whose invitations are shown.

local _, ns = ...

local Social = {}
ns.Social = Social

local function key(name)
	return type(name) == "string" and name ~= "" and name:lower() or nil
end

-- True if the player is on the game's ignore list.
function Social.IsIgnored(id)
	local check = C_FriendList and C_FriendList.IsIgnored
	if not check or type(id) ~= "string" then
		return false
	end
	for _, name in ipairs({ id, ns.Short(id) }) do
		local ok, ignored = pcall(check, name)
		if ok and ignored then
			return true
		end
	end
	return false
end

local known, knownAt

local function add(set, name)
	local full = name and ns.Full(name)
	local k = key(full)
	if k then
		set[k] = true
	end
end

local function build()
	local set = {}

	-- Character friends.
	if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
		local ok, count = pcall(C_FriendList.GetNumFriends)
		for i = 1, ok and tonumber(count) or 0 do
			local okInfo, info = pcall(C_FriendList.GetFriendInfoByIndex, i)
			if okInfo and type(info) == "table" then
				add(set, info.name)
			end
		end
	end

	-- Battle.net friends who are in this game.
	if BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendGameAccountInfo then
		local ok, count = pcall(BNGetNumFriends)
		for i = 1, ok and tonumber(count) or 0 do
			local okAccounts, accounts = pcall(C_BattleNet.GetFriendNumGameAccounts, i)
			for j = 1, okAccounts and tonumber(accounts) or 0 do
				local okInfo, info = pcall(C_BattleNet.GetFriendGameAccountInfo, i, j)
				if okInfo and type(info) == "table" and type(info.characterName) == "string" and info.characterName ~= "" then
					if ns.regional or type(info.realmName) ~= "string" or info.realmName == "" then
						add(set, info.characterName)
					else
						add(set, info.characterName .. "-" .. (info.realmName:gsub("[%s%-]", "")))
					end
				end
			end
		end
	end

	-- Guild members.
	if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
		local ok, count = pcall(GetNumGuildMembers)
		for i = 1, ok and tonumber(count) or 0 do
			local okInfo, name = pcall(GetGuildRosterInfo, i)
			if okInfo then
				add(set, name)
			end
		end
	end

	-- People in your party or raid.
	if GetNumGroupMembers and IsInRaid then
		local raid = IsInRaid()
		for i = 1, GetNumGroupMembers() or 0 do
			local id = ns.UnitId((raid and "raid" or "party") .. i)
			local k = key(id)
			if k then
				set[k] = true
			end
		end
	end

	-- People you already share a scene with.
	for _, scene in pairs(ns.Store.Scenes()) do
		if ns.Store.Mine(scene) == "in" then
			for full, entry in pairs(scene.members) do
				if entry.s == "in" then
					set[full:lower()] = true
				end
			end
		end
	end

	-- People in the same circle.
	for _, circle in pairs(ns.db.circles or {}) do
		local mine = circle.members and circle.members[ns.me]
		if mine and mine.s == "in" then
			for full, entry in pairs(circle.members) do
				if entry.s == "in" then
					set[full:lower()] = true
				end
			end
		end
	end
	return set
end

-- True if the player is a friend, a Battle.net friend, a guild member, in your
-- group, in one of your circles, or already writes with you in some scene.
function Social.IsKnown(id)
	local now = GetTime()
	if not known or now - knownAt > 20 then
		known, knownAt = build(), now
	end
	local k = key(id)
	return k ~= nil and known[k] == true
end

function Social.Forget()
	known = nil
end

-- Whether an invitation from this player should be shown at all.
function Social.AllowsInvite(id)
	if Social.IsIgnored(id) then
		return false
	end
	if ns.settings.knownOnly and not Social.IsKnown(id) then
		return false
	end
	return true
end

-- The guild roster is only filled in after it has been asked for.
ns:On("LOGIN", function()
	if IsInGuild and IsInGuild() then
		if C_GuildInfo and C_GuildInfo.GuildRoster then
			pcall(C_GuildInfo.GuildRoster)
		elseif GuildRoster then
			pcall(GuildRoster)
		end
	end
end)
