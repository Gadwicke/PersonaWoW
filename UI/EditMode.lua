-- EditMode: lets the game's own Edit Mode position the minified strip and the
-- notification pop-up, and hosts their options. Positions are kept per Edit
-- Mode layout, like the game's own frames.

local _, ns = ...

local UI = ns.UI

local LEM = LibStub and LibStub("LibEditMode", true)
if not LEM then
	return -- no Edit Mode on this client: the strip stays snapped to the chat window
end

local MINI_DEFAULT = { point = "BOTTOMLEFT", x = 40, y = 260 }
local TOAST_DEFAULT = { point = "TOP", x = 0, y = -140 }

local function isDefault(default, point, x, y)
	return point == default.point and math.abs(x - default.x) < 0.5 and math.abs(y - default.y) < 0.5
end

ns:On("LOGIN", function()
	local mini = UI.BuildMini()
	local toast = UI.BuildToast()

	-- Minified strip ---------------------------------------------------------

	LEM:AddFrame(mini, function(_, _, point, x, y)
		local cfg = UI.Layout().mini
		if isDefault(MINI_DEFAULT, point, x, y) then
			cfg.snap = true -- "Reset position" puts it back on the chat window
			cfg.point, cfg.x, cfg.y = nil, nil, nil
		else
			cfg.snap = false
			cfg.point, cfg.x, cfg.y = point, x, y
			cfg.width = cfg.width or math.floor(mini:GetWidth() + 0.5)
		end
		UI.PlaceMini(true)
		LEM:RefreshFrameSettings(mini)
	end, MINI_DEFAULT, "Persona strip")

	LEM:AddFrameSettings(mini, {
		{
			name = "Snap to chat window",
			desc = "Sit on top of the chat window and follow it. Dragging the strip turns this off.",
			kind = LEM.SettingType.Checkbox,
			default = true,
			get = function() return UI.Layout().mini.snap ~= false end,
			set = function(_, value)
				UI.Layout().mini.snap = value and true or false
				UI.PlaceMini(true)
				LEM:RefreshFrameSettings(mini)
			end,
		},
		{
			name = "Width",
			desc = "Used when the strip is not snapped to the chat window.",
			kind = LEM.SettingType.Slider,
			default = 430,
			minValue = 240, maxValue = 1000, valueStep = 10,
			disabled = function() return UI.Layout().mini.snap ~= false end,
			get = function() return UI.Layout().mini.width or 430 end,
			set = function(_, value)
				UI.Layout().mini.width = value
				UI.PlaceMini(true)
			end,
		},
	})

	-- Notification pop-up -------------------------------------------------------

	LEM:AddFrame(toast, function(_, _, point, x, y)
		local cfg = UI.Layout().toast
		cfg.point, cfg.x, cfg.y = point, x, y
	end, TOAST_DEFAULT, "Persona notification")

	LEM:AddFrameSettings(toast, {
		{
			name = "Show pop-ups",
			desc = "Show this pop-up when a post arrives and the scene is not on screen.",
			kind = LEM.SettingType.Checkbox,
			default = true,
			get = function() return ns.settings.toast and true or false end,
			set = function(_, value) ns.settings.toast = value and true or false end,
		},
		{
			name = "Play a sound",
			kind = LEM.SettingType.Checkbox,
			default = true,
			get = function() return ns.settings.sound and true or false end,
			set = function(_, value) ns.settings.sound = value and true or false end,
		},
		{
			name = "Seconds on screen",
			kind = LEM.SettingType.Slider,
			default = 7,
			minValue = 3, maxValue = 20, valueStep = 1,
			get = function() return ns.settings.toastSeconds or 7 end,
			set = function(_, value) ns.settings.toastSeconds = value end,
		},
	})

	-- Entering and leaving Edit Mode --------------------------------------------

	LEM:RegisterCallback("layout", function(layoutName)
		UI.layoutName = layoutName or "Default"
		UI.PlaceMini()
		UI.PlaceToast()
	end)

	LEM:RegisterCallback("enter", function()
		UI.editing = true
		-- Both frames are shown as samples so they can be dragged.
		UI.PreviewMini(true)
		UI.PreviewToast(true)
	end)

	LEM:RegisterCallback("exit", function()
		UI.editing = false
		UI.PreviewMini(false)
		UI.PreviewToast(false)
	end)
end)
