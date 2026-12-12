--!strict

local Titles = require(Shared.Config.Titles)

describe("Hand titles", function()
	it("unlocks each title at the Hall or its exact crew rank", function()
		expect(#Titles.List).toBe(9)
		expect(Titles.List[1].id).toBe(Titles.InitialId)
		local ranks = { 2, 4, 6, 8, 10, 12, 14, 18 }
		for index, title in Titles.List do
			expect(Titles.isUnlocked(title, 18, false)).toBe(false)
			local rank = ranks[index - 1]
			expect(title.rank).toBe(rank)
			if rank then
				expect(Titles.isUnlocked(title, rank - 1, true)).toBe(false)
			end
			expect(Titles.isUnlocked(title, rank or 1, true)).toBe(true)
		end
	end)

	it("assigns a distinct permanent color and id to each title", function()
		local colors = {}
		for _, title in Titles.List do
			expect(colors[title.color]).toBe(nil)
			expect(Titles.ById[title.id]).toBe(title)
			colors[title.color] = true
		end
	end)

	it("offers all four session colors initially and skips the previous color on rejoin", function()
		expect(#Titles.NameColors).toBe(4)
		for previous = 0, 4 do
			local chosen = {}
			local count = if previous == 0 then 4 else 3
			for roll = 1, count do
				local index = Titles.nextNameColorIndex(previous, roll)
				expect(Titles.validNameColorIndex(index)).toBe(true)
				expect(index == previous).toBe(false)
				expect(chosen[index]).toBe(nil)
				chosen[index] = true
			end
		end
	end)
end)
