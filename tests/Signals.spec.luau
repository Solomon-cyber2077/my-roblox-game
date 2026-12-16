local Signals = require(Shared.Logic.Signals)
local Config = require(Shared.Config.Telemetry)

describe("Signals", function()
	it("makes ids the Seen remote accepts", function()
		expect(Signals.id("Board_Car 2")).toBe("Board_Car_2")
		expect(Signals.id("  ")).toBe("none")
		expect(Signals.id("Talk|Mabel!")).toBe("Talk_Mabel")
		expect(#Signals.id(string.rep("a", 80))).toBe(48)
		expect(string.match(Signals.id("Ember Lamp · 49 R$"), "^[%w_]+$") ~= nil).toBe(true)
	end)

	it("keeps a once-kind once and stops each kind at its cap", function()
		local counts, seen = {}, {}
		expect(Signals.accept(counts, seen, "prompt", "Board_Car")).toBe("prompt|Board_Car")
		expect(Signals.accept(counts, seen, "prompt", "Board_Car")).toBe(nil)
		expect(Signals.accept(counts, seen, "made_up", "x")).toBe(nil)
		for _ = 1, Signals.ClientKinds.shop_tab.cap do
			expect(Signals.accept(counts, seen, "shop_tab", "Lantern") ~= nil).toBe(true)
		end
		expect(Signals.accept(counts, seen, "shop_tab", "Lantern")).toBe(nil)
	end)

	it("buckets Brass on the shop's price steps and reads the wallet", function()
		expect(Signals.brass(0)).toBe("0")
		expect(Signals.brass(99)).toBe("1-99")
		expect(Signals.brass(270)).toBe("270-899")
		expect(Signals.brass(5000)).toBe("900+")
		local prices = { a = 270, b = 900 }
		expect(Signals.cheapestUnowned(prices, { a = true })).toBe(900)
		expect(Signals.cheapestUnowned(prices, { a = true, b = true })).toBe(nil)
		expect(Signals.wallet(300, 270)).toBe("can_buy")
		expect(Signals.wallet(100, 270)).toBe("saving_up")
		expect(Signals.wallet(100, nil)).toBe("all_owned")
	end)

	it("counts crew carried over from the last run", function()
		expect(Signals.repeatCrew(nil, { 1, 2 })).toBe(0)
		expect(Signals.repeatCrew({ [1] = true, [3] = true }, { 1, 2, 3 })).toBe(2)
	end)

	it("keeps a position sample on movement or after a while", function()
		expect(Signals.keepPosition(nil, nil, nil, 0, 0, 0, 2, 15)).toBe(true)
		expect(Signals.keepPosition(0, 0, 0, 1, 1, 3, 2, 15)).toBe(false)
		expect(Signals.keepPosition(0, 0, 0, 2, 0, 3, 2, 15)).toBe(true)
		expect(Signals.keepPosition(0, 0, 0, 0, 0, 15, 2, 15)).toBe(true)
	end)

	it("asks for a rating on the 2nd run, then every 3rd, never the first", function()
		local asked = {}
		for runs = 0, 9 do
			if Signals.askRating(runs) then
				table.insert(asked, runs)
			end
		end
		expect(table.concat(asked, ",")).toBe("2,5,8")
	end)

	it("reads the input type", function()
		expect(Signals.input(true, false, false)).toBe("touch")
		expect(Signals.input(false, true, false)).toBe("gamepad")
		expect(Signals.input(false, true, true)).toBe("keyboard")
		expect(Signals.input(false, false, false)).toBe("unknown")
	end)

	it("lists every shop item and both new events in the telemetry vocabulary", function()
		expect(table.find(Config.Vocab.ShopItem, "other") ~= nil).toBe(true)
		expect(table.find(Config.Vocab.ShopItem, "pack_midnight") ~= nil).toBe(true)
		expect(Config.Events.robux_prompt ~= nil).toBe(true)
		expect(Config.Events.run_rating ~= nil).toBe(true)
	end)
end)
