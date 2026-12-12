local Trail = require(Shared.Logic.Trail)

describe("Trail", function()
	it("counts walking and standing still in a window", function()
		local s = Trail.new(0)
		Trail.step(s, 0, 0, 0, 0, 1, 5)
		Trail.step(s, 10, 0, 0, 1, 1, 5) -- walked 10
		Trail.step(s, 10.2, 0, 0, 2, 1, 5) -- still
		Trail.step(s, 10.2, 0, 0, 3, 1, 5) -- still
		local distance, still = Trail.window(s, 10, 10)
		expect(distance).toBe(10)
		expect(still).toBe(2)
		expect((Trail.window(s, 11, 10))).toBe(nil)
	end)

	it("reports a stand-still only when it lasts long enough", function()
		local s = Trail.new(0)
		Trail.step(s, 0, 0, 0, 0, 1, 5)
		for t = 1, 3 do
			expect(Trail.step(s, 0, 0, 0, t, 1, 5)).toBe(nil)
		end
		expect(Trail.step(s, 5, 0, 0, 4, 1, 5)).toBe(nil) -- 3 s: too short
		for t = 5, 12 do
			Trail.step(s, 5, 0, 0, t, 1, 5)
		end
		expect(Trail.stillFor(s, 12)).toBe(8)
		expect(Trail.step(s, 9, 0, 0, 13, 1, 5)).toBe(9)
	end)

	it("does not count a train ride or teleport as walking", function()
		local s = Trail.new(0)
		Trail.step(s, 0, 0, 0, 0, 1, 5)
		Trail.step(s, 500, 0, 0, 1, 1, 5)
		expect((Trail.window(s, 10, 10))).toBe(0)
	end)

	it("ends a stand-still when the character goes away", function()
		local s = Trail.new(0)
		for t = 0, 6 do
			Trail.step(s, 0, 0, 0, t, 1, 5)
		end
		expect(Trail.step(s, nil, nil, nil, 7, 1, 5)).toBe(7)
	end)

	it("reports lulls between actions and beats", function()
		local s = Trail.new(0)
		local gap, since = Trail.mark(s, 4, "act", 10)
		expect(gap).toBe(nil)
		gap, since = Trail.mark(s, 20, "departure", 10)
		expect(gap).toBe(16)
		expect(since).toBe("act")
		gap, since = Trail.mark(s, 35, "act", 10)
		expect(gap).toBe(15)
		expect(since).toBe("departure")
	end)
end)
