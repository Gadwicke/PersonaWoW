-- Dialogs: scene details, invitations, export, the character manager and the
-- character card.

local _, ns = ...

local UI, Store, Chars, F = ns.UI, ns.Store, ns.Chars, ns.Format
local K = UI.COLOR

local function label(parent, text)
	return UI.Text(parent, "GameFontNormalSmall", text, K.muted)
end

-- ---------------------------------------------------------------------------
-- New scene / scene details
-- ---------------------------------------------------------------------------

local sceneDialog

-- Names for a sentence: "Mira, Tomas and 3 more".
local function nameList(ids, most)
	local names = {}
	for i = 1, math.min(#ids, most) do
		names[i] = F.Escape(ns.Short(ids[i]))
	end
	local text = table.concat(names, ", ")
	if #ids > most then
		text = text .. " and " .. (#ids - most) .. " more"
	end
	return text
end

-- `options` is for new scenes only: { invite = { ids }, from = scene, circle = circle }.
-- With `from` the new scene continues that one and its members are invited;
-- with `circle` it is started for that circle.
function UI.SceneDialog(scene, options)
	local d = sceneDialog
	if not d then
		d = UI.Dialog("PersonaSceneDialog", "New scene", 380, 280)
		sceneDialog = d
		local body = d.body

		local titleLabel = label(body, "Title")
		titleLabel:SetPoint("TOPLEFT", 0, 0)
		d.titleBox = UI.Input(body, 100, 24, "The Gilded Rose, at dusk")
		d.titleBox:SetPoint("TOPLEFT", 0, -16)
		d.titleBox:SetPoint("RIGHT", 0, 0)
		d.titleBox:SetMaxLetters(ns.LIMITS.title)

		local descLabel = label(body, "Description")
		descLabel:SetPoint("TOPLEFT", 0, -50)
		d.desc = UI.TextArea(body)
		d.desc:SetPoint("TOPLEFT", 0, -66)
		d.desc:SetPoint("RIGHT", 0, 0)
		d.desc:SetHeight(90)
		d.desc.box:SetMaxLetters(ns.LIMITS.desc)

		d.note = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.note:SetPoint("TOPLEFT", 0, -162)
		d.note:SetPoint("RIGHT", 0, 0)
		d.note:SetWordWrap(true)
		if d.note.SetMaxLines then
			d.note:SetMaxLines(2)
		end

		d.save = UI.Button(body, "Create", 110, 24, function()
			local title = ns.Trim(d.titleBox:GetText())
			if title == "" then
				d.titleBox:SetFocus()
				return
			end
			local desc = ns.Trim(d.desc.box:GetText())
			if d.scene then
				ns.Proto.SetDetails(d.scene, title, desc, nil)
			else
				local created = ns.Proto.CreateScene(title, desc, d.options)
				UI.Show()
				UI.Select(created.id)
			end
			d:Hide()
		end)
		d.save:SetPoint("BOTTOMRIGHT", 0, 0)
		d.titleBox:SetScript("OnEnterPressed", function()
			d.save:GetScript("OnClick")(d.save)
		end)
	end
	options = not scene and options or nil
	local invite = options and options.invite or {}
	local from = options and options.from
	d.scene, d.options = scene, options
	d.title:SetText(scene and "Scene details" or (from and "Spin off a scene" or "New scene"))
	d.save:SetLabel(scene and "Save" or "Create")
	d.titleBox:SetText(scene and scene.title or "")
	d.desc.box:SetText(scene and scene.desc or "")
	local note = ""
	if from then
		note = "Continues " .. F.Escape(from.title) .. "."
		if #invite > 0 then
			note = note .. " Invites " .. nameList(invite, 3) .. "."
		end
	elseif options and options.circle then
		note = "For " .. F.Escape(options.circle.name) .. "."
		if #invite > 0 then
			note = note .. " Invites " .. nameList(invite, 3) .. "."
		elseif options.circle.kind == "guild" then
			note = note .. " Nobody else in the guild is online with Persona right now."
		end
	elseif #invite > 0 then
		note = "Invites " .. nameList(invite, 3) .. "."
	end
	d.note:SetText(note)
	d:SetHeight(note ~= "" and 280 or 250)
	d:Show()
	d:Raise()
	d.titleBox:SetFocus()
end

-- Starts a scene that continues `scene`, inviting its current members.
function UI.SpinoffDialog(scene)
	UI.SceneDialog(nil, { from = scene, invite = ns.Proto.Others(scene) })
end

-- ---------------------------------------------------------------------------
-- Invite
-- ---------------------------------------------------------------------------

local inviteDialog

function UI.InviteDialog(scene)
	local d = inviteDialog
	if not d then
		d = UI.Dialog("PersonaInviteDialog", "Invite to scene", 340, 186)
		inviteDialog = d
		local body = d.body

		d.hint = UI.Text(body, "GameFontHighlightSmall",
			ns.regional and "Enter the character's full name (given name and family name). They need Persona installed."
			or "Enter a character name. They need Persona installed, and must be on your realm and faction.", K.muted)
		d.hint:SetPoint("TOPLEFT", 0, 0)
		d.hint:SetPoint("RIGHT", 0, 0)
		d.hint:SetWordWrap(true)

		d.nameBox = UI.Input(body, 100, 24, ns.regional and "Given name Family name" or "Character name")
		d.nameBox:SetPoint("TOPLEFT", 0, -40)
		d.nameBox:SetPoint("RIGHT", -84, 0)

		local function invite(name, exact)
			local full = exact and name or ns.CleanName(name)
			if not full then
				if ns.Trim(name or "") ~= "" then
					d.result:SetText("|cffe66666" .. (ns.regional and "Enter both names, for example: Mira Vale"
						or "That is not a character name.") .. "|r")
				end
				return
			end
			d.link:Hide()
			local ok, err, how = ns.Proto.Invite(d.scene, full)
			if ok and how == "own" then
				d.result:SetText("|cff73cc80Added " .. F.Escape(ns.Short(full))
					.. ".|r Your own characters need no invitation.")
				d.nameBox:SetText("")
			elseif ok then
				d.asked = full
				d.result:SetText("|cff73cc80Invited " .. F.Escape(ns.Short(full))
					.. ".|r They will see it when they are online.")
				d.nameBox:SetText("")
			else
				d.result:SetText("|cffe66666" .. err .. "|r")
			end
		end

		d.send = UI.Button(body, "Invite", 78, 24, function()
			invite(d.nameBox:GetText())
		end)
		d.send:SetPoint("LEFT", d.nameBox, "RIGHT", 6, 0)
		d.nameBox:SetScript("OnEnterPressed", function()
			invite(d.nameBox:GetText())
		end)

		d.target = UI.Button(body, "Invite my target", 130, 22, function()
			local id = UnitExists("target") and UnitIsPlayer("target") and ns.UnitId("target")
			if id then
				invite(id, true)
			else
				d.result:SetText("|cffe66666Target a player first.|r")
			end
		end)
		d.target:SetPoint("TOPLEFT", 0, -72)

		-- Offered when an invitation goes unanswered by someone who is online.
		d.link = UI.Button(body, "Whisper them a link", 150, 22, function()
			if d.asked and ns.Proto.SendLink(d.asked) then
				d.result:SetText("Sent " .. F.Escape(ns.Short(d.asked)) .. " a whisper saying where to get Persona.")
				d.link:Hide()
			end
		end)
		d.link:SetPoint("TOPRIGHT", 0, -72)
		d.link:Hide()
		UI.Tip(d.link, "Whisper a link", "Sends one ordinary whisper from you:\n\n\"" .. ns.Proto.LinkText() .. "\"")

		d.result = UI.Text(body, "GameFontHighlightSmall", "")
		d.result:SetPoint("BOTTOMLEFT", 0, 0)
		d.result:SetPoint("RIGHT", 0, 0)
		d.result:SetWordWrap(true)

		ns:On("INVITE_ANSWER", function(full, sceneId, answer)
			if not d:IsShown() or d.asked ~= full or not d.scene or d.scene.id ~= sceneId then
				return
			end
			local who = F.Escape(ns.Short(full))
			if answer == "offline" then
				d.result:SetText(who .. " is offline. The invitation will reach them when you are both online, if they have Persona.")
			elseif answer == "none" then
				d.result:SetText("No answer from " .. who .. ". They may not have Persona installed.")
				d.link:Show()
			end
		end)
	end
	d.scene, d.asked = scene, nil
	d.link:Hide()
	d.title:SetText("Invite to " .. F.Escape(scene.title))
	d.result:SetText("")
	d.nameBox:SetText("")
	d:Show()
	d:Raise()
	d.nameBox:SetFocus()
end

-- Invites without a dialog (from menus), reporting in the chat window.
function UI.InviteTo(scene, full)
	local ok, err, how = ns.Proto.Invite(scene, full)
	if ok and how == "own" then
		ns.Print("Added " .. F.Escape(ns.Short(full)) .. " to \"" .. F.Escape(scene.title) .. "\".")
	elseif ok then
		ns.Print("Invited " .. F.Escape(ns.Short(full)) .. " to \"" .. F.Escape(scene.title) .. "\".")
	else
		ns.Print(err)
	end
	return ok
end

-- A menu of the scenes, and unless `scenesOnly` the circles, someone can be
-- invited to.
function UI.InviteMenu(full, scenesOnly)
	local items = { { text = "Invite " .. F.Escape(ns.Short(full)) .. " to", title = true } }
	for _, scene in ipairs(ns.Proto.InviteTargets(full)) do
		local text = F.Escape(scene.title)
		if Store.State(scene, full) == "inv" then
			text = text .. "  |cff" .. F.C.muted .. "(invite again)|r"
		end
		items[#items + 1] = { text = text, func = function() UI.InviteTo(scene, full) end }
	end
	if #items > 1 then
		items[#items + 1] = { separator = true }
	end
	items[#items + 1] = { text = "A new scene...", func = function() UI.SceneDialog(nil, { invite = { full } }) end }
	if not scenesOnly and UI.CircleInviteItems then
		items[#items + 1] = { separator = true }
		items[#items + 1] = { text = "Circles", title = true }
		for _, item in ipairs(UI.CircleInviteItems(full)) do
			items[#items + 1] = item
		end
	end
	UI.ShowMenu(items)
end

-- ---------------------------------------------------------------------------
-- Export
-- ---------------------------------------------------------------------------

local exportDialog

function UI.ExportDialog(scene)
	local d = exportDialog
	if not d then
		d = UI.Dialog("PersonaExportDialog", "Export scene", 640, 470)
		exportDialog = d
		local body = d.body

		local function fill(kind)
			d.kind = kind
			d.plain:SetActive(kind == "text")
			d.html:SetActive(kind == "html")
			local text = kind == "html" and F.ExportHTML(d.scene) or F.ExportText(d.scene)
			d.area.box:SetText(text)
			d.area.scroll:SetVerticalScroll(0)
			d.area.box:SetFocus()
			d.area.box:HighlightText()
		end
		d.fill = fill

		d.plain = UI.Button(body, "Plain text", 90, 22, function() fill("text") end)
		d.plain:SetPoint("TOPLEFT", 0, 0)
		d.html = UI.Button(body, "HTML", 70, 22, function() fill("html") end)
		d.html:SetPoint("LEFT", d.plain, "RIGHT", 6, 0)

		d.hint = UI.Text(body, "GameFontHighlightSmall",
			"Press Ctrl+C to copy, then paste into a file. The in-character story is exported.", K.muted)
		d.hint:SetPoint("LEFT", d.html, "RIGHT", 12, 0)
		d.hint:SetPoint("RIGHT", 0, 0)

		d.area = UI.TextArea(body)
		d.area:SetPoint("TOPLEFT", 0, -30)
		d.area:SetPoint("BOTTOMRIGHT", 0, 0)
		d.area.box:SetMaxLetters(0)
	end
	d.scene = scene
	d.title:SetText("Export: " .. F.Escape(scene.title))
	d:Show()
	d:Raise()
	d.fill(d.kind or "text")
end

-- ---------------------------------------------------------------------------
-- Character card
-- ---------------------------------------------------------------------------

local card

local function hexOf(color)
	return string.format("%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

-- The body of the card as one string: fields, what they are doing now, then
-- the longer text.
local function cardText(profile, fallback)
	local lines = {}
	local gold, muted = hexOf(K.gold), hexOf(K.muted)
	if profile then
		for _, field in ipairs(profile.f or {}) do
			lines[#lines + 1] = "|cff" .. muted .. F.Escape(field[1]) .. "|r  " .. F.Escape(field[2])
		end
		local function section(title, text)
			if text then
				if #lines > 0 then
					lines[#lines + 1] = ""
				end
				lines[#lines + 1] = "|cff" .. gold .. title .. "|r"
				lines[#lines + 1] = F.Escape(text)
			end
		end
		section("Currently", profile.cu)
		section("Out of character", profile.co)
		section("About", profile.a)
	end
	if #lines == 0 and fallback and fallback ~= "" then
		lines[1] = F.Escape(fallback)
	end
	return table.concat(lines, "\n")
end

-- Shows who a post is from. The profile comes from the author's own client
-- (their Total RP 3 profile, or the character's "about" text) when they are
-- online; `scene` is the scene both of you are in.
function UI.ShowCard(scene, msg)
	local d = card
	if not d then
		d = UI.Dialog("PersonaCard", "Character", 380, 460)
		card = d
		local body = d.body
		d.iconBg = body:CreateTexture(nil, "BORDER")
		d.iconBg:SetSize(84, 84)
		d.iconBg:SetPoint("TOPLEFT", 0, 0)
		d.icon = body:CreateTexture(nil, "ARTWORK")
		d.icon:SetAllPoints(d.iconBg)
		d.initial = body:CreateFontString(nil, "OVERLAY", UI.Font("GameFontNormalHuge"))
		d.initial:SetPoint("CENTER", d.iconBg, "CENTER", 0, 0)
		d.name = UI.Text(body, "GameFontNormalLarge")
		d.name:SetPoint("TOPLEFT", d.iconBg, "TOPRIGHT", 12, -4)
		d.name:SetPoint("RIGHT", 0, 0)
		d.name:SetWordWrap(false)
		d.subtitle = UI.Text(body, "GameFontHighlightSmall", "")
		d.subtitle:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -5)
		d.subtitle:SetPoint("RIGHT", 0, 0)
		d.subtitle:SetWordWrap(true)
		if d.subtitle.SetMaxLines then
			d.subtitle:SetMaxLines(2)
		end
		d.player = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.player:SetPoint("TOPLEFT", d.subtitle, "BOTTOMLEFT", 0, -5)
		d.player:SetPoint("RIGHT", 0, 0)

		d.panel = UI.Panel(body, K.bg)
		d.panel:SetPoint("TOPLEFT", 0, -94)
		d.panel:SetPoint("BOTTOMRIGHT", 0, 30)
		d.scroll = UI.ScrollArea(d.panel)
		d.scroll:SetPoint("TOPLEFT", 8, -8)
		d.scroll:SetPoint("BOTTOMRIGHT", -8, 8)
		d.text = UI.Text(d.scroll.content, "GameFontHighlight", "")
		d.text:SetPoint("TOPLEFT", 0, 0)
		d.text:SetJustifyV("TOP")
		d.text:SetWordWrap(true)
		if d.text.SetSpacing then
			d.text:SetSpacing(3)
		end

		d.status = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.status:SetPoint("BOTTOMLEFT", 0, 5)
		d.status:SetPoint("RIGHT", -250, 0)
		d.status:SetWordWrap(false)
		d.invite = UI.Button(body, "Invite", 64, 22, function()
			if d.who then
				UI.InviteMenu(d.who)
			end
		end)
		UI.Tip(d.invite, "Invite to a scene", "Invite this player to another of your scenes, or to a new one.")
		d.trp = UI.Button(body, "Open Total RP 3 profile", 170, 22, function()
			if d.who and TRP3_API and TRP3_API.slash and TRP3_API.slash.openProfile then
				pcall(TRP3_API.slash.openProfile, d.who)
			end
		end)
		d.trp:SetPoint("BOTTOMRIGHT", 0, 0)

		function d.fill()
			local shown = d.msg
			if not shown then
				return
			end
			local profile, state = nil, "none"
			if shown.cn then
				profile, state = ns.Proto.Profile(d.scene, shown.a, shown.cn)
			end
			local fallback
			local current = d.scene and ns.Proto.CharOf(d.scene, shown.a)
			if current and current.name == shown.cn then
				fallback = current.bio
			end
			d.subtitle:SetText(profile and profile.t and F.Escape(profile.t) or "")
			local text = cardText(profile, fallback)
			local width = math.max(50, d.scroll:GetWidth())
			d.text:SetWidth(width)
			d.text:SetText(text)
			d.scroll:SetContentHeight(d.text:GetStringHeight() + 4)
			local who = F.Escape(ns.Short(shown.a))
			if state == "waiting" then
				d.status:SetText("Asking " .. who .. " for the profile...")
			elseif state == "offline" and text == "" then
				d.status:SetText("Profile shows when " .. who .. " is online.")
			elseif text == "" then
				d.status:SetText("No profile written.")
			else
				d.status:SetText("")
			end
		end
		ns:On("PROFILE", function(author, name)
			if d:IsShown() and d.msg and d.msg.a == author and d.msg.cn == name then
				d.fill()
			end
		end)
		ns:On("THEME", function()
			if d:IsShown() then
				d.fill()
			end
		end)
	end

	local name = msg.cn or ns.Short(msg.a)
	local color = msg.cn and (msg.cc or "c9a86a") or "b8b0a0"
	local r, g, b = UI.HexToRGB(color)
	d.who = msg.a
	d.msg, d.scene = msg, scene
	d.name:SetText(F.Escape(name))
	d.name:SetTextColor(r, g, b)
	d.player:SetText("Played by " .. F.Escape(ns.Short(msg.a)))
	local hasIcon = UI.SetPortrait(d.icon, msg)
	d.icon:SetShown(hasIcon)
	d.iconBg:SetColorTexture(r * 0.35, g * 0.35, b * 0.35, 1)
	d.initial:SetShown(not hasIcon)
	d.initial:SetText(UI.Initial(name))
	d.initial:SetTextColor(r, g, b)
	d.trp:SetShown(TRP3_API ~= nil and TRP3_API.slash ~= nil and TRP3_API.slash.openProfile ~= nil)
	d.invite:SetShown(not ns.Store.IsOwn(msg.a))
	d.invite:ClearAllPoints()
	if d.trp:IsShown() then
		d.invite:SetPoint("RIGHT", d.trp, "LEFT", -6, 0)
	else
		d.invite:SetPoint("BOTTOMRIGHT", 0, 0)
	end
	d:Show()
	d:Raise()
	d.scroll:SetVerticalScroll(0)
	d.fill()
end

-- ---------------------------------------------------------------------------
-- Character manager
-- ---------------------------------------------------------------------------

local manager

local function loadMacroIcons()
	local icons = {}
	if GetLooseMacroIcons then
		pcall(GetLooseMacroIcons, icons)
	end
	if GetMacroIcons then
		pcall(GetMacroIcons, icons)
	end
	return icons
end

-- Game art that can serve as a portrait. Total RP 3 ships a catalogue of the
-- client's larger images (the same one its own image browser uses); entries
-- this client does not have are dropped.
local function loadGameArt()
	local out = {}
	local resources = TRP3_API and TRP3_API.utils and TRP3_API.utils.resources
	if not resources or not resources.getImageList then
		return out
	end
	local ok, list = pcall(resources.getImageList, "")
	if not ok or type(list) ~= "table" then
		return out
	end
	for _, image in ipairs(list) do
		if type(image) == "table" and type(image.url) == "string" and #image.url < 140
			and (tonumber(image.width) or 0) > 0 and (tonumber(image.height) or 0) > 0
			and UI.IconExists(image.url) then
			out[#out + 1] = { url = image.url, w = image.width, h = image.height, key = image.url:lower() }
		end
	end
	return out
end

local function hasGameArt()
	local resources = TRP3_API and TRP3_API.utils and TRP3_API.utils.resources
	return resources ~= nil and resources.getImageList ~= nil
end

local function buildIconBrowser(d)
	local browser = UI.Panel(d, K.bg)
	browser:SetPoint("TOPLEFT", d.form, "TOPLEFT", 0, 0)
	browser:SetPoint("BOTTOMRIGHT", d.form, "BOTTOMRIGHT", 0, 0)
	browser:SetFrameLevel(d.form:GetFrameLevel() + 20)
	browser:EnableMouse(true)
	browser:Hide()

	local TOP = 38
	local GRID = {
		icons = { cols = 9, rows = 7, size = 36, gap = 4 },
		art = { cols = 4, rows = 3, size = 90, gap = 6 },
	}
	browser.mode = "icons"
	browser.page = 1
	browser.cells = { icons = {}, art = {} }

	local function choose(value)
		d.iconBox:SetText(tostring(value))
		d.updatePreview()
		browser:Hide()
	end

	for mode, grid in pairs(GRID) do
		for i = 1, grid.cols * grid.rows do
			local button = CreateFrame("Button", nil, browser)
			button:SetSize(grid.size, grid.size)
			local col, rowIndex = (i - 1) % grid.cols, math.floor((i - 1) / grid.cols)
			button:SetPoint("TOPLEFT", 10 + col * (grid.size + grid.gap), -TOP - rowIndex * (grid.size + grid.gap))
			if mode == "art" then
				button.bg = UI.Fill(button, K.panel)
			end
			button.tex = button:CreateTexture(nil, "ARTWORK")
			if mode == "icons" then
				button.tex:SetAllPoints()
			else
				button.tex:SetPoint("CENTER")
			end
			button.hl = button:CreateTexture(nil, "HIGHLIGHT")
			button.hl:SetAllPoints()
			button.hl:SetColorTexture(1, 1, 1, 0.12)
			button:SetScript("OnClick", function(self)
				if self.value then
					choose(self.value)
				end
			end)
			button:SetScript("OnEnter", function(self)
				if self.tip and GameTooltip then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:SetText(self.tip, 1, 1, 1)
					GameTooltip:Show()
				end
			end)
			button:SetScript("OnLeave", function()
				if GameTooltip then
					GameTooltip:Hide()
				end
			end)
			button:Hide()
			browser.cells[mode][i] = button
		end
	end

	local function entries()
		if browser.mode == "icons" then
			if not browser.icons then
				browser.icons = loadMacroIcons()
			end
			return browser.icons
		end
		if not browser.art then
			browser.art = loadGameArt()
		end
		local filter = ns.Trim(browser.filter:GetText()):lower()
		if filter == "" then
			return browser.art
		end
		if browser.filtered and browser.filteredFor == filter then
			return browser.filtered
		end
		local out = {}
		for _, image in ipairs(browser.art) do
			if image.key:find(filter, 1, true) then
				out[#out + 1] = image
			end
		end
		browser.filtered, browser.filteredFor = out, filter
		return out
	end

	local function show()
		local mode = browser.mode
		local grid = GRID[mode]
		local list = entries()
		local per = grid.cols * grid.rows
		local pages = math.max(1, math.ceil(#list / per))
		browser.page = math.max(1, math.min(pages, browser.page))
		for other, cells in pairs(browser.cells) do
			if other ~= mode then
				for _, button in ipairs(cells) do
					button:Hide()
				end
			end
		end
		for i, button in ipairs(browser.cells[mode]) do
			local entry = list[(browser.page - 1) * per + i]
			button:SetShown(entry ~= nil)
			if entry and mode == "icons" then
				button.value, button.tip = entry, nil
				button.tex:SetTexture(entry)
			elseif entry then
				button.value = entry.url .. "#" .. entry.w .. "x" .. entry.h
				button.tip = entry.url:gsub("^[Ii]nterface\\", "")
				local scale = (grid.size - 4) / math.max(entry.w, entry.h)
				button.tex:SetSize(math.max(4, entry.w * scale), math.max(4, entry.h * scale))
				button.tex:SetTexture(entry.url)
			end
		end
		browser.iconsTab:SetActive(mode == "icons")
		browser.artTab:SetActive(mode == "art")
		browser.filter:SetShown(mode == "art")
		if #list == 0 then
			browser.label:SetText(mode == "art" and "Nothing matches" or "No icons found")
		else
			browser.label:SetText("Page " .. browser.page .. " of " .. pages)
		end
	end
	browser.Refresh = show

	local function setMode(mode)
		browser.mode = mode
		browser.page = 1
		show()
	end
	browser.SetMode = setMode

	browser.iconsTab = UI.Button(browser, "Icons", 70, 22, function() setMode("icons") end)
	browser.iconsTab:SetPoint("TOPLEFT", 10, -8)
	browser.artTab = UI.Button(browser, "Game art", 80, 22, function() setMode("art") end)
	browser.artTab:SetPoint("LEFT", browser.iconsTab, "RIGHT", 4, 0)
	UI.Tip(browser.artTab, "Game art",
		"Larger pictures from the game's own files. Everyone already has them, so only the file's name is sent.")
	browser.filter = UI.Input(browser, 100, 22, "Search, e.g. portrait, loadscreen")
	browser.filter:SetPoint("LEFT", browser.artTab, "RIGHT", 10, 0)
	browser.filter:SetPoint("RIGHT", browser, "RIGHT", -10, 0)
	browser.filter:SetScript("OnTextChanged", function(self)
		if self.placeholder then
			self.placeholder:SetShown(self:GetText() == "")
		end
		if browser:IsShown() and browser.mode == "art" then
			browser.page = 1
			show()
		end
	end)

	browser.prev = UI.Button(browser, "<", 26, 22, function()
		browser.page = browser.page - 1
		show()
	end)
	browser.prev:SetPoint("BOTTOMLEFT", 10, 8)
	browser.next = UI.Button(browser, ">", 26, 22, function()
		browser.page = browser.page + 1
		show()
	end)
	browser.next:SetPoint("LEFT", browser.prev, "RIGHT", 6, 0)
	browser.label = UI.Text(browser, "GameFontHighlightSmall", "", K.muted)
	browser.label:SetPoint("LEFT", browser.next, "RIGHT", 10, 0)
	browser.cancel = UI.Button(browser, "Cancel", 70, 22, function()
		browser:Hide()
	end)
	browser.cancel:SetPoint("BOTTOMRIGHT", -10, 8)

	browser:EnableMouseWheel(true)
	browser:SetScript("OnMouseWheel", function(_, delta)
		browser.page = browser.page - delta
		show()
	end)
	browser:SetScript("OnShow", function()
		browser.artTab:SetShown(hasGameArt())
		if browser.mode == "art" and not hasGameArt() then
			browser.mode = "icons"
		end
		show()
	end)
	return browser
end

local function buildManager()
	local d = UI.Dialog("PersonaCharacters", "Characters", 640, 570)
	manager = d
	local body = d.body

	-- Left: the list.
	d.listPanel = UI.Panel(body, K.panel)
	d.listPanel:SetPoint("TOPLEFT", 0, 0)
	d.listPanel:SetPoint("BOTTOMLEFT", 0, 30)
	d.listPanel:SetWidth(190)
	d.list = UI.ScrollArea(d.listPanel)
	d.list:SetPoint("TOPLEFT", 1, -1)
	d.list:SetPoint("BOTTOMRIGHT", -1, 1)
	d.rows = {}

	d.add = UI.Button(body, "New character", 190, 24, function()
		d.edit(nil)
	end)
	d.add:SetPoint("BOTTOMLEFT", 0, 0)

	-- Right: the form.
	d.form = CreateFrame("Frame", nil, body)
	d.form:SetPoint("TOPLEFT", d.listPanel, "TOPRIGHT", 14, 0)
	d.form:SetPoint("BOTTOMRIGHT", 0, 0)
	local form = d.form

	d.intro = UI.Text(form, "GameFontHighlightSmall",
		"The first entry is you. If you use a roleplay profile addon its details are shown; otherwise fill them in here. "
		.. "Add extra characters and NPCs to post as someone else. They are shared by all characters on this account.",
		K.muted)
	d.intro:SetPoint("TOPLEFT", 0, 0)
	d.intro:SetPoint("RIGHT", 0, 0)
	d.intro:SetWordWrap(true)

	d.fields = CreateFrame("Frame", nil, form)
	d.fields:SetPoint("TOPLEFT", 0, -52)
	d.fields:SetPoint("BOTTOMRIGHT", 0, 0)
	local fields = d.fields

	local nameLabel = label(fields, "Name")
	nameLabel:SetPoint("TOPLEFT", 0, 0)
	d.nameBox = UI.Input(fields, 100, 24, "Character name")
	d.nameBox:SetPoint("TOPLEFT", 0, -16)
	d.nameBox:SetPoint("RIGHT", -110, 0)
	d.nameBox:SetMaxLetters(ns.LIMITS.name)

	d.npc = UI.Button(fields, "NPC", 100, 24, function(self)
		self:SetActive(not self.active)
	end)
	d.npc:SetPoint("LEFT", d.nameBox, "RIGHT", 10, 0)
	UI.Tip(d.npc, "NPC", "NPCs are listed in their own group when you choose who to post as.")

	local colorLabel = label(fields, "Colour")
	colorLabel:SetPoint("TOPLEFT", 0, -52)
	d.swatches = {}
	for i, hex in ipairs(Chars.PALETTE) do
		local swatch = CreateFrame("Button", nil, fields)
		swatch:SetSize(20, 20)
		swatch:SetPoint("TOPLEFT", (i - 1) * 24, -68)
		local r, g, b = UI.HexToRGB(hex)
		swatch.tex = swatch:CreateTexture(nil, "ARTWORK")
		swatch.tex:SetAllPoints()
		swatch.tex:SetColorTexture(r, g, b, 1)
		swatch:SetScript("OnClick", function()
			d.colorBox:SetText(hex)
			d.updatePreview()
		end)
		d.swatches[i] = swatch
	end
	d.colorBox = UI.Input(fields, 70, 22, "rrggbb")
	d.colorBox:SetPoint("TOPLEFT", #Chars.PALETTE * 24 + 6, -67)
	d.colorBox:SetMaxLetters(6)
	d.colorBox:SetScript("OnTextChanged", function(self)
		if self.placeholder then
			self.placeholder:SetShown(self:GetText() == "")
		end
		d.updatePreview()
	end)

	d.pick = UI.Button(fields, "Pick...", 56, 22, function()
		if not ColorPickerFrame then
			return
		end
		local r, g, b = UI.HexToRGB(Store.CleanColor(d.colorBox:GetText()) or "c9a86a")
		local function apply()
			local nr, ng, nb = ColorPickerFrame:GetColorRGB()
			d.colorBox:SetText(string.format("%02x%02x%02x", nr * 255, ng * 255, nb * 255))
			d.updatePreview()
		end
		if ColorPickerFrame.SetupColorPickerAndShow then
			pcall(ColorPickerFrame.SetupColorPickerAndShow, ColorPickerFrame,
				{ r = r, g = g, b = b, hasOpacity = false, swatchFunc = apply })
		else
			ColorPickerFrame.func = apply
			ColorPickerFrame.hasOpacity = false
			pcall(ColorPickerFrame.SetColorRGB, ColorPickerFrame, r, g, b)
			ColorPickerFrame:Show()
		end
	end)
	d.pick:SetPoint("LEFT", d.colorBox, "RIGHT", 6, 0)

	local iconLabel = label(fields, "Portrait")
	iconLabel:SetPoint("TOPLEFT", 0, -102)
	d.previewBg = fields:CreateTexture(nil, "BORDER")
	d.previewBg:SetSize(40, 40)
	d.previewBg:SetPoint("TOPLEFT", 0, -118)
	d.preview = fields:CreateTexture(nil, "ARTWORK")
	d.preview:SetAllPoints(d.previewBg)
	d.previewInitial = fields:CreateFontString(nil, "OVERLAY", UI.Font("GameFontNormalLarge"))
	d.previewInitial:SetPoint("CENTER", d.previewBg, "CENTER", 0, 0)
	d.iconBox = UI.Input(fields, 100, 24, "Icon or game art (optional)")
	d.iconBox:SetPoint("TOPLEFT", 50, -126)
	d.iconBox:SetPoint("RIGHT", -90, 0)
	d.iconBox:SetScript("OnTextChanged", function(self)
		if self.placeholder then
			self.placeholder:SetShown(self:GetText() == "")
		end
		d.updatePreview()
	end)
	d.browse = UI.Button(fields, "Browse...", 80, 24, function()
		d.browser:Show()
	end)
	d.browse:SetPoint("LEFT", d.iconBox, "RIGHT", 10, 0)

	-- The simple profile: a few short fields and a longer text.
	d.profileWidgets = {}
	local function field(key, text, placeholder, x, y, width, limit)
		local fieldLabel = label(fields, text)
		fieldLabel:SetPoint("TOPLEFT", x, y)
		local box = UI.Input(fields, width or 100, 24, placeholder)
		box:SetPoint("TOPLEFT", x, y - 16)
		if not width then
			box:SetPoint("RIGHT", 0, 0)
		end
		box:SetMaxLetters(limit or ns.LIMITS.field)
		d.profileWidgets[#d.profileWidgets + 1] = fieldLabel
		d.profileWidgets[#d.profileWidgets + 1] = box
		d.profileBoxes = d.profileBoxes or {}
		d.profileBoxes[key] = box
		return box
	end
	field("title", "Title", "For example: Captain of the Night Watch", 0, -170)
	field("race", "Race", "Race", 0, -214, 136)
	field("class", "Class or calling", "Class", 144, -214, 136)
	field("age", "Age", "Age", 288, -214)
	field("currently", "Currently", "What they are doing right now", 0, -258, nil, 200)

	local bioLabel = label(fields, "About")
	bioLabel:SetPoint("TOPLEFT", 0, -302)
	d.bio = UI.TextArea(fields)
	d.bio:SetPoint("TOPLEFT", 0, -318)
	d.bio:SetPoint("RIGHT", 0, 0)
	d.bio:SetPoint("BOTTOM", 0, 34)
	d.bio.box:SetMaxLetters(ns.LIMITS.bio)
	d.bioLabel = bioLabel
	d.profileWidgets[#d.profileWidgets + 1] = bioLabel
	d.profileWidgets[#d.profileWidgets + 1] = d.bio

	d.linkedNote = UI.Text(fields, "GameFontHighlightSmall", "", K.muted)
	d.linkedNote:SetPoint("TOPLEFT", 0, -176)
	d.linkedNote:SetPoint("RIGHT", 0, 0)
	d.linkedNote:SetWordWrap(true)
	d.linkedNote:SetJustifyV("TOP")
	d.linkedNote:Hide()

	local function readProfile()
		local profile = {}
		for _, key in ipairs(Chars.PROFILE_KEYS) do
			profile[key] = d.profileBoxes[key]:GetText()
		end
		return profile
	end

	d.save = UI.Button(fields, "Save", 100, 24, function()
		local name = ns.Trim(d.nameBox:GetText())
		if name == "" then
			d.nameBox:SetFocus()
			return
		end
		if d.current and d.current.linked then
			Chars.SetPortrait(d.current.linked, d.readIcon())
			if d.current.editable then
				Chars.SaveSelf({
					name = name,
					color = d.colorBox:GetText(),
					bio = d.bio.box:GetText(),
					profile = readProfile(),
				})
			end
			d.refresh()
			return
		end
		local char = d.current or {}
		char.name = name
		char.color = d.colorBox:GetText()
		char.icon = d.readIcon()
		char.bio = ns.Trim(d.bio.box:GetText())
		char.profile = readProfile()
		char.npc = d.npc.active
		d.current = Chars.Save(char)
		d.refresh()
	end)
	d.save:SetPoint("BOTTOMRIGHT", 0, 0)

	d.delete = UI.Button(fields, "Delete", 80, 24, function()
		local current = d.current
		if not current or not current.id then
			return
		end
		UI.Confirm("Delete " .. F.Escape(current.name) .. "?\n\nPosts already made as this character keep their name and colour.",
			"Delete", function()
				Chars.Delete(current.id)
				d.edit(false)
			end)
	end)
	d.delete:SetPoint("BOTTOMLEFT", 0, 0)
	d.delete.textColor = K.red

	function d.readIcon()
		local text = ns.Trim(d.iconBox:GetText())
		if text == "" then
			return nil
		end
		local number = tonumber(text)
		if number then
			return number
		end
		if not text:find("[\\/]") then
			text = "Interface\\Icons\\" .. text
		end
		return text
	end

	function d.updatePreview()
		local color = Store.CleanColor(d.colorBox:GetText()) or "c9a86a"
		local r, g, b = UI.HexToRGB(color)
		local name = ns.Trim(d.nameBox:GetText())
		local icon = Store.CleanIcon(d.readIcon())
		if not icon and d.current and d.current.linked then
			icon = d.current.baseIcon
		end
		if icon and not UI.IconExists(icon) then
			icon = nil
		end
		local hasIcon = UI.SetIcon(d.preview, icon)
		d.preview:SetShown(hasIcon)
		d.previewBg:SetColorTexture(r * 0.35, g * 0.35, b * 0.35, 1)
		d.previewInitial:SetShown(not hasIcon)
		d.previewInitial:SetText(UI.Initial(name ~= "" and name or "?"))
		d.previewInitial:SetTextColor(r, g, b)
	end

	-- char: a saved character, nil for a new one, false to show nothing.
	function d.edit(char)
		d.browser:Hide()
		if char == false then
			d.current = nil
			d.fields:Hide()
			d.refresh()
			return
		end
		d.current = char
		d.fields:Show()
		local linked = char and char.linked
		-- A linked entry is read-only apart from its portrait when a profile
		-- addon owns it; with no profile addon, "you" is edited right here.
		local locked = linked and not char.editable
		d.nameBox:SetText(char and char.name or "")
		d.colorBox:SetText(char and char.color or Chars.PALETTE[math.random(#Chars.PALETTE)])
		if d.nameBox.SetEnabled then
			d.nameBox:SetEnabled(not locked)
			d.colorBox:SetEnabled(not locked)
		end
		for _, swatch in ipairs(d.swatches) do
			swatch:SetShown(not locked)
		end
		d.pick:SetShown(not locked)
		d.npc:SetShown(not linked)
		for _, widget in ipairs(d.profileWidgets) do
			widget:SetShown(not locked)
		end
		d.linkedNote:SetShown(locked and true or false)
		if locked then
			local source = Chars.SourceName() or "your profile addon"
			d.linkedNote:SetText("This comes from " .. source .. ". Its name, colour and the details shown on its card are edited there."
				.. "\n\nThe portrait is Persona's own, so you can choose a larger picture here. Leave it empty to use the icon from "
				.. source .. ".")
		end
		local icon = char and char.icon
		if linked then
			icon = Chars.PortraitFor(linked)
		end
		if type(icon) == "string" then
			icon = icon:gsub("^[Ii]nterface\\[Ii][Cc][Oo][Nn][Ss]\\", "")
		end
		d.iconBox:SetText(icon and tostring(icon) or "")
		d.bio.box:SetText(char and char.bio or "")
		local profile = char and char.profile or {}
		for _, key in ipairs(Chars.PROFILE_KEYS) do
			d.profileBoxes[key]:SetText(profile[key] or "")
		end
		d.npc:SetActive(char and char.npc or false)
		d.delete:SetShown(char ~= nil and not linked)
		d.updatePreview()
		d.refresh()
		if not char then
			d.nameBox:SetFocus()
		end
	end

	-- Your Total RP 3 identities come first; only their portrait is editable.
	local function linkedEntries()
		local out = {}
		local default = Chars.DefaultIdentity()
		local own = not Chars.Source() and Chars.Self() or nil
		out[1] = {
			linked = Chars.DEFAULT, name = default.name, color = default.color, tag = "You",
			editable = not Chars.Source(),
			bio = own and own.bio or nil,
			profile = own and own.profile or nil,
		}
		for _, profile in ipairs(Chars.TRPProfiles()) do
			out[#out + 1] = { linked = profile.key, name = profile.name, color = profile.color, tag = "TRP" }
		end
		for _, entry in ipairs(out) do
			entry.baseIcon = Chars.BaseIcon(entry.linked)
		end
		return out
	end

	function d.refresh()
		local chars = linkedEntries()
		for _, char in ipairs(Chars.List()) do
			chars[#chars + 1] = char
		end
		for i, char in ipairs(chars) do
			local row = d.rows[i]
			if not row then
				row = CreateFrame("Button", nil, d.list.content)
				row:SetHeight(24)
				row.hl = UI.Fill(row, K.hover)
				row.label = UI.Text(row, "GameFontHighlightSmall")
				row.label:SetPoint("LEFT", 8, 0)
				row.tag = UI.Text(row, "GameFontDisableSmall", "NPC")
				row.tag:SetPoint("RIGHT", -8, 0)
				row:SetScript("OnClick", function(self)
					d.edit(self.char)
				end)
				d.rows[i] = row
			end
			row.char = char
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
			row:SetPoint("RIGHT", d.list.content, "RIGHT", 0, 0)
			row.label:SetText(F.Escape(char.name))
			row.label:SetTextColor(UI.HexToRGB(char.color))
			row.tag:SetText(char.tag or "NPC")
			row.tag:SetShown(char.npc or char.tag ~= nil)
			local current = d.current
			row.hl:SetShown(current ~= nil and current ~= false
				and ((char.linked ~= nil and current.linked == char.linked)
					or (char.id ~= nil and current.id == char.id)))
			row:Show()
		end
		for i = #chars + 1, #d.rows do
			d.rows[i]:Hide()
		end
		d.list:SetContentHeight(#chars * 24)
	end

	d.browser = buildIconBrowser(d)
	d.nameBox:HookScript("OnTextChanged", function()
		d.updatePreview()
	end)
	return d
end

function UI.CharacterManager()
	local d = manager or buildManager()
	d:Show()
	d:Raise()
	d.edit(false)
end
