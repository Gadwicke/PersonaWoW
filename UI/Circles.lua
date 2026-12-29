-- Circles: the window listing your circles and their members, and the small
-- dialogs for creating one, changing its details and inviting people.

local _, ns = ...

local UI, F, C = ns.UI, ns.Format, ns.Circles
local K = UI.COLOR

local LIST = 176 -- width of the list of circles
local window, editDialog, inviteDialog
local refresh

local function label(parent, text)
	return UI.Text(parent, "GameFontNormalSmall", text, K.muted)
end

local function plural(n, one, many)
	return n .. " " .. (n == 1 and one or many)
end

-- ---------------------------------------------------------------------------
-- Creating a circle and changing its details
-- ---------------------------------------------------------------------------

local function rankLabel(index)
	if index <= 0 then
		return "The guild master only"
	end
	local names = C.RankNames()
	return (names[index + 1] or ("Rank " .. (index + 1))) .. " and above"
end

-- `circle` nil creates a free circle; `guild` set edits (or sets up) the
-- guild's circle instead. `invite` (new circles only) is someone to invite
-- as soon as the circle exists.
function UI.CircleDialog(circle, guild, invite)
	local d = editDialog
	if not d then
		d = UI.Dialog("PersonaCircleDialog", "New circle", 380, 286)
		editDialog = d
		local body = d.body

		d.nameLabel = label(body, "Name")
		d.nameLabel:SetPoint("TOPLEFT", 0, 0)
		d.nameBox = UI.Input(body, 100, 24, "The Lantern Company")
		d.nameBox:SetPoint("TOPLEFT", 0, -16)
		d.nameBox:SetPoint("RIGHT", 0, 0)
		d.nameBox:SetMaxLetters(ns.LIMITS.circle)

		d.guildName = UI.Text(body, "GameFontHighlight", "", K.text)
		d.guildName:SetPoint("TOPLEFT", 0, -18)
		d.guildName:SetPoint("RIGHT", 0, 0)
		d.guildName:SetWordWrap(false)

		local descLabel = label(body, "Description")
		descLabel:SetPoint("TOPLEFT", 0, -50)
		d.desc = UI.TextArea(body)
		d.desc:SetPoint("TOPLEFT", 0, -66)
		d.desc:SetPoint("RIGHT", 0, 0)
		d.desc:SetHeight(90)
		d.desc.box:SetMaxLetters(ns.LIMITS.desc)

		d.rankLabel = label(body, "Organizers")
		d.rankLabel:SetPoint("TOPLEFT", 0, -166)
		d.rank = UI.Button(body, "", 220, 22, function()
			local items = { { text = "Who organizes the circle", title = true } }
			local count = math.max(2, math.min(#C.RankNames(), 10))
			for index = 0, count - 1 do
				items[#items + 1] = { text = F.Escape(rankLabel(index)), checked = d.orank == index, func = function()
					d.orank = index
					d.rank:SetLabel(F.Escape(rankLabel(index)))
				end }
			end
			UI.ShowMenu(items)
		end)
		d.rank:SetPoint("TOPLEFT", 0, -182)
		d.rankNote = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.rankNote:SetPoint("TOPLEFT", 0, -186)
		d.rankNote:SetPoint("RIGHT", 0, 0)
		d.rankNote:SetWordWrap(false)

		d.note = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.note:SetPoint("BOTTOMLEFT", 0, 6)
		d.note:SetPoint("RIGHT", -120, 0)
		d.note:SetWordWrap(false)

		d.save = UI.Button(body, "Create", 110, 24, function()
			local desc = ns.Trim(d.desc.box:GetText())
			if d.guild then
				local values = { desc = desc, on = true }
				if d.master then
					values.orank = d.orank
				end
				local ok, err = C.SetGuild(values)
				if not ok then
					ns.Print(err)
				else
					UI.Circles(C.Guild().id)
				end
			else
				local name = ns.Trim(d.nameBox:GetText())
				if name == "" then
					d.nameBox:SetFocus()
					return
				end
				if d.circle then
					C.SetDetails(d.circle, name, desc)
				else
					local created = C.Create(name, desc)
					if d.invite then
						UI.CircleInvite(created, d.invite)
					end
					UI.Circles(created.id)
				end
			end
			d:Hide()
		end)
		d.save:SetPoint("BOTTOMRIGHT", 0, 0)
		d.nameBox:SetScript("OnEnterPressed", function()
			d.save:GetScript("OnClick")(d.save)
		end)
	end

	d.circle, d.guild = circle, guild and true or false
	d.invite = not circle and not guild and invite or nil
	d.note:SetText(d.invite and ("Invites " .. F.Escape(ns.Short(d.invite)) .. ".") or "")
	local setUp = guild and not circle.on
	d.title:SetText(guild and (setUp and "Set up a guild circle" or "Guild circle") or (circle and "Circle details" or "New circle"))
	d.save:SetLabel(guild and (setUp and "Set up" or "Save") or (circle and "Save" or "Create"))
	d.nameLabel:SetText(guild and "Guild" or "Name")
	d.nameBox:SetShown(not guild)
	d.guildName:SetShown(guild and true or false)
	d.guildName:SetText(guild and F.Escape(circle.name) or "")
	d.nameBox:SetText(circle and not guild and circle.name or "")
	d.desc.box:SetText(circle and circle.desc or "")
	d.rankLabel:SetShown(d.guild)
	d.master = false
	if guild then
		d.orank = circle.orank or 1
		d.master = C.IsOrganizer({ kind = "guild", id = circle.id, orank = 0 }, ns.me)
		d.rank:SetShown(d.master)
		d.rankNote:SetShown(not d.master)
		d.rank:SetLabel(F.Escape(rankLabel(d.orank)))
		d.rankNote:SetText(F.Escape(rankLabel(d.orank)) .. ". The guild master can change this.")
	else
		d.rank:Hide()
		d.rankNote:Hide()
	end
	d:SetHeight(guild and 286 or 240)
	d:Show()
	d:Raise()
	if guild then
		d.desc.box:SetFocus()
	else
		d.nameBox:SetFocus()
	end
end

-- ---------------------------------------------------------------------------
-- Inviting someone to a circle
-- ---------------------------------------------------------------------------

function UI.CircleInvite(circle, full)
	local ok, err = C.Invite(circle, full)
	if ok then
		ns.Print("Invited " .. F.Escape(ns.Short(full)) .. " to the circle \"" .. F.Escape(circle.name) .. "\".")
	else
		ns.Print(err)
	end
	return ok, err
end

function UI.CircleInviteDialog(circle)
	local d = inviteDialog
	if not d then
		d = UI.Dialog("PersonaCircleInviteDialog", "Invite to circle", 340, 150)
		inviteDialog = d
		local body = d.body
		d.hint = UI.Text(body, "GameFontHighlightSmall",
			ns.regional and "Enter the character's full name (given name and family name). They need Persona installed."
			or "Enter a character name. They need Persona installed.", K.muted)
		d.hint:SetPoint("TOPLEFT", 0, 0)
		d.hint:SetPoint("RIGHT", 0, 0)
		d.hint:SetWordWrap(true)
		d.box = UI.Input(body, 100, 24, ns.regional and "Given Family" or "Name or Name-Realm")
		d.box:SetPoint("TOPLEFT", 0, -34)
		d.box:SetPoint("RIGHT", -88, 0)
		d.result = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.result:SetPoint("TOPLEFT", 0, -66)
		d.result:SetPoint("RIGHT", 0, 0)
		d.result:SetWordWrap(true)
		local function send()
			local full = ns.CleanName(d.box:GetText())
			if not full then
				d.result:SetText(ns.regional and "Enter both the given name and the family name." or "Enter a character name.")
				return
			end
			local current = C.Get(d.circleId)
			if not current then
				d:Hide()
				return
			end
			local ok, err = C.Invite(current, full)
			if ok then
				d.result:SetText("Invited " .. F.Escape(ns.Short(full)) .. ".")
				d.box:SetText("")
			else
				d.result:SetText(F.Escape(err))
			end
		end
		d.send = UI.Button(body, "Invite", 80, 24, send)
		d.send:SetPoint("TOPRIGHT", 0, -34)
		d.box:SetScript("OnEnterPressed", send)
	end
	d.circleId = circle.id
	d.title:SetText("Invite to " .. F.Escape(circle.name))
	d.result:SetText("")
	d.box:SetText("")
	d:Show()
	d:Raise()
	d.box:SetFocus()
end

-- The menu entries for inviting someone to a circle: the circles you
-- organize that they are not in, then a new one.
function UI.CircleInviteItems(full)
	local items = {}
	for _, circle in ipairs(C.InviteTargets(full)) do
		local text = F.Escape(circle.name)
		if C.State(circle, full) == "inv" then
			text = text .. "  |cff" .. F.C.muted .. "(invite again)|r"
		end
		items[#items + 1] = { text = text, func = function() UI.CircleInvite(circle, full) end }
	end
	items[#items + 1] = { text = "A new circle...", func = function() UI.CircleDialog(nil, nil, full) end }
	return items
end

function UI.CircleInviteMenu(full)
	local items = { { text = "Invite " .. F.Escape(ns.Short(full)) .. " to", title = true } }
	for _, item in ipairs(UI.CircleInviteItems(full)) do
		items[#items + 1] = item
	end
	UI.ShowMenu(items)
end

-- ---------------------------------------------------------------------------
-- The circles window
-- ---------------------------------------------------------------------------

local function newCircleMenu()
	if not C.CanSetUpGuild() then
		UI.CircleDialog(nil)
		return
	end
	UI.ShowMenu({
		{ text = "New circle", title = true },
		{ text = "An invite-only circle...", func = function() UI.CircleDialog(nil) end },
		{ text = "A circle for " .. F.Escape(C.Guild().name) .. "...", func = function() UI.CircleDialog(C.Guild(), true) end },
	})
end

local function listRow(index)
	local row = window.rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, window.list.content)
	row:SetHeight(38)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.selected = UI.Fill(row, K.raised)
	row.hover = UI.Fill(row, K.hover, 0.5, "BORDER")
	row.hover:Hide()
	row.name = UI.Text(row, "GameFontHighlight")
	row.name:SetPoint("TOPLEFT", 8, -6)
	row.name:SetPoint("RIGHT", -6, 0)
	row.name:SetWordWrap(false)
	row.sub = UI.Text(row, "GameFontDisableSmall")
	row.sub:SetPoint("BOTTOMLEFT", 8, 6)
	row.sub:SetPoint("RIGHT", -6, 0)
	row.sub:SetWordWrap(false)
	row:SetScript("OnEnter", function(self) self.hover:Show() end)
	row:SetScript("OnLeave", function(self) self.hover:Hide() end)
	row:SetScript("OnClick", function(self)
		if self.invite then
			local id = self.invite
			UI.ShowMenu({
				{ text = "Invitation", title = true },
				{ text = "Join", func = function()
					local circle = C.Accept(id)
					if circle then
						window.selected = circle.id
						refresh()
					end
				end },
				{ text = "Decline", color = "e66666", func = function() C.Decline(id) end },
			})
		elseif self.circle then
			window.selected = self.circle
			refresh()
		end
	end)
	window.rows[index] = row
	return row
end

local function memberMenu(circle, row)
	local full = row.full
	if full == ns.me then
		return
	end
	local items = { { text = F.Escape(ns.Short(full)), title = true } }
	items[#items + 1] = { text = "Invite to a scene...", func = function() UI.InviteMenu(full, true) end }
	items[#items + 1] = { text = "Invite to another circle...", func = function() UI.CircleInviteMenu(full) end }
	if circle.kind ~= "guild" and C.IsOrganizer(circle, ns.me) then
		items[#items + 1] = { separator = true }
		if row.invited then
			items[#items + 1] = { text = "Cancel invitation", color = "e66666", func = function() C.Remove(circle, full) end }
		else
			if row.org then
				items[#items + 1] = { text = "Remove as organizer", func = function()
					local ok, err = C.SetOrganizer(circle, full, false)
					if not ok and err then
						ns.Print(err)
					end
				end }
			else
				items[#items + 1] = { text = "Make organizer", func = function() C.SetOrganizer(circle, full, true) end }
			end
			items[#items + 1] = { text = "Remove from circle", color = "e66666", func = function()
				UI.Confirm("Remove " .. F.Escape(ns.Short(full)) .. " from " .. F.Escape(circle.name) .. "?", "Remove", function()
					C.Remove(circle, full)
				end)
			end }
		end
	end
	UI.ShowMenu(items)
end

local function memberRow(index)
	local row = window.members[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, window.roster.content)
	row:SetHeight(22)
	row:RegisterForClicks("RightButtonUp")
	row.hover = UI.Fill(row, K.hover, 0.4, "BORDER")
	row.hover:Hide()
	row.dot = row:CreateTexture(nil, "ARTWORK")
	row.dot:SetSize(7, 7)
	row.dot:SetPoint("LEFT", 6, 0)
	row.name = UI.Text(row, "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", 20, 0)
	row.name:SetPoint("RIGHT", -6, 0)
	row.name:SetWordWrap(false)
	UI.Tip(row, nil, nil)
	row:HookScript("OnEnter", function(self) self.hover:Show() end)
	row:HookScript("OnLeave", function(self) self.hover:Hide() end)
	row:SetScript("OnClick", function(self)
		local circle = C.Get(window.selected) or (C.Guild() and C.Guild().id == window.selected and C.Guild())
		if circle and self.entry then
			memberMenu(circle, self.entry)
		end
	end)
	window.members[index] = row
	return row
end

local function selectedCircle(list)
	for _, circle in ipairs(list) do
		if circle.id == window.selected then
			return circle
		end
	end
	return list[1]
end

function refresh()
	if not window or not window:IsShown() then
		return
	end
	local list = C.List()
	local circle = selectedCircle(list)
	window.selected = circle and circle.id or nil

	-- The list: invitations first.
	local n = 0
	local invites = {}
	for id, invite in pairs(ns.db.circleInvites) do
		invites[#invites + 1] = { id = id, invite = invite }
	end
	table.sort(invites, function(a, b) return (a.invite.at or 0) > (b.invite.at or 0) end)
	for _, entry in ipairs(invites) do
		n = n + 1
		local row = listRow(n)
		row.invite, row.circle = entry.id, nil
		row.name:SetText("|cff" .. F.C.gold .. F.Escape(entry.invite.meta.ti) .. "|r")
		row.sub:SetText("Invitation from " .. F.Escape(ns.Short(entry.invite.from)))
		row.selected:Hide()
	end
	for _, item in ipairs(list) do
		n = n + 1
		local row = listRow(n)
		row.invite, row.circle = nil, item.id
		local rows = C.Roster(item)
		local online = 0
		for _, member in ipairs(rows) do
			if member.online and not member.invited then
				online = online + 1
			end
		end
		row.name:SetText(F.Escape(item.name))
		UI.TintText(row.name, K.text)
		row.sub:SetText((item.kind == "guild" and "Guild, " or "") .. online .. " of " .. #rows .. " online")
		row.selected:SetShown(circle == item)
	end
	for i = 1, n do
		local row = window.rows[i]
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 39)
		row:SetPoint("RIGHT", window.list.content, "RIGHT", 0, 0)
		row:Show()
	end
	for i = n + 1, #window.rows do
		window.rows[i]:Hide()
	end
	window.list:SetContentHeight(n * 39)

	-- The selected circle.
	local pane = window.pane
	pane:SetShown(circle ~= nil)
	window.empty:SetShown(circle == nil)
	if not circle then
		window.empty:SetText(n > 0 and "Click an invitation to answer it."
			or "A circle is a group that outlasts a scene: a guild, a community, or the people you write with. Start a scene for a circle and its members are invited together.")
		return
	end
	local guild = circle.kind == "guild"
	local organizer = C.IsOrganizer(circle, ns.me)
	local rows = C.Roster(circle)
	pane.name:SetText(F.Escape(circle.name))
	local kind = guild and "Guild circle" or "Circle"
	pane.kind:SetText(kind .. ", " .. plural(#rows, "member", "members") .. (organizer and "   |cff" .. F.C.gold .. "You organize this circle|r" or ""))
	pane.desc:SetText(F.Escape((circle.desc:gsub("%s+", " "))))

	for i, entry in ipairs(rows) do
		local row = memberRow(i)
		row.entry = entry
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
		row:SetPoint("RIGHT", window.roster.content, "RIGHT", 0, 0)
		local text = F.Escape(ns.Short(entry.full))
		local notes = {}
		if entry.org then notes[#notes + 1] = "organizer" end
		if entry.invited then notes[#notes + 1] = "invited" end
		if guild and entry.rank and not entry.org then notes[#notes + 1] = F.Escape(entry.rank) end
		if #notes > 0 then
			text = text .. "  |cff" .. F.C.muted .. "(" .. table.concat(notes, ", ") .. ")|r"
		end
		row.name:SetText(text)
		local lit = entry.online and not entry.invited
		local dot = lit and (entry.user and K.green or K.gold) or K.muted
		row.dot:SetColorTexture(dot[1], dot[2], dot[3], lit and 1 or 0.4)
		if lit then
			UI.TintText(row.name, K.text)
		else
			UI.TintText(row.name, K.muted)
		end
		if entry.invited then
			row.tipTitle, row.tipBody = "Invited", "They have not answered yet."
		elseif lit and not entry.user then
			row.tipTitle, row.tipBody = "Online", "Persona has not heard from their game, so they may not have it installed."
		else
			row.tipTitle, row.tipBody = nil, nil
		end
		row:Show()
	end
	for i = #rows + 1, #window.members do
		window.members[i]:Hide()
	end
	window.roster:SetContentHeight(#rows * 22)

	pane.invite:SetShown(not guild)
	pane.invite:SetDisabled(not organizer)
	pane.event:ClearAllPoints()
	pane.event:SetPoint("LEFT", guild and pane.scene or pane.edit, "RIGHT", 6, 0)
	if guild then
		pane.edit:ClearAllPoints()
		pane.edit:SetPoint("LEFT", pane.event, "RIGHT", 6, 0)
	else
		pane.edit:ClearAllPoints()
		pane.edit:SetPoint("LEFT", pane.invite, "RIGHT", 6, 0)
	end
	pane.edit:SetDisabled(not organizer)
	pane.leave:SetShown(not guild)
end

local function build()
	window = UI.Dialog("PersonaCircles", "Circles", 600, 430)
	window.rows, window.members = {}, {}
	local body = window.body

	window.list = UI.ScrollArea(body)
	window.list:SetPoint("TOPLEFT", 0, 0)
	window.list:SetPoint("BOTTOMLEFT", 0, 32)
	window.list:SetWidth(LIST)
	window.new = UI.Button(body, "New circle", LIST, 24, newCircleMenu)
	window.new:SetPoint("BOTTOMLEFT", 0, 0)

	local rule = body:CreateTexture(nil, "ARTWORK")
	UI.Tint(rule, K.border, 1)
	rule:SetWidth(1)
	rule:SetPoint("TOPLEFT", LIST + 8, 0)
	rule:SetPoint("BOTTOMLEFT", LIST + 8, 0)

	window.empty = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
	window.empty:SetPoint("TOPLEFT", LIST + 20, -4)
	window.empty:SetPoint("RIGHT", 0, 0)
	window.empty:SetWordWrap(true)

	local pane = CreateFrame("Frame", nil, body)
	window.pane = pane
	pane:SetPoint("TOPLEFT", LIST + 20, 0)
	pane:SetPoint("BOTTOMRIGHT", 0, 0)
	pane.name = UI.Text(pane, "GameFontNormalLarge", "", K.gold)
	pane.name:SetPoint("TOPLEFT", 0, 0)
	pane.name:SetPoint("RIGHT", 0, 0)
	pane.name:SetWordWrap(false)
	pane.kind = UI.Text(pane, "GameFontHighlightSmall", "", K.muted)
	pane.kind:SetPoint("TOPLEFT", 0, -22)
	pane.kind:SetPoint("RIGHT", 0, 0)
	pane.kind:SetWordWrap(false)
	pane.desc = UI.Text(pane, "GameFontHighlightSmall", "", K.text)
	pane.desc:SetPoint("TOPLEFT", 0, -40)
	pane.desc:SetPoint("RIGHT", 0, 0)
	pane.desc:SetWordWrap(true)
	pane.desc:SetJustifyV("TOP")
	pane.desc:SetHeight(40)

	window.roster = UI.ScrollArea(pane)
	window.roster:SetPoint("TOPLEFT", 0, -88)
	window.roster:SetPoint("BOTTOMRIGHT", 0, 32)

	local function current()
		return C.Get(window.selected) or (C.Guild() and C.Guild().id == window.selected and C.Guild()) or nil
	end
	pane.scene = UI.Button(pane, "New scene", 96, 24, function()
		local circle = current()
		if circle then
			UI.SceneDialog(nil, { circle = circle, invite = C.SceneInvitees(circle) })
		end
	end)
	pane.scene:SetPoint("BOTTOMLEFT", 0, 0)
	UI.Tip(pane.scene, "A scene for this circle", "Starts a scene and invites the circle's members. For a guild, the members who are online with Persona.")
	pane.invite = UI.Button(pane, "Invite", 76, 24, function()
		local circle = current()
		if circle then
			UI.CircleInviteDialog(circle)
		end
	end)
	pane.invite:SetPoint("LEFT", pane.scene, "RIGHT", 6, 0)
	pane.edit = UI.Button(pane, "Edit", 66, 24, function()
		local circle = current()
		if circle then
			UI.CircleDialog(circle, circle.kind == "guild")
		end
	end)
	pane.edit:SetPoint("LEFT", pane.invite, "RIGHT", 6, 0)
	pane.event = UI.Button(pane, "Event", 66, 24, function()
		local circle = current()
		if circle then
			if ns.Events.CanCreate("c", circle) then
				UI.EventDialog(nil, "c", circle)
			else
				UI.Events()
			end
		end
	end)
	UI.Tip(pane.event, "Events", "Organizers set a date for the circle; everyone else sees what is planned.")
	pane.leave = UI.Button(pane, "Leave", 66, 24, function()
		local circle = current()
		if circle then
			UI.Confirm("Leave " .. F.Escape(circle.name) .. "? You would need a new invitation to come back.", "Leave", function()
				C.Leave(circle)
			end)
		end
	end)
	pane.leave:SetPoint("BOTTOMRIGHT", 0, 0)
end

-- Opens the circles window, on the given circle if any.
function UI.Circles(id)
	if not window then
		build()
	end
	if id then
		window.selected = id
	end
	window:Show()
	window:Raise()
	refresh()
end

-- True while an invitation to a circle is waiting for an answer.
function UI.CirclesWaiting()
	return next(ns.db.circleInvites) ~= nil
end

local queued = false
local function later()
	if queued or not window or not window:IsShown() then
		return
	end
	queued = true
	C_Timer.After(0.1, function()
		queued = false
		refresh()
	end)
end

ns:On("CIRCLE", later)
ns:On("CIRCLE_INVITES", later)
ns:On("CIRCLE_PRESENCE", later)
ns:On("PRESENCE", later)
ns:On("USER", later)
