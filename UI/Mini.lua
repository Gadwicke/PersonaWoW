-- Mini: a one-line strip that sits on top of the chat window and shows the
-- latest post of your current scene. Click it to bring back the full window.

local _, ns = ...

local UI, Store, F = ns.UI, ns.Store, ns.Format
local K = UI.COLOR

local mini
local HEIGHT = 40
local TAB_CLEARANCE = 26 -- room for the chat window's tabs

-- The scene the strip follows: the one last open in the full window, or
-- failing that the scene with the most recent activity.
local function currentScene()
	local scene = Store.Get(ns.db.ui.scene)
	if scene then
		return scene
	end
	local best, bestAt
	for _, candidate in pairs(Store.Scenes()) do
		if Store.Mine(candidate) == "in" then
			local ic, ooc = Store.List(candidate, "ic"), Store.List(candidate, "ooc")
			local at = math.max(candidate.created or 0, ic[#ic] and ic[#ic].t or 0, ooc[#ooc] and ooc[#ooc].t or 0)
			if not bestAt or at > bestAt then
				best, bestAt = candidate, at
			end
		end
	end
	return best
end

local function lastMessage(scene)
	local ic, ooc = Store.List(scene, "ic"), Store.List(scene, "ooc")
	local a, b = ic[#ic], ooc[#ooc]
	if a and b then
		return a.t >= b.t and a or b
	end
	return a or b
end

local function describe(msg)
	if not msg then
		return "|cff" .. F.C.muted .. "No posts yet.|r"
	end
	if msg.m == "ooc" then
		return "|cff61afef(OOC)|r |cff" .. ns.Chars.PlayerColor(msg.a) .. F.Escape(ns.Short(msg.a)) .. ":|r "
			.. "|cff" .. F.C.chrome .. F.Escape(F.Preview(msg.x, 240)) .. "|r"
	end
	if F.IsBreak(msg) then
		return "|cff" .. F.C.gold .. "*   *   *|r"
	end
	local name = msg.cn or ns.Short(msg.a)
	local color = msg.cn and (msg.cc or "c9a86a") or F.C.name
	return "|cff" .. color .. F.Escape(name) .. "|r |cff" .. F.C.muted .. "\226\128\148|r |cff" .. F.C.chrome
		.. F.Escape(F.Preview(msg.x, 240)) .. "|r"
end

-- Positions and options are kept per Edit Mode layout.
function UI.Layout()
	local all = ns.settings.layouts
	if not all then
		all = {}
		ns.settings.layouts = all
	end
	local name = UI.layoutName or "Default"
	local layout = all[name]
	if not layout then
		layout = {}
		all[name] = layout
	end
	layout.mini = layout.mini or { snap = true }
	layout.toast = layout.toast or {}
	return layout
end

-- Puts the strip where the current layout says: on top of the chat window,
-- or at its own saved spot. While Edit Mode is open a snapped strip is given
-- a plain position of the same size, so that it can be picked up and dragged.
local function place(force)
	if not mini then
		return
	end
	if UI.editing and not force and not mini.needsPlacing then
		return
	end
	mini.needsPlacing = nil
	local cfg = UI.Layout().mini
	local chat = DEFAULT_CHAT_FRAME or ChatFrame1
	mini:ClearAllPoints()
	if cfg.snap ~= false and chat then
		mini:SetPoint("BOTTOMLEFT", chat, "TOPLEFT", 0, TAB_CLEARANCE)
		mini:SetPoint("BOTTOMRIGHT", chat, "TOPRIGHT", 0, TAB_CLEARANCE)
		if UI.editing then
			local left, bottom, width = mini:GetLeft(), mini:GetBottom(), mini:GetWidth()
			if left and bottom and width and width > 0 then
				mini:ClearAllPoints()
				mini:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
				mini:SetWidth(width)
			end
		end
	else
		mini:SetWidth(cfg.width or 430)
		mini:SetPoint(cfg.point or "BOTTOMLEFT", UIParent, cfg.point or "BOTTOMLEFT", cfg.x or 40, cfg.y or 260)
	end
end

local function refresh()
	if not mini or not mini:IsShown() then
		return
	end
	local scene = currentScene()
	mini.scene = scene
	if UI.editing and not scene then
		mini.title:SetText("Persona strip")
		mini.line:SetText("|cff" .. F.C.muted .. "The latest post of your scene appears here.|r")
		mini.badge:SetText("")
		return
	end
	if not scene then
		mini.title:SetText("Persona")
		mini.line:SetText("|cff" .. F.C.muted .. "No scenes yet. Click to open.|r")
		mini.badge:SetText("")
		return
	end
	mini.title:SetText(F.Escape(scene.title))
	mini.line:SetText(describe(lastMessage(scene)))

	local here = Store.Unread(scene, "ic") + Store.Unread(scene, "ooc")
	local elsewhere = 0
	for _, other in pairs(Store.Scenes()) do
		if other ~= scene and Store.Mine(other) == "in" then
			elsewhere = elsewhere + Store.Unread(other, "ic") + Store.Unread(other, "ooc")
		end
	end
	local invites = 0
	for _ in pairs(ns.db.invites) do
		invites = invites + 1
	end
	local parts = {}
	if here > 0 then
		parts[#parts + 1] = "|cff" .. F.C.gold .. here .. " new|r"
	end
	if elsewhere > 0 then
		parts[#parts + 1] = "|cff" .. F.C.muted .. elsewhere .. " in other scenes|r"
	end
	if invites > 0 then
		parts[#parts + 1] = "|cff" .. F.C.gold .. invites .. (invites == 1 and " invitation|r" or " invitations|r")
	end
	mini.badge:SetText(table.concat(parts, "   "))
end

local function flash()
	if not mini or not mini:IsShown() then
		return
	end
	mini.glow:SetAlpha(0.35)
	local started = GetTime()
	mini.flashAt = started
	C_Timer.After(1.2, function()
		if mini.flashAt == started then
			mini.glow:SetAlpha(0)
		end
	end)
end

local function build()
	mini = CreateFrame("Button", "PersonaMini", UIParent)
	mini:SetHeight(HEIGHT)
	mini:SetFrameStrata("LOW")
	mini:SetMovable(true)
	mini:SetClampedToScreen(true)
	UI.Fill(mini, K.bg, 0.9)
	UI.Window(mini, UI.Border(mini, K.border))
	mini.glow = UI.Fill(mini, K.gold, 1, "BORDER")
	mini.glow:SetAlpha(0)
	mini.hover = UI.Fill(mini, K.hover, 0.5, "BORDER")
	mini.hover:Hide()

	mini.title = UI.Text(mini, "GameFontNormalSmall", "", K.gold)
	mini.title:SetPoint("TOPLEFT", 10, -6)
	mini.title:SetWordWrap(false)
	mini.badge = UI.Text(mini, "GameFontHighlightSmall", "")
	mini.badge:SetPoint("TOPRIGHT", -26, -6)
	mini.badge:SetJustifyH("RIGHT")
	mini.title:SetPoint("RIGHT", mini.badge, "LEFT", -10, 0)
	mini.line = UI.Text(mini, "GameFontHighlightSmall", "")
	mini.line:SetPoint("BOTTOMLEFT", 10, 7)
	mini.line:SetPoint("RIGHT", -10, 0)
	mini.line:SetWordWrap(false)

	mini.close = UI.Button(mini, "x", 16, 16, function()
		UI.HideMini()
	end)
	mini.close:SetPoint("TOPRIGHT", -4, -4)
	UI.Tip(mini.close, "Hide", "Hide this strip. /persona mini brings it back.")

	mini:SetScript("OnEnter", function(self)
		self.hover:Show()
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Persona", 1, 1, 1)
		GameTooltip:AddLine("Click to open the full window.", 0.8, 0.76, 0.68)
		GameTooltip:AddLine("Move it and change its options in Edit Mode.", 0.55, 0.52, 0.47)
		GameTooltip:Show()
	end)
	mini:SetScript("OnLeave", function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end)
	mini:SetScript("OnClick", function()
		UI.Restore()
	end)
	mini:Hide()
end

function UI.BuildMini()
	if not mini then
		build()
		mini.needsPlacing = true
	end
	return mini
end

function UI.PlaceMini(force)
	place(force)
end

-- Edit Mode shows the strip as a sample even when it is not in use.
function UI.PreviewMini(editing)
	UI.BuildMini()
	if editing then
		mini:Show()
		place(true)
		refresh()
	else
		mini:SetShown(ns.db.ui.mini and true or false)
		place(true)
		refresh()
	end
end

function UI.ShowMini()
	UI.BuildMini()
	ns.db.ui.mini = true
	mini:Show()
	place(true)
	refresh()
end

function UI.HideMini()
	ns.db.ui.mini = false
	if mini and not UI.editing then
		mini:Hide()
	end
end

-- Called when the full window opens: the strip steps aside but is not
-- forgotten as a preference until the user hides it.
function UI.MiniStandDown()
	if mini and not UI.editing then
		mini:Hide()
	end
	ns.db.ui.mini = false
end

function UI.MiniShown()
	return mini ~= nil and mini:IsShown() and not UI.editing
end

-- True when the strip is already displaying this scene's latest post.
function UI.MiniShows(sceneId)
	return UI.MiniShown() and mini.scene ~= nil and mini.scene.id == sceneId
end

-- Shrinks the full window down to the strip.
function UI.Minify()
	UI.HideMain()
	UI.ShowMini()
end

-- Brings back the full window on the strip's scene.
function UI.Restore()
	local scene = mini and mini.scene
	UI.Open(scene and scene.id or nil)
end

ns:On("MSG", function(_, msg, result, live)
	refresh()
	if msg and result == "new" and live and not ns.Store.IsOwn(msg.a) then
		flash()
	end
end)
ns:On("SCENE", refresh)
ns:On("INVITES", refresh)

ns:On("LOGIN", function()
	if ns.db.ui.mini then
		-- Wait for the chat window to be laid out before snapping to it.
		C_Timer.After(1, UI.ShowMini)
	end
end)
