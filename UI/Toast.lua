-- Toast: notifications when the window is not showing the scene, plus the
-- slash commands and the optional minimap / addon-list launcher.

local _, ns = ...

local UI, Store, F = ns.UI, ns.Store, ns.Format
local K = UI.COLOR

local toast

local function buildToast()
	toast = CreateFrame("Button", "PersonaToast", UIParent)
	toast:SetSize(360, 56)
	toast:SetFrameStrata("HIGH")
	toast:SetMovable(true)
	toast:SetClampedToScreen(true)
	toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	UI.Fill(toast, K.bg, 0.96)
	UI.Window(toast, UI.Border(toast, K.gold, 0.8), K.gold)
	toast.title = UI.Text(toast, "GameFontNormal", "", K.gold)
	toast.title:SetPoint("TOPLEFT", 12, -9)
	toast.title:SetPoint("RIGHT", -12, 0)
	toast.title:SetWordWrap(false)
	toast.body = UI.Text(toast, "GameFontHighlightSmall", "")
	toast.body:SetPoint("TOPLEFT", 12, -28)
	toast.body:SetPoint("RIGHT", -12, 0)
	toast.body:SetWordWrap(false)
	toast:SetScript("OnClick", function(self, button)
		self:Hide()
		if button == "LeftButton" and self.onClick then
			self.onClick()
		end
	end)
	toast:Hide()
end

function UI.PlaceToast()
	if not toast then
		return
	end
	local cfg = UI.Layout().toast
	toast:ClearAllPoints()
	toast:SetPoint(cfg.point or "TOP", UIParent, cfg.point or "TOP", cfg.x or 0, cfg.y or -140)
end

function UI.BuildToast()
	if not toast then
		buildToast()
		UI.PlaceToast()
	end
	return toast
end

-- Edit Mode shows a sample pop-up so that it can be dragged into place.
function UI.PreviewToast(editing)
	UI.BuildToast()
	toast.shownAt = nil
	if editing then
		toast.title:SetText("Persona notification")
		toast.body:SetText("|cff" .. F.C.gold .. "Mira Vale:|r New posts are announced here.")
		toast.onClick = nil
		toast:Show()
	else
		toast:Hide()
	end
end

function UI.Toast(title, body, onClick)
	if not ns.settings.toast or UI.editing then
		return
	end
	UI.BuildToast()
	toast.title:SetText(title)
	toast.body:SetText(body)
	toast.onClick = onClick
	toast:Show()
	local shownAt = GetTime()
	toast.shownAt = shownAt
	C_Timer.After(ns.settings.toastSeconds or 7, function()
		if toast.shownAt == shownAt and not UI.editing then
			toast:Hide()
		end
	end)
end

local lastSound = 0

local function chime()
	if not ns.settings.sound or GetTime() - lastSound < 3 then
		return
	end
	lastSound = GetTime()
	local kit = SOUNDKIT and (SOUNDKIT.TELL_MESSAGE or SOUNDKIT.IG_CHAT_EMOTE_BUTTON)
	if kit then
		pcall(PlaySound, kit, "Master")
	end
end

ns:On("MSG", function(sceneId, msg, result, live)
	if result ~= "new" or not live or not msg or ns.Store.IsOwn(msg.a) or msg.d then
		return
	end
	if UI.IsViewing(sceneId, msg.m) then
		return
	end
	local scene = Store.Get(sceneId)
	if not scene then
		return
	end
	chime()
	if UI.MiniShows and UI.MiniShows(sceneId) then
		return -- the strip above the chat window is already showing this post
	end
	local who
	if msg.m == "ic" then
		who = msg.cn or ns.Short(msg.a)
	else
		who = ns.Short(msg.a) .. " (OOC)"
	end
	local body = F.IsBreak(msg) and "Scene break" or F.Preview(msg.x, 80)
	UI.Toast(F.Escape(scene.title), "|cff" .. F.C.gold .. F.Escape(who) .. ":|r " .. F.Escape(body), function()
		UI.Open(sceneId, msg.m)
	end)
end)

