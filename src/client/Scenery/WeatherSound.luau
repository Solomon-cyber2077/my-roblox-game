--!strict
--[[
	The stop's weather as heard, client side (Logic/Weather; Tuning.Weather; the cues in Config/Audio).
	Controllers/AtmosphereController drives it every frame; it adds to the rain's hiss and roar, the wind
	and the thunder that are already there, never replaces them.

	  roof      under a roof, the rain drums on it: slate and brick, an iron roof's rattle and tick, a
	            wooden canopy's patter (the roof over your head picks which), swelling and fading as you
	            step under and out
	  drips     off the eaves of a wall close by, and off the roof you shelter under: quick while it pours,
	            slower as the ground dries, still now and then for a minute after the rain stops
	  soaked    how wet the ground is, for the splash under each step (FootstepController)
	  snow      snow sliding off a roof onto the yard, now and then; a tree creaking under it, far off;
	            lying snow deadening the outdoor sounds' top end, as real snow does
	  ice       ice skinned over still water near you (Scenery/StationSnow) ticks and cracks as it sets
	            in the cold, now and then
	  gale      a snowstorm's or a thunderstorm's gusts, swelling with each gust
	  whispers  in fog thicker than light fog, far, faint whispers out in it, now and then, from
	            somewhere different each time: almost too faint to be sure of

	One-shots are kept apart (Tuning.Weather.OneShotGap; drips have their own, softer pace) so the
	weather never turns to clutter. Threat sounds sit in their own mixes and are never deadened.
]]

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage").Shared
local Audio = require(Shared.Config.Audio)
local Tuning = require(Shared.Config.Tuning)
local Weather = require(Shared.Logic.Weather)
local MathX = require(Shared.Util.MathX)

local StationSnow = require(script.Parent.StationSnow)

