--[[
	Where players stand around: reads recorder CSV (the `telemetry dump` format,
	key,session,seq,t,name,value,f1,f2,f3) and writes a Markdown summary of the trail, still, lull and
	input records.

	Run with:  lune run trail-report dump1.csv [dump2.csv ...] [--out=trail-report.md]

	Sections: dead time by phase (lulls), stand-still by phase and spot, the nearest prompts players
	stood beside, idle input windows (no camera, taps or keys), and each session's last 30 seconds.
	Player signals (Logic/Signals): the hall heatmap and zones, the busiest spots at each stop, where
	players go down, get grabbed and loot, prompts shown against used, signs noticed, the shop funnel
	per item (looked, pressed, bought, cancelled), wallets, what players wear, "good run?" answers, fear
	reactions, friends and crews, settings changed, devices, ping, chat and errors.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")

local files: { string } = {}
local out = "trail-report.md"
for _, arg in process.args do
	local value = string.match(arg, "^%-%-out=(.*)$")
	if value then
		out = value
	else
		table.insert(files, arg)
	end
end
if #files == 0 then
	print("usage: lune run trail-report dump.csv [...] [--out=trail-report.md]")
	process.exit(1)
end

type Row = {
	key: string,
	s: string,
	seq: number,
	t: number,
	name: string,
	value: number,
	f1: string,
	f2: string,
	f3: string,
}

local sessions: { [string]: { Row } } = {}
for _, file in files do
	for line in string.gmatch(fs.readFile(file), "[^\r\n]+") do
		local c = string.split(line, ",")
		local t = tonumber(c[4])
		if t and #c >= 6 then
			local row: Row = {
				key = c[1],
				s = c[2],
				seq = tonumber(c[3]) or 0,
				t = t,
				name = c[5],
				value = tonumber(c[6]) or 0,
				f1 = c[7] or "",
				f2 = c[8] or "",
				f3 = c[9] or "",
			}
			local id = `{row.key}|{row.s}`
			sessions[id] = sessions[id] or {}
			table.insert(sessions[id], row)
		end
	end
end

local function median(list: { number }): number
	if #list == 0 then
		return 0
	end
	table.sort(list)
	local mid = (#list + 1) / 2
	return (list[math.floor(mid)] + list[math.ceil(mid)]) / 2
end

local function add(map: { [string]: { number } }, key: string, value: number)
	map[key] = map[key] or {}
	table.insert(map[key], value)
end

local lullBy: { [string]: { number } } = {}
local stillBy: { [string]: { number } } = {}
local stillSpot: { [string]: { number } } = {}
local promptNear: { [string]: number } = {}
local idleWindows: { [string]: number } = {}
local inputWindows: { [string]: number } = {}
local lastLines: { string } = {}
local sessionCount = 0

for id, rows in sessions do
	table.sort(rows, function(a, b)
		return if a.t == b.t then a.seq < b.seq else a.t < b.t
	end)
	sessionCount += 1
	local finish = rows[#rows].t
	local tail: { string } = {}
	for _, r in rows do
		if r.name == "lull" then
			add(lullBy, `{r.f1} (after {r.f2}, {r.f3})`, r.value)
		elseif r.name == "still" then
			add(stillBy, r.f1, r.value)
			add(stillSpot, r.f2, r.value)
			if r.f3 ~= "-" and r.f3 ~= "" then
				promptNear[r.f3] = (promptNear[r.f3] or 0) + 1
			end
		elseif r.name == "input" then
			inputWindows[r.f1] = (inputWindows[r.f1] or 0) + 1
			if r.value < 5 and string.match(r.f2, "^j0 t0 k0$") then
				idleWindows[r.f1] = (idleWindows[r.f1] or 0) + 1
			end
		end
		if finish - r.t <= 30 and r.name ~= "client_health" then
			table.insert(tail, `{math.round(r.t - finish)}s {r.name} {r.f1} {r.f2} {r.f3}`)
		end
	end
	table.insert(lastLines, `- **{id}** ({math.round(finish)} s): ` .. table.concat(tail, "; "))
end

local function section(title: string, map: { [string]: { number } }, unit: string): string
	local keys: { string } = {}
	for k in map do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		local sa, sb = 0, 0
		for _, v in map[a] do
			sa += v
		end
		for _, v in map[b] do
			sb += v
		end
		return sa > sb
	end)
	local lines =
		{ `## {title}`, "", `| Where | Count | Median {unit} | Total {unit} |`, "|---|---:|---:|---:|" }
	for _, k in keys do
		local total = 0
		for _, v in map[k] do
			total += v
		end
		table.insert(
			lines,
			`| {k} | {#map[k]} | {math.round(median(table.clone(map[k])))} | {math.round(total)} |`
		)
	end
	return table.concat(lines, "\n")
end

local report = {
	`# Where players stand around`,
	"",
	`{sessionCount} sessions from {#files} file(s).`,
	"",
	section("Dead time: gaps of 10 s or more with no action", lullBy, "s"),
	"",
	section("Standing still (5 s or more) by phase", stillBy, "s"),
	"",
	section("Standing still by spot", stillSpot, "s"),
	"",
	"## Prompts players stood beside without using",
	"",
}
local prompts: { string } = {}
for k in promptNear do
	table.insert(prompts, k)
end
table.sort(prompts, function(a, b)
	return promptNear[a] > promptNear[b]
end)
for _, k in prompts do
	table.insert(report, `- {k}: {promptNear[k]}`)
end
table.insert(report, "")
table.insert(report, "## Idle input windows (no camera turn, taps, keys or jumps for 10 s)")
table.insert(report, "")
for phase, total in inputWindows do
	table.insert(report, `- {phase}: {idleWindows[phase] or 0} of {total}`)
end
table.insert(report, "")
table.insert(report, "## Last 30 seconds of each session")
table.insert(report, "")
for _, line in lastLines do
	table.insert(report, line)
end
-- Player signals -----------------------------------------------------------------------------

local function bump(map: { [string]: number }, key: string, by: number?)
	map[key] = (map[key] or 0) + (by or 1)
end

local function cleanId(text: string): string
	local clean = string.gsub(text, "[^%w_]+", "_")
	clean = string.gsub(clean, "^_+", "")
	return string.sub((string.gsub(clean, "_+$", "")), 1, 48)
end

local function sorted(map: { [string]: number }): { string }
	local keys: { string } = {}
	for k in map do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return map[a] > map[b]
	end)
	return keys
end

local function list(title: string, map: { [string]: number }, limit: number?)
	table.insert(report, "")
	table.insert(report, `## {title}`)
	table.insert(report, "")
	local keys = sorted(map)
	if #keys == 0 then
		table.insert(report, "- none yet")
	end
	for i, k in keys do
		if limit and i > limit then
			break
		end
		table.insert(report, `- {k}: {map[k]}`)
	end
end

local CELL = 8 -- studs per heatmap cell
local hallCells: { [string]: number } = {}
local stopCells: { [string]: { [string]: number } } = {}
local events: { [string]: number } = {}
local zoneTime: { [string]: number } = {}
local zoneFirst: { [string]: number } = {}
local zoneLast: { [string]: number } = {}
local promptShown: { [string]: number } = {}
local promptUsed: { [string]: number } = {}
local signs: { [string]: number } = {}
local shopLooked: { [string]: number } = {}
local shopTabs: { [string]: number } = {}
local shopPressed: { [string]: number } = {}
local shopRefused: { [string]: number } = {}
local shopBrass: { [string]: number } = {}
local robux: { [string]: number } = {}
local wallets: { [string]: number } = {}
local wearing: { [string]: number } = {}
local liveries: { [string]: number } = {}
local ratings: { [string]: number } = {}
local fearMoved: { [string]: { number } } = {}
local fearAboard: { [string]: number } = {}
local social: { [string]: number } = {}
local crews: { [string]: number } = {}
local settingsChanged: { [string]: number } = {}
local startingPreferences: { [string]: number } = {}
local preferenceHistory: { [string]: { string } } = {}
local preferenceLabels: { [string]: string } = {
	Ambience = "LTO ambience",
	GraphicsQuality = "LTO graphics mode",
	RobloxGraphics = "Roblox graphics quality",
}
local devices: { [string]: number } = {}
local gfx: { [string]: number } = {}
local pings: { [string]: { number } } = {}
local errors: { [string]: number } = {}
local daily: { [string]: number } = {}
local chatSessions, chatMessages = 0, 0

local function cellOf(at: string): (number?, number?)
	local x, z = string.match(at, "x(%-?%d+) z(%-?%d+)")
	if x == nil or z == nil then
		return nil, nil
	end
	return math.floor(tonumber(x) :: number / CELL), math.floor(tonumber(z) :: number / CELL)
end

for _, rows in sessions do
	local zones = 0
	local chatted = false
	local previousActivity: Row? = nil
	for _, r in rows do
		if
			r.name == "tutorial_step"
			or r.name == "at"
			or (r.name == "act" and r.f1 ~= "setting" and not string.match(r.f2, "^SetSetting|"))
		then
			previousActivity = r
		end
		if r.name == "preference" then
			local label = preferenceLabels[r.f1] or r.f1
			local from, to = string.match(r.f2, "^([^>]+)>(.+)$")
			local lines = preferenceHistory[r.s] or {}
			if from == "start" and to then
				bump(startingPreferences, `{label} • {to}`)
				table.insert(lines, `  - {r.t} s · {label} started at {to}`)
			elseif from and to then
				local context = ""
				if previousActivity and r.t - previousActivity.t <= 30 then
					local action = if previousActivity.name == "tutorial_step"
						then `tutorial {previousActivity.f1}`
						elseif previousActivity.name == "at" then previousActivity.f1
						else `{previousActivity.f1} {previousActivity.f2}`
					context =
						` (previous activity {action}, {math.round(r.t - previousActivity.t)} s earlier)`
				end
				table.insert(lines, `  - {r.t} s · {label} {from} → {to} · {r.f3}{context}`)
			end
			if #lines > 0 then
				preferenceHistory[r.s] = lines
			end
		elseif r.name == "pos" then
			local cx, cz = cellOf(r.f2)
			if cx and cz then
				if r.f1 == "lobby" or r.f1 == "countdown" then
					bump(hallCells, `{cx},{cz}`)
				elseif string.match(r.f1, "^stop") then
					stopCells[r.f1] = stopCells[r.f1] or {}
					bump(stopCells[r.f1], `{cx},{cz}`)
				end
			end
		elseif r.name == "at" then
			bump(events, `{r.f2} {r.f1}`)
			local cx, cz = cellOf(r.f3)
			if cx and cz and r.f1 ~= "loot" then
				bump(events, `{r.f2} {r.f1} @ cell {cx},{cz}`)
			end
		elseif r.name == "zone" then
			bump(zoneTime, r.f2, r.value)
			if zones < 3 and r.f1 ~= "left_hall" then
				zones += 1
				bump(zoneFirst, `{zones}. {r.f1}`)
			end
		elseif r.name == "zone_last" then
			bump(zoneLast, r.f1)
		elseif r.name == "seen" then
			if r.f1 == "prompt" then
				bump(promptShown, r.f2)
			elseif r.f1 == "sign" then
				bump(signs, r.f2)
			elseif r.f1 == "shop_item" then
				bump(shopLooked, r.f2)
			elseif r.f1 == "shop_tab" then
				bump(shopTabs, r.f2)
			elseif r.f1 == "shop_buy" then
				bump(shopPressed, r.f2)
			elseif r.f1 == "shop_refused" then
				bump(shopRefused, r.f2)
			elseif r.f1 == "chat" then
				chatted = true
				chatMessages += r.value
			elseif r.f1 == "error" then
				bump(errors, `client {r.f2}`)
			elseif r.f1 == "device" then
				bump(devices, `{r.f2}, short side {math.floor(r.value / 100) * 100}+ px`)
			elseif r.f1 == "gfx" then
				bump(gfx, `level {r.value}`)
			end
		elseif r.name == "act" then
			if r.f1 == "interacted" then
				bump(promptUsed, cleanId(r.f2))
			elseif r.f1 == "setting" then
				bump(settingsChanged, r.f2)
			elseif r.f1 == "clicked" and string.match(r.f2, "^ShopPurchase|") then
				bump(shopBrass, string.sub(r.f2, 14))
			end
		elseif r.name == "robux" then
			bump(robux, `{r.f1} {r.f2}`)
		elseif r.name == "wallet" then
			bump(wallets, `{r.f2} ({r.f1} Brass)`)
		elseif r.name == "wearing" then
			bump(wearing, `lantern {r.f1}`)
			bump(wearing, `livery {r.f2}`)
			bump(wearing, `uniform {r.f3}`)
		elseif r.name == "livery" then
			bump(liveries, r.f1)
		elseif r.name == "rating" then
			bump(ratings, r.f1)
		elseif r.name == "fear" then
			add(fearMoved, r.f1, r.value)
			if r.f2 == "on" then
				bump(fearAboard, r.f1)
			end
		elseif r.name == "social" then
			bump(social, r.f1)
			bump(social, r.f2)
			bump(social, r.f3)
		elseif r.name == "crew_friends" then
			bump(crews, `crew of {r.f1}: {r.value} friend(s) aboard`)
		elseif r.name == "crew" then
			bump(crews, `crew of {r.f1}: {r.value} from the last run`)
		elseif r.name == "ping" then
			add(pings, r.f1, r.value)
		elseif r.name == "server_error" then
			bump(errors, `server {r.f1}: {r.f2}`)
		elseif r.name == "daily_bonus" then
			bump(daily, r.f2)
		end
	end
	if chatted then
		chatSessions += 1
	end
end

-- a text heatmap: one character per CELL x CELL studs, darker = more samples
local function heatmap(cells: { [string]: number }): { string }
	local minX, maxX, minZ, maxZ, top = math.huge, -math.huge, math.huge, -math.huge, 0
	for key, n in cells do
		local x, z = string.match(key, "(%-?%d+),(%-?%d+)")
		local cx, cz = tonumber(x) :: number, tonumber(z) :: number
		minX, maxX = math.min(minX, cx), math.max(maxX, cx)
		minZ, maxZ = math.min(minZ, cz), math.max(maxZ, cz)
		top = math.max(top, n)
	end
	if top == 0 or maxX - minX > 120 or maxZ - minZ > 120 then
		return { "(no samples, or too spread out to draw)" }
	end
	local ramp = { ".", ":", "-", "=", "+", "*", "#", "@" }
	local drawn =
		{ "```", `x {minX * CELL}..{(maxX + 1) * CELL}, z {minZ * CELL} (top) to {(maxZ + 1) * CELL}` }
	for cz = minZ, maxZ do
		local row = {}
		for cx = minX, maxX do
			local n = cells[`{cx},{cz}`]
			table.insert(row, if n then ramp[math.max(1, math.ceil(n / top * #ramp))] else " ")
		end
		table.insert(drawn, table.concat(row))
	end
	table.insert(drawn, "```")
	return drawn
end

table.insert(report, "")
table.insert(report, `# Player signals`)
table.insert(report, "")
table.insert(report, `## Hall heatmap ({CELL}-stud cells; @ busiest)`)
table.insert(report, "")
for _, line in heatmap(hallCells) do
	table.insert(report, line)
end
list("Hall: seconds spent in each zone (nearest prompt, or floor)", zoneTime)
list("Hall: the first three zones players went to", zoneFirst)
list("Hall: the last zone before leaving the game", zoneLast)
local stopNames: { string } = {}
for stop in stopCells do
	table.insert(stopNames, stop)
end
table.sort(stopNames)
for _, stop in stopNames do
	list(`{stop}: busiest {CELL}-stud cells`, stopCells[stop], 8)
end
list("Downs, grabs, loot and Hollow sightings (by stop, and where)", events, 40)
local shownVsUsed: { [string]: number } = {}
for k, n in promptShown do
	shownVsUsed[`{k}: shown to {n}, used {promptUsed[k] or 0}`] = n
end
list("Prompts: shown (sessions) against used (times)", shownVsUsed, 60)
list("Signs and fixtures players noticed (sessions)", signs)
list("Shop: tabs opened", shopTabs)
local funnel: { [string]: number } = {}
for id, n in shopLooked do
	funnel[`{id}: looked {n}, Robux BUY {shopPressed[id] or 0}, Brass bought {shopBrass[id] or 0}, too little Brass {shopRefused[id] or 0}`] =
		n
end
list("Shop funnel per item", funnel)
list("Robux prompts closed (item, result)", robux)
list("Wallets on leaving", wallets)
list("What riders wear at run start", wearing, 30)
list("Livery buyers: their livery on the train or not", liveries)
list('"Good run?" answers', ratings)
local fear: { [string]: number } = {}
for where, moved in fearMoved do
	fear[`{where}: median {math.round(median(table.clone(moved)))} studs in 5 s, {fearAboard[where] or 0} of {#moved} ended aboard`] =
		#moved
end
list("Fear: after first seeing a Hollow", fear)
list("How they came (followed a friend, invited, voice)", social)
list("Crews: friends aboard and players kept from the last run", crews)
list("Settings changed (which, to what)", settingsChanged)
list("Starting audio and graphics settings (sessions)", startingPreferences)
table.insert(report, "")
table.insert(report, "## Audio and graphics settings by session")
table.insert(report, "")
local recordedSessions: { string } = {}
for session in preferenceHistory do
	table.insert(recordedSessions, session)
end
table.sort(recordedSessions)
if #recordedSessions == 0 then
	table.insert(report, "- none recorded")
end
for _, session in recordedSessions do
	table.insert(report, `- **{session}**`)
	for _, line in preferenceHistory[session] do
		table.insert(report, line)
	end
end
list("Devices", devices)
list("Roblox graphics samples (older recorder)", gfx)
local pingLines: { [string]: number } = {}
for scene, values in pings do
	pingLines[`{scene}: median {math.round(median(table.clone(values)))} ms over {#values} reports`] = #values
end
list("Ping by scene", pingLines)
list("Daily first-run bonus claimed (days since the last one)", daily)
table.insert(report, "")
table.insert(report, `## Chat`)
table.insert(report, "")
table.insert(
	report,
	`- {chatSessions} of {sessionCount} sessions sent chat, {chatMessages} messages (counts only)`
)
list("Script errors", errors, 30)

fs.writeFile(out, table.concat(report, "\n") .. "\n")
print(`wrote {out} ({sessionCount} sessions)`)
