-- MessageList: a scrolling stream of messages, used once for the in-character
-- column and once for the out-of-character panel.
--
-- The list is anchored to the newest message. It shows the most recent page
-- and loads older pages as you scroll up, keeping your place.

local _, ns = ...

local UI, Store, F = ns.UI, ns.Store, ns.Format
local K = UI.COLOR

local PAGE = 60
local PORTRAIT = 30
local PAD = 8
local GAP = 8
local BLOCK_GAP = 4

local measure -- hidden font string for measuring names

local function nameWidth(text)
	if not measure then
		measure = UIParent:CreateFontString(nil, "ARTWORK")
		measure:SetFontObject(PersonaFontMsg)
		measure:Hide()
	end
	measure:SetText(text)
	return measure:GetStringWidth()
end

local function showHoverCard(owner, msg)
	GameTooltip:SetOwner(owner, "ANCHOR_TOPLEFT")
	local player = ns.Short(msg.a)
	if msg.m == "ic" and msg.cn then
		local r, g, b = UI.HexToRGB(msg.cc or "c9a86a")
		GameTooltip:AddLine(msg.cn, r, g, b)
		GameTooltip:AddLine("Played by " .. player, 0.85, 0.82, 0.75)
	else
		GameTooltip:AddLine(player, 1, 1, 1)
	end
	GameTooltip:AddLine(F.Date(msg.t, "%A, %d %B %Y, %H:%M"), 0.55, 0.52, 0.47)
	if msg.e then
		GameTooltip:AddLine("Edited " .. F.Date(msg.e, "%d %B %Y, %H:%M"), 0.55, 0.52, 0.47)
	end
	GameTooltip:Show()
end

local function createRow(list)
	local row = CreateFrame("Button", nil, list.content)
	row:RegisterForClicks("RightButtonUp")
	row.hl = UI.Fill(row, K.pageHover, 0.6)
	row.hl:Hide()

	row.portrait = row:CreateTexture(nil, "ARTWORK")
	row.portrait:SetSize(PORTRAIT, PORTRAIT)
	row.portrait:SetPoint("TOPLEFT", PAD, -3)
	row.initialBg = row:CreateTexture(nil, "BORDER")
	row.initialBg:SetAllPoints(row.portrait)
	row.initial = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormalLarge"))
	row.initial:SetPoint("CENTER", row.portrait, "CENTER", 0, 0)

	row.portraitButton = CreateFrame("Button", nil, row)
	row.portraitButton:SetAllPoints(row.portrait)
	row.portraitButton:SetScript("OnClick", function()
		if row.msg and list.onPortrait then
			list.onPortrait(row.msg)
		end
	end)

	row.text = row:CreateFontString(nil, "ARTWORK")
	row.text:SetFontObject(PersonaFontMsg)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	row.text:SetWordWrap(true)
	if row.text.SetNonSpaceWrap then
		row.text:SetNonSpaceWrap(true)
	end
	row.text:SetSpacing(3)
	row.blocks = {} -- narration and dialogue blocks of an in-character post

	row.breakText = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormal"))
	row.breakText:SetPoint("CENTER", 0, 0)
	row.breakText:SetText("*        *        *")
	UI.TintText(row.breakText, K.pageAccent, 0.8)
	row.breakLeft = row:CreateTexture(nil, "ARTWORK")
	UI.Tint(row.breakLeft, K.border, 1)
	row.breakLeft:SetHeight(1)
	row.breakLeft:SetPoint("LEFT", 40, 0)
	row.breakLeft:SetPoint("RIGHT", row.breakText, "LEFT", -16, 0)
	row.breakRight = row:CreateTexture(nil, "ARTWORK")
	UI.Tint(row.breakRight, K.border, 1)
	row.breakRight:SetHeight(1)
	row.breakRight:SetPoint("RIGHT", -40, 0)
	row.breakRight:SetPoint("LEFT", row.breakText, "RIGHT", 16, 0)

	-- Invisible hit area over the name, for the hover card.
	row.nameButton = CreateFrame("Button", nil, row)
	row.nameButton:RegisterForClicks("RightButtonUp")
	row.nameButton:SetPoint("TOPLEFT", row.text, "TOPLEFT", 0, 0)
	row.nameButton:SetScript("OnEnter", function(self)
		row.hl:Show()
		if row.msg then
			showHoverCard(self, row.msg)
		end
	end)
	row.nameButton:SetScript("OnLeave", function()
		row.hl:Hide()
		GameTooltip:Hide()
	end)

	row.status = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableSmall"))
	row.status:SetJustifyH("LEFT")
	row.retry = UI.Button(row, "Retry", 46, 16, function()
		if row.msg and list.onRetry then
			list.onRetry(row.msg)
		end
	end)
	row.retry:SetPoint("LEFT", row.status, "RIGHT", 8, 0)
	row.retry:Hide()

	local function context()
		if row.msg and list.onContext then
			list.onContext(row.msg)
		end
	end
	row:SetScript("OnClick", context)
	row.nameButton:SetScript("OnClick", context)
	row:SetScript("OnEnter", function()
		row.hl:Show()
	end)
	row:SetScript("OnLeave", function()
		row.hl:Hide()
	end)
	return row