export type Frame = {
	now: number, -- os.clock()
	camera: Vector3,
	kind: string,
	strength: number, -- 0..1 the weather rolled in
	rain: number, -- 0..1 how hard it is raining (the near rain's)
	howl: number, -- 0..1 the wind's gust (AtmosphereController.Weather)
	cover: number, -- 0..1 snow lying
	roof: string?, -- the material of the roof over the camera, nil in the open
	wall: Vector3?, -- the nearest wall within Tuning.Weather.WallReach, if any
	group: SoundGroup?, -- the Outdoor mix
	play: (cue: string, position: Vector3?, gain: number?, pitch: number?) -> (),
}

local WeatherSound = {}

local T = Tuning.Weather
local ROOFS: { [string]: string } = { Slate = "RainRoofSlate", Tin = "RainRoofTin", Wood = "RainRoofWood" }
-- loops with more than one take: one is picked each time the loop fades in from silence
local TAKES: { [string]: { string } } = {
	RainRoofWood = { "RainRoofWood", "RainRoofWood2", "RainRoofWood3" },
	StormGusts = { "StormGusts", "StormGusts2", "StormGusts3" },
}

local folder: Folder? = nil
local loops: { [string]: Sound } = {}
local shown: { [string]: number } = {}
local armed: { [string]: boolean } = {} -- a multi-take loop picks a take on its next fade-in
local hushEq: EqualizerSoundEffect? = nil
local soaked = 0
local lastAt = 0
local nextShot = 0
local nextDrip = 0
local nextSlide = 0
local nextCreak = 0
local nextWhisper = 0
local nextIce = 0
local rng = Random.new()

local function loop(cueName: string): Sound
	local cue = Audio[cueName]
	local sound = Instance.new("Sound")
	sound.Name = cueName
	sound.SoundId = `rbxassetid://{cue.id}`
	sound.Looped = true
	sound.Volume = 0
	sound.PlaybackSpeed = cue.pitch or 1
	sound.Parent = folder
	sound:Play()
	loops[cueName] = sound
	shown[cueName] = 0
	return sound
end

function WeatherSound.build()
	local root = Instance.new("Folder")
	root.Name = "WeatherSound"
	root.Parent = Workspace
	folder = root
	for _, name in ROOFS do
		loop(name)
	end
	loop("StormGusts")
	if Audio.DripLoop then
		loop("DripLoop")
	end
end

-- 0..1 how soaked the ground is (the splash under a step).
function WeatherSound.soaked(): number
	return soaked
end

local function between(range: { number }): number
	return range[1] + rng:NextNumber() * (range[2] - range[1])
end

local function fade(name: string, target: number, dt: number, rate: number, group: SoundGroup?)
	local sound = loops[name]
	local takes = TAKES[name]
	if takes then
		if target <= 0 and shown[name] < 0.002 then
			armed[name] = true
		elseif target > 0 and armed[name] ~= false then
			armed[name] = false
			sound.SoundId = `rbxassetid://{Audio[takes[rng:NextInteger(1, #takes)]].id}`
		end
	end
	local value = MathX.lerp(shown[name], target, MathX.damp(rate, dt))
	shown[name] = value
	sound.Volume = Audio[name].volume * value
	if group and sound.SoundGroup ~= group then
		sound.SoundGroup = group
	end
end

-- A point `reach` studs out from `from` on a random bearing, at `height` over it.
local function around(from: Vector3, reach: number, height: number): Vector3
	local a = rng:NextNumber() * math.pi * 2
	return from + Vector3.new(math.cos(a) * reach, height, math.sin(a) * reach)
end

-- The nearest ice skin within Tuning.Weather.IceReach that has formed, if any.
local function nearestIce(from: Vector3): Vector3?
	local best, bestAt = T.IceReach, nil :: Vector3?
	for _, skin in StationSnow.ice() do
		if skin.Parent and skin.Transparency < 0.9 then
			local gap = (skin.Position - from).Magnitude
			if gap < best then
				best, bestAt = gap, skin.Position
			end
		end
	end
	return bestAt
end

-- A one-shot, if the weather's last one was long enough ago.
local function shot(f: Frame, cue: string, position: Vector3, gain: number, pitch: number): boolean
	if f.now < nextShot then
		return false
	end
	nextShot = f.now + T.OneShotGap
	f.play(cue, position, gain, pitch)
	return true
end

function WeatherSound.update(f: Frame)
	if folder == nil then
		return
	end
	local dt = math.clamp(f.now - lastAt, 0, 0.5)
	lastAt = f.now
	local def = Weather.def(f.kind)
	local s = math.clamp(f.strength, 0, 1)
	soaked = Weather.wet(soaked, f.rain, dt)

	-- the rain on the roof over your head
	local over = if f.roof then ROOFS[Weather.roof(f.roof)] else nil
	for _, name in ROOFS do
		fade(name, if name == over then f.rain else 0, dt, 2.5, f.group)
	end

	-- a storm's gusts
	local gale = if def.fall ~= nil and (def.gust or 0) >= 0.8 then f.howl * s else 0
	fade("StormGusts", gale, dt, 1.5, f.group)

	-- the steady drip off the eaves under a roof or by a wall, as the ground soaks
	if loops.DripLoop then
		local sheltered = f.wall ~= nil or f.roof ~= nil
		fade("DripLoop", if sheltered then MathX.saturate((soaked - 0.15) / 0.6) else 0, dt, 1.2, f.group)
	end

	-- drips off the eaves: near a wall, or off the roof you stand under
	if soaked > 0.15 and (f.wall or f.roof) and f.now >= nextDrip then
		local damp = MathX.saturate((soaked - 0.15) / 0.6)
		nextDrip = f.now + T.DripGap[2] + (T.DripGap[1] - T.DripGap[2]) * damp + rng:NextNumber() * 0.6
		local at = if f.wall
			then (f.wall :: Vector3) + Vector3.new(rng:NextNumber() * 4 - 2, 2.5, rng:NextNumber() * 4 - 2)
			else around(f.camera, 3 + rng:NextNumber() * 4, -1)
		f.play(`Drip{rng:NextInteger(1, 4)}`, at, 0.5 + 0.5 * damp, 0.85 + rng:NextNumber() * 0.3)
	end

	-- snow: off a roof now and then, a tree creaking far off, the hush of it lying
	local snowy = def.cover ~= nil and not def.frost and f.cover >= 0.5
	if snowy and f.wall and f.now >= nextSlide then
		if
			shot(
				f,
				`SnowSlide{rng:NextInteger(1, 3)}`,
				(f.wall :: Vector3) + Vector3.new(0, 7, 0),
				0.8,
				0.9 + rng:NextNumber() * 0.2
			)
		then
			nextSlide = f.now + between(T.SlideGap)
		end
	elseif not snowy then
		nextSlide = math.max(nextSlide, f.now + T.SlideGap[1] * 0.5)
	end
	local creaks = s > 0.5 and (snowy or (def.gust or 0) >= 0.8)
	if creaks and f.now >= nextCreak then
		if
			shot(
				f,
				"TreeCreak",
				around(f.camera, 35 + rng:NextNumber() * 30, 6),
				0.6,
				0.8 + rng:NextNumber() * 0.2
			)
		then
			nextCreak = f.now + between(T.CreakGap)
		end
	elseif not creaks then
		nextCreak = math.max(nextCreak, f.now + T.CreakGap[1] * 0.5)
	end
	-- the ice on a pond close by, setting in the cold
	local ice = if def.cover ~= nil and f.cover >= 0.15 then nearestIce(f.camera) else nil
	if ice and f.now >= nextIce then
		if shot(f, `IceCrack{rng:NextInteger(1, 3)}`, ice, 0.55, 0.85 + rng:NextNumber() * 0.25) then
			nextIce = f.now + between(T.IceGap)
		end
	elseif ice == nil then
		nextIce = math.max(nextIce, f.now + T.IceGap[1] * 0.5)
	end
	local hush = Weather.hush(f.kind, f.cover) * s
	if f.group and hushEq == nil then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.Name = "SnowHush"
		eq.LowGain, eq.MidGain, eq.HighGain = 0, 0, 0
		eq.Priority = 0
		eq.Parent = f.group
		hushEq = eq
	end
	if hushEq then
		hushEq.HighGain = -T.Hush * hush
		hushEq.MidGain = -0.25 * T.Hush * hush
	end

	-- the thick fog's whispers: far, faint, somewhere new each time
	if Weather.whispers(f.kind) and s > 0.6 and f.now >= nextWhisper then
		local reach = between(T.WhisperRange)
		if
			shot(
				f,
				`WeatherWhisper{rng:NextInteger(1, 2)}`,
				around(f.camera, reach, 2),
				0.7 + 0.3 * rng:NextNumber(),
				0.7 + rng:NextNumber() * 0.15
			)
		then
			nextWhisper = f.now + between(T.WhisperGap)
		end
	elseif not Weather.whispers(f.kind) then
		nextWhisper = math.max(nextWhisper, f.now + T.WhisperGap[1] * 0.5)
	end
end

return WeatherSound
