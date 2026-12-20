-- Themes: palettes that restyle every Persona window, chosen in the options.
-- A theme only supplies colours, an optional font and a frame style; the
-- widgets repaint themselves from the shared palette (see Widgets.lua).

local _, ns = ...
local UI, F = ns.UI, ns.Format
local K = UI.COLOR

local FRIZ = "Fonts\\FRIZQT__.TTF"
local MORPHEUS = "Fonts\\MORPHEUS.TTF"

-- The quest parchment, and the ink colours that read on it.
-- (The file is a sheet of several page colours; the coordinates cut out the
-- parchment one, for clients where the atlas name is not found.)
local PARCHMENT = { atlas = "QuestBG-Parchment", file = "Interface\\QuestFrame\\QuestBackgroundParchment",
	coords = { 0.0009765625, 0.29296875, 0.0009765625, 0.3984375 } }
local INK = {
	dialogue = "1c1008", bold = "000000", narration = "4a2a0c", boldNarration = "2e1a08",
	code = "0f4f4a", strike = "9a7748", heading = "5c1408", quote = "3c4650", ooc = "2e1c0e",
	emphasis = "5c1408", error = "a01010", inkMuted = "5a3c1c", inkGold = "5c1408", name = "3a2412",
}

-- The message colours of the original look, kept exactly for that theme.
local PERSONA_TEXT = {}
for key, value in pairs(F.C) do
	PERSONA_TEXT[key] = value
end

-- Reads the colours and font the player has set in ElvUI itself.
local function elvLive()
	local E = ElvUI and ElvUI[1]
	local media = E and E.media
	if type(media) ~= "table" then
		return nil
	end
	local out = {}
	local function rgb(value)
		if type(value) == "table" and tonumber(value[1]) and tonumber(value[2]) and tonumber(value[3]) then
			return { value[1], value[2], value[3] }
		end
	end
	local back, fade = rgb(media.backdropcolor), rgb(media.backdropfadecolor)
	out.bg = fade or back
	out.panel = back
	if back then
		out.raised = { math.min(1, back[1] + 0.07), math.min(1, back[2] + 0.07), math.min(1, back[3] + 0.07) }
		out.hover = { math.min(1, back[1] + 0.15), math.min(1, back[2] + 0.15), math.min(1, back[3] + 0.15) }
	end
	out.border = rgb(media.bordercolor)
	out.gold = rgb(media.rgbvaluecolor)
	if type(media.normFont) == "string" then
		out.fontPath = media.normFont
	end
	return out
end

