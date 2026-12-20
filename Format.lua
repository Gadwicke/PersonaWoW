-- Format: turns message text into coloured display text, and scenes into exports.
--
-- WoW text cannot mix italic or bold faces within one block of text, so within
-- a block narration is a muted tone and bold is a brighter one. The two-tone
-- narration/dialogue idiom is preserved.

local _, ns = ...

local F = {}
ns.Format = F

local C = {
	dialogue = "f2ead8",
	narration = "b8ad94",
	bold = "ffffff",
	boldNarration = "c9c1ad",
	code = "7fc9c0",
	strike = "6b665c",
	muted = "7a756a",
	heading = "e5c07b",
	quote = "8a94a0",
	ooc = "d6d2c8",
	emphasis = "e8d9a8",
	gold = "c9a86a",
	inkMuted = "7a756a", -- muted and accent tones for text on the page
	inkGold = "c9a86a",
	name = "8a8478", -- a speaker with no colour of their own
	chrome = "f2ead8", -- story text quoted outside the page (the strip)
	error = "ff6b6b",
}
F.C = C

function F.Escape(text)
	return (text:gsub("|", "||"))
end

function F.IsBreak(msg)
	return msg.x ~= nil and ns.Trim(msg.x) == "***"
end

-- Position of the next "*" at or after `from` that is not part of "**".
local function findSingleStar(text, from)
	local pos = from
	while true do
		local s = text:find("*", pos, true)
		if not s then
			return nil
		end
		if text:sub(s + 1, s + 1) == "*" then
			pos = s + 2
		else
			return s
		end
	end
end

