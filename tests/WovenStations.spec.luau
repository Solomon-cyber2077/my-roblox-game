local DifficultyModel = require(Shared.Logic.DifficultyModel)
local LayoutGen = require(Shared.Logic.LayoutGen)
local StationReach = require(Shared.Logic.StationReach)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local Woven = require(Shared.Logic.Woven)
local WovenConfig = require(Shared.Config.Woven)
local CameraFacing = require(Shared.Logic.CameraFacing)

local SEEDS = 8
-- carrying slows a jog to this share of it (Tuning.Crew WalkSpeed: duo 17.85, solo 13.65)
local SOLO_CARRY = 13.65 / Tuning.Crew.WalkSpeed

local cache: { { id: string, plan: any } } = {}
local function eachTwin(fn: (string, any) -> ())
	if #cache == 0 then
		local ids = {}
		for _, base in WovenConfig.Bases do
			table.insert(ids, base .. WovenConfig.Suffix)
		end
		table.insert(ids, "Tutorial") -- the tutorial's stop is laid out woven too (Config/Stations)
		for _, id in ids do
			for seed = 1, SEEDS do
				table.insert(cache, { id = id, plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35) })
			end
		end
	end
	for _, entry in cache do
		fn(entry.id, entry.plan)
	end
end

-- studs from the train to the farthest walk-in building's nearest way out
local function farthestDoor(plan: any, reach: any): number
	local far = 0
	for _, building in plan.buildings do
		local best = math.huge
		for _, exit in building.plan.exits do
			local x, z = LayoutGen.toStation(building, exit.x, exit.z)
			local gx, gz = StationReach.tileOf(plan, x, z)
			local d = reach.dist[gz * plan.cols + gx]
			if d and d < best then
				best = d
			end
		end
		if best < math.huge then
			far = math.max(far, best)
		end
	end
	return far
end

