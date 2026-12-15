--!strict
-- The crew clothing range: no hats or caps, every uniform described, and old saves that still name
-- the retired hats load and shop as before.

local Config = require(Shared.Config.CrewClothing)
local Cosmetics = require(Shared.Config.Cosmetics)
local Catalog = require(Shared.Logic.Catalog)
local Rules = require(Shared.Logic.CrewClothing)
local Npcs = require(Shared.Config.Npcs)
local Progression = require(Shared.Config.Progression)

local RETIRED =
	{ "hat_none", "hat_conductor", "hat_signalman", "hat_clerk", "hat_goggles", "hat_lampcap", "hat_topper" }

describe("Crew clothing range", function()
	it("sells no hats or caps", function()
		for _, def in Cosmetics.All do
			expect((def.category :: string) ~= "Headwear").toBe(true)
			expect(string.sub(def.id, 1, 4) ~= "hat_").toBe(true)
		end
		for _, category in Cosmetics.Categories do
			expect(category ~= "Headwear").toBe(true)
		end
		for _, def in Npcs.List do
			if def.cosmetic then
				expect(Cosmetics.ById[def.cosmetic] ~= nil).toBe(true)
			end
		end
		for _, milestone in Progression.Milestones do
			local cosmetic = milestone.reward.cosmetic
			if cosmetic then
				expect(Cosmetics.ById[cosmetic] ~= nil).toBe(true)
			end
		end
	end)

	it("gives every uniform its own line in the shop", function()
		local seen: { [string]: boolean } = {}
		for _, recipe in Config.List do
			expect(#recipe.description > 0).toBe(true)
			expect(#recipe.description <= 90).toBe(true) -- two lines on a phone card
			expect(seen[recipe.description]).toBe(nil)
			seen[recipe.description] = true
			expect(Cosmetics.ById[recipe.id].description).toBe(recipe.description)
		end
	end)

	it("keeps old saves that still hold hats", function()
		local owned: { [string]: boolean } = { lantern_ember = true }
		for _, id in RETIRED do
			owned[id] = true
			expect(Cosmetics.ById[id]).toBe(nil)
			expect(Catalog.isOwned(owned, id)).toBe(false)
			expect(Catalog.canUse(owned, id, 1, false)).toBe(false)
			expect((Catalog.canBuyWithBrass(owned, 99999, id, 0))).toBe("Unknown")
		end
		-- the rest of the locker is untouched
		expect(Catalog.isOwned(owned, "lantern_ember")).toBe(true)
		local profile: any = {
			owned = owned,
			equipped = { Lantern = "lantern_ember", Headwear = "hat_topper", Uniform = "uniform_smokebox" },
		}
		Rules.migrate(profile)
		expect(profile.equipped.Lantern).toBe("lantern_ember")
		expect(profile.equipped.Headwear).toBe("hat_topper") -- left as saved, ignored by the game
		expect(profile.equipped.Uniform).toBe("uniform_smokebox")
		expect(profile.owned.hat_topper).toBe(true)
	end)

	it("picks the clean or worn pair, and refuses a broken one", function()
		local recipe = Config.List[1]
		local shirt, pants = Rules.garments(recipe, false)
		expect(shirt).toBe(recipe.shirt)
		expect(pants).toBe(recipe.pants)
		shirt, pants = Rules.garments(recipe, true)
		expect(shirt).toBe(recipe.wornShirt)
		expect(pants).toBe(recipe.wornPants)
		local broken: any = table.clone(recipe)
		broken.wornPants = 0
		shirt, pants = Rules.garments(broken, true)
		expect(shirt).toBe(nil)
		expect(pants).toBe(nil)
		expect((Rules.garments(nil, false))).toBe(nil)
	end)

	it("keeps both switches off", function()
		expect(Config.Enabled).toBe(false)
		expect(Config.WearEnabled).toBe(false)
		expect(Cosmetics.Hidden.Uniform).toBe(true)
	end)
end)
