-- Composer: the writing box pinned to the bottom of a scene.
-- One composer serves both streams; each stream keeps its own saved draft.

local _, ns = ...

local UI, Store, Chars, F = ns.UI, ns.Store, ns.Chars, ns.Format
local K = UI.COLOR

local MIN_EDIT, MAX_EDIT = 44, 170
local TOOLBAR, STATUS = 30, 20

-- Menu entries for choosing a character. onPick receives a character key.
function UI.CharItems(currentKey, onPick, noneLabel)
	local items = {}
	local default = Chars.DefaultIdentity()
	items[#items + 1] = {
		text = F.Escape(default.name) .. (Chars.HasTRP() and "  |cff" .. F.C.muted .. "(Total RP 3 profile)|r" or "  |cff" .. F.C.muted .. "(your character)|r"),
		color = default.color,
		checked = currentKey == Chars.DEFAULT,
		func = function() onPick(Chars.DEFAULT) end,
	}
	local npcs = {}
	for _, char in ipairs(Chars.List()) do
		local item = {
			text = F.Escape(char.name),
			color = char.color,
			checked = currentKey == char.id,
			func = function() onPick(char.id) end,
		}
		if char.npc then
			npcs[#npcs + 1] = item
		else
			items[#items + 1] = item
		end
	end
	local profiles = Chars.TRPProfiles()
	if #profiles > 0 then
		items[#items + 1] = { text = "Other Total RP 3 profiles", title = true }
		for _, profile in ipairs(profiles) do
			local key = profile.key
			items[#items + 1] = {
				text = F.Escape(profile.name),
				color = profile.color,
				checked = currentKey == key,
				func = function() onPick(key) end,
			}
		end
	end
	if #npcs > 0 then
		items[#items + 1] = { text = "NPCs", title = true }
		for _, item in ipairs(npcs) do
			items[#items + 1] = item
		end
	end
	items[#items + 1] = { separator = true }
	items[#items + 1] = {
		text = noneLabel or "No character",
		checked = currentKey == Chars.NONE,
		func = function() onPick(Chars.NONE) end,
	}
	return items
end

function UI.CreateComposer(parent)
	local c = CreateFrame("Frame", nil, parent)
	UI.Glass(UI.Fill(c, K.panel))
	UI.Art(c, "panel")
	local rule = c:CreateTexture(nil, "BORDER")
	UI.Tint(rule, K.border, 1)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT")
	rule:SetPoint("TOPRIGHT")

	c.dots = 1

	-- Toolbar -----------------------------------------------------------------

	c.ic = UI.Button(c, "In character", 92, 22, function()
		UI.SetMode("ic")
	end)
	c.ic:SetPoint("TOPLEFT", 8, -5)
	c.ooc = UI.Button(c, "Out of character", 112, 22, function()
		UI.SetMode("ooc")
	end)
	c.ooc:SetPoint("LEFT", c.ic, "RIGHT", 2, 0)
	c.ooc.activeColor = K.blue
	c.pip = c.ooc:CreateTexture(nil, "OVERLAY")
	c.pip:SetSize(7, 7)
	c.pip:SetPoint("TOPRIGHT", 2, 2)
	UI.Tint(c.pip, K.blue, 1)
	c.pip:Hide()

	c.char = UI.Button(c, "", 150, 22, function()
		local scene = UI.scene
		if not scene then
			return
		end
		local items = { { text = "Post as", title = true } }
		for _, item in ipairs(UI.CharItems(Chars.KeyFor(scene), function(key)
			ns.Proto.SetChar(scene, key)
		end, "No character (out of character only)")) do
			items[#items + 1] = item
		end
		items[#items + 1] = { text = "Manage characters...", func = UI.CharacterManager }
		UI.ShowMenu(items)
	end)
	c.char:SetPoint("LEFT", c.ooc, "RIGHT", 10, 0)
	UI.Tip(c.char, "Character", "Who your in-character posts are from in this scene.")

	local function insert(left, right)
		local box = c.area.box
		if c.disabled then
			return
		end
		local text = box:GetText()
		local pos = box:GetCursorPosition()
		box:SetText(text:sub(1, pos) .. left .. (right or "") .. text:sub(pos + 1))
		box:SetFocus()
		box:SetCursorPosition(pos + #left)
		c:SaveDraft()
	end

	local function linePrefix(prefix)
		local box = c.area.box
		local text = box:GetText()
		local pos = box:GetCursorPosition()
		local atLineStart = pos == 0 or text:sub(pos, pos) == "\n"
		insert((atLineStart and "" or "\n") .. prefix)
	end

	local formats = {
		{ "B", "Bold", "**bold**", function() insert("**", "**") end },
		{ "I", "Narration", "*Wrap narration in asterisks.* Dialogue stays outside.", function() insert("*", "*") end },
		{ "S", "Strikethrough", "~~struck~~", function() insert("~~", "~~") end },
		{ "<>", "Code", "`code`", function() insert("`", "`") end },
		{ ">", "Quote", "Start a line with > to quote.", function() linePrefix("> ") end, true },
		{ "#", "Heading", "Start a line with # for a heading.", function() linePrefix("# ") end, true },
		{ "***", "Scene break", "A post containing only *** becomes a divider.", function()
			if ns.Trim(c.area.box:GetText()) == "" then
				insert("***")
			end
		end, false, true },
	}
	c.formatButtons = {}
	local previous
	for _, spec in ipairs(formats) do
		local button = UI.Button(c, spec[1], spec[1] == "***" and 30 or 24, 22, spec[4])
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
		else
			button:SetPoint("LEFT", c.char, "RIGHT", 10, 0)
		end
		UI.Tip(button, spec[2], spec[3])
		button.oocOnly, button.icOnly = spec[5], spec[6]
		c.formatButtons[#c.formatButtons + 1] = button
		previous = button
	end

	c.send = UI.Button(c, "Send", 60, 22, function()
		c:Submit()
	end)
	c.send:SetPoint("TOPRIGHT", -8, -5)
	c.expand = UI.Button(c, "Expand", 62, 22, function()
		c:SetExpanded(not c.expanded)
	end)
	c.expand:SetPoint("RIGHT", c.send, "LEFT", -4, 0)
	UI.Tip(c.expand, "Expand", "Give the writing box the whole window for a long post. Escape collapses it.")

	-- Writing box -------------------------------------------------------------

	-- The writing box hangs below an invisible spacer as tall as the toolbar.
	-- When the toolbar gains a second row only the spacer's height changes;
	-- the box's own anchors are set once and never touched again.
	c.toolbarSpacer = CreateFrame("Frame", nil, c)
	c.toolbarSpacer:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
	c.toolbarSpacer:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
	c.toolbarSpacer:SetHeight(TOOLBAR)
	c.toolbarHeight = TOOLBAR

	c.area = UI.TextArea(c, PersonaFontMsg)
	c.area:SetPoint("TOPLEFT", c.toolbarSpacer, "BOTTOMLEFT", 8, 0)
	c.area:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -8, STATUS)
	local box = c.area.box
	box:SetMaxLetters(ns.LIMITS.chars)
	if box.SetAltArrowKeyMode then
		box:SetAltArrowKeyMode(false)
	end

	UI.Tint(c.area.bg, K.page)
	UI.PageArt(c.area)
	c.placeholder = UI.Text(c.area, nil, "", K.pageMuted)
	c.placeholder:SetFontObject(PersonaFontMsg)
	UI.TintText(c.placeholder, K.pageMuted)
	c.placeholder:SetPoint("TOPLEFT", c.area, "TOPLEFT", 8, -7)
	c.placeholder:SetJustifyH("LEFT")
	c.placeholder:SetWordWrap(false)

	c.measure = c:CreateFontString(nil, "ARTWORK")
	c.measure:SetFontObject(PersonaFontMsg)
	c.measure:SetJustifyH("LEFT")
	c.measure:SetWordWrap(true)
	c.measure:Hide()

	-- Status line -------------------------------------------------------------

	c.status = UI.Text(c, "GameFontHighlightSmall", "", K.muted)
	c.status:SetPoint("BOTTOMLEFT", 10, 5)
	c.count = UI.Text(c, "GameFontDisableSmall", "")
	c.count:SetPoint("BOTTOMRIGHT", -10, 5)
	c.status:SetPoint("RIGHT", c.count, "LEFT", -10, 0)
	c.status:SetWordWrap(false)

	-- Behaviour ---------------------------------------------------------------

	function c:DesiredHeight()
		local width = self.area.scroll:GetWidth()
		local textHeight = 0
		if width > 20 then
			self.measure:SetWidth(width)
			local text = box:GetText()
			if text:sub(-1) == "\n" then
				text = text .. " "
			end
			self.measure:SetText(text)
			textHeight = self.measure:GetStringHeight()
		end
		local edit = math.max(MIN_EDIT, math.min(MAX_EDIT, textHeight + 18))
		return (self.toolbarHeight or TOOLBAR) + edit + STATUS
	end

	-- Fits the toolbar to the composer's width. With room to spare everything
	-- sits on one row. When narrower, the formatting buttons drop to a second
	-- row; narrower still, the stream buttons shorten to "IC" and "OOC" and the
	-- character button gives up width.
	function c:LayoutToolbar()
		local width = self:GetWidth()
		if width < 50 then
			return
		end
		local visible, formatWidth = {}, 0
		for _, button in ipairs(self.formatButtons) do
			if button:IsShown() then
				visible[#visible + 1] = button
				formatWidth = formatWidth + button:GetWidth() + 2
			end
		end
		local right = 8 + 60 + 4 + 62 -- Send and Expand, with margins
		local charWanted = self.charWanted or 120
		local longModes = 8 + 92 + 2 + 112
		local shortModes = 8 + 40 + 2 + 48
		local twoRows = longModes + 10 + charWanted + 10 + formatWidth + 10 + right > width
		local compact = twoRows and (longModes + 10 + charWanted + 10 + right > width)
		local labelsChanged = compact ~= self.compact
		self.compact = compact

		self.ic:SetWidth(compact and 40 or 92)
		self.ooc:SetWidth(compact and 48 or 112)
		local modes = compact and shortModes or longModes
		local room = width - modes - 20 - right - (twoRows and 0 or (formatWidth + 10))
		local charWidth = math.max(50, math.min(charWanted, room))
		self.char:SetWidth(charWidth)
		self.char.label:SetWidth(charWidth - 8)

		local previous
		for _, button in ipairs(visible) do
			button:ClearAllPoints()
			if previous then
				button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
			elseif twoRows then
				button:SetPoint("TOPLEFT", self, "TOPLEFT", 8, -(TOOLBAR + 1))
			else
				button:SetPoint("LEFT", self.char, "RIGHT", 10, 0)
			end
			previous = button
		end

		local toolbar = twoRows and (TOOLBAR + 26) or TOOLBAR
		if toolbar ~= self.toolbarHeight then
			self.toolbarHeight = toolbar
			self.toolbarSpacer:SetHeight(toolbar)
			self:Resize()
		end
		if labelsChanged and not self.inUpdateModes then
			self:UpdateModes()
		end
	end

	function c:Resize()
		-- The hint is cut off at the edge of the writing box.
		self.area.Fit()
		local boxWidth = self.area.boxWidth or 0
		if boxWidth > 20 then
			self.placeholder:SetWidth(boxWidth)
		end
		local height = self:DesiredHeight()
		if self.expanded then
			height = math.max(height, parent:GetHeight() - 56)
		end
		if math.abs(height - (self.lastHeight or 0)) > 0.5 then
			self.lastHeight = height
			self:SetHeight(height)
		end
	end

	function c:SetExpanded(expanded)
		self.expanded = expanded and true or false
		self.expand:SetLabel(self.expanded and "Collapse" or "Expand")
		self:Resize()
		if UI.OnComposerExpanded then
			UI.OnComposerExpanded(self.expanded)
		end
		if self.expanded then
			box:SetFocus()
		end
	end

	function c:SaveDraft()
		local scene = UI.scene
		if not scene or self.editing or self.disabled then
			return
		end
		local drafts = ns.db.drafts[scene.id]
		if not drafts then
			drafts = {}
			ns.db.drafts[scene.id] = drafts
		end
		local text = box:GetText()
		drafts[UI.mode] = text ~= "" and text or nil
		self.draftAt = text ~= "" and GetTime() or nil
	end

	function c:UpdateCount()
		local text = box:GetText()
		if text == "" then
			self.count:SetText("")
			return
		end
		local _, continuation = text:gsub("[\128-\191]", "")
		local chars = #text - continuation
		local _, words = text:gsub("%S+", "")
		self.count:SetText(F.Number(words) .. (words == 1 and " word" or " words")
			.. (chars > ns.LIMITS.chars * 0.8 and ("   " .. F.Number(chars) .. " / " .. F.Number(ns.LIMITS.chars)) or ""))
	end

	function c:UpdateStatus()
		local scene = UI.scene
		if not scene or self.disabled then
			self.status:SetText("")
			return
		end
		if self.editing then
			self.status:SetText("|cff" .. F.C.gold .. "Editing your post.|r Enter saves, Escape cancels.")
			return
		end
		local typing = ns.Proto.TypingIn(scene, UI.mode)
		if #typing == 1 then
			self.status:SetText(F.Escape(typing[1]) .. " is typing" .. string.rep(".", self.dots))
			return
		elseif #typing == 2 then
			self.status:SetText(F.Escape(typing[1]) .. " and " .. F.Escape(typing[2]) .. " are typing" .. string.rep(".", self.dots))
			return
		elseif #typing > 2 then
			self.status:SetText("Several people are typing" .. string.rep(".", self.dots))
			return
		end
		local now = GetTime()
		if self.draftAt and now - self.draftAt > 0.6 and now - self.draftAt < 3.5 then
			self.status:SetText("Draft saved")
			return
		end
		if UI.mode == "ic" then
			local turn = ns.Proto.Turn(scene)
			if turn == Store.Me(scene) then
				self.status:SetText("|cff" .. F.C.gold .. "Your turn to post|r")
				return
			elseif turn then
				local char = ns.Proto.CharOf(scene, turn)
				self.status:SetText("Waiting on " .. F.Escape(char and char.name or ns.Short(turn)))
				return
			end
		end
		self.status:SetText("")
	end

	-- Mode buttons: which stream is active, the OOC unread pip, and typing
	-- dots when someone is typing in the stream you are not looking at.
	function c:UpdateModes()
		local scene = UI.scene
		self.ic:SetActive(UI.mode == "ic")
		self.ooc:SetActive(UI.mode == "ooc")
		for _, button in ipairs(self.formatButtons) do
			button:SetShown(not (button.oocOnly and UI.mode ~= "ooc") and not (button.icOnly and UI.mode ~= "ic"))
		end
		self.inUpdateModes = true
		self:LayoutToolbar()
		self.inUpdateModes = false
		local icLabel, oocLabel = "In character", "Out of character"
		if self.compact then
			icLabel, oocLabel = "IC", "OOC"
		end
		local unread = false
		if scene then
			local dots = string.rep(".", self.dots)
			if UI.mode == "ic" and #ns.Proto.TypingIn(scene, "ooc") > 0 then
				oocLabel = "OOC " .. dots
			elseif UI.mode == "ooc" and #ns.Proto.TypingIn(scene, "ic") > 0 then
				icLabel = "IC " .. dots
			end
			unread = UI.mode == "ic" and Store.Unread(scene, "ooc") > 0
		end
		self.ic:SetLabel(icLabel)
		self.ooc:SetLabel(oocLabel)
		self.pip:SetShown(unread)
	end

	function c:UpdateChar()
		local scene = UI.scene
		if not scene then
			self.char:SetLabel("")
			return
		end
		local identity = Chars.Resolve(Chars.KeyFor(scene))
		if identity then
			self.char:SetLabel("as |cff" .. identity.color .. F.Escape(identity.name) .. "|r")
		else
			self.char:SetLabel("No character")
		end
		self.char.label:SetWidth(0) -- measure the label unconstrained
		self.charWanted = math.max(90, math.min(220, math.ceil(self.char.label:GetStringWidth()) + 20))
		self:LayoutToolbar()
		self:UpdatePlaceholder()
	end

	function c:UpdatePlaceholder()
		local scene = UI.scene
		local text = ""
		if not scene then
			text = ""
		elseif Store.Mine(scene) ~= "in" and ns.Proto.CanJoinOwn(scene) then
			text = "Reading as " .. ns.Short(ns.me) .. ". To write here, choose \"Join as "
				.. ns.Short(ns.me) .. "\" in the scene menu."
		elseif Store.Mine(scene) == nil then
			text = "This character is not in this scene."
		elseif Store.Mine(scene) ~= "in" then
			text = "You are no longer in this scene."
		elseif scene.archived then
			text = "This scene is archived."
		elseif UI.mode == "ooc" then
			text = "Out-of-character chat. Enter sends."
		else
			local identity = Chars.Resolve(Chars.KeyFor(scene))
			text = "Write as " .. (identity and identity.name or "yourself")
				.. ". *Narration* in asterisks. Enter sends."
		end
		self.placeholder:SetText(text)
		self.placeholder:SetShown(box:GetText() == "")
	end

	-- Loads the draft for the current scene and stream.
	function c:Load()
		self.editing = nil
		local scene = UI.scene
		local writable = scene ~= nil and Store.Mine(scene) == "in" and not scene.archived
		self.disabled = not writable
		if box.SetEnabled then
			box:SetEnabled(writable)
		end
		if not writable then
			box:ClearFocus()
		end
		self.send:SetDisabled(not writable)
		self.expand:SetDisabled(not writable)
		self.char:SetDisabled(not writable)
		local draft = ""
		if writable then
			local drafts = ns.db.drafts[scene.id]
			draft = drafts and drafts[UI.mode] or ""
		end
		self.draftAt = nil
		box:SetText(draft)
		box:SetCursorPosition(#draft)
		if self.expanded and not writable then
			self:SetExpanded(false)
		end
		self:UpdateModes()
		self:UpdateChar()
		self:UpdateCount()
		self:UpdateStatus()
		self:Resize()
	end

	-- Called when the scene changes under us (someone joined, it was archived).
	-- Only reloads the box when it has to, so typing is never interrupted.
	function c:Recheck()
		local scene = UI.scene
		local writable = scene ~= nil and Store.Mine(scene) == "in" and not scene.archived
		if writable == (self.disabled and true or false) then
			self:Load()
		else
			self:UpdatePlaceholder()
		end
	end

	function c:BeginEdit(msg)
		local scene = UI.scene
		if not scene or self.disabled or msg.a ~= Store.Me(scene) or msg.d then
			return
		end
		if self.editing then
			self:EndEdit()
		end
		if UI.mode ~= msg.m then
			UI.SetMode(msg.m)
		end
		self.editing = { id = msg.id, stash = box:GetText(), original = msg.x }
		box:SetText(msg.x)
		box:SetFocus()
		box:SetCursorPosition(#msg.x)
		self:UpdateStatus()
	end

	function c:EndEdit()
		local editing = self.editing
		if not editing then
			return
		end
		self.editing = nil
		box:SetText(editing.stash or "")
		self:UpdateStatus()
	end

	function c:Submit()
		local scene = UI.scene
		if not scene or self.disabled then
			return
		end
		local text = ns.Clip(ns.Trim(box:GetText()), ns.LIMITS.text)
		if self.editing then
			local editing = self.editing
			if text ~= "" and text ~= editing.original then
				ns.Proto.Edit(scene, editing.id, text)
			end
			self:EndEdit()
			return
		end
		if text == "" then
			return
		end
		local mode = UI.mode
		ns.Proto.Post(scene, mode, text, Chars.KeyFor(scene))
		local drafts = ns.db.drafts[scene.id]
		if drafts then
			drafts[mode] = nil
		end
		self.draftAt = nil
		box:SetText("")
		if self.expanded then
			self:SetExpanded(false)
		end
		if UI.OnPosted then
			UI.OnPosted(mode)
		end
	end

	function c:Focus()
		if not self.disabled then
			box:SetFocus()
		end
	end

	box:SetScript("OnTextChanged", function(self, userInput)
		c.placeholder:SetShown(self:GetText() == "")
		c:Resize()
		c:UpdateCount()
		if userInput then
			c:SaveDraft()
			local scene = UI.scene
			if scene and not c.editing and self:GetText() ~= "" then
				ns.Proto.SendTyping(scene, UI.mode)
			end
		end
	end)

	box:SetScript("OnEnterPressed", function(self)
		if IsShiftKeyDown() or IsControlKeyDown() then
			self:Insert("\n")
		else
			c:Submit()
		end
	end)

	box:SetScript("OnEscapePressed", function(self)
		if c.expanded then
			c:SetExpanded(false)
		elseif c.editing then
			c:EndEdit()
		else
			self:ClearFocus()
		end
	end)

	-- Up arrow on an empty draft edits your last post in this stream.
	if box:HasScript("OnArrowPressed") then
		box:SetScript("OnArrowPressed", function(self, key)
			if key == "UP" and self:GetText() == "" and not c.editing and UI.scene then
				local last = Store.LastOwn(UI.scene, UI.mode)
				if last then
					c:BeginEdit(last)
				end
			end
		end)
	end

	c.area.onFit = function()
		c:Resize()
	end
	c:SetScript("OnSizeChanged", function()
		c:LayoutToolbar()
	end)
	c.char.label:SetWordWrap(false)

	return c
end