describe("Woven stations", function()
	it("makes a twin of each base: same stop, each side scaled, never offered on its own", function()
		for _, base in WovenConfig.Bases do
			local twin = Stations.List[base .. WovenConfig.Suffix]
			local arch = Stations.List[base]
			expect(twin).toBeTruthy()
			expect(twin.base).toBe(base)
			expect(twin.weight).toBe(0)
			expect(twin.name).toBe(arch.name)
			expect(Stations.baseOf(twin.id)).toBe(base)
			expect(Stations.baseOf(base)).toBe(base)
			expect(table.find(Stations.Order, twin.id)).toBe(nil)
			local tile = Tuning.World.TileSize
			expect(twin.length).toBe(math.floor(arch.length * WovenConfig.Scale / tile + 0.5) * tile)
			expect(twin.depth).toBe(math.floor(arch.depth * WovenConfig.Scale / tile + 0.5) * tile)
		end
	end)

	it("replaces the chosen half for good when switched on, past stop 1", function()
		local base = WovenConfig.Bases[1]
		local twin = base .. WovenConfig.Suffix
		if not WovenConfig.Enabled then
			expect(Woven.pick(5, 3, base)).toBe(base)
		end
		local on = table.clone(WovenConfig) :: any
		on.Enabled = true
		for seed = 1, 50 do
			expect(Woven.pick(seed, 4, base, on)).toBe(twin)
		end
		expect(Woven.pick(5, 1, base, on)).toBe(base)
		expect(Woven.pick(5, 3, "Halt", on)).toBe("Halt")
		-- a twin left out of the replaced half is never picked
		on.Bases = {}
		expect(Woven.pick(5, 3, base, on)).toBe(base)
	end)

	it("splits the old stops in half: one half woven, the other kept old", function()
		local on = table.clone(WovenConfig) :: any
		on.Enabled = true
		local woven, old = 0, 0
		for _, id in Stations.Order do
			if Stations.List[id].weight <= 0 then
				continue -- the tutorial's stop
			end
			local twin = id .. WovenConfig.Suffix
			if table.find(WovenConfig.Bases, id) then
				expect(Stations.List[twin] ~= nil).toBe(true)
				local group, base = Woven.group(twin, on)
				expect(group).toBe("woven")
				expect(base).toBe(id)
				woven += 1
			else
				local group, base = Woven.group(id, on)
				expect(group).toBe("old")
				expect(base).toBe(id)
				old += 1
			end
		end
		expect(woven).toBe(old)
		local off = table.clone(WovenConfig) :: any
		off.Enabled = false
		expect(Woven.group("Halt", off)).toBe(nil)
	end)

	it("turns the yard and the grounds on for a twin, from its base's switch", function()
		local twin = WovenConfig.Bases[1] .. WovenConfig.Suffix
		for part, on in WovenConfig.Parts do
			if on then
				expect(Woven.part(twin, part)).toBe(Tuning.StationRemake.Enabled)
			end
		end
		expect(Woven.part(twin, "Trees")).toBe(Woven.part(WovenConfig.Bases[1], "Trees"))
	end)

	it("reaches all its loot on foot, walls its streets in and keeps the edge ring shut", function()
		eachTwin(function(id, plan)
			local reach = StationReach.measure(plan)
			if reach.unreachable > 0 then
				error(`{id}: {reach.unreachable} loot spots unreachable`)
			end
			expect(plan.yardWalls and #plan.yardWalls > 0).toBe(true)
			for k in reach.dist do
				local gx, gz = k % plan.cols, k // plan.cols
				local edge = gx == 0 or gx == plan.cols - 1 or gz == plan.rows - 1
				if edge and gz >= plan.safeRows then
					error(`{id} seed {plan.seed}: the edge ring is open at {gx},{gz}`)
				end
			end
			for _, c in plan.containers do
				if LayoutGen.sealedAt(plan, c.x, c.z) then
					error(`{id}: a {c.kind} lies in a shut yard`)
				end
			end
		end)
	end)

	it("leaves the payroll's spot at the back clear of anything built, dropped or stood", function()
		eachTwin(function(id, plan)
			local spot = plan.payroll
			if spot == nil then
				return
			end
			local gx, gz = StationReach.tileOf(plan, spot.x, spot.z)
			local half = Stations.Payroll.HalfTiles
			for _, list in { plan.structures, plan.buildings } do
				for _, b in list do
					if b.gz <= gz and b.gz + b.d > gz and b.gx <= gx + half and b.gx + b.w > gx - half then
						error(`{id}: a {b.kind} stands on the payroll's spot`)
					end
				end
			end
			for _, list in { plan.props, plan.containers, plan.loose } do
				for _, t in list do
					local tx, tz = StationReach.tileOf(plan, t.x, t.z)
					if t.slab ~= 1 and tz == gz and math.abs(tx - gx) <= half then
						error(`{id}: something lies on the payroll's spot`)
					end
				end
			end
		end)
	end)

	it("marks the main street where the Ember Watcher may never land", function()
		eachTwin(function(id, plan)
			expect(plan.noTeleport ~= nil).toBe(true)
			expect(plan.base).toBe(Stations.baseOf(id))
		end)
	end)

	it("keeps the walk-in houses' upstairs shut and about one building in three walk-in", function()
		eachTwin(function(id, plan)
			for _, building in plan.buildings do
				local upper = building.plan.upper
				if upper and #upper.rooms > 0 then
					-- only the stop's own landmarks keep a real upstairs
					expect(Stations.List[id].landmarks ~= nil).toBe(true)
					local own = false
					for _, rule in Stations.List[id].landmarks :: any do
						own = own or rule.kind == building.kind
					end
					if not own then
						error(`{id}: a {building.kind} has an open upstairs`)
					end
				end
			end
			local shells = 0
			for _, s in plan.structures do
				if string.sub(s.kind, 1, 5) == "Shell" then
					shells += 1
				end
			end
			local share = #plan.buildings / (#plan.buildings + shells)
			-- the tutorial's stop keeps its four walk-in cottages (owner 12-10: more enterable houses there)
			local most = if id == "Tutorial" then 0.6 else 0.55
			if share < 0.2 or share > most then
				error(`{id}: {#plan.buildings} walk-in of {#plan.buildings + shells}`)
			end
		end)
	end)

	it("gets a carrying player back from the farthest door inside the tightest clock", function()
		for _, base in WovenConfig.Bases do
			local arch = Stations.List[base]
			local params =
				DifficultyModel.params(1, arch, 4, nil, math.min(arch.minStation, Tuning.Run.StationCount))
			local open = params.dwell + params.lastCall
			eachTwin(function(id, plan)
				if Stations.baseOf(id) ~= base then
					return
				end
				local reach = StationReach.measure(plan)
				local door = farthestDoor(plan, reach)
				-- out at a jog, back carrying alone at a jog (no sprint: the worst case)
				local trip = door / Tuning.Crew.WalkSpeed + door / (Tuning.Crew.WalkSpeed * SOLO_CARRY)
				if trip * 2 > open then
					error(
						`{id}: {open} s open, the farthest door ({door} studs) is {trip} s out and back carrying`
					)
				end
				-- the farthest loot and back at a jog, with the margin every stop keeps (StationReach spec)
				local jog = StationReach.roundTrip(reach.farthestLoot, Tuning.Crew, false)
				if open < jog * 2.5 then
					error(`{id}: {open} s open, the farthest loot is {jog} s there and back at a jog`)
				end
			end)
		end
	end)

	it("nudges the view toward the train softly, only while moving and only from well behind", function()
		local cfg = WovenConfig.Nudge
		-- the train straight behind: it turns, but by no more than MaxRate a second
		local turned = CameraFacing.nudge(0, math.pi, 1 / 60, true, cfg)
		expect(math.abs(turned) > 0).toBe(true)
		expect(math.abs(turned) <= math.rad(cfg.MaxRate) / 60 + 1e-9).toBe(true)
		-- standing still: nothing
		expect(CameraFacing.nudge(0, math.pi, 1 / 60, false, cfg)).toBe(0)
		-- the train already inside the cone: left alone, never pointed at exactly
		expect(CameraFacing.nudge(0, math.rad(cfg.Behind - 5), 1 / 60, true, cfg)).toBe(0)
	end)
end)
