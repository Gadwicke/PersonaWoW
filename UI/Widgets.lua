-- Widgets: the small set of flat controls the rest of the UI is built from.
-- Everything is drawn with plain textures so it does not depend on any
-- particular Blizzard template being present in this client.

local _, ns = ...

local UI = {}
ns.UI = UI

UI.COLOR = {
	bg = { 0.066, 0.062, 0.058 },
	panel = { 0.095, 0.09, 0.084 },
	raised = { 0.14, 0.132, 0.122 },
	hover = { 0.2, 0.187, 0.168 },
	border = { 0.25, 0.23, 0.2 },
	gold = { 0.79, 0.66, 0.42 },
	blue = { 0.38, 0.69, 0.94 },
	text = { 0.9, 0.87, 0.8 },
	muted = { 0.52, 0.49, 0.44 },
	green = { 0.45, 0.8, 0.5 },
	red = { 0.9, 0.4, 0.4 },
	onAccent = { 0.08, 0.07, 0.06 }, -- text drawn on top of the accent colour
	buttonText = { 0.9, 0.87, 0.8 },
	-- The "page" is the surface the story is read and written on. Most
	-- themes leave it the same as the window; a parchment theme does not.
	page = { 0.066, 0.062, 0.058 },
	pageHover = { 0.14, 0.132, 0.122 },
	pageAccent = { 0.79, 0.66, 0.42 },
	pageMuted = { 0.52, 0.49, 0.44 },
}
local K = UI.COLOR

-- ---------------------------------------------------------------------------
-- Theme registry
-- ---------------------------------------------------------------------------
-- Every flat texture and coloured label remembers which palette entry it was
-- painted with. A theme changes the palette tables in place and then calls
-- UI.Repaint, which paints everything again.

local painted, inked, buttons = {}, {}, {}
local buttonPaint

function UI.Opacity()
	local value = tonumber(ns.settings and ns.settings.opacity) or 100
	return math.max(30, math.min(100, value)) / 100
end

-- See-through factor of a "glass" background: the opacity setting, and for
-- bars and side panels the theme's own panel alpha (which lets a textured
-- window background show through them).
local function glassAlpha(entry)
	if not entry.glass then
		return 1
	end
	local alpha = UI.Opacity()
	if entry.color == K.panel and UI.theme and UI.theme.panelAlpha then
		alpha = alpha * UI.theme.panelAlpha
	end
	return alpha
end

function UI.Tint(tex, color, alpha)
	local entry = painted[tex]
	if not entry then
		entry = {}
		painted[tex] = entry
	end
	entry.color, entry.alpha = color, alpha or 1
	tex:SetColorTexture(color[1], color[2], color[3], entry.alpha * glassAlpha(entry))
	return tex
end

-- Marks a background as one the "background opacity" setting applies to.
function UI.Glass(tex)
	local entry = painted[tex]
	if entry then
		entry.glass = true
		UI.Tint(tex, entry.color, entry.alpha)
	end
	return tex
end

function UI.TintText(fs, color, alpha)
	local entry = inked[fs]
	if not entry then
		entry = {}
		inked[fs] = entry
	end
	entry.color, entry.alpha = color, alpha or 1
	fs:SetTextColor(color[1], color[2], color[3], entry.alpha)
	return fs
end

function UI.Repaint()
	for tex, entry in pairs(painted) do
		local c = entry.color
		tex:SetColorTexture(c[1], c[2], c[3], entry.alpha * glassAlpha(entry))
	end
	for fs, entry in pairs(inked) do
		local c = entry.color
		fs:SetTextColor(c[1], c[2], c[3], entry.alpha)
	end
	for _, button in ipairs(buttons) do
		buttonPaint(button)
	end
end

-- ---------------------------------------------------------------------------
-- Fonts
-- ---------------------------------------------------------------------------

