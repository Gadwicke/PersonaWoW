-- UnitMenu: "Invite to scene" and "Invite to circle" in the game's
-- right-click player menus.

local _, ns = ...

local UI, Store, F = ns.UI, ns.Store, ns.Format

if not Menu or not Menu.ModifyMenu then
	return -- a client without the menu system: nothing to add to
end

-- Menus that describe a player: unit frames, group members, names in chat,
-- friends, Battle.net friends who are in the game, and guild members.
local TAGS = {
	"PLAYER", "PARTY", "RAID", "RAID_PLAYER", "FRIEND", "FRIEND_OFFLINE", "BN_FRIEND",
	"COMMUNITIES_GUILD_MEMBER", "COMMUNITIES_WOW_MEMBER",
}

local function onMenu(owner, root, context)
	if not ns.settings or not ns.settings.unitMenu or not ns.me then
		return
	end
	if owner and owner.IsForbidden and owner:IsForbidden() then
		return
	end
	if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then
		return -- additions to menus are blocked while the gamepad interface is on
	end
	local id = ns.ContextId(context)
	if not id or id == ns.me then
		return
	end

	root:CreateDivider()
	root:CreateTitle("Persona")
	local invite = root:CreateButton("Invite to scene")
	for _, scene in ipairs(ns.Proto.InviteTargets(id)) do
		local text = scene.title
		if Store.State(scene, id) == "inv" then
			text = text .. " (invite again)"
		end
		invite:CreateButton(F.Escape(text), function()
			UI.InviteTo(scene, id)
		end)
	end
	invite:CreateButton("A new scene...", function()
		UI.SceneDialog(nil, { invite = { id } })
	end)
	local circleMenu = root:CreateButton("Invite to circle")
	for _, circle in ipairs(ns.Circles.InviteTargets(id)) do
		local text = circle.name
		if ns.Circles.State(circle, id) == "inv" then
			text = text .. " (invite again)"
		end
		circleMenu:CreateButton(F.Escape(text), function()
			UI.CircleInvite(circle, id)
		end)
	end
	circleMenu:CreateButton("A new circle...", function()
		UI.CircleDialog(nil, nil, id)
	end)
end

ns:On("LOGIN", function()
	for _, tag in ipairs(TAGS) do
		-- Each registration needs its own function: the game keys them by it.
		Menu.ModifyMenu("MENU_UNIT_" .. tag, function(owner, root, context)
			-- A fault here must not break the game's own menu.
			xpcall(onMenu, geterrorhandler(), owner, root, context)
		end)
	end
end)
