local CameraFacing = require(Shared.Logic.CameraFacing)

local function v(x: number, y: number, z: number): any
	return { X = x, Y = y, Z = z }
end

describe("CameraFacing", function()
	it("reads the heading of a look vector as CFrame.Angles yaw", function()
		expect(CameraFacing.yaw(0, -1)).toBe(0)
		expect(math.abs((CameraFacing.yaw(-1, 0) :: number) - math.pi / 2) < 1e-9).toBe(true)
		expect(math.abs(math.abs(CameraFacing.yaw(0, 1) :: number) - math.pi) < 1e-9).toBe(true)
	end)

	it("has no heading looking straight up or down", function()
		expect(CameraFacing.yaw(0, 0)).toBe(nil)
		expect(CameraFacing.yaw(0.0001, 0.0001)).toBe(nil)
	end)

	it("turns the short way across the seam", function()
		local d = CameraFacing.delta(math.pi - 0.1, -math.pi + 0.1)
		expect(math.abs(d - 0.2) < 1e-9).toBe(true)
		expect(math.abs(CameraFacing.delta(0.1, -0.1) + 0.2) < 1e-9).toBe(true)
	end)

	it("closes the gap without snapping and the same at any frame rate", function()
		local once = CameraFacing.turn(0, 1, 0.1, 18)
		expect(once > 0.8 and once < 1).toBe(true)
		local twice = CameraFacing.turn(CameraFacing.turn(0, 1, 0.05, 18), 1, 0.05, 18)
		expect(math.abs(once - twice) < 1e-9).toBe(true)
	end)

	it("holds still with no time or no rate", function()
		expect(CameraFacing.turn(0.5, 2, 0, 18)).toBe(0.5)
		expect(CameraFacing.turn(0.5, 2, 0.1, 0)).toBe(0.5)
	end)

	it("fades your own body only as the view comes close to your head", function()
		expect(CameraFacing.bodyThin(10, 2.5, 6)).toBe(0)
		expect(CameraFacing.bodyThin(6, 2.5, 6)).toBe(0)
		expect(math.abs(CameraFacing.bodyThin(4.25, 2.5, 6) - 0.5) < 1e-9).toBe(true)
		expect(CameraFacing.bodyThin(2.5, 2.5, 6)).toBe(1)
		expect(CameraFacing.bodyThin(0.5, 2.5, 6)).toBe(1)
	end)

	it("knows when a door leaf stands between the view and your head", function()
		local half = v(2, 4, 0.3)
		expect(CameraFacing.crosses(v(0, 0, 5), v(0, 0, -5), half)).toBe(true)
		expect(CameraFacing.crosses(v(0, 0, 5), v(0, 0, 1), half)).toBe(false) -- stops short
		expect(CameraFacing.crosses(v(3, 0, 5), v(3, 0, -5), half)).toBe(false) -- beside it
		expect(CameraFacing.crosses(v(0, 0, 0), v(0, 0, 8), half)).toBe(true) -- the view is inside it
	end)
end)