local messageFont = CreateFont("PersonaFontMsg")
local defaultPath = (ChatFontNormal and ChatFontNormal:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
messageFont:SetFont(defaultPath, 13, "")
messageFont:SetTextColor(0.95, 0.92, 0.85)

-- Narration is set in a real italic. WoW ships no italic face, so the addon
-- carries one (Liberation Sans Italic). A font file is only picked up when the
-- game starts, so until the first restart narration falls back to the regular
-- face and is told apart by colour alone.
local ITALIC_PATH = "Interface\\AddOns\\Persona\\Fonts\\LiberationSans-Italic.ttf"
local ITALIC_NAME = "Liberation Sans Italic"
local narrationFont = CreateFont("PersonaFontNarr")
narrationFont:SetFont(defaultPath, 13, "")
narrationFont:SetTextColor(0.72, 0.68, 0.58)

-- Fonts come from LibSharedMedia when it is installed (on its own or inside
-- another addon); otherwise only the game's own faces are offered.
local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
UI.LSM = LSM
local BUILTIN = {
	["Friz Quadrata TT"] = "Fonts\\FRIZQT__.TTF",
	["Arial Narrow"] = "Fonts\\ARIALN.TTF",
	["Morpheus"] = "Fonts\\MORPHEUS.TTF",
	["Skurri"] = "Fonts\\SKURRI.TTF",
	[ITALIC_NAME] = ITALIC_PATH,
}
if LSM then
	LSM:Register("font", ITALIC_NAME, ITALIC_PATH)
end

-- Sorted names of every font that can be chosen.
function UI.FontNames()
	local names = {}
	if LSM then
		for _, name in ipairs(LSM:List("font")) do
			names[#names + 1] = name
		end
	else
		for name in pairs(BUILTIN) do
			names[#names + 1] = name
		end
		table.sort(names)
	end
	return names
end

-- File path of a font by name, or nil when it is not installed.
function UI.FontPath(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return (LSM and LSM:Fetch("font", name, true)) or BUILTIN[name]
end

local function setFont(font, path, size, flags, fallback)
	local ok = font:SetFont(path, size, flags)
	if ok == false or not font:GetFont() then
		font:SetFont(fallback, size, flags)
		return false
	end
	return true
end

-- Labels and buttons use private copies of the game's fonts, so the interface
-- font can be changed without touching anything outside this addon. While no
-- interface font is chosen the copies simply mirror the game's (and so follow
-- whatever a UI pack has done to them).
local chrome = {}

function UI.Font(name)
	local own = "PersonaUI_" .. name
	if not chrome[name] then
		local source = _G[name] or GameFontHighlightSmall
		local font = CreateFont(own)
		font:CopyFontObject(source)
		chrome[name] = { font = font, source = source }
	end
	return own
end

function UI.FontObject(name)
	UI.Font(name)
	return chrome[name].font
end

function UI.ApplyFonts()
	local settings = ns.settings or {}
	local theme = UI.theme or {}
	local size = math.max(10, math.min(22, tonumber(settings.fontSize) or 13))
	local flags = settings.fontOutline and "OUTLINE" or ""

	local themeFont = UI.FontPath(theme.font) or theme.fontPath
	local path = UI.FontPath(settings.fontMsg) or themeFont or defaultPath
	setFont(messageFont, path, size, flags, defaultPath)
	UI.italicAvailable = setFont(narrationFont, UI.FontPath(settings.fontNarr) or ITALIC_PATH, size, flags, path)

	local interface = UI.FontPath(settings.fontUI) or themeFont
	for _, entry in pairs(chrome) do
		entry.font:CopyFontObject(entry.source)
		if interface then
			local _, fontSize, fontFlags = entry.source:GetFont()
			entry.font:SetFont(interface, fontSize or 12, fontFlags or "")
		end
	end
	-- Some themes set titles in a display face (the quest-title lettering).
	local title = chrome.GameFontNormalLarge
	if title and theme.titleFontPath and not UI.FontPath(settings.fontUI) then
		local _, fontSize, fontFlags = title.source:GetFont()
		setFont(title.font, theme.titleFontPath, (fontSize or 16) + 2, fontFlags or "", interface or select(1, title.source:GetFont()) or defaultPath)
	end
end
UI.ApplyFontSize = UI.ApplyFonts

-- ---------------------------------------------------------------------------
-- Primitives
-- ---------------------------------------------------------------------------

function UI.Fill(frame, color, alpha, layer)
	local tex = frame:CreateTexture(nil, layer or "BACKGROUND")
	tex:SetAllPoints(frame)
	return UI.Tint(tex, color, alpha)
end

function UI.Border(frame, color, alpha)
	color = color or K.border
	local edges = {}
	for i = 1, 4 do
		local tex = frame:CreateTexture(nil, "BORDER")
		edges[i] = UI.Tint(tex, color, alpha)
	end
	edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
	return edges
end

function UI.Panel(parent, color, alpha)
	local frame = CreateFrame("Frame", nil, parent)
	frame.bg = UI.Fill(frame, color or K.panel, alpha)
	frame.border = UI.Border(frame)
	return frame
end

function UI.Text(parent, font, text, color)
	local fs = parent:CreateFontString(nil, "ARTWORK", UI.Font(font or "GameFontHighlightSmall"))
	fs:SetJustifyH("LEFT")
	if color then
		UI.TintText(fs, color)
	end
	if text then
		fs:SetText(text)
	end
	return fs
end

function UI.Tip(frame, title, body)
	frame.tipTitle, frame.tipBody = title, body
	if frame.tipHooked then
		return
	end
	frame.tipHooked = true
	frame:HookScript("OnEnter", function(self)
		if not self.tipTitle then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(self.tipTitle, 1, 1, 1)
		if self.tipBody then
			GameTooltip:AddLine(self.tipBody, 0.8, 0.76, 0.68, true)
		end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

-- Sets a texture to an icon (a file id or a path). Returns false when unset.
-- A portrait is an icon (name, path or file id) or a piece of game art. Art
-- is rarely square, so its size travels with the path as "path#WxH" and the
-- portrait shows a square cut from it.
function UI.IconParts(icon)
	if type(icon) ~= "string" then
		return icon
	end
	local path, w, h = icon:match("^(.-)#(%d+)x(%d+)$")
	if path then
		return path, tonumber(w), tonumber(h)
	end
	return icon
end

local function drawIcon(texture, icon)
	local path, w, h = UI.IconParts(icon)
	texture:SetTexture(path)
	if w and h and w > 0 and h > 0 then
		if w > h then
			local slack = (1 - h / w) / 2
			texture:SetTexCoord(slack, 1 - slack, 0, 1)
		else
			-- Tall art usually has its subject in the upper half.
			local slack = 1 - w / h
			texture:SetTexCoord(0, 1, slack * 0.15, 1 - slack * 0.85)
		end
	else
		texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
end

function UI.SetIcon(texture, icon)
	if icon then
		drawIcon(texture, icon)
		return true
	end
	texture:SetTexture(nil)
	return false
end

-- ---------------------------------------------------------------------------
-- Portraits
-- ---------------------------------------------------------------------------
--
-- In order of preference:
--   1. the icon chosen for the character (Total RP 3 icon, or a Persona icon);
--   2. a live render of the player's face, which the game can only draw for
--      yourself and for people in your party or raid;
--   3. the stock portrait for the character's race and sex;
--   4. nothing, and the caller shows a coloured initial instead.

local unitCache

local function unitFor(id)
	if id == ns.me then
		return "player"
	end
	if not unitCache then
		unitCache = {}
		local prefix, count = "party", 4
		if IsInRaid and IsInRaid() then
			prefix, count = "raid", 40
		end
		for i = 1, count do
			local unit = prefix .. i
			if UnitExists(unit) then
				local unitId = ns.UnitId(unit)
				if unitId then
					unitCache[unitId] = unit
				end
			end
		end
	end
	return unitCache[id]
end

local RACE_NAMES = { scourge = "undead" }
local raceAtlasCache = {}

local function raceAtlas(race, sex)
	if not race or not (C_Texture and C_Texture.GetAtlasInfo) then
		return nil
	end
	local key = race .. (sex or 0)
	local cached = raceAtlasCache[key]
	if cached ~= nil then
		return cached or nil
	end
	local name = race:lower()
	name = RACE_NAMES[name] or name
	local gender = sex == 3 and "female" or "male"
	local found = false
	for _, prefix in ipairs({ "raceicon-sd-", "raceicon-", "raceicon128-" }) do
		local atlas = prefix .. name .. "-" .. gender
		if C_Texture.GetAtlasInfo(atlas) then
			found = atlas
			break
		end
	end
	raceAtlasCache[key] = found
	return found or nil
end

local iconExists
function UI.IconExists(icon)
	return iconExists(icon)
end

function iconExists(icon)
	if type(icon) == "number" then
		return true
	end
	if type(icon) ~= "string" then
		return false
	end
	icon = UI.IconParts(icon)
	if GetFileIDFromPath then
		local ok, id = pcall(GetFileIDFromPath, icon)
		if ok then
			return id ~= nil and id ~= 0
		end
	end
	return true
end

-- What SetPortrait would draw for a message, as a short string (nil = nothing).
-- Rows use this to notice when a better portrait becomes available.
function UI.PortraitSource(msg)
	if msg.ci and iconExists(msg.ci) then
		return "icon"
	end
	if msg.cu then
		local unit = unitFor(msg.a)
		if unit then
			return unit
		end
		if raceAtlas(msg.cr, msg.cs) then
			return "race"
		end
	end
	return nil
end

-- Draws the best available portrait for a message. Returns false if there is
-- none, in which case the texture is cleared.
function UI.SetPortrait(texture, msg)
	local source = UI.PortraitSource(msg)
	if source == "icon" then
		drawIcon(texture, msg.ci)
		return true
	elseif source == "race" then
		texture:SetTexCoord(0, 1, 0, 1)
		texture:SetAtlas(raceAtlas(msg.cr, msg.cs))
		return true
	elseif source then
		texture:SetTexCoord(0.06, 0.94, 0.06, 0.94)
		SetPortraitTexture(texture, source)
		return true
	end
	texture:SetTexture(nil)
	return false
end

local unitWatcher = CreateFrame("Frame")
unitWatcher:RegisterEvent("GROUP_ROSTER_UPDATE")
unitWatcher:RegisterEvent("UNIT_PORTRAIT_UPDATE")
unitWatcher:SetScript("OnEvent", function()
	unitCache = nil
	ns:Fire("PORTRAITS")
end)

function UI.HexToRGB(hex)
	if type(hex) ~= "string" or #hex ~= 6 then
		return 0.79, 0.66, 0.42
	end
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

-- First character of a name (UTF-8 aware), for portrait placeholders.
function UI.Initial(name)
	local first = name:match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
	if #first == 1 then
		first = first:upper()
	end
	return first
end

-- ---------------------------------------------------------------------------
-- Button
-- ---------------------------------------------------------------------------

-- Button art. A theme may ask for the game's own buttons instead of flat fills:
--   "classic": the red panel button, drawn from its texture in three slices;
--   "native":  whatever this client's standard button template draws (a copy of
--              the real widget sits just behind ours and mirrors its state).
local BTN = "Interface\\Buttons\\UI-Panel-Button-"
local BTN_COORD = { 0, 0.09375, 0.53125, 0.625, 0.6875 }
local nativeButtonsFailed = false

local function classicArt(button)
	if button.art then
		return button.art
	end
	local art = { slices = {} }
	local function slice(l, r)
		local tex = button:CreateTexture(nil, "BACKGROUND", nil, 2)
		tex:SetTexCoord(l, r, 0, BTN_COORD[5])
		art.slices[#art.slices + 1] = tex
		return tex
	end
	art.left = slice(BTN_COORD[1], BTN_COORD[2])
	art.left:SetPoint("TOPLEFT")
	art.left:SetPoint("BOTTOMLEFT")
	art.right = slice(BTN_COORD[3], BTN_COORD[4])
	art.right:SetPoint("TOPRIGHT")
	art.right:SetPoint("BOTTOMRIGHT")
	art.mid = slice(BTN_COORD[2], BTN_COORD[3])
	art.mid:SetPoint("TOPLEFT", art.left, "TOPRIGHT")
	art.mid:SetPoint("BOTTOMRIGHT", art.right, "BOTTOMLEFT")
	art.glow = button:CreateTexture(nil, "ARTWORK")
	art.glow:SetTexture(BTN .. "Highlight")
	art.glow:SetTexCoord(0, BTN_COORD[4], 0, BTN_COORD[5])
	art.glow:SetBlendMode("ADD")
	art.glow:SetAllPoints(button)
	button.art = art
	return art
end

local function nativeArt(button)
	if button.native ~= nil then
		return button.native
	end
	button.native = false
	if nativeButtonsFailed then
		return false
	end
	local ok, art = pcall(CreateFrame, "Button", nil, button, "UIPanelButtonTemplate")
	if not (ok and art) then
		nativeButtonsFailed = true
		return false
	end
	art:SetAllPoints(button)
	art:EnableMouse(false)
	art:SetText("")
	if art.Text then
		art.Text:SetText("")
	end
	button.native = art
	return art
end

-- Keeps the copied widget one level under our button, and our button clear of
-- its parent's own fills.
local function tuckBehind(art, owner)
	local parent = owner:GetParent()
	local floor = (parent and parent.GetFrameLevel and parent:GetFrameLevel() or 0) + 2
	if owner:GetFrameLevel() < floor then
		owner:SetFrameLevel(floor)
	end
	art:SetFrameLevel(owner:GetFrameLevel() - 1)
end

local function buttonStyle(self)
	local style = UI.theme and UI.theme.buttons
	if not style or self:GetWidth() < 20 then
		return nil
	end
	if style == "native" and not nativeArt(self) then
		style = "classic"
	end
	return style
end

function buttonPaint(self)
	local style = buttonStyle(self)
	local lit = self.over and not self.disabled
	local held = (self.active or self.down) and not self.disabled

	if self.art then
		for _, tex in ipairs(self.art.slices) do
			tex:SetShown(style == "classic")
		end
		self.art.glow:SetShown(style == "classic" and (lit or self.active) and true or false)
	end
	if self.native then
		self.native:SetShown(style == "native")
	end

	if style then
		self.bg:SetColorTexture(0, 0, 0, 0)
		if style == "classic" then
			local art = classicArt(self)
			local file = BTN .. (self.disabled and "Disabled" or held and "Down" or "Up")
			local cap = math.min(12, self:GetWidth() / 2)
			art.left:SetWidth(cap)
			art.right:SetWidth(cap)
			for _, tex in ipairs(art.slices) do
				tex:SetTexture(file)
				tex:Show()
			end
			art.glow:SetShown((lit or self.active) and true or false)
		else
			local art = self.native
			pcall(function()
				tuckBehind(art, self)
				art:SetEnabled(not self.disabled)
				art:SetButtonState(held and "PUSHED" or "NORMAL")
				if lit or self.active then
					art:LockHighlight()
				else
					art:UnlockHighlight()
				end
			end)
		end
		if self.disabled then
			self.label:SetTextColor(0.5, 0.5, 0.5)
		elseif lit and not self.active then
			self.label:SetTextColor(1, 1, 1)
		elseif self.active then
			self.label:SetTextColor(1, 0.95, 0.6)
		else
			local c = self.textColor or K.buttonText
			self.label:SetTextColor(c[1], c[2], c[3])
		end
		return
	end

	local color
	if self.disabled then
		color = K.panel
	elseif self.active then
		color = self.activeColor or K.gold
	elseif self.over then
		color = K.hover
	else
		color = K.raised
	end
	self.bg:SetColorTexture(color[1], color[2], color[3], 1)
	if self.disabled then
		self.label:SetTextColor(K.muted[1] * 0.7, K.muted[2] * 0.7, K.muted[3] * 0.7)
	elseif self.active then
		self.label:SetTextColor(K.onAccent[1], K.onAccent[2], K.onAccent[3])
	else
		local c = self.textColor or K.buttonText
		self.label:SetTextColor(c[1], c[2], c[3])
	end
end

local buttonMethods = {
	SetLabel = function(self, text)
		self.label:SetText(text)
	end,
	SetActive = function(self, active)
		self.active = active and true or false
		buttonPaint(self)
	end,
	SetDisabled = function(self, disabled)
		self.disabled = disabled and true or false
		buttonPaint(self)
	end,
	FitWidth = function(self, padding)
		self:SetWidth(math.ceil(self.label:GetStringWidth()) + (padding or 16))
	end,
}

function UI.Button(parent, text, width, height, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width or 80, height or 22)
	button.bg = UI.Fill(button, K.raised)
	button.label = UI.Text(button, "GameFontHighlightSmall", text)
	button.label:SetPoint("CENTER", 0, 0)
	button.label:SetJustifyH("CENTER")
	for name, fn in pairs(buttonMethods) do
		button[name] = fn
	end
	button:SetScript("OnEnter", function(self)
		self.over = true
		buttonPaint(self)
	end)
	button:SetScript("OnLeave", function(self)
		self.over = false
		buttonPaint(self)
	end)
	button:SetScript("OnMouseDown", function(self)
		self.down = true
		buttonPaint(self)
	end)
	button:SetScript("OnMouseUp", function(self)
		self.down = false
		buttonPaint(self)
	end)
	button:SetScript("OnSizeChanged", function(self)
		if UI.theme and UI.theme.buttons then
			buttonPaint(self)
		end
	end)
	button:SetScript("OnHide", function(self)
		self.over, self.down = false, false
	end)
	button:SetScript("OnClick", function(self, mouseButton)
		if self.disabled then
			return
		end
		if onClick then
			onClick(self, mouseButton)
		end
	end)
	buttons[#buttons + 1] = button
	buttonPaint(button)
	return button
end

-- ---------------------------------------------------------------------------
-- Single-line input
-- ---------------------------------------------------------------------------

function UI.Input(parent, width, height, placeholder)
	local box = CreateFrame("EditBox", nil, parent)
	box:SetSize(width or 160, height or 24)
	box:SetAutoFocus(false)
	box:SetFontObject(UI.FontObject("ChatFontNormal"))
	box:SetTextInsets(6, 6, 0, 0)
	box.bg = UI.Fill(box, K.bg)
	box.border = UI.Border(box)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	if placeholder then
		box.placeholder = UI.Text(box, "GameFontDisableSmall", placeholder)
		box.placeholder:SetPoint("LEFT", 7, 0)
		box:HookScript("OnTextChanged", function(self)
			self.placeholder:SetShown(self:GetText() == "")
		end)
	end
	return box
end

-- ---------------------------------------------------------------------------
-- Scroll area for simple lists
-- ---------------------------------------------------------------------------

function UI.ScrollArea(parent)
	local scroll = CreateFrame("ScrollFrame", nil, parent)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	scroll.content = content
	scroll.contentHeight = 1

	function scroll:Range()
		return math.max(0, self.contentHeight - self:GetHeight())
	end

	function scroll:SetContentHeight(height)
		self.contentHeight = math.max(1, height)
		content:SetHeight(self.contentHeight)
		content:SetWidth(math.max(1, self:GetWidth()))
		local range = self:Range()
		if self:GetVerticalScroll() > range then
			self:SetVerticalScroll(range)
		end
	end

	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local target = self:GetVerticalScroll() - delta * 40
		self:SetVerticalScroll(math.max(0, math.min(self:Range(), target)))
	end)
	scroll:SetScript("OnSizeChanged", function(self)
		content:SetWidth(math.max(1, self:GetWidth()))
	end)
	return scroll
end

-- ---------------------------------------------------------------------------
-- Context menu
-- ---------------------------------------------------------------------------

local menu, catcher
local ROW = 20

local function hideMenu()
	if menu then
		menu:Hide()
		catcher:Hide()
	end
end
UI.HideMenu = hideMenu

local function buildMenu()
	catcher = CreateFrame("Button", nil, UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN")
	catcher:RegisterForClicks("AnyUp")
	catcher:SetScript("OnClick", hideMenu)
	catcher:Hide()

	menu = CreateFrame("Frame", "PersonaMenu", UIParent)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	UI.Fill(menu, K.panel)
	menu.edges = UI.Border(menu, K.border)
	menu.rows = {}
	menu:Hide()
end

local function menuRow(index)
	local row = menu.rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, menu)
	row:SetHeight(ROW)
	row.hl = UI.Fill(row, K.hover)
	row.hl:Hide()
	row.label = UI.Text(row, "GameFontHighlightSmall")
	row.label:SetPoint("LEFT", 10, 0)
	row.rule = row:CreateTexture(nil, "ARTWORK")
	UI.Tint(row.rule, K.border, 1)
	row.rule:SetHeight(1)
	row.rule:SetPoint("LEFT", 6, 0)
	row.rule:SetPoint("RIGHT", -6, 0)
	row:SetScript("OnEnter", function(self)
		if self.item and self.item.func and not self.item.disabled then
			self.hl:Show()
		end
	end)
	row:SetScript("OnLeave", function(self)
		self.hl:Hide()
	end)
	row:SetScript("OnClick", function(self)
		local item = self.item
		if item and item.func and not item.disabled then
			hideMenu()
			item.func()
		end
	end)
	menu.rows[index] = row
	return row
end

-- items: { text, func, title, separator, disabled, color = "rrggbb", checked }
function UI.ShowMenu(items)
	if not menu then
		buildMenu()
	end
	if UI.Window and not menu.dressed then
		menu.dressed = true
		UI.Window(menu, menu.edges)
	end
	local width = 120
	for i, item in ipairs(items) do
		local row = menuRow(i)
		row.item = item
		row.hl:Hide()
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -(i - 1) * ROW - 4)
		row:SetPoint("RIGHT", menu, "RIGHT", -1, 0)
		row.rule:SetShown(item.separator and true or false)
		if item.separator then
			row.label:SetText("")
		else
			local text = item.text or ""
			if item.checked then
				text = text .. "  |cff" .. ns.Format.C.gold .. "*|r"
			end
			row.label:SetText(text)
			if item.title then
				UI.TintText(row.label, K.muted)
			elseif item.disabled then
				row.label:SetTextColor(K.muted[1] * 0.7, K.muted[2] * 0.7, K.muted[3] * 0.7)
			elseif item.color then
				row.label:SetTextColor(UI.HexToRGB(item.color))
			else
				UI.TintText(row.label, K.text)
			end
			width = math.max(width, row.label:GetStringWidth() + 28)
		end
		row:Show()
	end
	for i = #items + 1, #menu.rows do
		menu.rows[i]:Hide()
	end
	menu:SetSize(math.ceil(width), #items * ROW + 8)

	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 2, y / scale - 2)
	catcher:Show()
	menu:Show()
	menu:Raise()
end

-- ---------------------------------------------------------------------------
-- Dialog shell and confirmation
-- ---------------------------------------------------------------------------

-- A movable, titled dialog. The caller fills `dialog.body`.
function UI.Dialog(name, title, width, height)
	local dialog = CreateFrame("Frame", name, UIParent)
	dialog:SetSize(width, height)
	dialog:SetPoint("CENTER", 0, 40)
	dialog:SetFrameStrata("DIALOG")
	dialog:SetToplevel(true)
	dialog:EnableMouse(true)
	dialog:SetMovable(true)
	dialog:SetClampedToScreen(true)
	dialog:RegisterForDrag("LeftButton")
	dialog:SetScript("OnDragStart", dialog.StartMoving)
	dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
	UI.Fill(dialog, K.bg, 0.98)
	dialog.edges = UI.Border(dialog, K.border)
	if UI.Art then
		UI.Art(dialog, "window")
	end

	dialog.title = UI.Text(dialog, "GameFontNormal", title, K.gold)
	dialog.title:SetPoint("TOPLEFT", 12, -10)

	dialog.close = UI.Button(dialog, "x", 20, 20, function()
		dialog:Hide()
	end)
	dialog.close:SetPoint("TOPRIGHT", -6, -6)

	dialog.body = CreateFrame("Frame", nil, dialog)
	dialog.body:SetPoint("TOPLEFT", 12, -34)
	dialog.body:SetPoint("BOTTOMRIGHT", -12, 12)
	if UI.Window then
		UI.Window(dialog, dialog.edges, nil, { kind = "window", title = dialog.title, close = dialog.close,
			-- Under a native title bar our own title row is not needed.
			onTitled = function(chrome)
				dialog.body:SetPoint("TOPLEFT", 12, chrome and -12 or -34)
			end })
	end

	if name then
		tinsert(UISpecialFrames, name)
	end
	dialog:Hide()
	return dialog
end

local confirm

function UI.Confirm(text, yesLabel, onYes)
	if not confirm then
		confirm = UI.Dialog("PersonaConfirm", "Persona", 340, 130)
		confirm:SetFrameStrata("FULLSCREEN_DIALOG")
		confirm.text = UI.Text(confirm.body, "GameFontHighlight")
		confirm.text:SetPoint("TOPLEFT", 0, 0)
		confirm.text:SetPoint("TOPRIGHT", 0, 0)
		confirm.text:SetWordWrap(true)
		confirm.yes = UI.Button(confirm.body, "Yes", 100, 24, function()
			confirm:Hide()
			if confirm.onYes then
				confirm.onYes()
			end
		end)
		confirm.yes:SetPoint("BOTTOMRIGHT", confirm.body, "BOTTOM", -4, 0)
		confirm.no = UI.Button(confirm.body, "Cancel", 100, 24, function()
			confirm:Hide()
		end)
		confirm.no:SetPoint("BOTTOMLEFT", confirm.body, "BOTTOM", 4, 0)
	end
	confirm.text:SetText(text)
	confirm.yes:SetLabel(yesLabel or "Yes")
	confirm.onYes = onYes
	confirm:Show()
	confirm:Raise()
end

-- ---------------------------------------------------------------------------
-- Multi-line text area
-- ---------------------------------------------------------------------------

function UI.TextArea(parent, font)
	local holder = UI.Panel(parent, K.bg)
	local scroll = CreateFrame("ScrollFrame", nil, holder)
	scroll:SetPoint("TOPLEFT", 7, -6)
	scroll:SetPoint("BOTTOMRIGHT", -7, 6)
	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject(font or UI.FontObject("ChatFontNormal"))
	box:SetWidth(200)
	scroll:SetScrollChild(box)
	holder.box, holder.scroll = box, scroll

	local function maxScroll()
		return math.max(0, box:GetHeight() - scroll:GetHeight())
	end

	-- The box has to follow the viewport's width by hand. The size event can
	-- report a width one step behind while the window is being dragged
	-- narrower, which leaves the box wider than its viewport and the client
	-- then stops drawing it. So the width is taken from the event's own
	-- argument and checked again every frame.
	local function fit(width)
		width = math.max(20, math.floor(width or scroll:GetWidth() or 0))
		if math.abs(width - (holder.boxWidth or 0)) < 0.5 then
			return
		end
		holder.boxWidth = width
		box:SetWidth(width)
		if scroll.UpdateScrollChildRect then
			scroll:UpdateScrollChildRect()
		end
		if scroll.SetHorizontalScroll then
			scroll:SetHorizontalScroll(0)
		end
		if holder.onFit then
			holder.onFit(width)
		end
	end
	holder.Fit = fit
	scroll:SetScript("OnSizeChanged", function(_, width)
		fit(width)
	end)
	scroll:SetScript("OnUpdate", function()
		fit()
	end)
	scroll:SetScript("OnShow", function()
		holder.boxWidth = nil
		fit()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	-- Keep the caret in view while typing.
	box:SetScript("OnCursorChanged", function(_, _, y, _, height)
		local top = -y
		local view = scroll:GetHeight()
		local current = scroll:GetVerticalScroll()
		if top < current then
			scroll:SetVerticalScroll(math.max(0, top))
		elseif top + height > current + view then
			scroll:SetVerticalScroll(top + height - view)
		end
	end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local target = self:GetVerticalScroll() - delta * 36
		self:SetVerticalScroll(math.max(0, math.min(maxScroll(), target)))
	end)
	holder:EnableMouse(true)
	holder:SetScript("OnMouseDown", function()
		box:SetFocus()
	end)
	return holder
end
