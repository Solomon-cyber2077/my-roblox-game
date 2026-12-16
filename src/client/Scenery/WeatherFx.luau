--!strict
--[[
	The stop's weather round the camera, client side only (Logic/Weather picks it, Config/Weather
	holds each kind's look; Controllers/AtmosphereController drives this every frame and owns the
	rain itself, the air and the lightning).

	  snow      two layers falling round the camera: big slow flakes close by, fine ones further
	            out; driven sideways and tumbling in a storm; none under a roof
	  drift     spindrift: snow blown along the ground in a storm, smoking off the yard
	  sheets    the heavy rain's far sheets, a roar on top of the near rain's hiss
	  banks     fog rolling past in banks on a ring round the camera, near and far, so the fog
	            has depth and moves (the air's thickness itself is the Atmosphere's)
	  mist      a mist lying flat on the ground, knee deep, creeping with the wind
	  rime      ice glints hanging in freezing fog, catching the lamps
	  splash    the rain bouncing off the ground round you: small drops kicked up where it lands
	  breath    in the cold (snow, freezing fog) every crewmate's breath smokes, quicker when running
	  eddies    still-air snow drifts and wanders on slow eddies instead of falling on rails, and no
	            two flakes are quite the same size

	Every particle takes the scene's light, so the weather is dark in the dark, warm round a lamp
	and red under the blood moon. Under the Performance graphics setting the same layers draw with
	fewer particles and fewer banks (Tuning.Weather.PhoneRate, PhoneBanks); the air, the storm and a
	Hollow's sight are whole on every setting.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Audio = require(Shared.Config.Audio)
local Tuning = require(Shared.Config.Tuning)
local Weather = require(Shared.Logic.Weather)
local MathX = require(Shared.Util.MathX)

export type Frame = {
	camera: Vector3,
	ground: number, -- the ground's height under the camera
	kind: string,
	strength: number, -- 0..1
	wind: number, -- studs/s sideways
	heading: number, -- radians: where the wind blows toward, round the up axis
	sheltered: boolean, -- the camera is under a roof
	rain: number, -- 0..1 how hard it is raining (AtmosphereController's, the drifting showers included)
	now: number,
	group: SoundGroup?,
}

local WeatherFx = {}

local T = Tuning.Weather
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FLAKE = Tuning.Weather.Flake
local STREAK = Tuning.Weather.Streak
local rgb = Color3.fromRGB

local SNOW_HEIGHT = 34 -- studs over the camera the flakes start
local SNOW_FALL = 7 -- studs/s a flake falls in still air
local NEAR_AREA = 70
local RAIN_HEIGHT = 24 -- studs over the camera the near rain starts
local RAIN_SPEED = 95 -- studs/s it falls
local STREAK_WIND = 14 -- studs/s of wind past which flakes streak
local streaking = false
local FAR_AREA = 230
local BANK_NEAR, BANK_FAR = 38, 120 -- studs: the ring the fog banks roll round
local MIST_AREA = 150
local SPLASH_AREA = 36 -- studs: the square round the camera the rain splashes in
local BREATH_GAP = { 3.2, 1.3 } -- seconds between breaths standing and running
local BREATH_RUN = 12 -- studs/s past which a crewmate is running
local EDDY = 1.1 -- studs/s² the still air's eddies push the snow about

type Layer = { part: Part, emitter: ParticleEmitter }

local folder: Folder? = nil
-- the near snow and rain, each four quarters round a gap that sits on the path that falls onto the
-- camera, so no flake or drop crosses the lens itself (Tuning.Weather.LensGap)
local snowNear: { Layer } = {}
local rainNear: { Layer } = {}
local snowFar: { Layer } = {}
local drift: Layer
local sheets: Layer
local mist: Layer
local rime: Layer
local banks: { Layer } = {}
local splash: Layer
-- each crewmate's breath (an emitter at the mouth), and when they next breathe out
local breaths: { [Model]: { emitter: ParticleEmitter, next: number } } = {}
local roar: Sound
local roarMuffle: EqualizerSoundEffect
local shown = { snow = 0, heavy = 0, drift = 0, banks = 0, mist = 0, rime = 0 }

local function layer(name: string, size: Vector3, props: { [string]: any }): Layer
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = size
	part.Parent = folder
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Rate = 0
	emitter.LockedToPart = false
	emitter.LightInfluence = 1
	for key, value in props do
		(emitter :: any)[key] = value
	end
	emitter.Parent = part
	return { part = part, emitter = emitter }
end

local function seq(points: { { number } }): NumberSequence
	local keys = {}
	for _, p in points do
		-- a third number is the envelope: how far each particle's own value strays from the curve
		table.insert(keys, NumberSequenceKeypoint.new(p[1], p[2], p[3] or 0))
	end
	return NumberSequence.new(keys)
end

function WeatherFx.build()
	local root = Instance.new("Folder")
	root.Name = "StopWeather"
	root.Parent = Workspace
	folder = root

	-- big, slow, tumbling flakes close by; they fade in at the top and out near the ground
	local quarter = NEAR_AREA / 2 - T.LensGap
	local nearProps = {
		Texture = FLAKE,
		EmissionDirection = Enum.NormalId.Bottom,
		Color = ColorSequence.new(rgb(236, 240, 248)),
		-- small enough that one passing right by the lens is a speck, not a blob
		-- soft enough not to read as flat white coins: a solid dot drawn half see-through
		-- every flake its own size (the envelope), so the fall is never a field of identical dots
		Size = seq({ { 0, 0.15, 0.05 }, { 0.5, 0.2, 0.07 }, { 1, 0.13, 0.04 } }),
		Transparency = seq({ { 0, 1 }, { 0.12, 0.42 }, { 0.85, 0.48 }, { 1, 1 } }),
		RotSpeed = NumberRange.new(-140, 140),
		Rotation = NumberRange.new(0, 360),
		-- a tight fall, so the gap over the lens holds; no drag, so they keep the speed the gap is set for
		SpreadAngle = Vector2.new(3, 3),
		LightEmission = 0.2,
		LightInfluence = 0.6,
	}
	for i = 1, 4 do
		snowNear[i] = layer(`SnowNear{i}`, Vector3.new(quarter, 1, quarter), nearProps)
	end
	-- the near rain: solid streaks stretched along the fall (negative squash; the engine clamps it to
	-- -3..3), dense in a square round the camera
	local rainQuarter = T.RainNear / 2 - T.LensGap
	for i = 1, 4 do
		rainNear[i] = layer(`RainNear{i}`, Vector3.new(rainQuarter, 1, rainQuarter), {
			Texture = STREAK,
			EmissionDirection = Enum.NormalId.Bottom,
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Color = ColorSequence.new(rgb(206, 216, 230)),
			Size = NumberSequence.new(0.1),
			Squash = NumberSequence.new(-3),
			Transparency = seq({ { 0, 1 }, { 0.1, 0.35 }, { 0.9, 0.4 }, { 1, 1 } }),
			LightEmission = 0.45,
			LightInfluence = 0.25,
		})
	end
	-- fine flakes further out, the curtain the near ones fall in front of
	local farProps = {
		Texture = FLAKE,
		EmissionDirection = Enum.NormalId.Bottom,
		Color = ColorSequence.new(rgb(226, 232, 242)),
		Size = seq({ { 0, 0.3, 0.1 }, { 1, 0.28, 0.1 } }),
		LightEmission = 0.15,
		LightInfluence = 0.6,
		Transparency = seq({ { 0, 1 }, { 0.15, 0.3 }, { 0.85, 0.35 }, { 1, 1 } }),
		RotSpeed = NumberRange.new(-60, 60),
		SpreadAngle = Vector2.new(4, 4),
	}
	for i = 1, 4 do
		snowFar[i] = layer(`SnowFar{i}`, Vector3.new(FAR_AREA / 2, 1, FAR_AREA / 2), farProps)
	end
	-- spindrift: low smoke of snow streaming off the yard
	drift = layer("Spindrift", Vector3.new(110, 0.5, 110), {
		Texture = SMOKE,
		EmissionDirection = Enum.NormalId.Top,
		Color = ColorSequence.new(rgb(222, 228, 236)),
		Size = seq({ { 0, 1.5 }, { 1, 5 } }),
		Transparency = seq({ { 0, 1 }, { 0.2, 0.78 }, { 0.7, 0.86 }, { 1, 1 } }),
		Lifetime = NumberRange.new(2, 3.5),
		Speed = NumberRange.new(0.5, 1.5),
		RotSpeed = NumberRange.new(-30, 30),
		Rotation = NumberRange.new(0, 360),
		SpreadAngle = Vector2.new(70, 70),
	})
	-- the far sheets of a downpour: long thin streaks
	sheets = layer("RainSheets", Vector3.new(140, 1, 140), {
		Texture = STREAK,
		EmissionDirection = Enum.NormalId.Bottom,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Color = ColorSequence.new(rgb(172, 184, 198)),
		-- wide enough to read on a phone at night: silver streaks that give a little light of their own
		Size = NumberSequence.new(0.12),
		Squash = NumberSequence.new(-3), -- negative: stretched along the fall
		Transparency = seq({ { 0, 1 }, { 0.12, 0.3 }, { 0.9, 0.35 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.3, 0.35),
		LightEmission = 0.5,
		LightInfluence = 0.2,
	})
	-- ground mist: flat sheets lying on the ground (their faces turned up by their slow rise)
	mist = layer("GroundMist", Vector3.new(MIST_AREA, 0.5, MIST_AREA), {
		Texture = SMOKE,
		EmissionDirection = Enum.NormalId.Top,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Color = ColorSequence.new(rgb(176, 184, 186)),
		Size = seq({ { 0, 7 }, { 1, 14 } }),
		Transparency = seq({ { 0, 1 }, { 0.3, 0.8 }, { 0.7, 0.84 }, { 1, 1 } }),
		Lifetime = NumberRange.new(9, 14),
		Speed = NumberRange.new(0.08, 0.2),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-6, 6),
	})
	-- ice glints in freezing fog
	rime = layer("Rime", Vector3.new(60, 18, 60), {
		Texture = SPARK,
		EmissionDirection = Enum.NormalId.Top,
		Color = ColorSequence.new(rgb(214, 228, 246)),
		Size = seq({ { 0, 0 }, { 0.5, 0.07 }, { 1, 0 } }),
		Transparency = NumberSequence.new(0.1),
		Lifetime = NumberRange.new(2.5, 4),
		Speed = NumberRange.new(0.1, 0.4),
		SpreadAngle = Vector2.new(180, 180),
		LightEmission = 0.7,
		LightInfluence = 0.6,
	})
	-- the rain kicking up off the ground: tiny drops thrown up and falling straight back
	splash = layer("RainSplash", Vector3.new(SPLASH_AREA, 0.2, SPLASH_AREA), {
		Texture = FLAKE,
		EmissionDirection = Enum.NormalId.Top,
		Color = ColorSequence.new(rgb(210, 220, 232)),
		Size = seq({ { 0, 0.12, 0.04 }, { 1, 0.03 } }),
		Transparency = seq({ { 0, 0.35 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.12, 0.22),
		Speed = NumberRange.new(4, 7),
		SpreadAngle = Vector2.new(40, 40),
		Acceleration = Vector3.new(0, -80, 0),
		LightEmission = 0.25,
		LightInfluence = 0.7,
	})
	for i = 1, T.Banks do
		table.insert(
			banks,
			layer(`FogBank{i}`, Vector3.new(26, 10, 26), {
				Texture = SMOKE,
				EmissionDirection = Enum.NormalId.Top,
				Color = ColorSequence.new(rgb(150, 158, 156)),
				Size = seq({ { 0, 14 }, { 1, 34 } }),
				Transparency = seq({ { 0, 1 }, { 0.25, 0.83 }, { 0.7, 0.86 }, { 1, 1 } }),
				Lifetime = NumberRange.new(9, 13),
				Speed = NumberRange.new(0.4, 1.2),
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-4, 4),
				SpreadAngle = Vector2.new(60, 60),
			})
		)
	end

	-- a downpour's roar (Config/Audio WeatherRoar), muffled under a roof like the near rain
	local cue = Audio.WeatherRoar
	roar = Instance.new("Sound")
	roar.Name = "Roar"
	roar.SoundId = `rbxassetid://{cue.id}`
	roar.Looped = true
	roar.Volume = 0
	roar.PlaybackSpeed = cue.pitch or 1
	roar.Parent = root
	roarMuffle = Instance.new("EqualizerSoundEffect")
	roarMuffle.LowGain = 2
	roarMuffle.MidGain = -5
	roarMuffle.HighGain = -10
	roarMuffle.Enabled = false
	roarMuffle.Parent = roar
	roar:Play()
end

local function phone(): boolean
	return Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
end

-- A breath's smoke at a crewmate's mouth: a soft puff pushed forward, rising and thinning.
local function breathOf(head: BasePart): ParticleEmitter
	local mouth = Instance.new("Attachment")
	mouth.Name = "ColdBreath"
	mouth.Position = Vector3.new(0, -0.25, -0.55) -- the head's front is -Z
	mouth.Parent = head
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Breath"
	emitter.Texture = SMOKE
	emitter.Rate = 0
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Color = ColorSequence.new(rgb(228, 232, 238))
	emitter.Size = seq({ { 0, 0.2, 0.05 }, { 1, 1.1, 0.2 } })
	emitter.Transparency = seq({ { 0, 0.72 }, { 0.4, 0.82 }, { 1, 1 } })
	emitter.Lifetime = NumberRange.new(1.1, 1.7)
	emitter.Speed = NumberRange.new(1.4, 2.2)
	emitter.Drag = 2.5
	emitter.SpreadAngle = Vector2.new(12, 12)
	emitter.Acceleration = Vector3.new(0, 0.6, 0)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-20, 20)
	emitter.LightInfluence = 1
	emitter.LightEmission = 0
	emitter.Parent = mouth
	return emitter
end

-- Every crewmate breathes smoke in the cold (`cold` 0..1); Performance puffs one wisp, Quality three.
local function breathe(f: Frame, cold: number)
	for character, b in breaths do
		if character.Parent == nil or b.emitter.Parent == nil then
			breaths[character] = nil
		end
	end
	if cold <= 0.05 then
		return
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		if character == nil or head == nil or not head:IsA("BasePart") then
			continue
		end
		local b = breaths[character]
		if b == nil then
			b = { emitter = breathOf(head), next = f.now + math.random() * BREATH_GAP[1] }
			breaths[character] = b
		end
		if f.now >= b.next then
			local root = character:FindFirstChild("HumanoidRootPart")
			local running = root ~= nil
				and root:IsA("BasePart")
				and root.AssemblyLinearVelocity.Magnitude > BREATH_RUN
			b.emitter:Emit(if phone() then 1 else 3)
			b.next = f.now
				+ (if running then BREATH_GAP[2] else BREATH_GAP[1])
					* (0.85 + math.random() * 0.3)
					/ cold ^ 0.3
		end
	end
end

-- The four pieces of a layer with a hole in it: a pinwheel of rectangles that together cover the
-- `area` square except a `gap`-wide square hole in the middle (no lanes along the axes). Returns the
-- piece's size and its centre, both in the layer's own frame.
local function pinwheel(quarter: number, area: number, gap: number): (Vector3, Vector3)
	local h = area / 2
	local long, short = h + gap, h - gap
	if quarter == 1 then
		return Vector3.new(long, 1, short), Vector3.new((-h + gap) / 2, 0, (-h - gap) / 2)
	elseif quarter == 2 then
		return Vector3.new(short, 1, long), Vector3.new((gap + h) / 2, 0, (-h + gap) / 2)
	elseif quarter == 3 then
		return Vector3.new(long, 1, short), Vector3.new((h - gap) / 2, 0, (gap + h) / 2)
	end
	return Vector3.new(short, 1, long), Vector3.new((-h - gap) / 2, 0, (h - gap) / 2)
end

-- A falling layer over `at`, leaning into the wind so its particles arrive where they should. With
-- `quarter` (1..4) it is one piece of a layer with a hole round the path that falls onto `at` itself
-- (`area` square, `gap` hole: Tuning.Weather lens gaps); the pieces fall at one speed so the hole holds
-- all the way down, and nothing crosses the lens.
local function fall(
	l: Layer,
	at: Vector3,
	height: number,
	speed: number,
	f: Frame,
	rate: number,
	quarter: number?,
	area: number?,
	gap: number?
)
	local tilt = math.atan2(f.wind, speed)
	local lead = f.wind * height / math.max(speed, 1) * (if quarter then 1 else 0.5)
	local toward = Vector3.new(math.cos(f.heading), 0, math.sin(f.heading))
	local offset = Vector3.zero
	if quarter and area and gap then
		local size, centre = pinwheel(quarter, area, gap)
		if (l.part.Size - size).Magnitude > 0.01 then
			l.part.Size = size
		end
		offset = centre
	end
	l.part.CFrame = CFrame.new(at.X - toward.X * lead, at.Y + height, at.Z - toward.Z * lead)
		* CFrame.Angles(0, -f.heading, 0)
		* CFrame.new(offset)
		* CFrame.Angles(0, 0, tilt) -- the part's underside turned toward the wind's heading
	local velocity = math.sqrt(speed * speed + f.wind * f.wind)
	local spread = if quarter then 0.03 else 0.15
	l.emitter.Speed = NumberRange.new(velocity * (1 - spread), velocity * (1 + spread))
	-- long enough to come all the way down: the fall is the vertical part of the speed, so a gale's
	-- flakes, flying near level, still reach the ground round the camera instead of passing over it
	l.emitter.Lifetime = NumberRange.new(height / speed * 0.95, height / speed * 1.2)
	l.emitter.Rate = rate
end

local function ease(key: string, target: number, dt: number, rate: number): number
	local value = MathX.lerp((shown :: any)[key], target, MathX.damp(rate, dt));
	(shown :: any)[key] = value
	return value
end

function WeatherFx.update(f: Frame, dt: number)
	if folder == nil then
		return
	end
	local def = Weather.def(f.kind)
	local s = math.clamp(f.strength, 0, 1)
	local share = if phone() then T.PhoneRate else 1
	local open = if f.sheltered then 0 else 1
	local toward = Vector3.new(math.cos(f.heading), 0, math.sin(f.heading))

	-- snow
	local snow = ease("snow", if def.fall == "Snow" then (def.rate or 0) * s else 0, dt, 0.6)
	local flakeFall = SNOW_FALL * (1 + 0.6 * MathX.saturate(f.wind / 30))
	-- in a gale the flakes streak along the wind instead of hanging as dots
	local streak = f.wind > STREAK_WIND
	if streak ~= streaking then
		streaking = streak
		for _, l in
			{
				snowNear[1],
				snowNear[2],
				snowNear[3],
				snowNear[4],
				snowFar[1],
				snowFar[2],
				snowFar[3],
				snowFar[4],
			}
		do
			l.emitter.Orientation = if streak
				then Enum.ParticleOrientation.VelocityParallel
				else Enum.ParticleOrientation.FacingCamera
			-- short, lined up with the gale: driven snow, not needles
			l.emitter.Squash = NumberSequence.new(if streak then -1.2 else 0)
		end
	end
	-- slow eddies in still air (none in a gale: the wind carries the flakes straight)
	local still = 1 - MathX.saturate(f.wind / STREAK_WIND)
	local eddy = Vector3.new(math.sin(f.now * 0.7), 0, math.cos(f.now * 0.53)) * EDDY * still
	for i, l in snowNear do
		fall(l, f.camera, SNOW_HEIGHT, flakeFall, f, 900 / 4 * snow * share * open, i, NEAR_AREA, T.SnowGap)
		l.emitter.Acceleration = eddy
	end
	for i, l in snowFar do
		-- the far layer too stops under a roof: it is drawn round the camera, so outdoors-only (it fell inside houses)
		fall(
			l,
			f.camera,
			SNOW_HEIGHT + 20,
			flakeFall * 1.2,
			f,
			900 / 4 * snow * share * open,
			i,
			FAR_AREA,
			T.FarGap
		)
		l.emitter.Acceleration = eddy * 1.4
	end
	local driftNow = ease("drift", (def.drift or 0) * s, dt, 0.6)
	drift.part.CFrame = CFrame.new(f.camera.X, f.ground + 0.3, f.camera.Z)
	drift.emitter.Acceleration = toward * f.wind * 0.9
	drift.emitter.Rate = 70 * driftNow * share

	-- the near rain (whatever is falling: the stop's own, or a shower drifting through)
	for i, l in rainNear do
		fall(
			l,
			f.camera,
			RAIN_HEIGHT,
			RAIN_SPEED,
			f,
			T.RainRate / 4 * f.rain * share * open,
			i,
			T.RainNear,
			T.LensGap
		)
	end

	-- the rain bouncing off the open ground round the camera
	splash.part.CFrame = CFrame.new(f.camera.X, f.ground + 0.15, f.camera.Z)
	splash.emitter.Rate = 900 * f.rain * share * open

	-- the downpour's far sheets and roar
	local heavy = ease("heavy", if def.fall == "Rain" then (def.heavy or 0) * s else 0, dt, 1)
	fall(sheets, f.camera, 30, 100, f, 1600 * heavy * share)
	roar.Volume = Audio.WeatherRoar.volume * heavy * (if f.sheltered then 0.5 else 1)
	roarMuffle.Enabled = f.sheltered
	if f.group and roar.SoundGroup ~= f.group then
		roar.SoundGroup = f.group
	end

	-- fog banks rolling round the camera with the wind
	local bankNow = ease("banks", (def.banks or 0) * s, dt, 0.35)
	local count = if phone() then math.min(T.PhoneBanks, #banks) else #banks
	local drag = f.now * (0.02 + f.wind * 0.004)
	for i, bank in banks do
		local on = i <= count
		local angle = (i / #banks) * math.pi * 2 + drag + math.sin(f.now * 0.05 + i) * 0.3
		local reach = BANK_NEAR + (BANK_FAR - BANK_NEAR) * (0.5 + 0.5 * math.sin(f.now * 0.031 + i * 2.1))
		bank.part.CFrame = CFrame.new(
			f.camera.X + math.cos(angle) * reach,
			f.ground + 4,
			f.camera.Z + math.sin(angle) * reach
		)
		bank.emitter.Acceleration = toward * (0.3 + f.wind * 0.05)
		bank.emitter.Rate = if on then 1.6 * bankNow * (#banks / count) else 0
	end

	-- the mist on the ground, and ice in the air
	local mistNow = ease("mist", (def.mist or 0) * s, dt, 0.35)
	mist.part.CFrame = CFrame.new(f.camera.X, f.ground + 0.6, f.camera.Z)
	mist.emitter.Acceleration = toward * (0.15 + f.wind * 0.03)
	mist.emitter.Rate = 9 * mistNow * share
	local rimeNow = ease("rime", (def.rime or 0) * s, dt, 0.5)
	rime.part.CFrame = CFrame.new(f.camera.X, f.camera.Y, f.camera.Z)
	rime.emitter.Rate = 45 * rimeNow * share

	-- breath smoking in the cold
	breathe(f, if def.fall == "Snow" or def.frost or def.cover then s else 0)
end

return WeatherFx
