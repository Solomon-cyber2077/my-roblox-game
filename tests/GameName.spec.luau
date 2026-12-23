--[[
	The game is Keepbound and its lobby is The Keep. The former names must not come back in anything
	players read, or in the tools that letter the painted art. Internal ids written as one word
	(LastTrainOut, DepotHall) are not text and stay.
]]

local fs = require("@lune/fs")

local FORMER = {
	"last train out",
	"last train co",
	"last train rly",
	"depot hall",
	"coldharbour",
	"the depot",
	'"depot"%s*,%s*"secondary"',
	"l%.t%.o",
	'"lto"',
}

-- Pictures replaced on 2026-12-22 because a former name is painted on them.
local RETIRED = {
	"71526834887238",
	"90497800231728",
	"125461446100305",
	"93337361364777",
	"136636009362926",
	"106367549348027",
	"74893363074773",
	"130929181825562",
	"126415823539685",
	"131270158014175",
	"116325397415200",
	"76957785407887",
	"114209098568040",
	"78844910549802",
	"73314730728971",
	"131669871197751",
	"98727915684338",
	"96903793223917",
	"85718881222615",
	"137787733781261",
	"82844215011448",
	"91999834340119",
	"74525656717633",
	"99993435012519",
	"124539771217195",
	"90614185428400",
	"137992450375142",
	"128392098322814",
}

-- Lowercase source without its comments, so notes about the past are free to name it.
local function code(source: string): string
	source = string.gsub(source, "%-%-%[%[.-%]%]", "")
	source = string.gsub(source, "%-%-[^\n]*", "")
	return string.lower(source)
end

local function walk(path: string, ending: string, visit: (string, string) -> ())
	for _, entry in fs.readDir(path) do
		local full = `{path}/{entry}`
		if fs.isDir(full) then
			walk(full, ending, visit)
		elseif string.sub(entry, -#ending) == ending then
			visit(full, fs.readFile(full))
		end
	end
end

describe("The game's name", function()
	it("never shows a former name to players", function()
		local found = {}
		walk("src", ".luau", function(file, source)
			local text = code(source)
			for _, name in FORMER do
				if string.find(text, name) then
					table.insert(found, `{file}: {name}`)
				end
			end
		end)
		expect(table.concat(found, "; ")).toBe("")
	end)

	it("never letters a former name on the painted art", function()
		local found = {}
		for _, dir in { "tools/uiart", "tools/trainshell" } do
			walk(dir, ".py", function(file, source)
				for _, name in { "LAST TRAIN OUT", "LAST TRAIN Co", '"LTO"', "L.T.O" } do
					if string.find(source, name, 1, true) then
						table.insert(found, `{file}: {name}`)
					end
				end
			end)
		end
		expect(table.concat(found, "; ")).toBe("")
	end)

	it("never links a retired picture that has a former name painted on it", function()
		local found = {}
		for _, ending in { ".luau", ".json" } do
			walk("src", ending, function(file, source)
				for _, id in RETIRED do
					if string.find(source, id, 1, true) then
						table.insert(found, `{file}: {id}`)
					end
				end
			end)
		end
		expect(table.concat(found, "; ")).toBe("")
	end)
end)