UI.THEMES = {
	{
		key = "persona", name = "Persona",
		note = "The original warm, dark look.",
		bg = { 0.066, 0.062, 0.058 }, panel = { 0.095, 0.09, 0.084 }, raised = { 0.14, 0.132, 0.122 },
		hover = { 0.2, 0.187, 0.168 }, border = { 0.25, 0.23, 0.2 }, gold = { 0.79, 0.66, 0.42 },
		text = { 0.9, 0.87, 0.8 }, muted = { 0.52, 0.49, 0.44 },
		messages = PERSONA_TEXT,
	},
	{
		key = "forever", name = "Forever",
		note = "Forever's own window frame and buttons, over its dark brown stone, with light text and gold lettering.",
		bg = { 0.04, 0.03, 0.02 }, panel = { 0.135, 0.075, 0.045 }, raised = { 0.22, 0.15, 0.1 },
		hover = { 0.31, 0.21, 0.13 }, border = { 0.38, 0.275, 0.145 }, gold = { 0.91, 0.75, 0.1 },
		text = { 0.95, 0.93, 0.88 }, muted = { 0.62, 0.52, 0.4 }, buttonText = { 1, 0.82, 0 },
		page = { 0.1, 0.075, 0.05 }, pageHover = { 0.24, 0.17, 0.1 },
		chrome = { window = "native", panel = "tooltip", pane = "inset" }, buttons = "native",
		-- The client's common brown stone on every pane (it tiles, so each
		-- pane shows it at the same scale), darker behind the bars and lists
		-- than behind the story.
		art = {
			page = { atlas = "UI-Background-Rock-Brown", tint = { 0.5, 0.5, 0.5 } },
			panel = { atlas = "UI-Background-Rock-Brown", tint = { 0.3, 0.3, 0.3 } },
			window = { atlas = "UI-Background-Rock-Brown", tint = { 0.22, 0.22, 0.22 } },
		},
		titleFontPath = MORPHEUS,
	},
	{
		key = "classic", name = "Classic Blizzard",
		note = "Vanilla, in the game's own art: the heavy dialog border, red buttons with gold lettering, a quest-log parchment page, Friz Quadrata.",
		bg = { 0.035, 0.035, 0.035 }, panel = { 0.07, 0.065, 0.06 }, raised = { 0.42, 0.03, 0.02 },
		hover = { 0.6, 0.08, 0.05 }, border = { 0.7, 0.7, 0.7 }, gold = { 1, 0.82, 0 },
		text = { 1, 1, 1 }, muted = { 0.5, 0.5, 0.5 }, buttonText = { 1, 0.82, 0 },
		page = { 0.86, 0.68, 0.42 }, pageHover = { 0.74, 0.55, 0.31 }, pageAccent = { 0.35, 0.08, 0.03 },
		pageMuted = { 0.36, 0.25, 0.13 }, lightPage = true, messages = INK,
		chrome = { window = "dialog", panel = "tooltip", pane = "inset" }, buttons = "classic", panelAlpha = 0.7,
		art = { page = PARCHMENT, window = { file = "Interface\\DialogFrame\\UI-DialogBox-Background", tile = true } },
		fontPath = FRIZ, titleFontPath = MORPHEUS,
	},
	{
		key = "modern", name = "Modern Blizzard",
		note = "Retail, in the game's own art: the metal window frame, rock and marble backgrounds, red buttons.",
		bg = { 0.06, 0.06, 0.065 }, panel = { 0.03, 0.03, 0.035 }, raised = { 0.42, 0.03, 0.02 },
		hover = { 0.6, 0.08, 0.05 }, border = { 0.45, 0.43, 0.4 }, gold = { 1, 0.82, 0 },
		text = { 0.95, 0.95, 0.95 }, muted = { 0.6, 0.6, 0.6 }, buttonText = { 1, 0.82, 0 },
		page = { 0.09, 0.09, 0.1 }, pageHover = { 0.2, 0.2, 0.22 },
		chrome = { window = "metal", panel = "tooltip", pane = "inset" }, buttons = "classic", panelAlpha = 0.6,
		art = {
			window = { file = "Interface\\FrameGeneral\\UI-Background-Rock", tile = true },
			page = { file = "Interface\\FrameGeneral\\UI-Background-Marble", tile = true, tint = { 0.6, 0.6, 0.6 } },
		},
	},
	{
		key = "elvui", name = "ElvUI",
		note = "Flat grey, black pixel border, blue accent. With ElvUI installed it uses your own ElvUI colours and font.",
		bg = { 0.06, 0.06, 0.06 }, panel = { 0.1, 0.1, 0.1 }, raised = { 0.17, 0.17, 0.17 },
		hover = { 0.25, 0.25, 0.25 }, border = { 0, 0, 0 }, gold = { 0.09, 0.52, 0.82 },
		text = { 0.93, 0.93, 0.93 }, muted = { 0.55, 0.55, 0.55 },
		font = "PT Sans Narrow", live = elvLive,
	},
	{
		key = "ellesmere", name = "EllesmereUI",
		note = "Warm near-black with hairline borders and the teal accent.",
		bg = { 0.069, 0.058, 0.047 }, panel = { 0.094, 0.082, 0.07 }, raised = { 0.15, 0.135, 0.12 },
		hover = { 0.22, 0.2, 0.18 }, border = { 0.115, 0.105, 0.095 }, gold = { 0.047, 0.824, 0.616 },
		text = { 1, 1, 1 }, muted = { 0.55, 0.54, 0.53 },
		font = "Expressway",
	},
	{
		key = "ellesmereforever", name = "EllesmereUI Forever",
		note = "EllesmereUI with its bronze Forever accent.",
		bg = { 0.069, 0.058, 0.047 }, panel = { 0.094, 0.082, 0.07 }, raised = { 0.15, 0.135, 0.12 },
		hover = { 0.22, 0.2, 0.18 }, border = { 0.115, 0.105, 0.095 }, gold = { 0.863, 0.655, 0.498 },
		text = { 1, 1, 1 }, muted = { 0.55, 0.54, 0.53 },
		font = "Expressway",
	},
	{
		key = "gw2", name = "GW2 UI",
		note = "Charcoal with the bronze accent GW2 UI uses on Forever.",
		bg = { 0.075, 0.07, 0.065 }, panel = { 0.11, 0.1, 0.09 }, raised = { 0.17, 0.155, 0.14 },
		hover = { 0.25, 0.22, 0.19 }, border = { 0.2, 0.17, 0.13 }, gold = { 0.686, 0.47, 0.275 },
		text = { 1, 0.945, 0.82 }, muted = { 0.6, 0.56, 0.48 },
	},
	{
		key = "pixel", name = "Pixel dark",
		note = "Neutral black with a white accent, in the manner of Tukui-style packs. Pairs well with the class colour option.",
		bg = { 0.04, 0.04, 0.04 }, panel = { 0.075, 0.075, 0.075 }, raised = { 0.14, 0.14, 0.14 },
		hover = { 0.22, 0.22, 0.22 }, border = { 0, 0, 0 }, gold = { 0.92, 0.92, 0.92 },
		text = { 0.9, 0.9, 0.9 }, muted = { 0.5, 0.5, 0.5 },
	},
}

