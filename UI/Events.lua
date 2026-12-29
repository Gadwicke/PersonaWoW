-- Events: the window listing what is coming up and who has signed up, and
-- the dialog for setting a date.

local _, ns = ...

local UI, F, E, C, Store = ns.UI, ns.Format, ns.Events, ns.Circles, ns.Store
local K = UI.COLOR

local LIST = 196 -- width of the list of events
local window, editDialog
local refresh

local function label(parent, text)
	return UI.Text(parent, "GameFontNormalSmall", text, K.muted)
end

-- ---------------------------------------------------------------------------
-- Reading and writing times
-- ---------------------------------------------------------------------------

local WEEKDAYS = { sun = 1, mon = 2, tue = 3, wed = 4, thu = 5, fri = 6, sat = 7 }

-- Reads a day as typed: 2027-01-31, 31/1 is not accepted (its order differs
-- by country), but "today", "tomorrow", a weekday, or "+3" (days from now) are.
-- Returns year, month, day.
local function parseDay(text, now)
	text = ns.Trim(text or ""):lower()
	local today = date("*t", now)
	local function offset(days)
		local t = date("*t", time({ year = today.year, month = today.month, day = today.day + days, hour = 12 }))
		return t.year, t.month, t.day
	end
	if text == "today" then
		return offset(0)
	elseif text == "tomorrow" then
		return offset(1)
	end
	local plus = text:match("^%+(%d+)$")
	if plus then
		return offset(tonumber(plus))
	end
	local weekday = WEEKDAYS[text:sub(1, 3)]
	if weekday and text:match("^%a+$") then
		local ahead = (weekday - today.wday) % 7
		return offset(ahead == 0 and 7 or ahead)
	end
	local y, m, d = text:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
	if y then
		y, m, d = tonumber(y), tonumber(m), tonumber(d)
		if m >= 1 and m <= 12 and d >= 1 and d <= 31 then
			return y, m, d
		end
	end
	return nil
end

-- Reads a time of day: 20:00, 2000, 8pm, 8:30 pm. Returns hour, minute.
local function parseTime(text)
	text = ns.Trim(text or ""):lower():gsub("%s+", "")
	local half = text:match("([ap])%.?m%.?$")
	if half then
		text = text:gsub("[ap]%.?m%.?$", "")
	end
	local h, m = text:match("^(%d%d?)[:%.h](%d%d)$")
	if not h then
		h, m = text:match("^(%d%d)(%d%d)$")
	end
	if not h then
		h, m = text:match("^(%d%d?)$"), "0"
	end
	h, m = tonumber(h), tonumber(m)
	if not h or not m or m > 59 then
		return nil
	end
	if half then
		if h < 1 or h > 12 then
			return nil
		end
		h = (h % 12) + (half == "p" and 12 or 0)
	end
	if h > 23 then
		return nil
	end
	return h, m
end

-- A stamp from a day and a time as typed, in this computer's time zone.
function UI.ParseWhen(dayText, timeText)
	local now = time()
	local year, month, day = parseDay(dayText, now)
	if not year then
		return nil, "Enter the day as 2027-01-31, a weekday, \"tomorrow\", or +3 for three days from now."
	end
	local hour, minute = parseTime(timeText)
	if not hour then
		return nil, "Enter the time as 20:00 or 8pm."
	end
	local at = time({ year = year, month = month, day = day, hour = hour, min = minute, sec = 0 })
	if not at then
		return nil, "That is not a date."
	end
	return at * 1000
end

local function span(seconds)
	seconds = math.abs(seconds)
	if seconds < 3600 then
		return math.max(1, math.floor(seconds / 60 + 0.5)) .. " min"
	elseif seconds < 86400 then
		local hours = math.floor(seconds / 3600)
		local minutes = math.floor((seconds % 3600) / 60)
		return hours .. " h" .. (minutes > 0 and (" " .. minutes .. " min") or "")
	end
	local days = math.floor(seconds / 86400 + 0.5)
	return days .. (days == 1 and " day" or " days")
end

