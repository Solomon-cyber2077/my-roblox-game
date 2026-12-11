local Audio = require(Shared.Config.Audio)
local Kit = require(Shared.Config.StationLife)
local Life = require(Shared.Logic.StationLife)
local Tuning = require(Shared.Config.Tuning)

describe("StationLife", function()
	it("is off by default, and crows know a Hollow from further than a crewmate", function()
		local cfg = Tuning.StationLife
		expect(cfg.Enabled).toBe(false)
		for id in cfg.Archetypes do
			expect(Tuning.StationRemake.Archetypes[id]).toBe(true) -- only where the stop is remade
		end
		expect(cfg.PhoneCrows > 0 and cfg.PhoneCrows <= cfg.Crows).toBe(true)
		expect(cfg.HollowStartle).toBeGreaterThan(cfg.CrewStartle)
		expect(Life.startled(math.huge, cfg.HollowStartle - 1, cfg.CrewStartle, cfg.HollowStartle)).toBe(true)
		expect(Life.startled(cfg.CrewStartle + 1, math.huge, cfg.CrewStartle, cfg.HollowStartle)).toBe(false)
	end)

	it("has every sound and kit piece the controller asks for", function()
		for _, name in
			{
				"CrowWings",
				"CrowAlarm",
				"CrowAlarm2",
				"CrowCall",
				"CrowCall2",
				"PaneWind",
				"TimberGroan",
				"TimberGroan2",
				"GateCreak",
				"GateCreak2",
				"GateCreak3",
				"GateRattle",
				"ShutterBang",
				"ShutterRattle",
				"GutterDrip",
				"GutterDrip2",
				"TarpFlap",
				"SignHinge",
				"ChainCreak",
			}
		do
			expect(Audio[name] ~= nil).toBe(true)
			expect(Audio[name].spatial).toBe(true)
		end
		for _, name in
			{
				"CrowPerch",
				"CrowHead",
				"CrowFly",
				"CrowArmL",
				"CrowArmR",
				"CrowHandL",
				"CrowHandR",
				"Shutter",
			}
		do
			local piece = Kit.Pieces[name]
			expect(piece ~= nil).toBe(true)
			expect(piece.size[1] > 0 and piece.size[2] > 0 and piece.size[3] > 0).toBe(true)
		end
		for _, name in Kit.TarpStrips do
			expect(Kit.Pieces[name] ~= nil).toBe(true)
		end
	end)

	it("blows one gust curve, in [0, 1], the same for everyone", function()
		local lo, hi = 1, 0
		for t = 0, 120, 0.25 do
			local g = Life.gust(t, 17, 11, 0.15)
			expect(g).toBeBetween(0, 1)
			expect(g).toBe(Life.gust(t, 17, 11, 0.15))
			lo, hi = math.min(lo, g), math.max(hi, g)
		end
		expect(lo).toBeLessThan(0.35) -- calms between
		expect(hi).toBeGreaterThan(0.6) -- and real gusts
	end)

	it("finds a pitched roof's ridge, steeper with the remade pitch but never past the cap", function()
		local plan = { height = 10, outerX = 8, outerZ = 6 }
		expect(Life.ridge(plan, "Flat", 0.8, 16, false, 1)).toBe(nil)
		local low = Life.ridge(plan, "Pitched", nil, 16, false, 1) :: any
		local steep = Life.ridge(plan, "Pitched", 0.8, 16, false, 1) :: any
		expect(low.z).toBe(0)
		expect(low.half).toBe(8)
		expect(steep.y).toBeGreaterThan(low.y)
		expect(steep.y).toBeAtMost(11 + 16)
		local bell = Life.ridge(plan, "Pitched", 0.8, 16, true, 1) :: any
		expect(bell.y).toBe(low.y)
	end)

	it("picks perches apart, a few to a roost, the same each time", function()
		local spots = {}
		for i = 1, 60 do
			table.insert(spots, { x = (i % 10) * 1.5, y = 10, z = math.floor(i / 10) * 1.5, roost = i % 4 })
		end
		local a = Life.pick(spots, 99, 12, 2.2, 3)
		local b = Life.pick(spots, 99, 12, 2.2, 3)
		expect(#a).toBeAtMost(12)
		expect(#a).toBe(#b)
		local count = {}
		for i, s in a do
			expect(s).toBe(b[i])
			count[s.roost] = (count[s.roost] or 0) + 1
			for j, o in a do
				if i ~= j then
					local d = math.sqrt((s.x - o.x) ^ 2 + (s.y - o.y) ^ 2 + (s.z - o.z) ^ 2)
					expect(d).toBeGreaterThan(2.2 - 1e-6)
				end
			end
		end
		for _, n in count do
			expect(n).toBeAtMost(3)
		end
	end)

	it("flies a crow up and away from its perch", function()
		local x0, y0, z0 = Life.flight(0, 5)
		expect(math.abs(x0) + math.abs(y0) + math.abs(z0)).toBeLessThan(0.01)
		local _, y1, z1 = Life.flight(1, 5)
		local _, y4, z4 = Life.flight(4, 5)
		expect(y1).toBeGreaterThan(2)
		expect(z4).toBeGreaterThan(z1)
		expect(z4).toBeGreaterThan(40) -- well away within the Away window
		expect(y4).toBeGreaterThan(y1)
		local arm, hand = Life.wings(0.3, 5)
		expect(math.abs(arm) + math.abs(hand)).toBeGreaterThan(0)
		expect(select(1, Life.wings(1, 5, true))).toBe(0)
	end)

	it("hears a shutter or gate hit its stop, and keeps a leaf off anyone in its sweep", function()
		expect(Life.hit(0.2, 0.05, 0.08, 2.95)).toBe(true)
		expect(Life.hit(2.9, 3.0, 0.08, 2.95)).toBe(true)
		expect(Life.hit(1, 1.2, 0.08, 2.95)).toBe(false)
		-- someone standing 2 studs out at 45 degrees: a leaf there is pushed off them, either way
		local p = { { math.cos(math.pi / 4) * 2, math.sin(math.pi / 4) * 2 } }
		local a = Life.clear(math.pi / 4, 4, p, 0, 1.5, 1)
		expect(math.abs(a - math.pi / 4)).toBeGreaterThan(0.4)
		expect(a).toBeBetween(0, 1.5)
		-- nobody near: untouched
		expect(Life.clear(0.7, 4, {}, 0, 1.5, 1)).toBe(0.7)
		-- someone behind the wall: untouched
		expect(Life.clear(0.7, 4, { { 1, -2 } }, 0, 1.5, 1)).toBe(0.7)
	end)

	it("swings and flaps within reason", function()
		for t = 0, 60, 0.5 do
			local g = Life.gust(t, 3, 11, 0.15)
			expect(math.abs(Life.sign(t, 3, g))).toBeLessThan(math.rad(40))
			expect(Life.tarp(t, 3, g, 2)).toBeBetween(0, math.rad(80))
			local yaw = Life.head(t, 3)
			expect(math.abs(yaw)).toBeAtMost(1.1 + 1e-6)
		end
	end)
end)