ns:On("INVITE", function(_, sender, meta)
	chime()
	UI.Toast("Scene invitation", F.Escape(ns.Short(sender)) .. " invited you to " .. F.Escape(meta.ti), function()
		UI.Show()
	end)
	ns.Print(F.Escape(ns.Short(sender)) .. " invited you to the scene \"" .. F.Escape(meta.ti)
		.. "\". Type /persona to answer.")
end)

ns:On("CIRCLE_INVITE", function(id, sender, meta)
	chime()
	UI.Toast("Circle invitation", F.Escape(ns.Short(sender)) .. " invited you to " .. F.Escape(meta.ti), function()
		UI.Circles()
	end)
	ns.Print(F.Escape(ns.Short(sender)) .. " invited you to the circle \"" .. F.Escape(meta.ti)
		.. "\". Type /persona circles to answer.")
end)

-- Events: a new date, a change to one you signed up for, and reminders.
local function eventToast(title, event, body)
	chime()
	UI.Toast(title, body, function() UI.Events(event.id) end)
	ns.Print(body)
end

ns:On("EVENT_NEW", function(event)
	eventToast("New event", event, F.Escape(event.title) .. " for " .. F.Escape(ns.Events.OwnerName(event)) .. ": "
		.. UI.EventWhen(event.at) .. ". Type /persona events to sign up.")
end)

ns:On("EVENT_CHANGED", function(event, what)
	if what == "cancelled" then
		eventToast("Event cancelled", event, F.Escape(event.title) .. " has been cancelled.")
	else
		eventToast("Event moved", event, F.Escape(event.title) .. " is now on " .. UI.EventWhen(event.at) .. ".")
	end
end)

ns:On("EVENT_SOON", function(event, minutes)
	eventToast("Starting soon", event, F.Escape(event.title) .. " starts in " .. minutes .. (minutes == 1 and " minute" or " minutes")
		.. (event.where ~= "" and (", at " .. F.Escape(event.where)) or "") .. ".")
end)

ns:On("EVENT_NOW", function(event)
	eventToast("Starting now", event, F.Escape(event.title) .. " is starting"
		.. (event.where ~= "" and (" at " .. F.Escape(event.where)) or "") .. ".")
end)

ns:On("EVENTS_LOGIN", function()
	local waiting = ns.Events.Unanswered()
	if waiting > 0 then
		ns.Print(waiting .. (waiting == 1 and " event is" or " events are") .. " waiting for your answer. Type /persona events.")
	end
end)

ns:On("EVENTS", function()
	ns:Fire("INVITES")
end)

ns:On("CIRCLE_INVITES", function()
	ns:Fire("INVITES")
end)

-- An invitation nobody answered: the player may not have the addon. Offered
-- once per person; the member list keeps the option afterwards.
ns:On("INVITE_ANSWER", function(full, sceneId, answer)
	if answer ~= "none" or ns.db.linked[full] then
		return
	end
	local dialog = PersonaInviteDialog
	if dialog and dialog:IsShown() and dialog.asked == full then
		return -- the invite dialog is showing the same offer
	end
	ns.db.linked[full] = 0
	local who = F.Escape(ns.Short(full))
	UI.Toast(who .. " did not answer", "They may not have Persona. Click to whisper them a link.", function()
		if ns.Proto.SendLink(full) then
			ns.Print("Sent " .. who .. " a whisper saying where to get Persona.")
		end
	end)
	ns.Print("No answer from " .. who .. ": they may not have Persona installed. Right-click their name in the scene's member list to whisper them a link.")
end)

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------