local BY_KEY = {}
for _, theme in ipairs(UI.THEMES) do
	BY_KEY[theme.key] = theme
end

local function hex(c)
	return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function mix(a, b, t)
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function luminance(c)
	return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]
end

-- ---------------------------------------------------------------------------
-- Game art
-- ---------------------------------------------------------------------------
-- Themes may use the game's own textures. Everything is looked up when the
-- theme is applied, and anything this client does not have falls back to the
-- flat look, so a missing texture never leaves a hole.

local atlasProbe

local function hasAtlas(name)
	if not (name and C_Texture and C_Texture.GetAtlasInfo) then
		return false
	end
	local ok, info = pcall(C_Texture.GetAtlasInfo, name)
	if ok and info ~= nil then
		return true
	end
	-- Second opinion: see whether a texture accepts the name.
	if not atlasProbe then
		atlasProbe = UIParent:CreateTexture()
		atlasProbe:Hide()
	end
	local set, got = pcall(function()
		atlasProbe:SetAtlas(name)
		return atlasProbe:GetAtlas()
	end)
	return set and got ~= nil and got ~= ""
end

local function hasFile(path)
	if not path then
		return false
	end
	if GetFileIDFromPath then
		local ok, id = pcall(GetFileIDFromPath, path)
		if ok then
			return id ~= nil and id ~= 0
		end
	end
	return true
end

-- Background art by role: "page" (the story and the writing box) and
-- "window" (behind everything else). theme.art[role] = { atlas, file, tile,
-- tint = { r, g, b }, alpha }.
local arts = {}
UI.artSources = {}

local function dressArt(a)
	local spec = UI.theme and UI.theme.art and UI.theme.art[a.role]
	local tex, source = a.tex, nil
	if spec and hasAtlas(spec.atlas) then
		tex:SetHorizTile(false)
		tex:SetVertTile(false)
		tex:SetAtlas(spec.atlas)
		source = "atlas " .. spec.atlas
	elseif spec and hasFile(spec.file) then
		if spec.tile then
			tex:SetTexture(spec.file, "REPEAT", "REPEAT")
		else
			tex:SetTexture(spec.file)
		end
		local c = spec.coords
		tex:SetTexCoord(c and c[1] or 0, c and c[2] or 1, c and c[3] or 0, c and c[4] or 1)
		tex:SetHorizTile(spec.tile and true or false)
		tex:SetVertTile(spec.tile and true or false)
		source = spec.file
	end
	UI.artSources[a.role] = source
	tex:SetShown(source ~= nil)
	if source then
		local tint = spec.tint
		tex:SetVertexColor(tint and tint[1] or 1, tint and tint[2] or 1, tint and tint[3] or 1)
		tex:SetAlpha((spec.alpha or 1) * UI.Opacity())
	end
