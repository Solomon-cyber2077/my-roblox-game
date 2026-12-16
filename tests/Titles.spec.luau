--!strict

local Titles = require(Shared.Config.Titles)

describe("Hand titles", function()
	it("shows only Pungent Hand (rank 2) and Fledged Hand (a finished First Line)", function()
		expect(#Titles.List).toBe(2)
		local pungent, fledged = Titles.ById.pungent, Titles.ById.fledged
		expect(Titles.List[1]).toBe(pungent)
		expect(Titles.List[2]).toBe(fledged)
		expect(Titles.isUnlocked(pungent, 18, false)).toBe(false)
		expect(Titles.isUnlocked(pungent, 1, true)).toBe(false)
		expect(Titles.isUnlocked(pungent, 2, true)).toBe(true)
		expect(Titles.isUnlocked(fledged, 18, true, 0)).toBe(false)
		expect(Titles.isUnlocked(fledged, 18, true, nil)).toBe(false)
		expect(Titles.isUnlocked(fledged, 1, true, 1)).toBe(true)
		expect(Titles.isUnlocked(fledged, 1, false, 1)).toBe(false)
	end)

	it("keeps the hidden titles resolvable but never earned, so saved equips survive", function()
		for _, id in { "ragged", "crooked", "rancid", "fetid" } do
			local title = Titles.ById[id]
			expect(title ~= nil).toBe(true)
			expect(title.hidden).toBe(true)
			expect(Titles.isUnlocked(title, 18, true, 5)).toBe(false)
			expect(Titles.isUnread(title, 18, true, nil, 5)).toBe(false)
		end
		expect(Titles.ById[Titles.InitialId].hidden).toBe(true)
		for _, id in { "putrid", "blighted", "pestilent", "grotesque" } do
			expect(Titles.ById[id]).toBe(nil)
		end
	end)

	it("wears the equipped title when allowed, else Pungent Hand if earned, else none", function()
		expect(Titles.worn("fetid", 8, 0)).toBe(Titles.ById.pungent)
		expect(Titles.worn("fetid", 1, 0)).toBe(nil)
		expect(Titles.worn("ragged", 1, 0)).toBe(nil)
		expect(Titles.worn(nil, 3, 0)).toBe(Titles.ById.pungent)
		expect(Titles.worn("fledged", 1, 1)).toBe(Titles.ById.fledged)
		expect(Titles.worn("fledged", 2, 0)).toBe(Titles.ById.pungent)
		expect(Titles.worn("pungent", 2, 1)).toBe(Titles.ById.pungent)
	end)

	it("only sets an unread dot for an earned title the player has yet to open", function()
		local pungent = Titles.ById.pungent
		expect(Titles.isUnread(pungent, 2, false, nil)).toBe(false)
		expect(Titles.isUnread(pungent, 1, true, nil)).toBe(false)
		expect(Titles.isUnread(pungent, 2, true, nil)).toBe(true)
		local seen = { [Titles.seenKey(pungent.id)] = true }
		expect(Titles.isUnread(pungent, 2, true, seen)).toBe(false)
	end)

	it("assigns a distinct permanent color and id to each title", function()
		local colors = {}
		for _, title in Titles.All do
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
