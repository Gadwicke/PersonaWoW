-- Tooltip badge: marks other Persona users on player tooltips, the way
-- Total RP 3 marks its own. Works on the game's tooltip and on Total RP 3's
-- replacement tooltip.

local _, ns = ...
local UI, Store, F = ns.UI, ns.Store, ns.Format
local P = ns.Proto

local marked = {} -- tooltip -> id the badge was added for

-- The identity behind a unit, or nil when it is not a player or the game is
-- keeping identities secret (in combat instances, for example).
local function playerId(unit)
	if type(unit) ~= "string" then
		return nil
	end
	local ok, id = pcall(function()
		if not UnitExists(unit) or not UnitIsPlayer(unit) then
			return nil
		end
		if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret and C_Secrets.ShouldUnitIdentityBeSecret(unit) then
			return nil
		end
		local id = ns.UnitId(unit)
		if issecretvalue and issecretvalue(id) then
			return nil
		end
		return id
	end)
	return ok and type(id) == "string" and id or nil
end

local function badgeText(id)
	local text = "|cff" .. F.C.gold .. "Persona|r"
	if id == ns.me then
		return text
	end
	local first, more = nil, 0
	for _, scene in pairs(Store.Scenes()) do
		if not scene.archived and Store.Mine(scene) == "in" and Store.State(scene, id) == "in" then
			if not first or scene == UI.scene then
				if first then
					more = more + 1
				end
				first = scene
			else
				more = more + 1
			end
		end
	end
	if first then
		text = text .. " |cffb0b0b0\226\128\148 in|r |cffffffff" .. F.Escape(first.title) .. "|r"
		if more > 0 then
			text = text .. " |cffb0b0b0+" .. more .. "|r"
		end
		local char = P.CharOf(first, id)
		if char and char.name then
			text = text .. " |cffb0b0b0as|r |cff" .. (char.color or F.C.gold) .. F.Escape(char.name) .. "|r"
		end
	end
	return text
end

-- `resize` is for a tooltip that is already on screen: showing it again makes
-- it grow to fit the new line. While the game is still building the tooltip
-- that is neither needed nor wise.
local function addBadge(tooltip, id, resize)
	if marked[tooltip] == id then
		return
	end
	marked[tooltip] = id
	tooltip:AddLine(badgeText(id))
	if resize then
		tooltip:Show()
	end
end

local function sameFaction(unit)
	if not UnitFactionGroup then
		return true
	end
	local ok, same = pcall(function()
		return UnitFactionGroup(unit) == UnitFactionGroup("player")
	end)
	return ok and same
end

local function onUnit(tooltip, unit, resize)
	if not ns.settings or not ns.settings.badge or not ns.me then
		return
	end
	local id = playerId(unit)
	if not id then
		return
	end
	if id == ns.me or P.User(id) then
		addBadge(tooltip, id, resize)
	elseif not InCombatLockdown() and sameFaction(unit) and (not UnitIsConnected or UnitIsConnected(unit)) then
		P.Probe(id)
	end
end

local function unitOf(tooltip)
	if UnitExists("mouseover") then
		return "mouseover"
	end
	if tooltip.GetUnit then
		local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
		if ok and type(unit) == "string" then
			return unit
		end
	end
	return nil
end

local function hook()
	local function gameTooltip(tooltip)
		if tooltip ~= GameTooltip then
			return
		end
		marked[tooltip] = nil
		local ok, err = pcall(onUnit, tooltip, unitOf(tooltip))
		if not ok and ns.debug then
			ns.Print(err)
		end
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, gameTooltip)
	else
		pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", gameTooltip)
	end
	pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipCleared", function(tooltip)
		marked[tooltip] = nil
	end)

	-- Total RP 3 hides the game's tooltip for players and shows its own.
	local trp = TRP3_CharacterTooltip
	if trp and trp.HookScript then
		pcall(trp.HookScript, trp, "OnShow", function(tooltip)
			marked[tooltip] = nil
			local unit = tooltip.targetType
			pcall(onUnit, tooltip, type(unit) == "string" and unit or "mouseover", true)
		end)
		pcall(trp.HookScript, trp, "OnHide", function(tooltip)
			marked[tooltip] = nil
		end)
	end
end

-- An answer arrived while the pointer is still on that player.
ns:On("USER", function(id)
	if not ns.settings.badge or playerId("mouseover") ~= id then
		return
	end
	local trp = TRP3_CharacterTooltip
	if trp and trp:IsShown() then
		pcall(addBadge, trp, id, true)
	elseif GameTooltip:IsShown() then
		pcall(addBadge, GameTooltip, id, true)
	end
end)

ns:On("LOGIN", function()
	C_Timer.After(1, hook)
end)

UI.TooltipBadge = { onUnit = onUnit, text = badgeText }