end

function UI.Art(frame, role)
	local tex = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	tex:SetAllPoints(frame)
	local a = { tex = tex, role = role }
	arts[#arts + 1] = a
	dressArt(a)
	return tex
end

function UI.PageArt(frame)
	return UI.Art(frame, "page")
end

-- ---------------------------------------------------------------------------
-- Window frames
-- ---------------------------------------------------------------------------
-- Every top-level frame registers here. theme.chrome picks its border by
-- kind ("window" for the main window and dialogs, "panel" for menus, the
-- strip and pop-ups):
--   nil        the flat one-pixel border
--   "tooltip"  the rounded tooltip border
--   "inset"    a thinner rounded line, for the panes inside the main window
--              (kind "pane": scenes list, story, header, composer, members)
--   "dialog"   the heavy Blizzard dialog border
--   "native"   this client's own window frame, with its title bar and close
--              button, taken from the game's standard frame template
--   "metal"    the same frame re-dressed in the retail metal border

local TOOLTIP_EDGE = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 }
local INSET_EDGE = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 }
local DIALOG_EDGE = { edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 32 }
-- How far a frame template's art reaches past the area it leaves for content:
-- left, top (the title bar), right, bottom. Measured from the frame textures.
local NATIVE_PAD = { 10, 25, 5, 3 } -- Forever's bronze frame
local METAL_PAD = { 6, 21, 2, 2 } -- the retail metal frame

-- The retail metal frame. On Forever the metal atlases resolve to Forever's
-- own bronze art, so the retail pieces are cut straight from the retail
-- texture files (which this client also carries) by coordinate.
local METAL_DIR = "Interface\\FrameGeneral\\"
local METAL = {
	corner = METAL_DIR .. "UIFrameMetal2x",
	horizontal = METAL_DIR .. "UIFrameMetalHorizontal2x",
	vertical = METAL_DIR .. "UIFrameMetalVertical2x",
}

local windows = {}

local function edgeOver(frame, backdrop, out)
	local edge = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
	if not edge.SetBackdrop then
		return nil
	end
	edge:SetPoint("TOPLEFT", frame, "TOPLEFT", -out, out)
	edge:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", out, -out)
	edge:SetFrameLevel(math.min(frame:GetFrameLevel() + 30, 9000))
	edge:EnableMouse(false)
	edge:SetBackdrop(backdrop)
	return edge
end

local function setChromeTitle(chrome, text)
	text = text or ""
	if chrome.ownTitle then
		chrome.ownTitle:SetText(text)
	elseif chrome.SetTitle then
		pcall(chrome.SetTitle, chrome, text)
	elseif type(chrome.TitleText) == "table" then
		chrome.TitleText:SetText(text)
	end
end

