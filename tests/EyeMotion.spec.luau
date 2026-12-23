local EyeMotion = require(Shared.Logic.EyeMotion)
local Tuning = require(Shared.Config.Tuning)

local FAR = 1000 -- a top above every eye

local function looking(x, y, z)
	return EyeMotion.eye(0, 5, 0, { X = x, Y = y, Z = z }, 70, 2, Tuning.Motion.ViewMargin)
end

describe("When a piece of the passing world is moved", function()
	it("matches how far a point really turns past the eye", function()
		local eye = looking(0, 0, 1)
		for _, at in { { 0, 30 }, { 200, 30 }, { 40, 300 }, { 900, 420 } } do
			local real = math.abs(math.atan2(at[2], at[1]) - math.atan2(at[2], at[1] - 0.01)) / 0.01
			local told = EyeMotion.turn(eye, at[1], at[1], at[2], at[2], FAR)
			expect(math.abs(real - told) < 0.001 * math.max(real, 0.01) + 1e-6).toBe(true)
		end
	end)
	it("never tells less than any point inside a piece", function()
		local eye = looking(0, 0, 1)
		local most = EyeMotion.turn(eye, 100, 220, 20, 420, FAR)
		for x = 100, 220, 20 do
			for z = 20, 420, 20 do
				expect(EyeMotion.turn(eye, x, x, z, z, FAR) <= most + 1e-9).toBe(true)
			end
		end
	end)
	it("moves what passes the window every frame at cruise", function()
		local perFrame = Tuning.Motion.CruiseSpeed / 60
		local step = Tuning.Motion.EyeStep
		expect(EyeMotion.due(looking(0, 0, 1), -30, 30, 6, 60, FAR, perFrame, step, 40)).toBe(true)
		expect(EyeMotion.due(looking(0, 0, 1), -60, 60, 20, 420, FAR, perFrame, step, 40)).toBe(true)
	end)
	it("lets the line far ahead wait", function()
		local step = Tuning.Motion.EyeStep
		expect(EyeMotion.due(looking(1, 0, 0), 600, 648, 0, 16, -4, 2, step, 40)).toBe(false)
	end)
	it("lets what is behind the camera lag, but not without end", function()
		local eye = looking(1, 0, 0)
		expect(EyeMotion.seen(eye, -300, -240, 60)).toBe(false)
		expect(EyeMotion.seen(eye, 240, 300, 60)).toBe(true)
		expect(EyeMotion.due(eye, -300, -240, 6, 60, FAR, 39, 0.005, 40)).toBe(false)
		expect(EyeMotion.due(eye, -300, -240, 6, 60, FAR, 41, 0.005, 40)).toBe(true)
	end)
	it("counts everything as seen beside the eye or when it looks steeply", function()
		expect(EyeMotion.seen(looking(1, 0, 0), -90, -20, 60)).toBe(true)
		expect(EyeMotion.seen(looking(0.1, -0.99, 0), -300, -240, 60)).toBe(true)
	end)
	it("sees the edges of the view", function()
		-- 70 degrees tall and twice as wide reaches about 54 degrees to each side
		local eye = looking(0, 0, 1)
		expect(EyeMotion.seen(eye, 100, 160, 100)).toBe(true)
		expect(EyeMotion.seen(eye, 2000, 2048, 16)).toBe(false)
	end)
end)
