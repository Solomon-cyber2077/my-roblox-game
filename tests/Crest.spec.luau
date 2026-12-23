local Crest = require(Shared.Config.Crest)
local TrainShell = require(Shared.Config.TrainShell)

describe("Crest", function()
	it("has both pictures uploaded", function()
		expect(Crest.floor > 0).toBe(true)
		expect(Crest.simple > 0).toBe(true)
		expect(Crest.floor ~= Crest.simple).toBe(true)
	end)

	it("puts one on each side of its cars, inside the car and clear of the ends", function()
		for name, spots in Crest.Cars do
			local car = TrainShell.Cars[name]
			expect(car ~= nil).toBe(true)
			local sides = {}
			for _, spot in spots do
				sides[spot.side] = true
				expect(spot.x - Crest.CAR_DIAMETER / 2 > car.x0 + 1).toBe(true)
				expect(spot.x + Crest.CAR_DIAMETER / 2 < car.x1 - 1).toBe(true)
			end
			expect(sides[1] and sides[-1]).toBe(true)
		end
	end)
end)