end

-- Fills a row from a message and returns the row's height.
local function fillRow(list, row, msg, width, isLast)
	local state = ns.Proto.DeliveryState(msg)
	if state == "queued" and not isLast then
		state = nil -- only the newest undelivered post carries the note
	end
	local online = state == "failed" and ns.Proto.OnlineCount(list.scene) or 0
	local portrait = msg.m == "ic" and UI.PortraitSource(msg) or ""
	local signature = table.concat({ msg.id, msg.r or 0, state or "", width, online, msg.cn or "", list.fontSize or 0,
		portrait or "", list.portraitEpoch or 0 }, ":")
	row.msg = msg
	if row.signature == signature then
		return row.height
	end
	row.signature = signature

	local isIC = msg.m == "ic"
	local isBreak = isIC and F.IsBreak(msg)

	row.breakText:SetShown(isBreak)
	row.breakLeft:SetShown(isBreak)
	row.breakRight:SetShown(isBreak)
	row.text:SetShown(not isBreak)
	row.nameButton:SetShown(not isBreak)
	row.portraitButton:SetShown(isIC and not isBreak)

	local textLeft = isIC and (PAD + PORTRAIT + 10) or PAD
	local height
	local usedBlocks = 0

	if isBreak then
		row.portrait:Hide()
		row.initialBg:Hide()
		row.initial:Hide()
		height = 34
	else
		local name, color
		if isIC then
			name = msg.cn or ns.Short(msg.a)
			color = UI.PageColor(msg.cn and (msg.cc or "c9a86a") or F.C.name)
			local hasIcon = UI.SetPortrait(row.portrait, msg)
			row.portrait:SetShown(hasIcon)
			row.initialBg:SetShown(not hasIcon)
			row.initial:SetShown(not hasIcon)
			if not hasIcon then
				local r, g, b = UI.HexToRGB(color)
				row.initialBg:SetColorTexture(r * 0.35, g * 0.35, b * 0.35, 1)
				row.initial:SetText(UI.Initial(name))
				row.initial:SetTextColor(r, g, b)
			end
		else
			name = ns.Short(msg.a)
			color = UI.PageColor(ns.Chars.PlayerColor(msg.a))
			row.portrait:Hide()
			row.initialBg:Hide()
			row.initial:Hide()
		end

		local edited = msg.e and (" |cff" .. F.C.inkMuted .. "(edited)|r") or ""
		local text, blocks
		if isIC then
			-- The name gets its own line; narration and dialogue follow as
			-- separate blocks so the two never run together.
			text = "|cff" .. color .. F.Escape(name) .. "|r" .. edited
			blocks = F.Blocks(msg.x)
		else
			text = "|cff" .. color .. F.Escape(name) .. "|r  |cff" .. F.C.inkMuted .. F.Date(msg.t, "%H:%M") .. "|r\n"
				.. F.OOC(msg.x) .. edited
		end

		local textWidth = math.max(60, width - textLeft - PAD - 4)
		row.text:ClearAllPoints()
		row.text:SetPoint("TOPLEFT", row, "TOPLEFT", textLeft, -4)
		row.text:SetWidth(textWidth)
		row.text:SetText(text)
		local textHeight = row.text:GetStringHeight()
		row.nameButton:SetSize(math.min(textWidth, nameWidth(name) + 2), (list.fontSize or 13) + 4)

		if blocks then
			for i, block in ipairs(blocks) do
				local fs = row.blocks[i]
				if not fs then
					fs = row:CreateFontString(nil, "ARTWORK")
					fs:SetFontObject(PersonaFontMsg)
					fs:SetJustifyH("LEFT")
					fs:SetJustifyV("TOP")
					fs:SetWordWrap(true)
					if fs.SetNonSpaceWrap then
						fs:SetNonSpaceWrap(true)
					end
					fs:SetSpacing(3)
					row.blocks[i] = fs
				end
				fs:SetFontObject(block.narr and PersonaFontNarr or PersonaFontMsg)
				textHeight = textHeight + BLOCK_GAP
				fs:ClearAllPoints()
				fs:SetPoint("TOPLEFT", row, "TOPLEFT", textLeft, -4 - textHeight)
				fs:SetWidth(textWidth)
				fs:SetText(block.text)
				fs:Show()
				textHeight = textHeight + fs:GetStringHeight()
			end
			usedBlocks = #blocks
		end

		height = math.max(textHeight, isIC and PORTRAIT or 0) + 8
	end

	for i = usedBlocks + 1, #row.blocks do
		row.blocks[i]:Hide()
	end

	if state then
		local label
		if state == "sending" then
			label = "Sending..."
		elseif state == "failed" then
			label = "|cff" .. F.C.error .. "Failed to send|r"
		else
			label = "Saved. It will reach the others when one of them is online."
		end
		row.status:SetText(label)
		row.status:ClearAllPoints()
		row.status:SetPoint("TOPLEFT", row, "TOPLEFT", textLeft, -height + 2)
		row.status:Show()
		row.retry:SetShown(state == "failed")
		row.retry:SetDisabled(online == 0)
		height = height + 16
	else
		row.status:Hide()
		row.retry:Hide()
	end

	row.height = height
	row:SetHeight(height)
	return height
