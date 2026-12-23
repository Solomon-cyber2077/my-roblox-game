local StillArrival = require(Shared.Logic.StillArrival)
local Motion = require(Shared.Logic.Motion)
local Tuning = require(Shared.Config.Tuning)

local function piece(x, y, z, depth, light)
	return { size = { X = x, Y = y, Z = z }, depth = depth, light = light == true }
end

describe("The arriving copy of a stop", function()
	it("keeps the largest faces first and stays inside its limit", function()
		local picks =
			StillArrival.choose({ piece(1, 1, 1, 5), piece(40, 20, 1, 30), piece(10, 10, 1, 30) }, 2, 4, 170)
		expect(#picks).toBe(2)
		expect(picks[1].index).toBe(2)
		expect(picks[2].index).toBe(3)
	end)
	it("keeps a post at the platform before a wall far behind it", function()
		local picks = StillArrival.choose({ piece(20, 12, 1, 160), piece(1, 14, 1, 4) }, 1, 4, 170)
		expect(picks[1].index).toBe(2)
	end)
	it("keeps only the nearest lamps lit", function()
		local picks = StillArrival.choose(
			{ piece(1, 1, 1, 90, true), piece(1, 1, 1, 4, true), piece(9, 9, 1, 4) },
			5,
			1,
			170
		)
		expect(#picks).toBe(2)
		expect(picks[1].index).toBe(2)
		expect(picks[1].lit).toBe(true)
		expect(picks[2].lit).toBe(false)
	end)
	it("leaves out what stands beyond reach", function()
		expect(#StillArrival.choose({ piece(50, 50, 1, 400) }, 5, 5, 170)).toBe(0)
		expect(#StillArrival.choose({ piece(50, 1, 1, -14) }, 5, 5, 170)).toBe(0) -- the rails under the train
	end)
	it("ends at the dock, at rest, exactly as the doors' clock runs out", function()
		local total = Tuning.Run.ArrivalSeconds
		expect(Motion.arrivalOffset(total)).toBe(0)
		expect(math.abs(Motion.arrivalVelocity(total))).toBe(0)
		expect(Motion.arrivalOffset(0)).toBe(Motion.arrivalDistance())
	end)
end)
