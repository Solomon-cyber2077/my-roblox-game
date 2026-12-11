--!strict
--[[
	Life at a remade stop (Tuning.StationLife): crows on the roofs, chimneys, gate piers and dead trees, and the
	things the wind moves (hanging signs, loose shutters, torn tarps, gates). Pure numbers, no engine types, so
	the server's markers (Builders/StationLife), every client's animation (Controllers/StationLifeController)
	and the specs agree.

	Wind: one gust curve per stop from its seed and the server clock, so every player sees the same gust run
	through the yard: the sign swings, a shutter bangs, a tarp lifts and a gate creaks together.

	Angles are radians. A hinged leaf (shutter, gate) lies along +u when shut and opens toward +v; a point
	near the hinge is given in that same (u, v) plane.
]]

local Rng = require(script.Parent.Parent.Util.Rng)

local StationLife = {}

local TAU = math.pi * 2

-- a steady value in [0, 1) for (seed, k)
local function hash(seed: number, k: number): number
	return Rng.new(Rng.derive(seed, k)):next()
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

--[[
	The wind's strength in [0, 1]: a low, uneven base with gusts passing every `every` seconds or so, each
	swelling over a second or two and dying slower. `calm` is the floor between gusts.
]]
function StationLife.gust(time: number, seed: number, every: number, calm: number): number
	local base = calm + (1 - calm) * 0.18 * (math.sin(time * 0.31 + seed) + 1) / 2
	local slot = math.floor(time / every)
	local strongest = 0
	for k = slot - 1, slot do
		local start = k * every + hash(seed, k) * every * 0.6
		local strength = 0.55 + 0.45 * hash(seed, k + 7919)
		local s = time - start
		if s >= 0 then
			-- quick to rise (1.4 s), slow to fade (4 s)
			local g = if s < 1.4 then smooth(s / 1.4) else 1 - smooth((s - 1.4) / 4)
			strongest = math.max(strongest, g * strength)
		end
	end
	return math.clamp(base + (1 - base) * strongest, 0, 1)
end

--[[
	A remade pitched roof's ridge in the building's own frame (Builders/VillageDress's arithmetic):
	{ y = ridge height, z = ridge line, half = half its length along X }, or nil for a flat roof.
	`pitch` is Config/VillageKit.Pitch for the roof's material (nil keeps BuildingBuilder's low rise).
]]
function StationLife.ridge(
	plan: any,
	roofStyle: string,
	pitch: number?,
	maxRise: number,
	bellcote: boolean?,
	wall: number
): { y: number, z: number, half: number }?
	if roofStyle ~= "Pitched" then
		return nil
	end
	local top, z0, z1 = plan.height + 1, -plan.outerZ, plan.outerZ
	if plan.upper then
		top, z0 = plan.upper.top + 1, plan.upper.south - wall / 2
	end
	local half = (z1 - z0) / 2
	local depth = half + 1.2
	local low = math.min(12, half * 0.45)
	local rise = if pitch and not bellcote then math.max(low, math.min(maxRise, depth * pitch)) else low
	return { y = top + rise, z = (z0 + z1) / 2, half = plan.outerX }
end

export type Spot = { x: number, y: number, z: number, roost: number }

--[[
	Picks up to `cap` perches from `spots`, in a seeded order, none nearer than `spacing` studs to one already
	picked (crows sit a little apart), and at most `perRoost` on any one roof, stack, pier or tree.
]]
function StationLife.pick(
	spots: { Spot },
	seed: number,
	cap: number,
	spacing: number,
	perRoost: number
): { Spot }
	local order: { { spot: Spot, key: number } } = {}
	for i, spot in spots do
		table.insert(order, { spot = spot, key = hash(seed, i) })
	end
	table.sort(order, function(a, b)
		return a.key < b.key
	end)
	local picked: { Spot } = {}
	local count: { [number]: number } = {}
	for _, entry in order do
		if #picked >= cap then
			break
		end
		local s = entry.spot
		local ok = (count[s.roost] or 0) < perRoost
		if ok then
			for _, p in picked do
				local dx, dy, dz = p.x - s.x, p.y - s.y, p.z - s.z
				if dx * dx + dy * dy + dz * dz < spacing * spacing then
					ok = false
					break
				end
			end
		end
		if ok then
			table.insert(picked, s)
			count[s.roost] = (count[s.roost] or 0) + 1
		end
	end
	return picked
