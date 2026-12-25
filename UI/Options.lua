-- Options: theme, fonts, text size, background opacity, invitations and the tooltip badge.

local _, ns = ...
local UI, F = ns.UI, ns.Format
local K = UI.COLOR

local options, picker
local ROW = 30

-- ---------------------------------------------------------------------------
-- Font picker: a scrolling list in which every font is shown in itself.
-- Only the visible rows exist, so opening it does not load every font file.
-- ---------------------------------------------------------------------------

local VISIBLE = 14

local function pickerRefresh()
	local names = picker.names
	local maxOffset = math.max(0, #names - VISIBLE)
	picker.offset = math.max(0, math.min(maxOffset, picker.offset))
	for i = 1, VISIBLE do
		local row = picker.rows[i]
		local name = names[picker.offset + i]
		row.name = name
		row:SetShown(name ~= nil)
		if name then
			local path = name ~= picker.defaultLabel and UI.FontPath(name) or nil
			local ok = path and row.label:SetFont(path, 13, "")
			if not path or ok == false or not row.label:GetFont() then
				row.label:SetFontObject(UI.FontObject("GameFontHighlight"))
			end
			row.label:SetText(name)
			local current = (name == picker.defaultLabel and not picker.current) or name == picker.current
			if current then
				UI.TintText(row.label, K.gold)
			else
				UI.TintText(row.label, K.text)
			end
		end
	end
	picker.count:SetText(#names > VISIBLE and ((picker.offset + 1) .. "-" .. math.min(#names, picker.offset + VISIBLE) .. " of " .. #names .. "  (scroll)") or "")
end

function UI.FontPicker(title, current, defaultLabel, onPick)
	if not picker then
		picker = UI.Dialog("PersonaFontPicker", "Font", 300, 34 + VISIBLE * 24 + 34)
		picker:SetFrameStrata("FULLSCREEN_DIALOG")
		picker.rows = {}
		for i = 1, VISIBLE do
			local row = CreateFrame("Button", nil, picker.body)
			row:SetHeight(24)
			row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
			row:SetPoint("RIGHT", 0, 0)
			row.hl = UI.Fill(row, K.hover)
			row.hl:Hide()
			row.label = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlight"))
			row.label:SetPoint("LEFT", 8, 0)
			row.label:SetPoint("RIGHT", -8, 0)
			row.label:SetJustifyH("LEFT")
			row.label:SetWordWrap(false)
			row:SetScript("OnEnter", function(self) self.hl:Show() end)
			row:SetScript("OnLeave", function(self) self.hl:Hide() end)
			row:SetScript("OnClick", function(self)
				local name = self.name
				picker:Hide()
				if name and picker.onPick then
					picker.onPick(name ~= picker.defaultLabel and name or nil)
				end
			end)
			picker.rows[i] = row
		end
		picker.count = UI.Text(picker.body, "GameFontDisableSmall", "")
		picker.count:SetPoint("BOTTOMLEFT", 4, 2)
		picker:EnableMouseWheel(true)
		picker:SetScript("OnMouseWheel", function(_, delta)
			picker.offset = picker.offset - delta * 3
			pickerRefresh()
		end)
	end
	picker.title:SetText(title)
	picker.current, picker.defaultLabel, picker.onPick = current, defaultLabel, onPick
	picker.names = { defaultLabel }
	local at = 0
	for i, name in ipairs(UI.FontNames()) do
		picker.names[#picker.names + 1] = name
		if name == current then
			at = i
		end
	end
	picker.offset = math.max(0, at - 4)
	pickerRefresh()
	picker:Show()
	picker:Raise()
end

-- ---------------------------------------------------------------------------
-- The options window
-- ---------------------------------------------------------------------------

local function restyle()
	UI.ApplyTheme()
	if options then
		options:Refresh()
	end
end

local function fontRow(key, title, defaultLabel)
	return function()
		UI.FontPicker(title, ns.settings[key], defaultLabel, function(name)
			ns.settings[key] = name
			restyle()
		end)
	end
end

local function build()
	options = UI.Dialog("PersonaOptions", "Persona options", 430, 0)
	local body = options.body
	local y = 0
	local rows = {}

	local function heading(text)
		local fs = UI.Text(body, "GameFontNormalSmall", text, K.gold)
		fs:SetPoint("TOPLEFT", 0, -y - 4)
		y = y + 24
	end

	local function label(text)
		local fs = UI.Text(body, "GameFontHighlightSmall", text, K.text)
		fs:SetPoint("TOPLEFT", 0, -y - 6)
		return fs
	end

	-- A row whose value is shown on a wide button that opens a chooser.
	local function choice(key, text, onClick)
		label(text)
		local button = UI.Button(body, "", 220, 22, onClick)
		button:SetPoint("TOPRIGHT", 0, -y)
		button.label:SetWidth(208)
		button.label:SetWordWrap(false)
		rows[key] = button
		y = y + ROW
	end

	local function toggle(key, text, tipText, onChange)
		local fs = label(text)
		local button = UI.Button(body, "", 54, 22, function()
			ns.settings[key] = not ns.settings[key]
			if onChange then
				onChange()
			end
			options:Refresh()
		end)
		button:SetPoint("TOPRIGHT", 0, -y)
		if tipText then
			UI.Tip(button, text, tipText)
		end
		fs:SetPoint("RIGHT", button, "LEFT", -8, 0)
		fs:SetWordWrap(false)
		rows[key] = button
		y = y + ROW
	end

	local function stepper(key, text, low, high, step, suffix, onChange)
		label(text)
		local plus = UI.Button(body, "+", 24, 22, function()
			ns.settings[key] = math.min(high, (tonumber(ns.settings[key]) or high) + step)
			onChange()
		end)
		plus:SetPoint("TOPRIGHT", 0, -y)
		local value = UI.Text(body, "GameFontHighlightSmall", "", K.text)
		value:SetPoint("RIGHT", plus, "LEFT", 0, 0)
		value:SetWidth(56)
		value:SetJustifyH("CENTER")
		local minus = UI.Button(body, "-", 24, 22, function()
			ns.settings[key] = math.max(low, (tonumber(ns.settings[key]) or high) - step)
			onChange()
		end)
		minus:SetPoint("RIGHT", value, "LEFT", 0, 0)
		rows[key] = { value = value, suffix = suffix or "" }
		y = y + ROW
	end

	heading("APPEARANCE")
	choice("theme", "Theme", function()
		local items = {}
		for _, theme in ipairs(UI.THEMES) do
			items[#items + 1] = {
				text = theme.name,
				checked = theme.key == UI.ThemeKey(),
				func = function()
					ns.settings.theme = theme.key
					restyle()
				end,
			}
		end
		UI.ShowMenu(items)
	end)
	options.note = UI.Text(body, "GameFontDisableSmall", "")
	options.note:SetPoint("TOPLEFT", 0, -y + 2)
	options.note:SetPoint("RIGHT", 0, 0)
	options.note:SetWordWrap(true)
	y = y + 34
	toggle("classAccent", "Use my class colour as the accent", nil, restyle)
	stepper("opacity", "Window background opacity", 30, 100, 5, "%", restyle)

	heading("TEXT")
	stepper("fontSize", "Story text size", 10, 22, 1, "", restyle)
	toggle("fontOutline", "Outline story text", "Easier to read over a see-through window.", restyle)
	choice("fontMsg", "Story font", fontRow("fontMsg", "Story font", "Theme default"))
	choice("fontNarr", "Narration font", fontRow("fontNarr", "Narration font", "Italic (built in)"))
	choice("fontUI", "Interface font", fontRow("fontUI", "Interface font", "Theme default"))
	options.fontNote = UI.Text(body, "GameFontDisableSmall", "")
	options.fontNote:SetPoint("TOPLEFT", 0, -y + 2)
	options.fontNote:SetPoint("RIGHT", 0, 0)
	options.fontNote:SetWordWrap(true)
	y = y + 30

	heading("INVITATIONS")
	toggle("knownOnly", "Only from people I know",
		"When on, scene invitations are shown only if they come from a friend, a Battle.net friend, a guild member, someone in your group, or someone you already share a scene with. Invitations from players on your ignore list are never shown, whatever this is set to.",
		function()
			ns.Social.Forget()
		end)

	toggle("unitMenu", "Persona in right-click player menus",
		"Adds \"Invite to scene\" to the menu you get by right-clicking a player, a name in chat, or a group, friend or guild member.")

	heading("YOUR CHARACTERS")
	toggle("shareScenes", "Use my scenes on all my characters",
		"When on, a character of yours that is not in a scene can still read and write there, in place of one of your characters who is. The other members see the member character; this character's name is not shown to them. When off, such scenes can only be read.",
		function()
			ns:Fire("SCENE", UI.scene and UI.scene.id or nil)
			ns:Fire("PRESENCE", ns.me)
		end)

	heading("TOOLTIPS")
	toggle("badge", "Persona badge on player tooltips",
		"Marks other Persona users when you point at them, and lets them see the same about you. To find out, your game quietly asks theirs; people without the addon notice nothing. People you share a scene with are always marked.")

	local reset = UI.Button(body, "Reset appearance", 130, 22, function()
		local s = ns.settings
		s.theme, s.classAccent, s.opacity, s.fontSize = "persona", nil, 100, 13
		s.fontOutline, s.fontMsg, s.fontNarr, s.fontUI = nil, nil, nil, nil
		restyle()
	end)
	reset:SetPoint("TOPLEFT", 0, -y - 6)
	local layout = UI.Button(body, "Move strip and pop-up", 150, 22, function()
		options:Hide()
		SlashCmdList["PERSONA"]("edit")
	end)
	layout:SetPoint("TOPRIGHT", 0, -y - 6)
	UI.Tip(layout, "Edit Mode", "The minified strip and the notification pop-up are placed and configured in the game's Edit Mode.")
	y = y + 34

	options:SetHeight(y + 34 + 14)

	function options:Refresh()
		local s = ns.settings
		local theme = UI.theme or {}
		rows.theme:SetLabel(theme.name or "Persona")
		self.note:SetText(theme.note or "")
		rows.classAccent:SetLabel(s.classAccent and "On" or "Off")
		rows.classAccent:SetActive(s.classAccent and true or false)
		rows.fontOutline:SetLabel(s.fontOutline and "On" or "Off")
		rows.fontOutline:SetActive(s.fontOutline and true or false)
		rows.knownOnly:SetLabel(s.knownOnly and "On" or "Off")
		rows.knownOnly:SetActive(s.knownOnly and true or false)
		rows.unitMenu:SetLabel(s.unitMenu and "On" or "Off")
		rows.unitMenu:SetActive(s.unitMenu and true or false)
		rows.shareScenes:SetLabel(s.shareScenes and "On" or "Off")
		rows.shareScenes:SetActive(s.shareScenes and true or false)
		rows.badge:SetLabel(s.badge and "On" or "Off")
		rows.badge:SetActive(s.badge and true or false)
		rows.opacity.value:SetText((tonumber(s.opacity) or 100) .. "%")
		rows.fontSize.value:SetText(tostring(tonumber(s.fontSize) or 13))
		rows.fontMsg:SetLabel(s.fontMsg or "Theme default")
		rows.fontNarr:SetLabel(s.fontNarr or "Italic (built in)")
		rows.fontUI:SetLabel(s.fontUI or "Theme default")
		if UI.LSM then
			self.fontNote:SetText(#UI.FontNames() .. " fonts available through SharedMedia.")
		else
			self.fontNote:SetText("Only the game's own fonts are listed. Install SharedMedia (LibSharedMedia) to choose from more.")
		end
	end
end

function UI.Options()
	if not options then
		build()
	end
	if options:IsShown() then
		options:Hide()
		return
	end
	options:Refresh()
	options:Show()
	options:Raise()
end
