local LobbyIdle = require(Shared.Logic.LobbyIdle)

describe("LobbyIdle", function()
	it("waits for the supplied delay and attempts once", function()
		local state = LobbyIdle.new(10, 12)
		expect(LobbyIdle.step(state, 10, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 21.99, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 22, true, false)).toBe(true)
		expect(LobbyIdle.step(state, 30, true, false)).toBe(false)
	end)

	it("resets while blocked or held", function()
		local state = LobbyIdle.new(0, 5)
		expect(LobbyIdle.step(state, 5, false, false)).toBe(false)
		expect(LobbyIdle.step(state, 5, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 6, true, true)).toBe(false)
		expect(LobbyIdle.step(state, 10.99, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 11, true, false)).toBe(true)
	end)

	it("supports an explicit reset and backward clock", function()
		local state = LobbyIdle.new(10, 2)
		expect(LobbyIdle.step(state, 10, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 12, true, false)).toBe(true)
		LobbyIdle.reset(state, 30)
		expect(LobbyIdle.step(state, 31, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 29, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 31, true, false)).toBe(true)
		expect(LobbyIdle.step(state, 32, true, false)).toBe(false)
	end)

	it("requires a fresh eligibility interval and detects backward samples", function()
		local state = LobbyIdle.new(0, 12)
		expect(LobbyIdle.step(state, 0, false, false)).toBe(false)
		expect(LobbyIdle.step(state, 12, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 12.01, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 23.99, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 24, true, false)).toBe(true)
		expect(LobbyIdle.step(state, 25, true, false)).toBe(false)
		expect(LobbyIdle.step(state, 24, true, false)).toBe(false)
	end)

	it("rejects invalid constructor values", function()
		local finiteOk = pcall(function()
			LobbyIdle.new(math.huge, 1)
		end)
		local delayOk = pcall(function()
			LobbyIdle.new(0, -1)
		end)
		expect(finiteOk).toBe(false)
		expect(delayOk).toBe(false)
	end)

	it("ramps the orbit's angular speed, then holds it", function()
		local rate = math.rad(2)
		expect(LobbyIdle.orbitAngle(0, 2, 1.5)).toBe(0)
		expect(LobbyIdle.orbitAngle(-1, 2, 1.5)).toBe(0)
		expect(math.abs(LobbyIdle.orbitAngle(0.75, 2, 1.5) - rate * 0.75 * 0.75 / 3) < 1e-12).toBe(true)
		expect(math.abs(LobbyIdle.orbitAngle(1.5, 2, 1.5) - rate * 0.75) < 1e-12).toBe(true)
		local a = LobbyIdle.orbitAngle(10, 2, 1.5)
		local b = LobbyIdle.orbitAngle(11, 2, 1.5)
		expect(math.abs((b - a) - rate) < 1e-12).toBe(true)
		expect(math.abs(LobbyIdle.orbitAngle(180.75, 2, 1.5) - 2 * math.pi) < 1e-9).toBe(true)
		expect(LobbyIdle.orbitAngle(0 / 0, 2, 1.5)).toBe(0)
		expect(LobbyIdle.orbitAngle(3, 2, 0)).toBe(rate * 3)
	end)

	it("eases the drift in, then breathes without stopping", function()
		local rate = math.rad(2)
		expect(LobbyIdle.driftAngle(0, 2, 6, 0.3, 28)).toBe(0)
		expect(LobbyIdle.driftAngle(0 / 0, 2, 6, 0.3, 28)).toBe(0)
		-- eased: slower than the linear ramp early on, the same total at the end of the ramp
		expect(LobbyIdle.driftAngle(1, 2, 6, 0, 28) < LobbyIdle.orbitAngle(1, 2, 6)).toBe(true)
		expect(math.abs(LobbyIdle.driftAngle(6, 2, 6, 0.3, 28) - rate * 3) < 1e-12).toBe(true)
		-- no sway: a steady turn after the ramp
		local a = LobbyIdle.driftAngle(20, 2, 6, 0, 28)
		expect(math.abs(LobbyIdle.driftAngle(21, 2, 6, 0, 28) - a - rate) < 1e-12).toBe(true)
		-- with sway: speed stays between (1 - sway) and (1 + sway) of the rate, always forward
		local prev = LobbyIdle.driftAngle(0, 2, 6, 0.3, 28)
		local lo, hi = math.huge, 0
		for i = 1, 2000 do
			local t = i * 0.05
			local cur = LobbyIdle.driftAngle(t, 2, 6, 0.3, 28)
			local speed = (cur - prev) / 0.05
			expect(speed > 0).toBe(true)
			if t > 7 then
				lo, hi = math.min(lo, speed), math.max(hi, speed)
			end
			prev = cur
		end
		expect(lo > rate * 0.69 and lo < rate * 0.72).toBe(true)
		expect(hi > rate * 1.28 and hi < rate * 1.31).toBe(true)
	end)

	it("turns the drift towards the open middle of the hall", function()
		-- focus at the origin, camera 10 south (+z); hall centre to the east (+x)
		-- a positive yaw moves the camera along (dz, -dx) = (+10, 0): east
		expect(LobbyIdle.driftSign(0, 10, 0, 0, 50, 10)).toBe(1)
		expect(LobbyIdle.driftSign(0, 10, 0, 0, -50, 10)).toBe(-1)
		expect(LobbyIdle.driftSign(0, 0, 0, 0, 5, 5)).toBe(1)
	end)

	it("moves the piano envelope at its own rise and fall rates", function()
		expect(LobbyIdle.approach(0, 1, 1.5, 1, 0.75)).toBe(0.5)
		expect(LobbyIdle.approach(0.9, 1, 1.5, 1, 1)).toBe(1)
		expect(LobbyIdle.approach(1, 0, 1.5, 1, 0.25)).toBe(0.75)
		expect(LobbyIdle.approach(0.1, 0, 1.5, 1, 1)).toBe(0)
		expect(LobbyIdle.approach(0.4, 1, 1.5, 1, 0)).toBe(0.4)
		expect(LobbyIdle.approach(0.4, 1, 0, 1, 0.1)).toBe(1)
		expect(LobbyIdle.approach(0 / 0, 1, 1.5, 1, 0.1)).toBe(0)
	end)

	it("keeps idle to the hall floor", function()
		local hall = { HalfX = 111, MinZ = -21, MaxZ = 71, MinY = -4, MaxY = 30 }
		expect(LobbyIdle.inHall(0, 3, 10, hall)).toBe(true)
		expect(LobbyIdle.inHall(110.9, 3, 70.9, hall)).toBe(true)
		expect(LobbyIdle.inHall(0, 3, -24, hall)).toBe(false) -- on the track
		expect(LobbyIdle.inHall(112, 3, 10, hall)).toBe(false) -- through the end wall
		expect(LobbyIdle.inHall(0, 3, 72, hall)).toBe(false) -- through the back wall
		expect(LobbyIdle.inHall(0, -10, 10, hall)).toBe(false) -- fallen through
		expect(LobbyIdle.inHall(0, 40, 10, hall)).toBe(false) -- up in the roof
		expect(LobbyIdle.inHall(0 / 0, 3, 10, hall)).toBe(false)
	end)
end)