end

-- Whether a perched crow takes off: a crewmate within `crew` studs, or a Hollow within `hollow` (further:
-- crows know a Hollow sooner, which is the warning).
function StationLife.startled(
	crewDistance: number,
	hollowDistance: number,
	crew: number,
	hollow: number
): boolean
	return crewDistance < crew or hollowDistance < hollow
end

--[[
	A crow's flight `t` seconds after it took off, relative to its perch in a frame whose +Z points away from
	what startled it and +Y up: x, y, z in studs, `pitch` (nose up, radians) and `bank`. It springs up,
	climbs hard for a second, then flies off, curving to one side, a little up and down.
]]
function StationLife.flight(t: number, seed: number): (number, number, number, number, number)
	local side = if hash(seed, 1) < 0.5 then -1 else 1
	local curve = 0.25 + 0.35 * hash(seed, 2)
	local speed = 22 + 8 * hash(seed, 3)
	-- forward: from a standing start to cruising speed in about 1.6 s
	local ramp = math.min(t, 1.6)
	local z = speed * (ramp * ramp / 3.2) + speed * math.max(0, t - 1.6)
	-- up: the spring and climb, then a slow rise with a gentle swell
	local y = 2.2 * math.min(t, 0.4) / 0.4
		+ 6 * smooth(t / 2.2)
		+ 0.9 * math.max(0, t - 2.2)
		+ math.sin(t * 1.3 + seed) * 0.6 * smooth(t / 3)
	local x = side * curve * z * z / 90
	local pitch = math.rad(35) * (1 - smooth(t / 1.4)) + math.rad(4)
	local bank = side * math.rad(20) * smooth((t - 0.8) / 1.5)
	return x, y, z, pitch, bank
end

--[[
	The wings at `t` seconds into a flight: (arm, hand) angles about the shoulder and the wrist, up positive.
	Fast deep beats for the first second (the take-off), then bursts of beats with glides between them, as
	crows fly. `perched` folds them.
]]
function StationLife.wings(t: number, seed: number, perched: boolean?): (number, number)
	if perched then
		return 0, 0
	end
	local rate = if t < 1.1 then 5.2 else 3.6
	local depth = if t < 1.1 then 1 else (0.45 + 0.55 * math.max(0, math.sin(t * 0.9 + seed)))
	local phase = t * rate * TAU
	local arm = (0.15 + 0.75 * math.sin(phase)) * depth
	local hand = (0.1 + 0.9 * math.sin(phase - 0.7)) * depth
	if depth < 0.5 then
		-- a glide: wings out, the hands just below the line, held
		local glide = (0.5 - depth) / 0.05
		arm = arm * (1 - math.min(1, glide)) + 0.05 * math.min(1, glide)
		hand = hand * (1 - math.min(1, glide)) - 0.06 * math.min(1, glide)
	end
	return arm, hand
end

--[[
	A perched crow's head: turns in quick snaps between held looks, as birds do. Returns its yaw (radians,
	left positive) and a bob (0 to 1) when it calls, which happens in short bouts now and then.
]]
function StationLife.head(time: number, seed: number): (number, number)
	local hold = 0.9 + 1.8 * hash(seed, 11)
	local k = math.floor((time + seed % 7) / hold)
	local s = (time + seed % 7) - k * hold
	local from = (hash(seed, k - 1) - 0.5) * 2.2
	local to = (hash(seed, k) - 0.5) * 2.2
	local yaw = from + (to - from) * smooth(s / 0.14)
	-- a bout of calling: in 1 slot of every 9, three bobs
	local bout = math.floor(time / 4)
	local bob = 0
	if hash(seed, bout + 101) < 1 / 9 then
		local b = (time - bout * 4) / 4
		if b < 0.6 then
			bob = math.max(0, math.sin(b / 0.6 * 3 * math.pi))
		end
	end
	return yaw, bob