-- The game's own window frame, placed around ours. Returns nil if this
-- client has no such template.
local function nativeChrome(w)
	local frame = w.frame
	local ok, chrome = pcall(CreateFrame, "Frame", nil, frame, "ButtonFrameTemplate")
	if not (ok and chrome) then
		return nil
	end
	pcall(function()
		chrome:SetPoint("TOPLEFT", frame, "TOPLEFT", -NATIVE_PAD[1], NATIVE_PAD[2])
		chrome:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", NATIVE_PAD[3], -NATIVE_PAD[4])
		if ButtonFrameTemplate_HidePortrait then
			ButtonFrameTemplate_HidePortrait(chrome)
		end
		if ButtonFrameTemplate_HideButtonBar then
			ButtonFrameTemplate_HideButtonBar(chrome)
		end
		if type(chrome.Inset) == "table" and chrome.Inset.Hide then
			chrome.Inset:Hide()
		end
		if chrome.SetClampedToScreen then
			chrome:SetClampedToScreen(false)
		end
		if frame:GetFrameLevel() < 1 then
			frame:SetFrameLevel(1)
		end
		chrome:SetFrameLevel(frame:GetFrameLevel() - 1)
		chrome:EnableMouse(false)

		-- Border and title sit above our contents; the backdrop stays below.
		local top = math.min(frame:GetFrameLevel() + 20, 9000)
		for _, key in ipairs({ "NineSlice", "TitleContainer" }) do
			local part = chrome[key]
			if type(part) == "table" and part.SetFrameLevel then
				if part.SetUsingParentLevel then
					part:SetUsingParentLevel(false)
				end
				part:SetFrameLevel(top)
				part:EnableMouse(false)
			end
		end
		if type(chrome.CloseButton) == "table" then
			if chrome.CloseButton.UnregisterAllEvents then
				chrome.CloseButton:UnregisterAllEvents()
			end
			chrome.CloseButton:SetFrameLevel(top + 2)
			chrome.CloseButton:SetScript("OnClick", function()
				frame:Hide()
			end)
		end

		-- The native title bar drags the window.
		local grab = CreateFrame("Frame", nil, chrome)
		grab:SetPoint("TOPLEFT", chrome, "TOPLEFT", 8, 0)
		grab:SetPoint("TOPRIGHT", chrome, "TOPRIGHT", -28, 0)
		grab:SetHeight(NATIVE_PAD[2])
		grab:SetFrameLevel(top + 1)
		grab:EnableMouse(true)
		grab:RegisterForDrag("LeftButton")
		grab:SetScript("OnDragStart", function()
			frame:StartMoving()
		end)
		grab:SetScript("OnDragStop", function()
			frame:StopMovingOrSizing()
			if frame.afterMove then
				frame.afterMove()
			end
		end)
	end)
	chrome.roof = NATIVE_PAD[2]
	return chrome
end

-- The retail metal frame, assembled from its texture files.
local function metalChrome(w)
	if not (hasFile(METAL.corner) and hasFile(METAL.horizontal) and hasFile(METAL.vertical)) then
		return nil
	end
	local frame = w.frame
	local chrome = CreateFrame("Frame", nil, frame)
	chrome:SetPoint("TOPLEFT", frame, "TOPLEFT", -METAL_PAD[1], METAL_PAD[2])
	chrome:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", METAL_PAD[3], -METAL_PAD[4])
	chrome:SetFrameLevel(math.min(frame:GetFrameLevel() + 20, 9000))
	chrome:EnableMouse(false)

	local function piece(file, l, r, t, b, width, height)
		local tex = chrome:CreateTexture(nil, "OVERLAY")
		tex:SetTexture(file)
		tex:SetTexCoord(l, r, t, b)
		if width then
			tex:SetWidth(width)
		end
		if height then
			tex:SetHeight(height)
		end
		return tex
	end
	local tl = piece(METAL.corner, 0.001953125, 0.294921875, 0.001953125, 0.294921875, 75, 75)
	tl:SetPoint("TOPLEFT", chrome, "TOPLEFT", -8, 16)
	local tr = piece(METAL.corner, 0.298828125, 0.591796875, 0.001953125, 0.294921875, 75, 75)
	tr:SetPoint("TOPRIGHT", chrome, "TOPRIGHT", 4, 16)
	local bl = piece(METAL.corner, 0.298828125, 0.423828125, 0.298828125, 0.423828125, 32, 32)
	bl:SetPoint("BOTTOMLEFT", chrome, "BOTTOMLEFT", -8, -3)
	local br = piece(METAL.corner, 0.427734375, 0.552734375, 0.298828125, 0.423828125, 32, 32)
	br:SetPoint("BOTTOMRIGHT", chrome, "BOTTOMRIGHT", 4, -3)
	local top = piece(METAL.horizontal, 0, 1, 0.00390625, 0.58984375, nil, 75)
	top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
	top:SetPoint("TOPRIGHT", tr, "TOPLEFT")
	local bottom = piece(METAL.horizontal, 0, 0.5, 0.59765625, 0.84765625, nil, 32)
	bottom:SetPoint("BOTTOMLEFT", bl, "BOTTOMRIGHT")
	bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
	local left = piece(METAL.vertical, 0.001953125, 0.294921875, 0, 1, 75, nil)
	left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
	left:SetPoint("BOTTOMLEFT", bl, "TOPLEFT")
	local right = piece(METAL.vertical, 0.298828125, 0.591796875, 0, 1, 75, nil)
	right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT")
	right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")

	chrome.ownTitle = chrome:CreateFontString(nil, "OVERLAY", UI.Font("GameFontNormal"))
	chrome.ownTitle:SetPoint("TOP", chrome, "TOP", 0, -5)

	local grab = CreateFrame("Frame", nil, chrome)
	grab:SetPoint("TOPLEFT", chrome, "TOPLEFT", 0, 0)
	grab:SetPoint("TOPRIGHT", chrome, "TOPRIGHT", 0, 0)
	grab:SetHeight(METAL_PAD[2])
	grab:EnableMouse(true)
	grab:RegisterForDrag("LeftButton")
	grab:SetScript("OnDragStart", function()
		frame:StartMoving()
	end)
	grab:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		if frame.afterMove then
			frame.afterMove()
		end
	end)
	chrome.roof = METAL_PAD[2]
	chrome.keepClose = true -- no close button of its own
	return chrome