-- "Saturday 2 January, 20:00", in this computer's time zone.
function UI.EventWhen(at, short)
	local seconds = math.floor(at / 1000)
	local t = date("*t", seconds)
	local text = date(short and "%a " or "%A ", seconds) .. t.day .. date(short and " %b, %H:%M" or " %B, %H:%M", seconds)
	if t.year ~= date("*t", time()).year then
		text = text:gsub(",", " " .. t.year .. ",", 1)
	end
	return text
end

-- "in 3 days", "started 20 min ago".
function UI.EventIn(at)
	local left = math.floor(at / 1000) - time()
	if left >= 0 then
		return "in " .. span(left)
	end
	return "started " .. span(left) .. " ago"
end

-- ---------------------------------------------------------------------------
-- Setting a date
-- ---------------------------------------------------------------------------

-- `event` nil makes a new one for `owner`, a scene (kind "s") or circle ("c").
function UI.EventDialog(event, kind, owner)
	local d = editDialog
	if not d then
		d = UI.Dialog("PersonaEventDialog", "New event", 400, 372)
		editDialog = d
		local body = d.body

		label(body, "Name"):SetPoint("TOPLEFT", 0, 0)
		d.nameBox = UI.Input(body, 100, 24, "Tavern night")
		d.nameBox:SetPoint("TOPLEFT", 0, -16)
		d.nameBox:SetPoint("RIGHT", 0, 0)
		d.nameBox:SetMaxLetters(ns.LIMITS.title)

		label(body, "Day"):SetPoint("TOPLEFT", 0, -50)
		d.dayBox = UI.Input(body, 130, 24, "2027-01-31 or sat")
		d.dayBox:SetPoint("TOPLEFT", 0, -66)
		label(body, "Time, yours"):SetPoint("TOPLEFT", 140, -50)
		d.timeBox = UI.Input(body, 80, 24, "20:00")
		d.timeBox:SetPoint("TOPLEFT", 140, -66)
		label(body, "Hours long"):SetPoint("TOPLEFT", 230, -50)
		d.durBox = UI.Input(body, 60, 24, "2")
		d.durBox:SetPoint("TOPLEFT", 230, -66)

		d.when = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.when:SetPoint("TOPLEFT", 0, -96)
		d.when:SetPoint("RIGHT", 0, 0)
		d.when:SetWordWrap(true)
		d.when:SetJustifyV("TOP")
		d.when:SetHeight(26)

		label(body, "Where"):SetPoint("TOPLEFT", 0, -126)
		d.whereBox = UI.Input(body, 100, 24, "The Gilded Rose, Stormwind")
		d.whereBox:SetPoint("TOPLEFT", 0, -142)
		d.whereBox:SetPoint("RIGHT", 0, 0)
		d.whereBox:SetMaxLetters(ns.LIMITS.title)

		label(body, "Description"):SetPoint("TOPLEFT", 0, -176)
		d.desc = UI.TextArea(body)
		d.desc:SetPoint("TOPLEFT", 0, -192)
		d.desc:SetPoint("RIGHT", 0, 0)
		d.desc:SetHeight(80)
		d.desc.box:SetMaxLetters(ns.LIMITS.desc)

		d.note = UI.Text(body, "GameFontHighlightSmall", "", K.muted)
		d.note:SetPoint("BOTTOMLEFT", 0, 6)
		d.note:SetPoint("RIGHT", -120, 0)
		d.note:SetWordWrap(false)

		-- Shows how the day and time were understood, as they are typed.
		function d:Preview()
			if ns.Trim(self.dayBox:GetText()) == "" and ns.Trim(self.timeBox:GetText()) == "" then
				self.when:SetText("Everyone sees the time in their own time zone.")
				return nil
			end
			local at, err = UI.ParseWhen(self.dayBox:GetText(), self.timeBox:GetText())
			if not at then
				self.when:SetText("|cffe66666" .. err .. "|r")
				return nil
			end
			local text = UI.EventWhen(at) .. " (" .. UI.EventIn(at) .. ")"
			if at < ns.Stamp() then
				text = "|cffe66666" .. text .. ". That is in the past.|r"
			end
			self.when:SetText(text)
			return at
		end
		d.dayBox:HookScript("OnTextChanged", function() d:Preview() end)
		d.timeBox:HookScript("OnTextChanged", function() d:Preview() end)

		d.save = UI.Button(body, "Create", 110, 24, function()
			local name = ns.Trim(d.nameBox:GetText())
			if name == "" then
				d.nameBox:SetFocus()
				return
			end
			local at = d:Preview()
			if not at then
				d.dayBox:SetFocus()
				return
			end
			local hours = tonumber((ns.Trim(d.durBox:GetText()):gsub(",", ".")))
			local fields = {
				title = name, at = at, where = ns.Trim(d.whereBox:GetText()), desc = ns.Trim(d.desc.box:GetText()),
				dur = hours and hours > 0 and math.floor(hours * 60 + 0.5) or false,
			}
			local result, err
			if d.event then
				result, err = E.Update(d.event, fields)
				result = result and d.event
			else
				if at < ns.Stamp() then
					d.dayBox:SetFocus()
					return
				end
				result, err = E.Create(d.kind, d.owner, fields)
			end
			if not result then
				ns.Print(err)
				return
			end
			d:Hide()
			UI.Events(result.id)
		end)
		d.save:SetPoint("BOTTOMRIGHT", 0, 0)
		d.nameBox:SetScript("OnEnterPressed", function()
			d.save:GetScript("OnClick")(d.save)
		end)
	end

	d.event, d.kind, d.owner = event, kind, owner
	if event then
		d.kind, d.owner = event.o, E.Owner(event)
	end
	d.title:SetText(event and "Event details" or "New event")
	d.save:SetLabel(event and "Save" or "Create")
	d.nameBox:SetText(event and event.title or "")
	d.whereBox:SetText(event and event.where or "")
	d.desc.box:SetText(event and event.desc or "")
	if event then
		local seconds = math.floor(event.at / 1000)
		d.dayBox:SetText(date("%Y-%m-%d", seconds))
		d.timeBox:SetText(date("%H:%M", seconds))
		d.durBox:SetText(event.dur and tostring(math.floor(event.dur / 6 + 0.5) / 10) or "")
	else
		d.dayBox:SetText("")
		d.timeBox:SetText("")
		d.durBox:SetText("")
	end
	local name = d.owner and (d.kind == "s" and d.owner.title or d.owner.name) or "?"
	d.note:SetText("For " .. F.Escape(name) .. ".")
	d:Preview()
	d:Show()
	d:Raise()
	d.nameBox:SetFocus()