end

-- A hanging sign's swing about its hinge (radians): a slow pendulum pushed by the gust.
function StationLife.sign(time: number, seed: number, gust: number): number
	local w = 1.9 + 0.3 * hash(seed, 21)
	return math.rad(4 + 26 * gust) * math.sin(time * w + seed) + math.rad(6) * gust
end

--[[
	A loose shutter's angle: 0 shut over the window, `open` flat back against the wall. The wind works it
	between; the raw swing goes past both ends and is stopped there, so it rests against the wall or the
	frame and bangs when it gets there.
]]
function StationLife.shutterRaw(time: number, seed: number, gust: number, open: number): number
	local mid = open * (0.55 + 0.1 * hash(seed, 31))
	local a = math.sin(time * (0.9 + 0.4 * hash(seed, 32)) + seed)
	local b = 0.5 * math.sin(time * (2.3 + 0.5 * hash(seed, 33)) + seed * 0.37)
	return mid + open * (0.12 + 0.55 * gust) * (a + b) / 1.5
end

-- A garden or field gate swinging on its pier: 0 shut, out to `open`, rocked by the gust.
function StationLife.gateRaw(time: number, seed: number, gust: number, open: number): number
	local rest = open * (0.2 + 0.5 * hash(seed, 41))
	local a = math.sin(time * (0.55 + 0.25 * hash(seed, 42)) + seed)
	local b = 0.35 * math.sin(time * 1.7 + seed * 0.53)
	return rest + open * (0.08 + 0.5 * gust) * (a + b) / 1.35
end

-- A strip of torn tarpaulin, hung from its top edge: blown out from the wall (radians), rippling.
function StationLife.tarp(time: number, seed: number, gust: number, strip: number): number
	local lift = math.rad(10 + 55 * gust)
	local ripple = math.sin(time * (6 + 3 * gust) - strip * 0.9 + seed) * (0.3 + 0.7 * gust)
	local slow = math.sin(time * 1.3 + strip * 0.4 + seed * 0.2)
	return math.max(0, lift * (0.55 + 0.3 * ripple + 0.15 * slow))
end

-- Whether a swing crossed one of its stops this frame (a bang or a latch): the raw angle went past `limit`
-- from the inside.
function StationLife.hit(before: number, now: number, lo: number, hi: number): boolean
	return (before > lo and now <= lo) or (before < hi and now >= hi)
end

--[[
	Keeps a hinged leaf off anyone standing in its sweep, as if they held it: `points` are (u, v) offsets
	from the hinge in the leaf's plane, `length` the leaf's length. A point within reach and inside the
	swing [lo, hi] pushes the leaf to whichever side of it the leaf is already on, `pad` studs clear.
]]
function StationLife.clear(
	angle: number,
	length: number,
	points: { { number } },
	lo: number,
	hi: number,
	pad: number
): number
	local a = angle
	for _, p in points do
		local r = math.sqrt(p[1] * p[1] + p[2] * p[2])
		if r < length + pad and r > 0.05 then
			local b = math.atan2(p[2], p[1])
			if b >= lo - 0.3 and b <= hi + 0.3 then
				local margin = math.asin(math.min(1, pad / math.max(r, pad)))
				if math.abs(a - b) < margin then
					-- a leaf already past them stays past them; at the hinge end it yields toward open
					if a < b and b - margin > lo then
						a = b - margin
					else
						a = b + margin
					end
				end
			end
		end
	end
	return math.clamp(a, lo, hi)
end

return StationLife