-- Splits text into runs: { text, bold, strike, narr, code }.
-- A marker only counts when it is closed later in the same message, so a
-- stray asterisk stays an asterisk.
function F.Runs(text)
	local runs = {}
	local buffer = {}
	local bold, strike, narr = false, false, false
	local pos, length = 1, #text

	local function flush()
		if #buffer > 0 then
			runs[#runs + 1] = { text = table.concat(buffer), bold = bold, strike = strike, narr = narr }
			buffer = {}
		end
	end

	while pos <= length do
		local s = text:find("[`%*~]", pos)
		if not s then
			buffer[#buffer + 1] = text:sub(pos)
			break
		end
		if s > pos then
			buffer[#buffer + 1] = text:sub(pos, s - 1)
		end
		local ch = text:sub(s, s)
		if ch == "`" then
			local close = text:find("`", s + 1, true)
			if close and close > s + 1 then
				flush()
				runs[#runs + 1] = { text = text:sub(s + 1, close - 1), code = true, narr = narr }
				pos = close + 1
			else
				buffer[#buffer + 1] = "`"
				pos = s + 1
			end
		elseif ch == "~" then
			if text:sub(s, s + 1) == "~~" and (strike or text:find("~~", s + 2, true)) then
				flush()
				strike = not strike
				pos = s + 2
			else
				buffer[#buffer + 1] = "~"
				pos = s + 1
			end
		elseif text:sub(s, s + 1) == "**" then
			if bold or text:find("**", s + 2, true) then
				flush()
				bold = not bold
			else
				buffer[#buffer + 1] = "**"
			end
			pos = s + 2
		else
			if narr or findSingleStar(text, s + 1) then
				flush()
				narr = not narr
			else
				buffer[#buffer + 1] = "*"
			end
			pos = s + 1
		end
	end
	flush()
	return runs
end

local function colourRunList(runs, base, emphasis, boldEmphasis)
	local out = {}
	for _, run in ipairs(runs) do
		local color
		if run.code then
			color = C.code
		elseif run.strike then
			color = C.strike
		elseif run.narr then
			color = run.bold and boldEmphasis or emphasis
		elseif run.bold then
			color = C.bold
		else
			color = base
		end
		if run.text ~= "" then
			out[#out + 1] = "|cff" .. color .. F.Escape(run.text) .. "|r"
		end
	end
	return table.concat(out)
end

local function colourRuns(text, base, emphasis, boldEmphasis)
	return colourRunList(F.Runs(text), base, emphasis, boldEmphasis)
end

-- Splits an in-character post into alternating blocks of narration and
-- dialogue, each returned as { narr = boolean, text = coloured text }.
-- The message list draws every block on its own line, narration in italics.
function F.Blocks(text)
	local blocks = {}
	local group

	local function close()
		if not group then
			return
		end
		-- Trim the white space where the block was cut out of the sentence.
		local first, last = group.runs[1], group.runs[#group.runs]
		first.text = first.text:gsub("^%s+", "")
		last.text = last.text:gsub("%s+$", "")
		local body = colourRunList(group.runs, C.dialogue, C.narration, C.boldNarration)
		if body ~= "" then
			blocks[#blocks + 1] = { narr = group.narr, text = body }
		end
		group = nil
	end

	for _, run in ipairs(F.Runs(text)) do
		local narr = run.narr and true or false
		if group and group.narr ~= narr then
			close()
		end
		if not group then
			group = { narr = narr, runs = {} }
		end
		group.runs[#group.runs + 1] = run
	end
	close()

	if #blocks == 0 then
		blocks[1] = { narr = false, text = "|cff" .. C.dialogue .. F.Escape(text) .. "|r" }
	end
	return blocks
end

-- In-character body: dialogue in the primary colour, *narration* muted.
function F.IC(text)
	return colourRuns(text, C.dialogue, C.narration, C.boldNarration)
end

-- Out-of-character body: chat-style, with headings, quotes and list items.
function F.OOC(text)
	local lines = {}
	for line in (text .. "\n"):gmatch("(.-)\n") do
		local heading = line:match("^#+%s+(.+)$")
		local quote = line:match("^>%s?(.*)$")
		local item = line:match("^%-%s+(.+)$")
		if heading then
			lines[#lines + 1] = "|cff" .. C.heading .. F.Escape(heading) .. "|r"
		elseif quote then
			lines[#lines + 1] = "|cff" .. C.inkMuted .. "> |r" .. colourRuns(quote, C.quote, C.quote, C.quote)
		elseif item then
			lines[#lines + 1] = "|cff" .. C.inkMuted .. "  - |r" .. colourRuns(item, C.ooc, C.emphasis, C.bold)
		else
			lines[#lines + 1] = colourRuns(line, C.ooc, C.emphasis, C.bold)
		end
	end
	return table.concat(lines, "\n")
end

-- Text with the markup characters removed, on one line.
function F.Plain(text)
	local out = {}
	for _, run in ipairs(F.Runs(text)) do
		out[#out + 1] = run.text
	end
	return (table.concat(out):gsub("%s+", " "))
end

function F.Preview(text, maxBytes)
	local plain = ns.Trim(F.Plain(text))
	if #plain > maxBytes then
		plain = ns.Clip(plain, maxBytes) .. "..."
	end
	return plain
end

function F.Date(stamp, pattern)
	return date(pattern or "%Y-%m-%d %H:%M", math.floor(stamp / 1000))
end

function F.Number(n)
	local text = string.format("%d", n)
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

-- ---------------------------------------------------------------------------
-- Export
-- ---------------------------------------------------------------------------

local function speaker(msg)
	local player = ns.Short(msg.a)
	if msg.cn then
		return msg.cn, player
	end
	return player, nil
end

function F.ExportText(scene)
	local out = { scene.title }
	if scene.desc ~= "" then
		out[#out + 1] = scene.desc
	end
	out[#out + 1] = "Exported " .. date("%Y-%m-%d %H:%M")
	out[#out + 1] = ""
	for _, msg in ipairs(ns.Store.List(scene, "ic")) do
		if F.IsBreak(msg) then
			out[#out + 1] = "* * *"
		else
			local name, player = speaker(msg)
			local head = name
			if player then
				head = head .. " (" .. player .. ")"
			end
			out[#out + 1] = head .. ", " .. F.Date(msg.t) .. ":"
			out[#out + 1] = msg.x
		end
		out[#out + 1] = ""
	end
	return table.concat(out, "\n")
end

local function html(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function htmlRuns(text)
	local out = {}
	for _, run in ipairs(F.Runs(text)) do
		local piece = html(run.text):gsub("\n", "<br>\n")
		if run.code then piece = "<code>" .. piece .. "</code>" end
		if run.bold then piece = "<strong>" .. piece .. "</strong>" end
		if run.strike then piece = "<s>" .. piece .. "</s>" end
		if run.narr then piece = '<em class="narr">' .. piece .. "</em>" end
		out[#out + 1] = piece
	end
	return table.concat(out)
end

function F.ExportHTML(scene)
	local out = {
		"<!DOCTYPE html>",
		'<html lang="en"><head><meta charset="utf-8">',
		"<title>" .. html(scene.title) .. "</title>",
		"<style>",
		"body{max-width:44em;margin:3em auto;padding:0 1em;font:17px/1.6 Georgia,serif;color:#222;background:#faf7f0}",
		"h1{font-size:1.6em;margin-bottom:.2em}",
		".desc,.meta{color:#777;font-size:.9em}",
		"p{margin:0 0 1em}",
		".name{font-weight:bold}",
		".narr{color:#6b655a}",
		".break{text-align:center;color:#999;letter-spacing:1em;margin:2em 0}",
		"code{font-family:monospace;font-size:.9em}",
		"</style></head><body>",
		"<h1>" .. html(scene.title) .. "</h1>",
	}
	if scene.desc ~= "" then
		out[#out + 1] = '<p class="desc">' .. html(scene.desc) .. "</p>"
	end
	out[#out + 1] = '<p class="meta">Exported ' .. date("%Y-%m-%d %H:%M") .. "</p>"
	for _, msg in ipairs(ns.Store.List(scene, "ic")) do
		if F.IsBreak(msg) then
			out[#out + 1] = '<p class="break">***</p>'
		else
			local name, player = speaker(msg)
			local title = F.Date(msg.t)
			if player then
				title = "Played by " .. player .. ", " .. title
			end
			local style = msg.cc and (' style="color:#' .. msg.cc .. '"') or ""
			out[#out + 1] = '<p><span class="name" title="' .. html(title) .. '"' .. style .. ">"
				.. html(name) .. "</span> &mdash; " .. htmlRuns(msg.x) .. "</p>"
		end
	end
	out[#out + 1] = "</body></html>"
	return table.concat(out, "\n")
end
