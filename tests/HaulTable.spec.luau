local HaulTable = require(Shared.Logic.HaulTable)
local Config = require(Shared.Config.HaulTable)
local Items = require(Shared.Config.Items)

local function stop(n: number, coal: number, parts: number, relics: number)
	return { stop = n, haul = { coal = coal, parts = parts, relics = relics, downs = 0 } }
end

local function run(stops: number): { any }
	local log = {}
	for n = 1, stops do
		table.insert(log, stop(n, 9, 4, 2))
	end
	return log
end

describe("HaulTable", function()
	it("is on (owner, 12-09)", function()
		expect(Config.Enabled).toBe(true)
	end)

	it("lays out a stop's banked valuables first, the very ones", function()
		local log = {
			{
				stop = 1,
				haul = {
					coal = 3,
					parts = 2,
					relics = 0,
					downs = 0,
					valuableIds = { "Sovereign", "SilverWatch" },
				},
			},
		}
		local pieces = HaulTable.pieces(log, Config, 16)
		expect(pieces[1].item).toBe("Sovereign")
		expect(pieces[2].item).toBe("SilverWatch")
		expect(#pieces <= Config.PerStop).toBe(true)
	end)

	it("only uses items the game has", function()
		for _, list in { Config.Relics, Config.Parts, { Config.Lump, Config.Sack } } do
			for _, id in list do
				expect(Items[id] ~= nil).toBe(true)
			end
		end
	end)

	it("only gives meshes to items the game has, each with its texture", function()
		local ItemMeshes = require(Shared.Config.ItemMeshes)
		for id, asset in ItemMeshes do
			expect(Items[id] ~= nil).toBe(true)
			expect(asset.mesh > 0 and asset.texture > 0).toBe(true)
		end
	end)

	it("has room on the tables for the full cap", function()
		expect(#HaulTable.slots(Config, 1) >= Config.Cap.Quality).toBe(true)
		expect(Config.Cap.Performance > 0).toBe(true)
		expect(Config.Cap.Performance < Config.Cap.Quality).toBe(true)
	end)

	it("lays nothing out before a stop has banked anything", function()
		expect(#HaulTable.layout(nil, Config, 5, "Quality")).toBe(0)
		expect(#HaulTable.layout({}, Config, 5, "Quality")).toBe(0)
		expect(#HaulTable.layout({ { stop = 1, haul = nil } }, Config, 5, "Quality")).toBe(0)
		expect(#HaulTable.layout({ stop(1, 0, 0, 0) }, Config, 5, "Quality")).toBe(0)
	end)

	it("gives each stop its relics, then its parts, then its coal", function()
		local p = HaulTable.pieces({ stop(1, 3, 3, 1) }, Config, 99)
		expect(#p).toBe(4) -- 1 relic, 2 part pieces (3 parts, 2 each), 1 lump
		expect(table.find(Config.Relics, p[1].item) ~= nil).toBe(true)
		expect(table.find(Config.Parts, p[2].item) ~= nil).toBe(true)
		expect(p[4].item).toBe(Config.Lump)
		local big = HaulTable.pieces({ stop(1, Config.SackAt, 0, 0) }, Config, 99)
		expect(big[1].item).toBe(Config.Sack)
	end)

	it("shows the very relics banked when the log names them", function()
		local entry: any = stop(1, 0, 0, 2)
		entry.haul.relicIds = { "TicketPunch", "PocketWatch" }
		local p = HaulTable.pieces({ entry }, Config, 99)
		expect(#p).toBe(2)
		expect(p[1].item).toBe("TicketPunch")
		expect(p[2].item).toBe("PocketWatch")
	end)

	it("caps one stop so it can't fill the tables alone", function()
		expect(#HaulTable.pieces({ stop(1, 50, 50, 50) }, Config, 99)).toBe(Config.PerStop)
	end)

	it("grows over the run and never moves what is already down", function()
		local early = HaulTable.layout(run(2), Config, 42, "Quality")
		local later = HaulTable.layout(run(4), Config, 42, "Quality")
		expect(#later > #early).toBe(true)
		for i, a in early do
			local b = later[i]
			expect(b.key).toBe(a.key)
			expect(b.item).toBe(a.item)
			expect(b.x).toBe(a.x)
			expect(b.z).toBe(a.z)
			expect(b.yaw).toBe(a.yaw)
		end
	end)

	it("keeps the oldest pieces once the cap is reached", function()
		local full = HaulTable.layout(run(20), Config, 3, "Quality")
		expect(#full).toBe(Config.Cap.Quality)
		expect(full[1].stop).toBe(1)
		local phone = HaulTable.layout(run(20), Config, 3, "Performance")
		expect(#phone).toBe(Config.Cap.Performance)
		for i, a in phone do
			expect(full[i].key).toBe(a.key) -- Performance shows the same first pieces, fewer of them
		end
	end)

	it("is the same layout for the same run, and a different one for another run", function()
		local a = HaulTable.layout(run(6), Config, 77, "Quality")
		local b = HaulTable.layout(run(6), Config, 77, "Quality")
		local c = HaulTable.layout(run(6), Config, 78, "Quality")
		local differs = false
		for i, p in a do
			expect(b[i].x).toBe(p.x)
			expect(b[i].z).toBe(p.z)
			expect(b[i].item).toBe(p.item)
			if c[i].x ~= p.x or c[i].z ~= p.z then
				differs = true
			end
		end
		expect(differs).toBe(true)
	end)

	it("never overlaps two pieces and keeps every piece on its table", function()
		for seed = 1, 25 do
			local placed = HaulTable.layout(run(20), Config, seed, "Quality")
			for i, a in placed do
				local ra = HaulTable.footprint(a.item) * a.scale
				local onTable = false
				for _, rect in Config.Tables do
					if
						a.x - ra >= rect.x0
						and a.x + ra <= rect.x1
						and a.z - ra >= rect.z0
						and a.z + ra <= rect.z1
					then
						onTable = true
					end
				end
				expect(onTable).toBe(true)
				expect(a.scale <= Config.Scale).toBe(true)
				for j = i + 1, #placed do
					local b = placed[j]
					local rb = HaulTable.footprint(b.item) * b.scale
					local gap = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
					expect(gap >= ra + rb).toBe(true)
				end
			end
		end
	end)
end)