local function slash(input)
	local command, rest = ns.Trim(input or ""):match("^(%S*)%s*(.-)$")
	command = (command or ""):lower()
	if command == "" or command == "show" then
		UI.Toggle()
	elseif command == "font" then
		local size = tonumber(rest)
		if size then
			ns.settings.fontSize = math.max(10, math.min(22, math.floor(size)))
			UI.ApplyFontSize()
			ns:Fire("FONT")
			ns.Print("Text size set to " .. ns.settings.fontSize .. ".")
		else
			ns.Print("Usage: /persona font 10-22 (currently " .. ns.settings.fontSize .. ")")
		end
	elseif command == "mini" then
		if UI.MiniShown() then
			UI.HideMini()
		else
			UI.Minify()
		end
	elseif command == "edit" then
		if EditModeManagerFrame and ShowUIPanel and not InCombatLockdown() then
			ShowUIPanel(EditModeManagerFrame)
		else
			ns.Print("Edit Mode is not available right now.")
		end
	elseif command == "options" or command == "config" or command == "theme" or command == "style" then
		UI.Options()
	elseif command == "circles" or command == "circle" then
		UI.Circles()
	elseif command == "events" or command == "event" or command == "calendar" then
		UI.Events()
	elseif command == "sync" then
		if not UI.scene then
			ns.Print("Open a scene first.")
		else
			for _, line in ipairs(ns.Proto.SyncReport(UI.scene)) do
				ns.Print(F.Escape(line))
			end
		end
	elseif command == "net" then
		local lines = ns.Comm.Report()
		ns.db.diag = { at = ns.Stamp and ns.Stamp() or time(), lines = lines }
		for _, line in ipairs(lines) do
			ns.Print(F.Escape(line))
		end
	elseif command == "debug" then
		for _, line in ipairs(UI.DebugLayout and UI.DebugLayout() or { "The window has not been opened yet." }) do
			ns.Print(line)
		end
	elseif command == "sound" then
		ns.settings.sound = not ns.settings.sound
		ns.Print("Notification sound " .. (ns.settings.sound and "on" or "off") .. ".")
	elseif command == "toast" then
		ns.settings.toast = not ns.settings.toast
		ns.Print("Pop-up notifications " .. (ns.settings.toast and "on" or "off") .. ".")
	elseif command == "minimap" then
		local icon = LibStub and LibStub("LibDBIcon-1.0", true)
		ns.settings.minimap = ns.settings.minimap or {}
		ns.settings.minimap.hide = not ns.settings.minimap.hide
		if icon and icon:IsRegistered("Persona") then
			if ns.settings.minimap.hide then icon:Hide("Persona") else icon:Show("Persona") end
		end
		ns.Print("Minimap button " .. (ns.settings.minimap.hide and "hidden" or "shown") .. ".")
	else
		ns.Print("Commands: /persona (open), /persona circles, /persona events, /persona options (themes, fonts, tooltip badge), /persona mini, /persona edit (move the strip and pop-up), /persona font <size>, /persona sound, /persona toast, /persona minimap")
	end
end

SLASH_PERSONA1 = "/persona"
SLASH_PERSONA2 = "/prp"
SlashCmdList["PERSONA"] = slash

function Persona_OnAddonCompartmentClick()
	UI.Toggle()
end

ns:On("LOGIN", function()
	UI.ApplyTheme()
	-- A theme that mirrors another addon's settings is applied once more
	-- after that addon has had time to start.
	C_Timer.After(3, function()
		if UI.theme and UI.theme.live then
			UI.ApplyTheme()
		end
	end)

	-- A launcher for data-broker displays and the minimap, when another addon
	-- has already loaded those libraries.
	local broker = LibStub and LibStub("LibDataBroker-1.1", true)
	if broker then
		local object = broker:NewDataObject("Persona", {
			type = "launcher",
			text = "Persona",
			icon = "Interface\\Icons\\INV_Misc_Book_09",
			OnClick = function() UI.Toggle() end,
			OnTooltipShow = function(tooltip)
				tooltip:AddLine("Persona")
				local unread = 0
				for _, scene in pairs(Store.Scenes()) do
					if Store.Mine(scene) == "in" then
						unread = unread + Store.Unread(scene, "ic") + Store.Unread(scene, "ooc")
					end
				end
				tooltip:AddLine(unread > 0 and (unread .. " unread") or "Click to open", 0.8, 0.76, 0.68)
			end,
		})
		local icon = LibStub("LibDBIcon-1.0", true)
		if icon and object then
			ns.settings.minimap = ns.settings.minimap or {}
			icon:Register("Persona", object, ns.settings.minimap)
		end
	end

	local pending = 0
	for _ in pairs(ns.db.invites) do
		pending = pending + 1
	end
	if pending > 0 then
		ns.Print("You have " .. pending .. " scene invitation" .. (pending == 1 and "" or "s") .. ". Type /persona to answer.")
	end
end)
