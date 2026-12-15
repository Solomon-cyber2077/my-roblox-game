--!strict
-- Each player's own screen: their own livery when they wear one, else the crew's pick (owner 2026-12-15).

local Cosmetics = require(Shared.Config.Cosmetics)
local Catalog = require(Shared.Logic.Catalog)

local ISSUED = Cosmetics.Defaults.Livery

local function aLivery(paid: boolean): string
	for _, def in Cosmetics.All do
		if def.category == "Livery" and not def.default and ((def.robux ~= nil) == paid) then
			return def.id
		end
	end
	error("no such livery")
end

describe("Livery each player sees", function()
	local paid = aLivery(true)
	local other = aLivery(false)

	it("shows the player's own livery over the crew's", function()
		expect(Catalog.liveryToShow(paid, true, other)).toBe(paid)
	end)

	it("shows the crew's pick to a player in the issued livery", function()
		expect(Catalog.liveryToShow(ISSUED, true, paid)).toBe(paid)
		expect(Catalog.liveryToShow(nil, false, paid)).toBe(paid)
	end)

	it("never shows a livery the player may not use", function()
		expect(Catalog.liveryToShow(paid, false, other)).toBe(other)
		expect(Catalog.liveryToShow(paid, false, nil)).toBe(ISSUED)
	end)

	it("ignores ids that are not liveries", function()
		expect(Catalog.liveryToShow("lantern_signal", true, "lantern_ember")).toBe(ISSUED)
		expect(Catalog.liveryToShow("no_such_item", true, 42)).toBe(ISSUED)
	end)

	it("falls back to the issued livery when the crew has none named", function()
		expect(Catalog.liveryToShow(nil, false, nil)).toBe(ISSUED)
	end)
end)
