-- Main: the scene window.
--
--   +-----------+-------------------------------+-----------+ +-----------+
--   | Scenes    | Scene title        [buttons]  | Members   | | Out of    |
--   |  ...      |-------------------------------|  ...      | | character |
--   |           | In-character story            |           | | chat      |
--   |           |                               |           | | (slides   |
--   |           |-------------------------------|           | |  out)     |
--   | [New]     | Composer                      |           | |           |
--   +-----------+-------------------------------+-----------+ +-----------+

local _, ns = ...

local UI, Store, Chars, F = ns.UI, ns.Store, ns.Chars, ns.Format
local K = UI.COLOR

local SIDEBAR, PRESENCE, OOC_WIDTH = 196, 176, 340
local HEADER = 48

UI.mode = "ic"
UI.scene = nil

local frame, sidebar, center, header, stats, icList, composer, presence, oocPanel, oocList, oocToast, emptyState
local refreshPending = false

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function lastActivity(scene)
	local stamp = scene.created or 0
	local ic, ooc = Store.List(scene, "ic"), Store.List(scene, "ooc")
	if ic[#ic] and ic[#ic].t > stamp then stamp = ic[#ic].t end
	if ooc[#ooc] and ooc[#ooc].t > stamp then stamp = ooc[#ooc].t end
	return stamp
end

local function isVisible()
	return frame ~= nil and frame:IsShown()
end

local function markRead()
	local scene = UI.scene
	if not scene or not isVisible() then
		return
	end
	Store.MarkRead(scene, "ic")
	if UI.mode == "ooc" then
		Store.MarkRead(scene, "ooc")
	end
end

-- ---------------------------------------------------------------------------
-- Menus
-- ---------------------------------------------------------------------------

local refreshAll, toggleScenes

local function sceneMenu(scene)
	local items = { { text = F.Escape(scene.title), title = true } }
	-- Always offered here, because a narrow window hides the header buttons.
	items[#items + 1] = {
		text = ns.db.ui.hideMembers and "Show members" or "Hide members",
		func = function()
			ns.db.ui.hideMembers = not ns.db.ui.hideMembers
			refreshAll()
		end,
	}
	items[#items + 1] = {
		text = ns.db.ui.showStats and "Hide scene info" or "Show scene info",
		func = function()
			ns.db.ui.showStats = not ns.db.ui.showStats
			refreshAll()
		end,
	}
	items[#items + 1] = { separator = true }
	local mine = Store.Mine(scene)
	local owner = scene.owner == Store.Me(scene) and mine == "in"
	if owner then
		items[#items + 1] = { text = "Scene details...", func = function() UI.SceneDialog(scene) end }
		items[#items + 1] = {
			text = scene.archived and "Unarchive scene" or "Archive scene (read-only)",
			func = function() ns.Proto.SetDetails(scene, nil, nil, not scene.archived) end,
		}
	end
	if mine == "in" and not scene.archived then
		items[#items + 1] = { text = "Invite someone...", func = function() UI.InviteDialog(scene) end }
		local added = false
		for _, full in ipairs(Store.OwnCharacters()) do
			if Store.State(scene, full) ~= "in" then
				if not added then
					items[#items + 1] = { text = "Add one of my characters", title = true }
					added = true
				end
				items[#items + 1] = { text = F.Escape(ns.Short(full)), func = function() UI.InviteTo(scene, full) end }
			end
		end
		if added then
			items[#items + 1] = { separator = true }
		end
	end
	if mine == "in" and Store.Me(scene) ~= ns.me then
		local seats = Store.OwnMembers(scene)
		if #seats > 1 then
			items[#items + 1] = { text = "Write here as", title = true }
			for _, full in ipairs(seats) do
				items[#items + 1] = {
					text = F.Escape(ns.Short(full)),
					checked = full == Store.Me(scene),
					func = function() ns.Proto.SetSeat(scene, full) end,
				}
			end
			items[#items + 1] = { separator = true }
		end
	end
	if ns.Proto.CanJoinOwn(scene) then
		-- This character is here in place of another of the player's.
		items[#items + 1] = {
			text = "Join as " .. F.Escape(ns.Short(ns.me)) .. " too",
			func = function()
				UI.Confirm("Join " .. F.Escape(scene.title) .. " as " .. F.Escape(ns.Short(ns.me))
					.. "?\n\nThe other members will see this character's name. Without joining, you write here as "
					.. F.Escape(ns.Short(Store.OwnIn(scene))) .. " and this character stays unnamed.",
					"Join", function() ns.Proto.JoinOwn(scene) end)
			end,
		}
	end
	if ns.Events.CanCreate("s", scene) then
		items[#items + 1] = { text = "Set a date...", func = function() UI.EventDialog(nil, "s", scene) end }
	end
	for _, event in ipairs(ns.Events.List("s", scene.id)) do
		items[#items + 1] = {
			text = "Event: " .. F.Escape(event.title) .. ", " .. UI.EventWhen(event.at, true),
			color = "c9a86a",
			func = function() UI.Events(event.id) end,
		}
	end
	items[#items + 1] = { text = "Spin off a new scene...", func = function() UI.SpinoffDialog(scene) end }
	items[#items + 1] = { text = "Export...", func = function() UI.ExportDialog(scene) end }
	local parent, parentTitle, children = ns.Proto.Lineage(scene)
	if parent or parentTitle or #children > 0 then
		items[#items + 1] = { separator = true }
		if parent then
			items[#items + 1] = { text = "Continues: " .. F.Escape(parent.title), func = function() UI.Select(parent.id) end }
		elseif parentTitle then
			items[#items + 1] = { text = "Continues: " .. F.Escape(parentTitle), disabled = true }
		end
		for _, child in ipairs(children) do
			items[#items + 1] = { text = "Continued in: " .. F.Escape(child.title), func = function() UI.Select(child.id) end }
		end
	end
	items[#items + 1] = { separator = true }
	if mine ~= "in" and Store.OwnIn(scene) then
		-- The copy is shared with a character who is still in the scene.
	elseif mine == "in" then
		items[#items + 1] = {
			text = "Leave scene",
			color = "e66666",
			func = function()
				UI.Confirm("Leave " .. F.Escape(scene.title) .. "?\n\nYou keep your copy of the story but stop receiving new posts.",
					"Leave", function() ns.Proto.Leave(scene) end)
			end,
		}
	else
		items[#items + 1] = {
			text = "Delete my copy",
			color = "e66666",
			func = function()
				UI.Confirm("Delete your copy of " .. F.Escape(scene.title) .. "?\n\nThis cannot be undone. Export it first if you want to keep the story.",
					"Delete", function()
						if UI.scene == scene then
							UI.Select(nil)
						end
						ns.Proto.DeleteLocal(scene.id)
					end)
			end,
		}
	end
	UI.ShowMenu(items)
end

-- Every scene and invitation in a menu: how you change scene while the
-- scenes panel is collapsed.
local function sceneSwitcher()
	local items = { { text = "Scenes", title = true } }
	for id, invite in pairs(ns.db.invites) do
		items[#items + 1] = {
			text = "Accept invitation: " .. F.Escape(invite.meta.ti),
			color = "c9a86a",
			func = function()
				local scene = ns.Proto.Accept(id)
				if scene then
					UI.Select(scene.id)
				end
			end,
		}
	end
	local scenes = {}
	for _, scene in pairs(Store.Scenes()) do
		scenes[#scenes + 1] = scene
	end
	table.sort(scenes, function(a, b)
		local ia, ib = Store.Mine(a) == "in", Store.Mine(b) == "in"
		if ia ~= ib then
			return ia
		end
		return lastActivity(a) > lastActivity(b)
	end)
	for _, scene in ipairs(scenes) do
		local unread = Store.Unread(scene, "ic") + Store.Unread(scene, "ooc")
		local label = F.Escape(scene.title)
		if unread > 0 and scene ~= UI.scene then
			label = label .. "  |cff" .. F.C.gold .. "(" .. unread .. " new)|r"
		end
		items[#items + 1] = {
			text = label,
			checked = scene == UI.scene,
			disabled = false,
			color = (Store.Mine(scene) ~= "in" or scene.archived) and "857d70" or nil,
			func = function() UI.Select(scene.id) end,
		}
	end
	items[#items + 1] = { separator = true }
	items[#items + 1] = { text = "New scene...", func = function() UI.SceneDialog(nil) end }
	items[#items + 1] = { text = "Characters...", func = UI.CharacterManager }
	items[#items + 1] = { text = "Options...", func = function() UI.Options() end }
	items[#items + 1] = {
		text = ns.db.ui.hideScenes and "Show scenes panel" or "Hide scenes panel",
		func = function() toggleScenes() end,
	}
	UI.ShowMenu(items)
end

local function messageMenu(msg)
	local scene = UI.scene
	if not scene or msg.a ~= Store.Me(scene) or msg.d then
		return -- only your own posts have a menu
	end
	if Store.Mine(scene) ~= "in" or scene.archived then
		return
	end
	local items = {
		{ text = "Edit", func = function() composer:BeginEdit(msg) end },
	}
	if msg.m == "ic" then
		items[#items + 1] = { text = "Reattribute to", title = true }
		local currentKey
		for _, item in ipairs(UI.CharItems(currentKey, function(key)
			ns.Proto.Reattribute(scene, msg.id, key)
		end, "No character")) do
			items[#items + 1] = item
		end
	else
		items[#items + 1] = { separator = true }
	end
	items[#items + 1] = {
		text = "Delete",
		color = "e66666",
		func = function()
			UI.Confirm("Delete this post for everyone in the scene?", "Delete", function()
				ns.Proto.Delete(scene, msg.id)
			end)
		end,
	}
	UI.ShowMenu(items)
end

-- ---------------------------------------------------------------------------
-- Sidebar
-- ---------------------------------------------------------------------------

local function sidebarRow(index)
	local row = sidebar.rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, sidebar.list.content)
	row:SetHeight(38)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.selected = UI.Fill(row, K.raised)
	row.hover = UI.Fill(row, K.hover, 0.5, "BORDER")
	row.hover:Hide()
	row.bar = row:CreateTexture(nil, "ARTWORK")
	UI.Tint(row.bar, K.gold, 1)
	row.bar:SetWidth(2)
	row.bar:SetPoint("TOPLEFT")
	row.bar:SetPoint("BOTTOMLEFT")
	row.title = UI.Text(row, "GameFontHighlight")
	row.title:SetPoint("TOPLEFT", 10, -6)
	row.title:SetPoint("RIGHT", -26, 0)
	row.title:SetWordWrap(false)
	row.sub = UI.Text(row, "GameFontDisableSmall")
	row.sub:SetPoint("BOTTOMLEFT", 10, 6)
	row.sub:SetPoint("RIGHT", -8, 0)
	row.sub:SetWordWrap(false)
	row.icPip = row:CreateTexture(nil, "OVERLAY")
	row.icPip:SetSize(7, 7)
	row.icPip:SetPoint("TOPRIGHT", -8, -9)
	UI.Tint(row.icPip, K.gold, 1)
	row.oocPip = row:CreateTexture(nil, "OVERLAY")
	row.oocPip:SetSize(7, 7)
	row.oocPip:SetPoint("TOPRIGHT", -18, -9)
	UI.Tint(row.oocPip, K.blue, 1)
	row:SetScript("OnEnter", function(self) self.hover:Show() end)
	row:SetScript("OnLeave", function(self) self.hover:Hide() end)
	row:SetScript("OnClick", function(self, button)
		if self.invite then
			local id = self.invite
			UI.ShowMenu({
				{ text = "Invitation", title = true },
				{ text = "Accept", func = function()
					local scene = ns.Proto.Accept(id)
					if scene then
						UI.Select(scene.id)
					end
				end },
				{ text = "Decline", color = "e66666", func = function() ns.Proto.Decline(id) end },
			})
		elseif self.scene then
			if button == "RightButton" then
				sceneMenu(self.scene)
			else
				UI.Select(self.scene.id)
			end
		end
	end)
	sidebar.rows[index] = row
	return row
end

local function refreshSidebar()
	if not frame then
		return
	end
	local entries = {}
	for id, invite in pairs(ns.db.invites) do
		entries[#entries + 1] = { invite = id, meta = invite.meta, from = invite.from, rank = 0, at = invite.at or 0 }
	end
	for _, scene in pairs(Store.Scenes()) do
		local mine = Store.Mine(scene)
		local rank = 1
		local other = mine ~= "in" and Store.OwnIn(scene) or nil
		if other then
			rank = 2.5 -- another of your characters is in it
		elseif mine ~= "in" then
			rank = 3
		elseif scene.archived then
			rank = 2
		end
		entries[#entries + 1] = { scene = scene, rank = rank, at = lastActivity(scene), other = other }
	end
	table.sort(entries, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.at > b.at
	end)

	for i, entry in ipairs(entries) do
		local row = sidebarRow(i)
		row.scene, row.invite = entry.scene, entry.invite
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 39)
		row:SetPoint("RIGHT", sidebar.list.content, "RIGHT", 0, 0)
		if entry.invite then
			row.title:SetText("|cff" .. F.C.gold .. F.Escape(entry.meta.ti) .. "|r")
			row.sub:SetText("Invitation from " .. F.Escape(ns.Short(entry.from)))
			row.icPip:Show()
			row.oocPip:Hide()
			row.selected:Hide()
			row.bar:Hide()
		else
			local scene = entry.scene
			local selected = UI.scene == scene
			local sub
			if entry.other then
				sub = F.Escape(ns.Short(entry.other)) .. " is in this scene"
			elseif entry.rank == 3 then
				sub = Store.Mine(scene) == nil and "Not a member" or "You left this scene"
			elseif scene.archived then
				sub = "Archived"
			else
				local members = #Store.Members(scene, "in")
				local online = ns.Proto.OnlineCount(scene) + 1
				sub = members == 1 and "Only you so far" or (online .. " of " .. members .. " online")
			end
			row.title:SetText(F.Escape(scene.title))
			if entry.rank == 1 then
				UI.TintText(row.title, K.text)
			else
				UI.TintText(row.title, K.muted)
			end
			row.sub:SetText(sub)
			row.icPip:SetShown(not selected and Store.Unread(scene, "ic") > 0)
			row.oocPip:SetShown(Store.Unread(scene, "ooc") > 0 and not (selected and UI.mode == "ooc"))
			row.selected:SetShown(selected)
			row.bar:SetShown(selected)
		end
		row:Show()
	end
	for i = #entries + 1, #sidebar.rows do
		sidebar.rows[i]:Hide()
	end
	sidebar.list:SetContentHeight(#entries * 39)

	-- With the panel collapsed, the title-bar button carries the unread hint.
	local waiting = false
	if ns.db.ui.hideScenes then
		for _, entry in ipairs(entries) do
			if entry.invite then
				waiting = true
			elseif entry.scene ~= UI.scene and entry.rank == 1
				and Store.Unread(entry.scene, "ic") + Store.Unread(entry.scene, "ooc") > 0 then
				waiting = true
			end
		end
	end
	if ns.db.ui.hideScenes and UI.CirclesWaiting and UI.CirclesWaiting() then
		waiting = true
	end
	frame.scenesButton:SetLabel(waiting and "Scenes |cff" .. F.C.gold .. "*|r" or "Scenes")
	sidebar.circles:SetLabel(UI.CirclesWaiting and UI.CirclesWaiting() and "Circles |cff" .. F.C.gold .. "*|r" or "Circles")
	sidebar.eventsButton:SetLabel(UI.EventsWaiting and UI.EventsWaiting() and "Events |cff" .. F.C.gold .. "*|r" or "Events")
	sidebar.hint:SetShown(#entries == 0)
end

-- ---------------------------------------------------------------------------
-- Header, stats and presence
-- ---------------------------------------------------------------------------

local function refreshHeader()
	local scene = UI.scene
	if not scene then
		return
	end
	local mine = Store.Mine(scene)
	header.title:SetText(F.Escape(scene.title))
	local badge = ""
	local other = mine ~= "in" and Store.OwnIn(scene)
	if mine == "in" and Store.Me(scene) ~= ns.me then
		badge = "|cff" .. F.C.gold .. "Here as " .. F.Escape(ns.Short(Store.Me(scene))) .. "|r   "
	elseif other then
		badge = "|cff" .. F.C.gold .. F.Escape(ns.Short(other)) .. " is in this scene|r   "
	elseif mine == nil then
		badge = "|cffe66666Not a member|r   "
	elseif mine ~= "in" then
		badge = "|cffe66666You left this scene|r   "
	elseif scene.archived then
		badge = "|cff" .. F.C.gold .. "Archived|r   "
	end
	local _, parentTitle = ns.Proto.Lineage(scene)
	if parentTitle then
		badge = badge .. "|cff" .. F.C.muted .. "Continues " .. F.Escape(parentTitle) .. "|r   "
	end
	local extra = scene.extra
	if type(extra) == "table" and type(extra.cn) == "string" and extra.cn ~= "" then
		badge = badge .. "|cff" .. F.C.muted .. "For " .. F.Escape(extra.cn) .. "|r   "
	end
	header.desc:SetText(badge .. F.Escape((scene.desc:gsub("%s+", " "))))
	header.invite:SetDisabled(mine ~= "in" or scene.archived)
	header.members:SetActive(not ns.db.ui.hideMembers)
	header.info:SetActive(ns.db.ui.showStats and true or false)

	stats:SetShown(ns.db.ui.showStats and true or false)
	if ns.db.ui.showStats then
		local s = Store.Stats(scene)
		stats.text:SetText(F.Number(s.messages) .. (s.messages == 1 and " post" or " posts") .. "     "
			.. F.Number(s.words) .. (s.words == 1 and " word" or " words") .. "     "
			.. F.Number(s.chars) .. " characters     started " .. F.Date(scene.created, "%d %B %Y"))
	end
end

local function presenceRow(index)
	local row = presence.rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, presence.list.content)
	row:SetHeight(36)
	row:RegisterForClicks("RightButtonUp")
	row.dot = row:CreateTexture(nil, "ARTWORK")
	row.dot:SetSize(7, 7)
	row.dot:SetPoint("TOPLEFT", 10, -9)
	row.name = UI.Text(row, "GameFontHighlightSmall")
	row.name:SetPoint("TOPLEFT", 24, -5)
	row.name:SetPoint("RIGHT", -6, 0)
	row.name:SetWordWrap(false)
	row.char = UI.Text(row, "GameFontHighlightSmall")
	row.char:SetPoint("TOPLEFT", 24, -19)
	row.char:SetPoint("RIGHT", -6, 0)
	row.char:SetWordWrap(false)
	UI.Tip(row, nil, nil)
	row:SetScript("OnClick", function(self)
		local scene = UI.scene
		if not scene or not self.full or self.full == Store.Me(scene) then
			return
		end
		local full = self.full
		local state = Store.State(scene, full)
		local owner = scene.owner == Store.Me(scene) and Store.Mine(scene) == "in"
		local items = { { text = F.Escape(ns.Short(full)), title = true } }
		items[#items + 1] = { text = "Invite to another scene...", func = function() UI.InviteMenu(full, true) end }
		items[#items + 1] = { text = "Invite to a circle...", func = function() UI.CircleInviteMenu(full) end }
		if state == "inv" and Store.Mine(scene) == "in" and not ns.Proto.User(full) then
			items[#items + 1] = { text = "Whisper a link to Persona", func = function()
				if ns.Proto.SendLink(full) then
					ns.Print("Sent " .. F.Escape(ns.Short(full)) .. " a whisper saying where to get Persona.")
				end
			end }
		end
		if owner then
			items[#items + 1] = { separator = true }
			if state == "inv" then
				items[#items + 1] = { text = "Cancel invitation", color = "e66666", func = function()
					ns.Proto.Kick(scene, full)
				end }
			else
				items[#items + 1] = { text = "Remove from scene", color = "e66666", func = function()
					UI.Confirm("Remove " .. F.Escape(ns.Short(full)) .. " from this scene?", "Remove", function()
						ns.Proto.Kick(scene, full)
					end)
				end }
			end
		end
		UI.ShowMenu(items)
	end)
	presence.rows[index] = row
	return row
end

local function refreshPresence()
	local scene = UI.scene
	if not scene or not presence:IsShown() then
		return
	end
	local entries = {}
	for _, full in ipairs(Store.Members(scene, "in")) do
		entries[#entries + 1] = { full = full, online = ns.Proto.IsOnline(full) and Store.Mine(scene) == "in" }
	end
	-- Online first; join order is kept within each group.
	local sorted = {}
	for _, entry in ipairs(entries) do
		if entry.online then sorted[#sorted + 1] = entry end
	end
	for _, entry in ipairs(entries) do
		if not entry.online then sorted[#sorted + 1] = entry end
	end
	for _, full in ipairs(Store.Members(scene, "inv")) do
		sorted[#sorted + 1] = { full = full, invited = true }
	end

	for i, entry in ipairs(sorted) do
		local row = presenceRow(i)
		row.full = entry.full
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 36)
		row:SetPoint("RIGHT", presence.list.content, "RIGHT", 0, 0)
		local name = F.Escape(ns.Short(entry.full))
		if entry.full == scene.owner then
			name = name .. "  |cff" .. F.C.muted .. "(owner)|r"
		end
		row.name:SetText(name)
		if entry.invited then
			UI.Tint(row.dot, K.muted, 0.4)
			UI.TintText(row.name, K.muted)
			row.char:SetText("|cff" .. F.C.muted .. "invited|r")
		else
			local dot = entry.online and K.green or K.muted
			row.dot:SetColorTexture(dot[1], dot[2], dot[3], entry.online and 1 or 0.5)
			if entry.online then
				UI.TintText(row.name, K.text)
			else
				UI.TintText(row.name, K.muted)
			end
			local char = ns.Proto.CharOf(scene, entry.full)
			if char and (entry.online or entry.full == Store.Me(scene)) then
				row.char:SetText("|cff" .. F.C.muted .. "as|r |cff" .. char.color .. F.Escape(char.name) .. "|r")
			elseif entry.online then
				row.char:SetText("|cff" .. F.C.muted .. "OOC|r")
			else
				row.char:SetText("|cff5c584foffline|r")
			end
			-- While their copy of the story differs from ours, say so instead.
			local sync = ns.Proto.SyncState(scene, entry.full)
			local who = F.Escape(ns.Short(entry.full))
			if not sync then
				row.tipTitle, row.tipBody = nil, nil
			elseif sync.kind == "sending" then
				row.char:SetText("|cff" .. F.C.gold .. "sending " .. sync.done .. " / " .. sync.total .. "|r")
				row.tipTitle = "Sending the story"
				row.tipBody = "You are sending " .. who .. " posts they are missing: " .. sync.done .. " of " .. sync.total
					.. " so far. The game limits how fast addons may send, so a long story takes a while. Other scenes being sent at the same time share that limit."
			elseif sync.kind == "receiving" then
				row.char:SetText("|cff" .. F.C.gold .. "receiving " .. sync.done .. " / " .. sync.total .. "|r")
				row.tipTitle = "Receiving the story"
				row.tipBody = who .. " is sending you posts you are missing: " .. sync.done .. " of " .. sync.total .. " so far."
			else
				local text, body = "catching up", "Your copies of this scene differ. Persona compares them about once a minute and sends whatever is missing."
				if sync.theirs and sync.theirs < sync.mine then
					text = "has " .. sync.theirs .. " of " .. sync.mine .. " posts"
					body = who .. " has " .. sync.theirs .. " of your " .. sync.mine .. " posts. The rest is waiting its turn to be sent."
				elseif sync.theirs and sync.theirs > sync.mine then
					text = "has " .. (sync.theirs - sync.mine) .. " more posts"
					body = who .. " has " .. (sync.theirs - sync.mine) .. " posts you do not have yet. They are waiting their turn to be sent."
				end
				row.char:SetText("|cff" .. F.C.gold .. text .. "|r")
				row.tipTitle, row.tipBody = "Not in sync yet", body
			end
		end
		if entry.invited or entry.full == Store.Me(scene) then
			row.tipTitle, row.tipBody = nil, nil
		end
		row:Show()
	end
	for i = #sorted + 1, #presence.rows do
		presence.rows[i]:Hide()
	end
	presence.list:SetContentHeight(#sorted * 36)
end

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------

-- The narrowest the window may be with the panels currently open.
local function minWidth()
	local ui = ns.db.ui
	local width = 330
	if not ui.hideScenes then
		width = width + SIDEBAR
	end
	if UI.scene and not ui.hideMembers then
		width = width + PRESENCE
	end
	return width
end

local function applyBounds()
	local min = minWidth()
	if frame.SetResizeBounds then
		frame:SetResizeBounds(min, 360, 1800, 2000)
	elseif frame.SetMinResize then
		frame:SetMinResize(min, 360)
	end
	if frame:GetWidth() < min then
		frame:SetWidth(min)
	end
end

local function layout()
	local scene = UI.scene
	local hasScene = scene ~= nil
	local showMembers = hasScene and not ns.db.ui.hideMembers
	local showScenes = not ns.db.ui.hideScenes

	applyBounds()
	sidebar:SetShown(showScenes)
	frame.scenesButton:SetActive(showScenes)
	presence:SetShown(showMembers)
	center:ClearAllPoints()
	if showScenes then
		center:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 0, 0)
		center:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT", 0, 0)
	else
		center:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(frame.barHeight + 1))
		center:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
	end
	if showMembers then
		center:SetPoint("RIGHT", presence, "LEFT", 0, 0)
	else
		center:SetPoint("RIGHT", frame, "RIGHT", -1, 0)
	end

	-- A narrow writing column folds the header buttons into one menu.
	local columnWidth = frame:GetWidth() - 2 - (showScenes and SIDEBAR or 0) - (showMembers and PRESENCE or 0)
	local compact = columnWidth < 500
	header.compact = compact
	header.info:SetShown(not compact)
	header.invite:SetShown(not compact)
	header.export:SetShown(not compact)
	header.members:SetShown(not compact)
	header.menu:SetLabel(compact and "Menu" or "Scene")
	header.menu:ClearAllPoints()
	if compact then
		header.menu:SetPoint("TOPRIGHT", header, "TOPRIGHT", -10, -13)
	else
		header.menu:SetPoint("RIGHT", header.members, "LEFT", -4, 0)
	end
	local edge = compact and header.menu or header.info
	header.title:ClearAllPoints()
	header.title:SetPoint("TOPLEFT", header, "TOPLEFT", 14, -9)
	header.title:SetPoint("RIGHT", edge, "LEFT", -12, 0)
	header.desc:ClearAllPoints()
	header.desc:SetPoint("TOPLEFT", header, "TOPLEFT", 14, -29)
	header.desc:SetPoint("RIGHT", edge, "LEFT", -12, 0)
	header.switch:ClearAllPoints()
	header.switch:SetPoint("TOPLEFT", header, "TOPLEFT", 8, -4)
	header.switch:SetPoint("BOTTOM", header, "BOTTOM", 0, 4)
	header.switch:SetPoint("RIGHT", edge, "LEFT", -8, 0)

	header:SetShown(hasScene)
	composer:SetShown(hasScene)
	emptyState:SetShown(not hasScene)
	icList:SetShown(hasScene and not composer.expanded)
	oocPanel:SetShown(hasScene and UI.mode == "ooc")

	icList:ClearAllPoints()
	if ns.db.ui.showStats and hasScene then
		icList:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, 0)
		icList:SetPoint("TOPRIGHT", stats, "BOTTOMRIGHT", 0, 0)
	else
		icList:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
		icList:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
	end
	icList:SetPoint("BOTTOM", composer, "TOP", 0, 0)
end

function refreshAll()
	refreshPending = false
	if not frame then
		return
	end
	-- The selected scene may have been deleted.
	if UI.scene and Store.Get(UI.scene.id) ~= UI.scene then
		UI.scene = nil
		ns.db.ui.scene = nil
		composer:Load()
	end
	layout()
	refreshSidebar()
	if UI.scene then
		refreshHeader()
		refreshPresence()
		composer:UpdateModes()
		composer:UpdateStatus()
	end
end

local function scheduleRefresh()
	if refreshPending or not frame then
		return
	end
	refreshPending = true
	C_Timer.After(0.05, refreshAll)
end

-- ---------------------------------------------------------------------------
-- Selection and mode
-- ---------------------------------------------------------------------------

local function savePosition()
	local saved = ns.db.ui
	local point, _, _, x, y = frame:GetPoint(1)
	saved.point, saved.x, saved.y = point, x, y
	saved.width, saved.height = frame:GetWidth(), frame:GetHeight()
end

-- Collapses or restores the scenes panel. The window changes width by the
-- panel's width, so the writing column keeps its size.
function toggleScenes()
	local ui = ns.db.ui
	ui.hideScenes = not ui.hideScenes
	local width = frame:GetWidth() + (ui.hideScenes and -SIDEBAR or SIDEBAR)
	frame:SetWidth(math.max(minWidth(), width))
	savePosition()
	refreshAll()
end

function UI.Select(sceneId)
	local scene = sceneId and Store.Get(sceneId) or nil
	UI.scene = scene
	ns.db.ui.scene = scene and scene.id or nil
	if not frame then
		return
	end
	if composer.expanded then
		composer:SetExpanded(false)
	end
	oocToast:Hide()
	icList:SetScene(scene)
	oocList:SetScene(scene)
	composer:Load()
	if scene then
		ns.Proto.Refresh(scene)
	end
	markRead()
	refreshAll()
end

-- Choosing OOC opens the out-of-character panel; choosing IC closes it.
function UI.SetMode(mode)
	if mode ~= "ic" and mode ~= "ooc" then
		return
	end
	if composer and composer.editing then
		composer:EndEdit()
	end
	UI.mode = mode
	if not frame then
		return
	end
	oocToast:Hide()
	composer:Load()
	layout()
	if mode == "ooc" then
		oocList:ScrollToBottom()
	end
	markRead()
	refreshSidebar()
	composer:UpdateModes()
	composer:Focus()
end

UI.OnPosted = function(mode)
	local list = mode == "ic" and icList or oocList
	list:ScrollToBottom()
end

UI.OnComposerExpanded = function()
	layout()
end

-- ---------------------------------------------------------------------------
-- Construction
-- ---------------------------------------------------------------------------

local function build()
	local saved = ns.db.ui

	frame = CreateFrame("Frame", "PersonaFrame", UIParent)
	frame:SetSize(saved.width or 940, saved.height or 600)
	if saved.point then
		frame:SetPoint(saved.point, UIParent, saved.point, saved.x or 0, saved.y or 0)
	else
		frame:SetPoint("CENTER", -OOC_WIDTH / 4, 20)
	end
	frame:SetFrameStrata("MEDIUM")
	frame:SetToplevel(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetResizable(true)
	frame:SetClampedToScreen(true)
	UI.Glass(UI.Fill(frame, K.bg, 0.97))
	UI.Art(frame, "window")
	local frameEdges = UI.Border(frame, K.border)
	frame.afterMove = savePosition
	tinsert(UISpecialFrames, "PersonaFrame")

	-- Title bar -------------------------------------------------------------
	local bar = CreateFrame("Frame", nil, frame)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(28)
	frame.barHeight = 28
	UI.Glass(UI.Fill(bar, K.panel))
	UI.Art(bar, "panel")
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		savePosition()
	end)
	frame.scenesButton = UI.Button(bar, "Scenes", 56, 20, function() toggleScenes() end)
	frame.scenesButton:SetPoint("LEFT", 4, 0)
	UI.Tip(frame.scenesButton, "Scenes panel", "Show or collapse the list of scenes. While it is collapsed, click the scene's title to switch scene.")
	local brand = UI.Text(bar, "GameFontNormal", "Persona", K.gold)
	brand:SetPoint("LEFT", frame.scenesButton, "RIGHT", 10, 0)
	local close = UI.Button(bar, "x", 22, 20, function() frame:Hide() end)
	close:SetPoint("RIGHT", -4, 0)
	local shrink = UI.Button(bar, "_", 22, 20, function() UI.Minify() end)
	UI.Tip(shrink, "Minimise", "Shrink to a strip above the chat window that shows the latest post.")
	frame.shrink = shrink

	-- With a theme that supplies a real title bar, the buttons of our own
	-- title row move up onto it and the row itself disappears.
	local roofTools = CreateFrame("Frame", nil, frame)
	roofTools:SetAllPoints(frame)
	roofTools:SetFrameLevel(frame:GetFrameLevel() + 25)
	local function placeTitleRow(chrome)
		local host = chrome and roofTools or bar
		for _, button in ipairs({ frame.scenesButton, close, shrink }) do
			button:SetParent(host)
			button:ClearAllPoints()
		end
		if chrome then
			local lift = math.floor((chrome.roof - 20) / 2)
			frame.scenesButton:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 2, lift)
			close:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -2, lift)
			-- A native frame has its own close button in that corner.
			shrink:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", chrome.keepClose and -26 or -24, lift)
			bar:SetHeight(1)
			bar:Hide()
			frame.barHeight = 1
		else
			frame.scenesButton:SetPoint("LEFT", bar, "LEFT", 4, 0)
			close:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
			shrink:SetPoint("RIGHT", close, "LEFT", -2, 0)
			bar:SetHeight(28)
			bar:Show()
			frame.barHeight = 28
		end
		if center then
			layout()
		end
	end
	frame.placeTitleRow = placeTitleRow
	placeTitleRow(nil)
	frame.registerWindow = function()
		UI.Window(frame, frameEdges, nil, { kind = "window", title = brand, close = close, onTitled = placeTitleRow })
	end

	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -1, 1)
	grip:SetFrameLevel(frame:GetFrameLevel() + 30)
	local gripTex = grip:CreateTexture(nil, "OVERLAY")
	gripTex:SetAllPoints()
	gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		savePosition()
	end)

	-- Sidebar ----------------------------------------------------------------
	sidebar = CreateFrame("Frame", nil, frame)
	sidebar:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
	sidebar:SetPoint("BOTTOMLEFT", 1, 1)
	sidebar:SetWidth(SIDEBAR)
	UI.Glass(UI.Fill(sidebar, K.panel))
	UI.Art(sidebar, "panel")
	UI.Window(sidebar, nil, nil, { kind = "pane" })
	sidebar.rows = {}
	local sideTitle = UI.Text(sidebar, "GameFontNormalSmall", "SCENES", K.muted)
	sideTitle:SetPoint("TOPLEFT", 10, -10)
	sidebar.list = UI.ScrollArea(sidebar)
	sidebar.list:SetPoint("TOPLEFT", 0, -28)
	sidebar.list:SetPoint("BOTTOMRIGHT", 0, 116)
	sidebar.hint = UI.Text(sidebar, "GameFontDisableSmall",
		"No scenes yet.\n\nCreate one and invite the people you write with.")
	sidebar.hint:SetPoint("TOPLEFT", 10, -36)
	sidebar.hint:SetPoint("RIGHT", -10, 0)
	sidebar.hint:SetWordWrap(true)
	sidebar.new = UI.Button(sidebar, "New scene", SIDEBAR - 16, 24, function() UI.SceneDialog(nil) end)
	sidebar.new:SetPoint("BOTTOMLEFT", 8, 86)
	local half = math.floor((SIDEBAR - 16 - 4) / 2)
	sidebar.circles = UI.Button(sidebar, "Circles", half, 22, function() UI.Circles() end)
	sidebar.circles:SetPoint("BOTTOMLEFT", 8, 60)
	sidebar.eventsButton = UI.Button(sidebar, "Events", SIDEBAR - 16 - 4 - half, 22, function() UI.Events() end)
	sidebar.eventsButton:SetPoint("LEFT", sidebar.circles, "RIGHT", 4, 0)
	sidebar.chars = UI.Button(sidebar, "Characters", SIDEBAR - 16, 22, UI.CharacterManager)
	sidebar.chars:SetPoint("BOTTOMLEFT", 8, 34)
	sidebar.options = UI.Button(sidebar, "Options", SIDEBAR - 16, 22, function() UI.Options() end)
	sidebar.options:SetPoint("BOTTOMLEFT", 8, 8)

	-- Presence ---------------------------------------------------------------
	presence = CreateFrame("Frame", nil, frame)
	presence:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
	presence:SetPoint("BOTTOMRIGHT", -1, 1)
	presence:SetWidth(PRESENCE)
	UI.Glass(UI.Fill(presence, K.panel))
	UI.Art(presence, "panel")
	UI.Window(presence, nil, nil, { kind = "pane" })
	presence.rows = {}
	local presTitle = UI.Text(presence, "GameFontNormalSmall", "IN THIS SCENE", K.muted)
	presTitle:SetPoint("TOPLEFT", 10, -10)
	presence.list = UI.ScrollArea(presence)
	presence.list:SetPoint("TOPLEFT", 0, -28)
	presence.list:SetPoint("BOTTOMRIGHT", 0, 18)

	-- Center -----------------------------------------------------------------
	center = CreateFrame("Frame", nil, frame)

	header = CreateFrame("Frame", nil, center)
	UI.Art(header, "panel")
	UI.Window(header, nil, nil, { kind = "pane" })
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(HEADER)
	local headRule = header:CreateTexture(nil, "BORDER")
	UI.Tint(headRule, K.border, 1)
	headRule:SetHeight(1)
	headRule:SetPoint("BOTTOMLEFT")
	headRule:SetPoint("BOTTOMRIGHT")

	header.members = UI.Button(header, "Members", 66, 22, function()
		ns.db.ui.hideMembers = not ns.db.ui.hideMembers
		refreshAll()
	end)
	header.members:SetPoint("TOPRIGHT", -10, -13)
	header.menu = UI.Button(header, "Scene", 54, 22, function()
		if UI.scene then
			sceneMenu(UI.scene)
		end
	end)
	header.menu:SetPoint("RIGHT", header.members, "LEFT", -4, 0)
	UI.Tip(header.menu, "Scene", "Details, archive, leave.")
	header.export = UI.Button(header, "Export", 56, 22, function()
		if UI.scene then
			UI.ExportDialog(UI.scene)
		end
	end)
	header.export:SetPoint("RIGHT", header.menu, "LEFT", -4, 0)
	header.invite = UI.Button(header, "Invite", 54, 22, function()
		if UI.scene then
			UI.InviteDialog(UI.scene)
		end
	end)
	header.invite:SetPoint("RIGHT", header.export, "LEFT", -4, 0)
	header.info = UI.Button(header, "Info", 44, 22, function()
		ns.db.ui.showStats = not ns.db.ui.showStats
		refreshAll()
	end)
	header.info:SetPoint("RIGHT", header.invite, "LEFT", -4, 0)
	UI.Tip(header.info, "Scene info", "Post, word and character counts.")

	header.title = UI.Text(header, "GameFontNormalLarge", "", K.text)
	header.title:SetPoint("TOPLEFT", 14, -9)
	header.title:SetPoint("RIGHT", header.info, "LEFT", -12, 0)
	header.title:SetWordWrap(false)
	header.desc = UI.Text(header, "GameFontHighlightSmall", "", K.muted)
	header.desc:SetPoint("TOPLEFT", 14, -29)
	header.desc:SetPoint("RIGHT", header.info, "LEFT", -12, 0)
	header.desc:SetWordWrap(false)

	-- The title doubles as a scene switcher.
	header.switch = CreateFrame("Button", nil, header)
	header.switch.hover = UI.Fill(header.switch, K.hover, 0.35)
	header.switch.hover:Hide()
	header.switch:SetScript("OnEnter", function(self)
		self.hover:Show()
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine("Switch scene", 1, 1, 1)
		if UI.scene and UI.scene.desc ~= "" then
			GameTooltip:AddLine(F.Escape(UI.scene.desc), 0.8, 0.76, 0.68, true)
		end
		GameTooltip:Show()
	end)
	header.switch:SetScript("OnLeave", function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end)
	header.switch:SetScript("OnClick", sceneSwitcher)

	stats = CreateFrame("Frame", nil, center)
	stats:SetPoint("TOPLEFT", header, "BOTTOMLEFT")
	stats:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT")
	stats:SetHeight(22)
	UI.Glass(UI.Fill(stats, K.panel))
	UI.Art(stats, "panel")
	stats.text = UI.Text(stats, "GameFontHighlightSmall", "", K.muted)
	stats.text:SetPoint("LEFT", 14, 0)
	stats.text:SetPoint("RIGHT", -14, 0)
	stats.text:SetWordWrap(false)

	composer = UI.CreateComposer(center)
	UI.Window(composer, nil, nil, { kind = "pane" })
	composer:SetPoint("BOTTOMLEFT")
	composer:SetPoint("BOTTOMRIGHT")
	composer:SetHeight(94)

	icList = UI.CreateMessageList(center, "ic")
	UI.Window(icList, nil, nil, { kind = "pane" })
	icList.onContext = messageMenu
	icList.onPortrait = function(msg) UI.ShowCard(UI.scene, msg) end
	icList.onRetry = function(msg)
		if UI.scene then
			ns.Proto.Retry(UI.scene, msg.id)
		end
	end

	emptyState = UI.Text(center, "GameFontDisableLarge",
		"Persona\n\nCollaborative prose roleplay.\nCreate a scene, or accept an invitation, to begin.")
	emptyState:SetPoint("CENTER", 0, 0)
	emptyState:SetJustifyH("CENTER")

	-- A notice inside the story column when OOC chat arrives while writing IC.
	oocToast = UI.Button(center, "", 300, 26, function()
		UI.SetMode("ooc")
	end)
	oocToast:SetPoint("BOTTOM", composer, "TOP", 0, 8)
	oocToast:SetFrameLevel(center:GetFrameLevel() + 20)
	oocToast.textColor = K.blue
	oocToast:Hide()

	-- OOC panel --------------------------------------------------------------
	oocPanel = CreateFrame("Frame", nil, frame)
	oocPanel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 3, 0)
	oocPanel:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 3, 0)
	oocPanel:SetWidth(OOC_WIDTH)
	oocPanel:EnableMouse(true)
	UI.Fill(oocPanel, K.bg, 0.97)
	UI.Window(oocPanel, UI.Border(oocPanel, K.border))
	local oocBar = CreateFrame("Frame", nil, oocPanel)
	oocBar:SetPoint("TOPLEFT", 1, -1)
	oocBar:SetPoint("TOPRIGHT", -1, -1)
	oocBar:SetHeight(28)
	UI.Fill(oocBar, K.panel)
	UI.Art(oocBar, "panel")
	local oocTitle = UI.Text(oocBar, "GameFontNormal", "Out of character", K.blue)
	oocTitle:SetPoint("LEFT", 12, 0)
	local oocClose = UI.Button(oocBar, "x", 22, 20, function() UI.SetMode("ic") end)
	oocClose:SetPoint("RIGHT", -4, 0)
	oocList = UI.CreateMessageList(oocPanel, "ooc")
	oocList:SetPoint("TOPLEFT", 1, -30)
	oocList:SetPoint("BOTTOMRIGHT", -1, 1)
	oocList.onContext = messageMenu
	oocList.onRetry = icList.onRetry
	oocPanel:Hide()

	frame:SetScript("OnShow", function()
		markRead()
		refreshAll()
		if UI.scene then
			ns.Proto.Refresh(UI.scene)
		end
	end)
	frame.registerWindow()
	frame:SetScript("OnSizeChanged", function()
		layout()
		composer:Resize()
	end)

	-- Typing dots, typing expiry, the turn hint and the draft hint.
	local elapsedTotal = 0
	frame:SetScript("OnUpdate", function(_, elapsed)
		elapsedTotal = elapsedTotal + elapsed
		if elapsedTotal < 0.5 then
			return
		end
		elapsedTotal = 0
		composer.dots = composer.dots % 3 + 1
		if UI.scene then
			composer:UpdateStatus()
			composer:UpdateModes()
		end
	end)

	frame:Hide()
	UI.scene = saved.scene and Store.Get(saved.scene) or nil
	icList:SetScene(UI.scene)
	oocList:SetScene(UI.scene)
	composer:Load()
	layout()
end

function UI.Show()
	if not frame then
		build()
	end
	if UI.MiniStandDown then
		UI.MiniStandDown()
	end
	frame:Show()
	frame:Raise()
end

function UI.HideMain()
	if frame then
		frame:Hide()
	end
end

function UI.Toggle()
	if isVisible() then
		frame:Hide()
	else
		UI.Show()
	end
end

function UI.IsViewing(sceneId, mode)
	if not isVisible() or not UI.scene or UI.scene.id ~= sceneId then
		return false
	end
	return mode == "ic" or UI.mode == "ooc"
end

-- Opens the window on a scene and stream (used by notifications).
function UI.Open(sceneId, mode)
	UI.Show()
	if sceneId and Store.Get(sceneId) then
		UI.Select(sceneId)
	end
	if mode then
		UI.SetMode(mode)
	end
end

-- ---------------------------------------------------------------------------
-- Reacting to the data layer
-- ---------------------------------------------------------------------------

ns:On("MSG", function(sceneId, msg, result, live)
	if not frame then
		return
	end
	if UI.scene and UI.scene.id == sceneId and msg then
		local list = msg.m == "ic" and icList or oocList
		list:Refresh()
		local fromOther = result == "new" and not Store.IsOwn(msg.a)
		if fromOther then
			list:NoteNew()
		end
		if isVisible() then
			markRead()
			if fromOther and live and msg.m == "ooc" and UI.mode == "ic" and not msg.d then
				local label = ns.Short(msg.a) .. " (OOC): " .. F.Preview(msg.x, 80)
				oocToast:SetLabel(F.Escape(label))
				oocToast:SetWidth(math.min(center:GetWidth() - 40, math.ceil(oocToast.label:GetStringWidth()) + 28))
				oocToast:Show()
				local shownAt = GetTime()
				oocToast.shownAt = shownAt
				C_Timer.After(8, function()
					if oocToast.shownAt == shownAt then
						oocToast:Hide()
					end
				end)
			end
		end
	end
	scheduleRefresh()
end)

ns:On("SCENE", function(sceneId)
	if not frame then
		return
	end
	if UI.scene and UI.scene.id == sceneId then
		composer:Recheck()
		icList:Refresh()
		oocList:Refresh()
	end
	scheduleRefresh()
end)

ns:On("PRESENCE", function()
	if frame then
		if UI.scene then
			composer:UpdateChar()
			-- A failed post's Retry button depends on who is online.
			icList:Refresh()
		end
		scheduleRefresh()
	end
end)

ns:On("TYPING", function(sceneId)
	if frame and UI.scene and UI.scene.id == sceneId then
		composer:UpdateStatus()
		composer:UpdateModes()
	end
end)

ns:On("INVITES", scheduleRefresh)

ns:On("SYNC", function(sceneId)
	if frame and frame:IsShown() and UI.scene and UI.scene.id == sceneId then
		refreshPresence()
	end
end)

ns:On("CHARACTERS", function()
	if frame and UI.scene then
		composer:UpdateChar()
		refreshPresence()
	end
end)

-- Someone joined or left the group, or changed how they look: redraw faces.
ns:On("PORTRAITS", function()
	if frame and UI.scene then
		icList.portraitEpoch = (icList.portraitEpoch or 0) + 1
		icList:Refresh()
	end
end)

ns:On("THEME", function()
	if frame then
		refreshAll()
	end
end)

ns:On("FONT", function()
	if frame then
		for _, list in ipairs({ icList, oocList }) do
			for _, row in ipairs(list.rows) do
				row.signature = nil
			end
			list:Refresh()
		end
		composer:Resize()
	end
end)

-- Sizes of the main parts of the window, for troubleshooting layout problems.
function UI.DebugLayout()
	if not frame then
		return nil
	end
	local function describe(label, region)
		return string.format("%s: %s, %.0f x %.0f", label, region:IsShown() and "shown" or "hidden",
			region:GetWidth() or 0, region:GetHeight() or 0)
	end
	return {
		describe("window", frame),
		describe("scenes panel", sidebar),
		describe("writing column", center),
		describe("story list", icList),
		describe("composer", composer),
		describe("writing box", composer.area),
		describe("edit box", composer.area.box),
		"toolbar rows: " .. ((composer.toolbarHeight or 0) > 30 and 2 or 1) .. (composer.compact and ", compact" or "")
			.. ", italic font: " .. (UI.italicAvailable and "yes" or "no"),
		"theme: " .. (UI.theme and UI.theme.key or "?") .. ", page art: " .. (UI.artSources.page or "none")
			.. ", window art: " .. (UI.artSources.window or "none"),
		"window frame: " .. (UI.chromeStyles.window or "?") .. ", panel frame: " .. (UI.chromeStyles.panel or "?")
			.. ", buttons: " .. (UI.theme and UI.theme.buttons or "flat"),
	}
end