end

local function chromeStyle(w)
	local theme = UI.theme or {}
	return theme.chrome and theme.chrome[w.kind]
end

local function buildChrome(w, style)
	if style == "tooltip" then
		return edgeOver(w.frame, TOOLTIP_EDGE, 4)
	elseif style == "inset" then
		-- A thin rounded line just inside a pane, so neighbouring panes
		-- meet at a border instead of a hard seam.
		return edgeOver(w.frame, INSET_EDGE, 1)
	elseif style == "dialog" then
		return edgeOver(w.frame, DIALOG_EDGE, 8)
	elseif style == "native" then
		return nativeChrome(w)
	elseif style == "metal" then
		return metalChrome(w)
	end
end

local function dressWindow(w)
	local style = chromeStyle(w)
	if style and w.chromes[style] == nil then
		w.chromes[style] = buildChrome(w, style) or false
	end
	if style and not w.chromes[style] then
		-- This client cannot draw that frame: fall back to the dialog border,
		-- then to the flat one.
		style = style ~= "dialog" and style ~= "tooltip" and style ~= "inset" and "dialog" or nil
		if style and w.chromes[style] == nil then
			w.chromes[style] = buildChrome(w, style) or false
		end
		if style and not w.chromes[style] then
			style = nil
		end
	end
	UI.chromeStyles[w.kind] = style or "flat"

	for name, chrome in pairs(w.chromes) do
		if chrome then
			chrome:SetShown(name == style)
		end
	end
	local chrome = style and w.chromes[style]
	local titled = style == "native" or style == "metal"
	if chrome and (style == "tooltip" or style == "inset") then
		local c = w.color or K.border
		chrome:SetBackdropBorderColor(c[1], c[2], c[3], 1)
	elseif chrome and style == "dialog" then
		chrome:SetBackdropBorderColor(1, 1, 1, 1)
	elseif chrome and titled then
		setChromeTitle(chrome, w.title and w.title:GetText() or "Persona")
	end
	w.titled = titled and chrome or nil

	-- With a native title bar our own title and close button step aside.
	if w.title then
		w.title:SetShown(not titled)
	end
	if w.close then
		w.close:SetShown(not titled or (chrome and chrome.keepClose) or false)
	end
	if w.frame.SetClampRectInsets then
		w.frame:SetClampRectInsets(0, 0, titled and chrome and chrome.roof or 0, 0)
	end
	for _, tex in ipairs(w.flat) do
		tex:SetShown(style == nil)
	end
	if w.onTitled then
		w.onTitled(titled and chrome or nil)
	end
end

