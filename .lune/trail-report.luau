--[[
	Where players stand around: reads recorder CSV (the `telemetry dump` format,
	key,session,seq,t,name,value,f1,f2,f3) and writes a Markdown summary of the trail, still, lull and
	input records.

	Run with:  lune run trail-report dump1.csv [dump2.csv ...] [--out=trail-report.md]

	Sections: dead time by phase (lulls), stand-still by phase and spot, the nearest prompts players
	stood beside, idle input windows (no camera, taps or keys), and each session's last 30 seconds.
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
		return a.t < b.t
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
fs.writeFile(out, table.concat(report, "\n") .. "\n")
print(`wrote {out} ({sessionCount} sessions)`)