end

function UI.CreateMessageList(parent, mode)
	local list = CreateFrame("Frame", nil, parent)
	list.mode = mode
	list.limit = PAGE
	list.atBottom = true
	list.fromBottom = 0
	list.rows = {}
	UI.Glass(UI.Fill(list, K.page))
	UI.PageArt(list)

	local scroll = CreateFrame("ScrollFrame", nil, list)
	scroll:SetPoint("TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", -16, 0)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	list.scroll, list.content = scroll, content

	list.header = UI.Text(content, "GameFontDisableSmall")
	list.header:SetPoint("TOP", content, "TOP", 0, -8)
	list.header:SetJustifyH("CENTER")

	list.empty = UI.Text(list, "GameFontDisable")
	list.empty:SetPoint("CENTER", 0, 0)
	list.empty:SetJustifyH("CENTER")
	list.empty:Hide()

	-- Scrollbar: a gutter on the right with a handle to drag, and a button
	-- at each end that jumps to the start or the end of the scene.
	local BAR, END = 14, 16
	list.gutter = CreateFrame("Button", nil, list)
	list.gutter:SetPoint("TOPRIGHT", -1, -(END + 3))
	list.gutter:SetPoint("BOTTOMRIGHT", -1, END + 3)
	list.gutter:SetWidth(BAR)
	list.gutter:SetFrameLevel(scroll:GetFrameLevel() + 5)
	list.gutter.bg = list.gutter:CreateTexture(nil, "BACKGROUND")
	list.gutter.bg:SetPoint("TOP")
	list.gutter.bg:SetPoint("BOTTOM")
	list.gutter.bg:SetWidth(4)
	list.gutter.bg:SetColorTexture(0, 0, 0, 0.3)
	list.gutter:Hide()

	-- The handle is as wide as the gutter so it is easy to catch; the part
	-- that is drawn is narrower and brightens under the pointer.
	list.track = CreateFrame("Button", nil, list.gutter)
	list.track:SetWidth(BAR)
	list.track.tex = list.track:CreateTexture(nil, "ARTWORK")
	list.track.tex:SetPoint("TOP", 0, -1)
	list.track.tex:SetPoint("BOTTOM", 0, 1)
	list.track.tex:SetWidth(8)
	UI.Tint(list.track.tex, K.border, 1)
	list.track.glow = list.track:CreateTexture(nil, "OVERLAY")
	list.track.glow:SetAllPoints(list.track.tex)
	list.track.glow:SetColorTexture(1, 1, 1, 0.25)
	list.track.glow:Hide()

	local function endButton(texture, title, body, onClick)
		local button = CreateFrame("Button", nil, list)
		button:SetSize(BAR + 2, END)
		button:SetFrameLevel(scroll:GetFrameLevel() + 5)
		button.tex = button:CreateTexture(nil, "ARTWORK")
		-- The game's arrow art sits a little left of centre in its own texture.
		button.tex:SetSize(BAR + 2, END)
		button.tex:SetPoint("CENTER", 1.5, 0)
		button.tex:SetTexture(texture)
		button.tex:SetVertexColor(1, 1, 1, 0.75)
		button:SetScript("OnEnter", function(self)
			self.tex:SetVertexColor(1, 1, 1, 1)
		end)
		button:SetScript("OnLeave", function(self)
			self.tex:SetVertexColor(1, 1, 1, 0.75)
		end)
		button:SetScript("OnClick", onClick)
		UI.Tip(button, title, body)
		button:Hide()
		return button
	end
	list.toStart = endButton("Interface\\Buttons\\Arrow-Up-Up", "Jump to start",
		"Go to the first post of the scene.", function()
			list:ScrollToTop()
		end)
	list.toStart:SetPoint("TOPRIGHT", 0, -2)
	list.toEnd = endButton("Interface\\Buttons\\Arrow-Down-Up", "Jump to end",
		"Go to the newest post.", function()
			list:ScrollToBottom()
		end)
	list.toEnd:SetPoint("BOTTOMRIGHT", 0, 2)

	list.jump = UI.Button(list, "New posts below", 120, 20, function()
		list:ScrollToBottom()
	end)
	list.jump:SetPoint("BOTTOM", 0, 8)
	list.jump:SetFrameLevel(scroll:GetFrameLevel() + 10)
	list.jump:Hide()

	local function range()
		return math.max(0, (list.contentHeight or 0) - scroll:GetHeight())
	end

	local function hideBar()
		list.gutter:Hide()
		list.toStart:Hide()
		list.toEnd:Hide()
	end

	local function updateTrack()
		local total = list.contentHeight or 0
		local view = scroll:GetHeight()
		if total <= view + 1 or view <= 0 then
			hideBar()
			return
		end
		local room = math.max(1, list.gutter:GetHeight())
		local size = math.max(28, math.min(room, room * view / total))
		local offset = (room - size) * (scroll:GetVerticalScroll() / range())
		list.track:ClearAllPoints()
		list.track:SetPoint("TOP", list.gutter, "TOP", 0, -offset)
		list.track:SetHeight(size)
		list.trackRoom = room - size
		list.gutter:Show()
		list.toStart:Show()
		list.toEnd:Show()
	end

	function list:SetScene(scene)
		if self.scene ~= scene then
			self.scene = scene
			self.limit = PAGE
			self.atBottom = true
			self.fromBottom = 0
			for _, row in ipairs(self.rows) do
				row.signature = nil
			end
		end
		self:Refresh()
	end

	function list:ScrollToBottom()
		self.atBottom = true
		self.fromBottom = 0
		self.jump:Hide()
		self:Render()
	end

	-- Shows the whole scene from its first post.
	function list:ScrollToTop()
		local scene = self.scene
		if not scene then
			return
		end
		self.limit = math.max(self.limit or PAGE, #Store.List(scene, self.mode))
		self.atBottom = false
		self.fromBottom = math.huge
		self:Render()
		self.fromBottom = range()
	end

	function list:Render()
		self.dirty = false
		local scene = self.scene
		local width = scroll:GetWidth()
		if not scene or width < 80 then
			for _, row in ipairs(self.rows) do
				row:Hide()
			end
			self.header:SetText("")
			self.empty:Hide()
			hideBar()
			return
		end
		content:SetWidth(width)
		self.fontSize = ns.settings.fontSize

		local msgs = Store.List(scene, self.mode)
		local count = #msgs
		local first = math.max(1, count - self.limit + 1)
		self.first = first

		self.empty:SetShown(count == 0)
		if count == 0 then
			self.empty:SetText(self.mode == "ic" and "The page is blank.\nWrite the first post below."
				or "No out-of-character chat yet.")
			self.header:SetText("")
		elseif first == 1 then
			self.header:SetText(ns.Proto.Syncing(scene) and "Fetching scene history..." or "Beginning of scene history")
		else
			self.header:SetText("Scroll up for older posts")
		end

		local y = count > 0 and 28 or 0
		local used = 0
		for i = first, count do
			used = used + 1
			local row = self.rows[used]
			if not row then
				row = createRow(self)
				self.rows[used] = row
			end
			local height = fillRow(self, row, msgs[i], width, i == count)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			row:SetWidth(width)
			row:Show()
			y = y + height + GAP
		end
		for i = used + 1, #self.rows do
			self.rows[i]:Hide()
			self.rows[i].msg = nil
		end

		self.contentHeight = y + 4
		content:SetHeight(math.max(1, self.contentHeight))
		local max = range()
		local target = self.atBottom and max or math.max(0, math.min(max, max - self.fromBottom))
		scroll:SetVerticalScroll(target)
		updateTrack()
	end

	function list:Refresh()
		if self.dirty then
			return
		end
		self.dirty = true
		C_Timer.After(0, function()
			if self.dirty then
				self:Render()
			end
		end)
	end

	-- Called when a post arrives while the reader has scrolled up.
	function list:NoteNew()
		if not self.atBottom then
			self.jump:Show()
		end
	end

	function list:ScrollBy(delta)
		local max = range()
		local target = math.max(0, math.min(max, scroll:GetVerticalScroll() + delta))
		scroll:SetVerticalScroll(target)
		self.atBottom = target >= max - 1
		self.fromBottom = max - target
		if self.atBottom then
			self.jump:Hide()
		end
		updateTrack()
		if target <= 0 and delta < 0 and (self.first or 1) > 1 then
			-- Reached the top of what is loaded: bring in an older page.
			self.limit = self.limit + PAGE
			self:Render()
		end
	end

	-- Dragging the handle. The pointer's travel maps onto the scroll range;
	-- if an older page loads mid-drag the mapping starts again from there.
	local drag
	local function pointerY()
		local _, y = GetCursorPosition()
		return y / (list:GetEffectiveScale() or 1)
	end
	local function startDrag()
		drag = { y = pointerY(), scroll = scroll:GetVerticalScroll(), height = list.contentHeight }
	end
	list.track:SetScript("OnMouseDown", function(_, button)
		if button == nil or button == "LeftButton" then
			startDrag()
			list.track.glow:Show()
		end
	end)
	list.track:SetScript("OnMouseUp", function(self)
		drag = nil
		list.track.glow:SetShown(self.over or false)
	end)
	list.track:SetScript("OnEnter", function(self)
		self.over = true
		self.glow:Show()
	end)
	list.track:SetScript("OnLeave", function(self)
		self.over = false
		self.glow:SetShown(drag ~= nil)
	end)
	list.track:SetScript("OnHide", function()
		drag = nil
	end)
	list.track:SetScript("OnUpdate", function()
		if not drag then
			return
		end
		if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
			drag = nil
			list.track.glow:SetShown(list.track.over or false)
			return
		end
		local room = list.trackRoom or 0
		if room <= 0 then
			return
		end
		local moved = drag.y - pointerY()
		local target = drag.scroll + moved * range() / room
		local delta = target - scroll:GetVerticalScroll()
		if math.abs(delta) >= 0.5 then
			list:ScrollBy(delta)
			if list.contentHeight ~= drag.height then
				startDrag()
			end
		end
	end)
	-- Clicking the gutter above or below the handle moves by a screenful.
	list.gutter:SetScript("OnClick", function()
		local _, top = list.track:GetCenter()
		local y = pointerY()
		local page = scroll:GetHeight() * 0.9
		list:ScrollBy((top and y > top) and -page or page)
	end)
	list.gutter:EnableMouseWheel(true)
	list.gutter:SetScript("OnMouseWheel", function(_, delta)
		list:ScrollBy(-delta * 70)
	end)

	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		list:ScrollBy(-delta * 70)
	end)
	list:SetScript("OnSizeChanged", function()
		list:Refresh()
	end)
	list:SetScript("OnShow", function()
		list:Refresh()
	end)
	return list
end
