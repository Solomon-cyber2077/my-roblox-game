--!strict

local Titles = require(Shared.Config.Titles)

describe("Hand titles", function()
	it("unlocks the first release's titles at the Hall or their exact crew rank", function()
		expect(#Titles.List).toBe(5)
		expect(Titles.List[1].id).toBe(Titles.InitialId)
		local ranks = { 2, 4, 6, 8 }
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

	it("omits the unreleased titles from the equip and notification catalog", function()
		for _, id in { "putrid", "blighted", "pestilent", "grotesque" } do
			expect(Titles.ById[id]).toBe(nil)
		end
	end)

	it("only sets an unread dot for an earned title the player has yet to open", function()
		local first = Titles.List[1]
		local nextTitle = Titles.List[2]
		expect(Titles.isUnread(first, 1, false, nil)).toBe(false)
		expect(Titles.isUnread(first, 1, true, nil)).toBe(true)
		expect(Titles.isUnread(nextTitle, 1, true, nil)).toBe(false)
		local seen = { [Titles.seenKey(first.id)] = true }
		expect(Titles.isUnread(first, 2, true, seen)).toBe(false)
		expect(Titles.isUnread(nextTitle, 2, true, seen)).toBe(true)
		seen[Titles.seenKey(nextTitle.id)] = true
		expect(Titles.isUnread(nextTitle, 2, true, seen)).toBe(false)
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
