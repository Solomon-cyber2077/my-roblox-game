local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local LampTone = require(Shared.Logic.LampTone)

local L = Tuning.StationLook

local function warmish(c: { number }): boolean
	return c[3] / c[1] < 0.56 and c[2] <= c[1] and c[2] >= c[3]
end

describe("LampTone", function()
	it("ships switched off", function()
		expect(L.Enabled).toBe(false)
	end)

	it("turns every station's lamp into a warm flame, never white", function()
		for _, arch in Stations.List do
			expect(LampTone.isLamp(arch.palette.light)).toBe(true)
			expect(warmish(LampTone.warm(arch.palette.light, L.Flame, L.FlameBlue))).toBe(true)
		end
	end)

	it("replaces white light, leaves flame-red and moonlight alone", function()
		local white = LampTone.warm({ 230, 236, 255 }, L.Flame, L.FlameBlue)
		expect(white[1]).toBe(L.Flame[1])
		expect(white[3]).toBe(L.Flame[3])
		expect(LampTone.isLamp({ 214, 70, 34 })).toBe(false) -- the danger lamps' red glass
		expect(LampTone.isLamp({ 150, 172, 215 })).toBe(false) -- the buildings' moonlight
		expect(LampTone.isLamp({ 26, 24, 22 })).toBe(false)
		expect(LampTone.isLamp({ 255, 214, 160 })).toBe(true) -- a lit window
	end)

	it("makes the glass the same hue, dimmer", function()
		local g = LampTone.glass(L.Flame, L.Glass)
		expect(g[1]).toBeLessThan(255)
		expect(math.abs(g[1] / g[3] - L.Flame[1] / L.Flame[3])).toBeLessThan(0.1)
	end)
end)