-- Registers a top-level frame: `flat` is what UI.Border returned for it.
-- opts: kind ("window" or "panel"), title (a font string), close (a button).
function UI.Window(frame, flat, color, opts)
	opts = opts or {}
	local w = { frame = frame, flat = flat or {}, color = color, kind = opts.kind or "panel",
		title = opts.title, close = opts.close, onTitled = opts.onTitled, chromes = {} }
	windows[#windows + 1] = w
	if w.title and hooksecurefunc then
		hooksecurefunc(w.title, "SetText", function(_, text)
			if w.titled then
				setChromeTitle(w.titled, text)
			end
		end)
	end
	dressWindow(w)
	return frame
end
UI.chromeStyles = {}

-- ---------------------------------------------------------------------------
-- Applying a theme
-- ---------------------------------------------------------------------------

local PALETTE = { "bg", "panel", "raised", "hover", "border", "gold", "text", "muted", "buttonText", "page", "pageHover", "pageAccent", "pageMuted" }
local FALLBACK = { buttonText = "text", page = "bg", pageHover = "raised", pageAccent = "gold", pageMuted = "muted" }

-- A character's name colour, adjusted to stay readable on the page: the
-- pastel colours people pick for dark windows are deepened on a light page.
function UI.PageColor(hexColor)
	if not (UI.theme and UI.theme.lightPage) then
		return hexColor
	end
	local r, g, b = UI.HexToRGB(hexColor)
	local scale = math.min(1, 0.2 / math.max(0.01, luminance({ r, g, b })))
	return string.format("%02x%02x%02x", math.floor(r * scale * 255 + 0.5), math.floor(g * scale * 255 + 0.5), math.floor(b * scale * 255 + 0.5))
end

function UI.ThemeKey()
	local key = ns.settings and ns.settings.theme
	return BY_KEY[key] and key or "persona"
end

function UI.ApplyTheme()
	local settings = ns.settings or {}
	local base = BY_KEY[UI.ThemeKey()]
	local theme = {}
	for key, value in pairs(base) do
		theme[key] = value
	end
	if base.live then
		local ok, live = pcall(base.live)
		if ok and type(live) == "table" then
			for key, value in pairs(live) do
				theme[key] = value
			end
		end
	end
	if settings.classAccent and UnitClass and RAID_CLASS_COLORS then
		local _, class = UnitClass("player")
		local c = class and RAID_CLASS_COLORS[class]
		if c then
			theme.gold = { c.r, c.g, c.b }
		end
	end
	UI.theme = theme

	for _, key in ipairs(PALETTE) do
		local from, to = theme[key] or theme[FALLBACK[key]], K[key]
		to[1], to[2], to[3] = from[1], from[2], from[3]
	end
	local dark = luminance(K.gold) > 0.45
	K.onAccent[1], K.onAccent[2], K.onAccent[3] = dark and 0.08 or 1, dark and 0.07 or 1, dark and 0.06 or 1

	-- Colours used inside message text.
	local C = F.C
	C.muted, C.gold, C.chrome = hex(K.muted), hex(K.gold), hex(mix(K.text, { 1, 1, 1 }, 0.35))
	C.inkMuted, C.inkGold = C.muted, C.gold
	C.name = hex(mix(K.text, K.muted, 0.45))
	if theme.messages then
		for key, value in pairs(theme.messages) do
			C[key] = value
		end
	else
		local bright = mix(K.text, { 1, 1, 1 }, 0.35)
		C.dialogue = hex(bright)
		C.bold = "ffffff"
		C.narration = hex(mix(K.text, K.muted, 0.55))
		C.boldNarration = hex(mix(K.text, K.muted, 0.2))
		C.ooc = hex(mix(K.text, K.muted, 0.15))
		C.strike = hex(mix(K.muted, K.bg, 0.25))
		C.heading = hex(mix(K.gold, { 1, 1, 1 }, 0.25))
		C.emphasis = hex(mix(K.text, K.gold, 0.3))
		C.code, C.quote, C.error = PERSONA_TEXT.code, PERSONA_TEXT.quote, PERSONA_TEXT.error
	end
	PersonaFontMsg:SetTextColor(UI.HexToRGB(C.dialogue))
	PersonaFontNarr:SetTextColor(UI.HexToRGB(C.narration))

	UI.ApplyFonts()
	UI.Repaint()
	for _, w in ipairs(windows) do
		dressWindow(w)
	end
	for _, a in ipairs(arts) do
		dressArt(a)
	end
	ns:Fire("THEME")
	ns:Fire("FONT")
end