end

-- What a new event could be for: the circles this character organizes, and
-- the scenes it is in.
local function newEventMenu()
	local items = { { text = "An event for", title = true } }
	for _, circle in ipairs(C.List()) do
		if E.CanCreate("c", circle) then
			items[#items + 1] = { text = F.Escape(circle.name), func = function() UI.EventDialog(nil, "c", circle) end }
		end
	end
	local scenes = {}
	for _, scene in pairs(Store.Scenes()) do
		if E.CanCreate("s", scene) then
			scenes[#scenes + 1] = scene
		end
	end
	table.sort(scenes, function(a, b)
		if a.metaTs ~= b.metaTs then
			return a.metaTs > b.metaTs
		end
		return a.id < b.id
	end)
	if #scenes > 0 then
		items[#items + 1] = { text = "A scene", title = true }
		for i = 1, math.min(#scenes, 12) do
			local scene = scenes[i]
			items[#items + 1] = { text = F.Escape(scene.title), func = function() UI.EventDialog(nil, "s", scene) end }
		end
	end
	if #items == 1 then
		items[#items + 1] = { text = "Join a scene, or organize a circle, to set a date for it.", disabled = true }
	end
	UI.ShowMenu(items)
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local ANSWER = { y = "Going", m = "Maybe", n = "Can't make it" }

local function listRow(index)
	local row = window.rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, window.list.content)
	row:SetHeight(38)
	row:RegisterForClicks("LeftButtonUp")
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
		window.selected = self.event
		refresh()
	end)
	window.rows[index] = row
	return row
end

local function personRow(index)
	local row = window.people[index]
	if row then
		return row
	end
	row = CreateFrame("Frame", nil, window.roster.content)
	row:SetHeight(20)
	row.name = UI.Text(row, "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", 4, 0)
	row.name:SetPoint("RIGHT", -6, 0)
	row.name:SetWordWrap(false)
	window.people[index] = row
	return row
end

function refresh()
	if not window or not window:IsShown() then
		return
	end
	local list = E.List()
	local event
	for _, candidate in ipairs(list) do
		if candidate.id == window.selected then
			event = candidate
		end
	end
	event = event or list[1]
	window.selected = event and event.id or nil

	for i, item in ipairs(list) do
		local row = listRow(i)
		row.event = item.id
		local mine = E.Mine(item)
		row.name:SetText((mine == nil and "|cff" .. F.C.gold .. "* |r" or "") .. F.Escape(item.title))
		row.sub:SetText(UI.EventWhen(item.at, true) .. "  " .. F.Escape(E.OwnerName(item)))
		row.selected:SetShown(item == event)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 39)
		row:SetPoint("RIGHT", window.list.content, "RIGHT", 0, 0)
		row:Show()
	end
	for i = #list + 1, #window.rows do
		window.rows[i]:Hide()
	end
	window.list:SetContentHeight(#list * 39)

	local pane = window.pane
	pane:SetShown(event ~= nil)
	window.empty:SetShown(event == nil)
	if not event then
		return
	end
	local mine = E.Mine(event)
	pane.name:SetText(F.Escape(event.title))
	local when = UI.EventWhen(event.at) .. "  |cff" .. F.C.muted .. "(" .. UI.EventIn(event.at)
	if event.dur then
		when = when .. ", " .. span(event.dur * 60) .. " long"
	end
	pane.when:SetText(when .. ")|r")
	local place = event.where ~= "" and (F.Escape(event.where) .. "   ") or ""
	pane.where:SetText(place .. "|cff" .. F.C.muted .. (event.o == "s" and "Scene: " or "Circle: ") .. F.Escape(E.OwnerName(event))
		.. ", set by " .. F.Escape(ns.Short(event.by)) .. "|r")
	pane.desc:SetText(F.Escape((event.desc:gsub("%s+", " "))))
	for key, button in pairs(pane.answers) do
		button:SetActive(mine == key)
	end

	-- Who is coming.
	local who = E.Attendees(event)
	local n = 0
	local function heading(text)
		n = n + 1
		local row = personRow(n)
		row.name:SetText("|cff" .. F.C.gold .. text .. "|r")
	end
	local function person(full)
		n = n + 1
		local row = personRow(n)
		row.name:SetText("   " .. F.Escape(ns.Short(full)))
		UI.TintText(row.name, K.text)
	end
	for _, key in ipairs({ "y", "m", "n" }) do
		if #who[key] > 0 then
			heading(ANSWER[key] .. " (" .. #who[key] .. ")")
			for _, full in ipairs(who[key]) do
				person(full)
			end
		end
	end
	if n == 0 then
		heading("Nobody has answered yet.")
	end
	for i = 1, n do
		local row = window.people[i]
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
		row:SetPoint("RIGHT", window.roster.content, "RIGHT", 0, 0)
		row:Show()
	end
	for i = n + 1, #window.people do
		window.people[i]:Hide()
	end
	window.roster:SetContentHeight(n * 20)

	local editable = E.CanEdit(event)
	pane.edit:SetShown(editable)
	pane.cancel:SetShown(editable)
	pane.calendar:SetLabel(E.InCalendar(event) and "In calendar" or "Calendar")
	pane.calendar:SetDisabled(E.InCalendar(event))
	pane.open:SetShown(event.o == "s")
end

local function selected()
	local event = E.Get(window.selected)
	return event and not event.x and event or nil
end

local function build()
	window = UI.Dialog("PersonaEvents", "Events", 640, 440)
	window.rows, window.people = {}, {}
	local body = window.body

	window.list = UI.ScrollArea(body)
	window.list:SetPoint("TOPLEFT", 0, 0)
	window.list:SetPoint("BOTTOMLEFT", 0, 32)
	window.list:SetWidth(LIST)
	window.new = UI.Button(body, "New event", LIST, 24, newEventMenu)
	window.new:SetPoint("BOTTOMLEFT", 0, 0)

	local rule = body:CreateTexture(nil, "ARTWORK")
	UI.Tint(rule, K.border, 1)
	rule:SetWidth(1)
	rule:SetPoint("TOPLEFT", LIST + 8, 0)
	rule:SetPoint("BOTTOMLEFT", LIST + 8, 0)

	window.empty = UI.Text(body, "GameFontHighlightSmall",
		"Nothing is planned. An event is a date for a circle or a scene: people sign up, and Persona reminds them when it is about to start.",
		K.muted)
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
	pane.when = UI.Text(pane, "GameFontHighlight", "", K.text)
	pane.when:SetPoint("TOPLEFT", 0, -22)
	pane.when:SetPoint("RIGHT", 0, 0)
	pane.when:SetWordWrap(false)
	pane.where = UI.Text(pane, "GameFontHighlightSmall", "", K.text)
	pane.where:SetPoint("TOPLEFT", 0, -42)
	pane.where:SetPoint("RIGHT", 0, 0)
	pane.where:SetWordWrap(false)
	pane.desc = UI.Text(pane, "GameFontHighlightSmall", "", K.text)
	pane.desc:SetPoint("TOPLEFT", 0, -60)
	pane.desc:SetPoint("RIGHT", 0, 0)
	pane.desc:SetWordWrap(true)
	pane.desc:SetJustifyV("TOP")
	pane.desc:SetHeight(52)

	pane.answers = {}
	local previous
	for _, key in ipairs({ "y", "m", "n" }) do
		local button = UI.Button(pane, ANSWER[key], key == "n" and 110 or 76, 24, function()
			local event = selected()
			if event then
				-- Pressing the answer already given takes it back.
				E.Answer(event, E.Mine(event) ~= key and key or nil)
			end
		end)
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
		else
			button:SetPoint("TOPLEFT", 0, -118)
		end
		pane.answers[key] = button
		previous = button
	end

	window.roster = UI.ScrollArea(pane)
	window.roster:SetPoint("TOPLEFT", 0, -152)
	window.roster:SetPoint("BOTTOMRIGHT", 0, 32)

	pane.group = UI.Button(pane, "Invite to group", 110, 24, function()
		local event = selected()
		if event then
			local sent, note = E.InviteGroup(event)
			if sent > 0 then
				ns.Print("Invited " .. sent .. (sent == 1 and " person" or " people") .. " who signed up for \"" .. F.Escape(event.title) .. "\".")
			end
			if note then
				ns.Print(note)
			end
		end
	end)
	pane.group:SetPoint("BOTTOMLEFT", 0, 0)
	UI.Tip(pane.group, "Invite to group", "Invites everyone who signed up as going to your party or raid.")
	pane.calendar = UI.Button(pane, "Calendar", 84, 24, function()
		local event = selected()
		if event then
			local ok, err = E.AddToCalendar(event)
			if ok then
				ns.Print("\"" .. F.Escape(event.title) .. "\" is in your calendar.")
			else
				ns.Print(err)
			end
			refresh()
		end
	end)
	pane.calendar:SetPoint("LEFT", pane.group, "RIGHT", 6, 0)
	UI.Tip(pane.calendar, "Add to my calendar", "Puts this event in the game's calendar for this character. If its time changes later, add it again.")
	pane.open = UI.Button(pane, "Scene", 60, 24, function()
		local event = selected()
		if event and event.o == "s" then
			UI.Open(event.oi)
		end
	end)
	pane.open:SetPoint("LEFT", pane.calendar, "RIGHT", 6, 0)
	pane.cancel = UI.Button(pane, "Cancel it", 76, 24, function()
		local event = selected()
		if event then
			UI.Confirm("Cancel " .. F.Escape(event.title) .. "? Everyone who signed up is told.", "Cancel event", function()
				E.Cancel(event)
			end)
		end
	end)
	pane.cancel:SetPoint("BOTTOMRIGHT", 0, 0)
	pane.edit = UI.Button(pane, "Edit", 56, 24, function()
		local event = selected()
		if event then
			UI.EventDialog(event)
		end
	end)
	pane.edit:SetPoint("RIGHT", pane.cancel, "LEFT", -6, 0)
end

-- Opens the events window, on the given event if any.
function UI.Events(id)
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

-- True while an event is waiting for this player's answer.
function UI.EventsWaiting()
	return E.Unanswered() > 0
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

ns:On("EVENTS", later)
ns:On("CIRCLE", later)
ns:On("SCENE", later)
