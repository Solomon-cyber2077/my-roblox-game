local Budget = require(Shared.Logic.StationBudget)
describe("Station decoration budget", function()
	it("pauses on a hitch until three stable seconds", function()
		local s = Budget.new()
		expect(Budget.step(s, 0.25)).toBe(0)
		for _ = 1, 89 do
			expect(Budget.step(s, 1 / 30)).toBe(0)
		end
		Budget.step(s, 0.06)
		for _ = 1, 89 do
			expect(Budget.step(s, 1 / 30)).toBe(0)
		end
		Budget.step(s, 1 / 30)
		expect(Budget.step(s, 1 / 30)).toBe(8)
	end)
	it("tolerates an isolated slow frame and throttles sustained load", function()
		local s = Budget.new()
		expect(Budget.step(s, 0.05)).toBe(12)
		for _ = 1, 7 do
			Budget.step(s, 0.05)
		end
		expect(Budget.step(s, 0.05)).toBe(2)
		expect(Budget.step(s, 0.1)).toBe(0)
		for _ = 1, 181 do
			Budget.step(s, 1 / 60)
		end
		expect(Budget.step(s, 1 / 60)).toBe(24)
	end)
end)
