--!strict
--[[
	Client-side life on the static train (and the lobby's display train):
	turning wheels and coupling rods, sliding doors, chimney smoke and cylinder
	steam that follow speed, the tender's coal heap, breach steam, and every fire
	aboard: the firebox (it roars up when coal goes in, and gutters when there is
	none), the guard's stove and the lantern over his chairs. All of it is local
	CFrame and emitter work on anchored parts the server never touches again, so
	none of it replicates.

	The place streams instances, so a car's parts can arrive after the train model does
	(and leave and come back as new instances). Parts are registered as they stream in and
	dropped as they stream out; reading the model once left whole cars' doors still for
	players whose cars streamed in late.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MathX = require(ReplicatedStorage.Shared.Util.MathX)
local Safe = require(ReplicatedStorage.Shared.Util.Safe)
local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)
local Difficulty = require(ReplicatedStorage.Shared.Config.Difficulty)
local GrabLook = require(ReplicatedStorage.Shared.Logic.GrabLook)
local GasFlame = require(ReplicatedStorage.Shared.Visual.GasFlame)
local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local StokingConfig = require(ReplicatedStorage.Shared.Config.Stoking)
local Stoking = require(ReplicatedStorage.Shared.Logic.Stoking)
local EndingLogic = require(ReplicatedStorage.Shared.Logic.Endings)

local Registry = require(script.Parent.Parent.Registry)
local BrokenThingMarkers = require(script.Parent.Parent.UI.BrokenThingMarkers)

type Spin = { part: BasePart, base: CFrame, radius: number, pivot: Vector3? }
type Rod = { part: BasePart, base: CFrame, radius: number, phase: number }
type Door = { part: BasePart, base: CFrame, slide: number }

type Rig = {
	model: Model,
	spins: { Spin },
	rods: { Rod },
	doors: { Door },
	heap: { BasePart },
	smoke: ParticleEmitter?,
	cinders: ParticleEmitter?,
	vents: { ParticleEmitter },
	firebox: PointLight?,
	flames: { ParticleEmitter },
	glows: { PointLight }, -- the stove and the lantern: they flicker on their own
	gas: { GasLamp }, -- lamps with a flame (Visual/GasFlame): it follows its light's level
	flare: number, -- 0..1 the fire roaring after a shovel of coal
	lastFill: number,
	breaches: { [BasePart]: ParticleEmitter },
	doorOpen: number,
	live: boolean,
	doorLamps: { PointLight }?, -- at the platform-side doors, made at the first Last Call grace
	cabFittings: BasePart?, -- hidden while the doors are open (see CAB_FITTINGS)
	nextBlow: number, -- os.clock() of the display engine's next drain-cock blow
	lamps: { PointLight }, -- the saloon's table lamps: a steady flame that dips over the rail joints
	curtains: { Curtain }, -- swinging with the ride
	swung: boolean, -- the curtains are off their rest and must be put back when the ride stops
}

type Curtain = { part: BasePart, base: CFrame }
type GasLamp = { flame: GasFlame.Flame, light: PointLight, base: number }

local TrainVisualsController = {}

local rigs: { Rig } = {}
-- a line's end (Controllers/EndingController): the live train's lamps swell toward `color`, front car
-- first; `order` ranks each lamp 0 (front) .. 1 (last car) along the train, worked out when it starts
local ending: {
	light: any, -- Config/Endings Light
	color: Color3,
	startedAt: number,
	order: { [PointLight]: number },
}? =
	nil
local angle = 0
local lastPuff = 0

-- The Last Light's cab door: its glazing sills are baked into the static FittingsP mesh, so they
-- would hang in the doorway once the leaves slide open. Everything else on that mesh sits below
-- the platform edge, and the doors only open at a platform, so the mesh is hidden while they are.
-- (A cut mesh is in assets/train for a re-import; EditableMesh cannot cut it in a live game.)
local CAB_FITTINGS = "LocomotiveFittingsP"

local SMOKE = ColorSequence.new(Color3.fromRGB(70, 66, 64), Color3.fromRGB(150, 144, 138))
local STARVING_SMOKE = ColorSequence.new(Color3.fromRGB(176, 172, 168), Color3.fromRGB(214, 210, 206))

local function smokeEmitter(parent: BasePart): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = SMOKE
	emitter.Rate = 8
	emitter.Lifetime = NumberRange.new(2.4, 3.6)
	emitter.Speed = NumberRange.new(8, 12)
	emitter.SpreadAngle = Vector2.new(12, 12)
	emitter.EmissionDirection = Enum.NormalId.Right
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 9) })
	emitter.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	emitter.RotSpeed = NumberRange.new(-30, 30)
	emitter.Parent = parent
	return emitter
end

-- Hot cinders thrown from the chimney: only at speed, where the draught pulls them up the stack.
local function cinderEmitter(parent: BasePart): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Cinders"
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 196, 110)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(232, 96, 32)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(110, 30, 14)),
	})
	emitter.LightEmission = 1
	emitter.Rate = 0
	emitter.Lifetime = NumberRange.new(0.7, 1.6)
	emitter.Speed = NumberRange.new(10, 18)
	emitter.SpreadAngle = Vector2.new(18, 18)
	emitter.EmissionDirection = Enum.NormalId.Right
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 0.08) })
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = parent
	return emitter
end

local function steamEmitter(parent: BasePart, rate: number): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(236, 236, 236))
	emitter.Rate = rate
	emitter.Lifetime = NumberRange.new(0.6, 1.1)
	emitter.Speed = NumberRange.new(6, 10)
	emitter.SpreadAngle = Vector2.new(25, 25)
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 4) })
	emitter.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	emitter.Parent = parent
	return emitter
end

-- Picks up one part of a rig: a wheel, rod, door leaf, coal lump, chimney, vent or fire.
local function register(rig: Rig, part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local radius = part:GetAttribute("WheelRadius")
	local crank = part:GetAttribute("CrankRadius")
	local slide = part:GetAttribute("DoorSlide")
	if type(radius) == "number" then
		local pivot = part:GetAttribute("WheelPivot")
		table.insert(rig.spins, {
			part = part,
			base = part.CFrame,
			radius = radius,
			pivot = if typeof(pivot) == "Vector3" then pivot else nil,
		})
	elseif type(crank) == "number" then
		table.insert(rig.rods, {
			part = part,
			base = part.CFrame,
			radius = crank,
			phase = math.rad((part:GetAttribute("CrankPhase") :: number?) or 0),
		})
	elseif type(slide) == "number" then
		table.insert(rig.doors, { part = part, base = part.CFrame, slide = slide })
	end
	if part:GetAttribute("CoalTier") then
		table.insert(rig.heap, part)
	end
	if part.Name == "DoorBlocker" then
		rig.doorLamps = nil -- a doorway arrived: the Last Call lamps are found again
	end
	if part.Name == CAB_FITTINGS then
		rig.cabFittings = part
	end
	if part.Name == "ChimneyTop" then
		rig.smoke = smokeEmitter(part)
		rig.cinders = cinderEmitter(part)
	elseif part.Name == "SteamVent" then
		table.insert(rig.vents, steamEmitter(part, 0))
	elseif part.Name == "Firebox" then
		rig.firebox = part:FindFirstChildOfClass("PointLight")
		if rig.firebox == nil then
			-- its light can stream in after the part: without it the fire's glow, smoke and result plate
			-- had nothing to hang on for the whole session
			local wait: RBXScriptConnection
			wait = part.ChildAdded:Connect(function(child)
				if child:IsA("PointLight") then
					rig.firebox = child
					wait:Disconnect()
				end
			end)
		end
	elseif part.Name == "FireFlame" then
		for _, emitter in part:GetChildren() do
			if emitter:IsA("ParticleEmitter") then
				table.insert(rig.flames, emitter)
			end
		end
	elseif part.Name == "SaloonLamp" then
		local light = part:FindFirstChildOfClass("PointLight")
		if light then
			light:SetAttribute("Base", light.Brightness)
			table.insert(rig.lamps, light)
		end
	end
	-- a lamp's flame layers can arrive after the lamp itself: each one tries its lamp again
	local holder = if string.sub(part.Name, 1, 5) == "Flame" then part.Parent else part
	if holder and holder:IsA("BasePart") and holder:GetAttribute("GasFlame") == true then
		for _, lamp in rig.gas do
			if lamp.flame.holder == holder then
				return
			end
		end
		local light = holder:FindFirstChildOfClass("PointLight")
		local flame = GasFlame.find(holder, #rig.gas * 2.17 + 0.5)
		if light and flame then
			local base = light:GetAttribute("Base")
			table.insert(rig.gas, {
				flame = flame,
				light = light,
				base = if type(base) == "number" then base else light.Brightness,
			})
		end
	end
	if part.Name == "Curtain" then
		table.insert(rig.curtains, { part = part, base = part.CFrame })
	elseif part.Name == "StoveGlow" or part.Name == "LanternFlame" then
		local light = part:FindFirstChildOfClass("PointLight")
		if light then
			light:SetAttribute("Base", light.Brightness)
			light:SetAttribute("BaseColor", light.Color)
			table.insert(rig.glows, light)
		end
	end
end

local function without<T>(list: { T }, gone: (T) -> boolean)
	for i = #list, 1, -1 do
		if gone(list[i]) then
			table.remove(list, i)
		end
	end
end

-- Drops a part that streamed out (it comes back as a new instance and is registered again).
local function unregister(rig: Rig, part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	if rig.cabFittings == part then
		rig.cabFittings = nil
	end
	without(rig.spins, function(spin: Spin)
		return spin.part == part
	end)
	without(rig.rods, function(rod: Rod)
		return rod.part == part
	end)
	without(rig.doors, function(door: Door)
		return door.part == part
	end)
	without(rig.heap, function(lump: BasePart)
		return lump == part
	end)
	without(rig.vents, function(emitter: ParticleEmitter)
		return emitter.Parent == part
	end)
	without(rig.flames, function(emitter: ParticleEmitter)
		return emitter.Parent == part
	end)
	without(rig.glows, function(light: PointLight)
		return light.Parent == part
	end)
	without(rig.lamps, function(light: PointLight)
		return light.Parent == part
	end)
	without(rig.gas, function(lamp: GasLamp)
		return lamp.flame.holder == part
	end)
	without(rig.curtains, function(curtain: Curtain)
		return curtain.part == part
	end)
	if rig.smoke and rig.smoke.Parent == part then
		rig.smoke = nil
	end
	if rig.cinders and rig.cinders.Parent == part then
		rig.cinders = nil
	end
	if rig.firebox and rig.firebox.Parent == part then
		rig.firebox = nil
	end
	if part.Name == "DoorBlocker" then
		rig.doorLamps = nil
	end
end

local function rigFor(model: Model, live: boolean): Rig
	local rig: Rig = {
		model = model,
		spins = {},
		rods = {},
		doors = {},
		heap = {},
		smoke = nil,
		cinders = nil,
		vents = {},
		firebox = nil,
		flames = {},
		glows = {},
		gas = {},
		flare = 0,
		lastFill = -1,
		breaches = {},
		doorOpen = 0,
		live = live,
		doorLamps = nil,
		cabFittings = nil,
		nextBlow = os.clock() + math.random(4, 12),
		lamps = {},
		curtains = {},
		swung = false,
	}
	for _, part in model:GetDescendants() do
		register(rig, part)
	end
	model.DescendantAdded:Connect(function(part)
		register(rig, part)
	end)
	model.DescendantRemoving:Connect(function(part)
		unregister(rig, part)
	end)
	return rig
end

local LAMP = Color3.fromRGB(255, 196, 120)

-- The Last Call grace: a lantern glow pulses at every platform-side door (DepartureClock.InGrace).
local function updateDoorLamps(rig: Rig, t: number)
	local grace = Registry.DepartureClock ~= nil and Registry.DepartureClock.InGrace()
	local lamps = rig.doorLamps
	if lamps == nil then
		if not grace then
			return
		end
		-- found now, not in rigFor: with streaming the doors may not have been there yet
		local made: { PointLight } = {}
		for _, doorway in rig.model:GetDescendants() do
			if not (doorway:IsA("BasePart") and doorway.Name == "DoorBlocker" and doorway.Position.Z > 0) then
				continue
			end
			local light = doorway:FindFirstChild("LastCallLamp") :: PointLight? or Instance.new("PointLight")
			light.Name = "LastCallLamp"
			light.Color = LAMP
			light.Range = Tuning.LastCallGrace.LanternRange
			light.Shadows = false
			light.Enabled = false
			light.Parent = doorway
			table.insert(made, light)
		end
		rig.doorLamps = made
		lamps = made
	end
	local pulse = 0.5 + 0.5 * math.sin(t * Tuning.LastCallGrace.PulseRate * 2 * math.pi)
	for _, light in lamps :: { PointLight } do
		light.Enabled = grace
		light.Brightness = Tuning.LastCallGrace.LanternBrightness * pulse
	end
end

-- A leak's steam and hiss, by how bad it has got (LeakSeverity, from TrainService). Always on,
-- whatever the settings say: the leak is a thing in the world.
-- With Broken Things Markers off there is no ! mark or HUD alert, so the leak itself is louder,
-- its hiss carries into the next cars and its steam is thick enough to see through doorways.
local function shapeLeak(part: BasePart, emitter: ParticleEmitter)
	local leaks = Difficulty.Leaks
	local severity = (part:GetAttribute("LeakSeverity") :: number?) or 1
	local off = not BrokenThingMarkers.visible()
	emitter.Rate = (if off then leaks.SteamRateOff else leaks.SteamRate) * severity
	emitter.Lifetime = if off then NumberRange.new(1, 1.9) else NumberRange.new(0.6, 1.1)
	emitter.Size = if off
		then NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 6.5) })
		else NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 4) })
	local sound = Registry.AudioController and Registry.AudioController.LoopSound(`breach_{part.Name}`)
	if sound then
		sound.RollOffMaxDistance = if off then leaks.HissRangeOff else leaks.HissRange
		sound.Volume = (0.45 + 0.25 * severity) * (if off then Difficulty.Hull.MarkersOffBoost else 1)
	end
end

local function updateBreaches(rig: Rig)
	for _, part in rig.model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("BreachAnchor") then
			local active = part:GetAttribute("Breach") == true
			local emitter: ParticleEmitter? = rig.breaches[part]
			if active and emitter == nil then
				local steam = steamEmitter(part, 40)
				steam.EmissionDirection = Enum.NormalId.Front
				steam.Speed = NumberRange.new(10, 16)
				rig.breaches[part] = steam
				if Registry.AudioController then
					Registry.AudioController.Loop(`breach_{part.Name}`, "SteamLeak", part)
				end
				shapeLeak(part, steam)
			elseif active and emitter then
				shapeLeak(part, emitter)
			elseif not active and emitter then
				emitter:Destroy()
				rig.breaches[part] = nil
				if Registry.AudioController then
					Registry.AudioController.StopLoop(`breach_{part.Name}`)
				end
			end
		end
	end
end

-- Firing by hand (Config/Stoking): the smothered fire's smoke at this player's graphics setting.
local function smokeLevel(): { puff: number, curl: number }
	local level = Players.LocalPlayer:GetAttribute("GraphicsQuality")
	local levels = StokingConfig.Smoke :: { [string]: { puff: number, curl: number } }
	return (type(level) == "string" and levels[level]) or StokingConfig.Smoke.Quality
end

-- The smoke a smothered fire chokes out of the fire-hole, made once beside the flames (TrainInterior
-- "FireFlame"): a dark puff on the smother, then a thinning curl until the fire comes back.
-- One shovelful's burst out of the open fire-hole doors, towards the fireman: the fire's own flames
-- and sparks lick upward inside the hole and are lost against its glow, so a good shovel throws its
-- own tongue of flame and shower of sparks out into the cab, and a smothered one a puff of dark smoke.
local function stokeBurst(rig: Rig, name: string): ParticleEmitter?
	local flames = rig.flames[1]
	local holder = flames and flames.Parent
	if holder == nil then
		return nil
	end
	local existing = holder:FindFirstChild(name)
	if existing and existing:IsA("ParticleEmitter") then
		return existing
	end
	local burst = Instance.new("ParticleEmitter")
	burst.Name = name
	burst.Rate = 0
	burst.EmissionDirection = Enum.NormalId.Left
	burst.Rotation = NumberRange.new(0, 360)
	if name == "StokeFlame" then
		-- deeper and less additive than the fire's own, or it vanishes against the glowing hole
		burst.Texture = "rbxasset://textures/particles/fire_main.dds"
		burst.Color = ColorSequence.new(Color3.fromRGB(255, 150, 50), Color3.fromRGB(190, 40, 14))
		burst.LightEmission = 0.3
		burst.Lifetime = NumberRange.new(0.4, 0.7)
		burst.Speed = NumberRange.new(5, 8)
		burst.SpreadAngle = Vector2.new(25, 18)
		burst.Acceleration = Vector3.new(0, 9, 0)
		burst.Drag = 3
		burst.Size =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0.3) })
		burst.Transparency =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	elseif name == "StokeSparks" then
		burst.Texture = "rbxasset://textures/particles/fire_sparks_main.dds"
		burst.Color = ColorSequence.new(Color3.fromRGB(255, 170, 70))
		burst.LightEmission = 1
		burst.Lifetime = NumberRange.new(0.8, 1.4)
		burst.Speed = NumberRange.new(3, 7)
		burst.SpreadAngle = Vector2.new(45, 35)
		burst.Acceleration = Vector3.new(0, -4, 0)
		burst.Drag = 1
		burst.Size =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.26), NumberSequenceKeypoint.new(1, 0) })
	else
		burst.Texture = "rbxasset://textures/particles/smoke_main.dds"
		burst.Color = ColorSequence.new(Color3.fromRGB(30, 26, 24), Color3.fromRGB(70, 64, 60))
		burst.LightEmission = 0
		burst.LightInfluence = 0.5
		burst.Lifetime = NumberRange.new(1.4, 2.4)
		burst.Speed = NumberRange.new(3, 5)
		burst.SpreadAngle = Vector2.new(20, 14)
		burst.Acceleration = Vector3.new(0, 1.6, 0)
		burst.Drag = 2.2
		burst.RotSpeed = NumberRange.new(-30, 30)
		burst.Size =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.6) })
		burst.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.5, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	burst.Parent = holder
	return burst
end

local function stokeSmoke(rig: Rig): ParticleEmitter?
	local flames = rig.flames[1]
	local holder = flames and flames.Parent
	if holder == nil then
		return nil
	end
	local existing = holder:FindFirstChild("StokeSmoke")
	if existing and existing:IsA("ParticleEmitter") then
		return existing
	end
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "StokeSmoke"
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(46, 40, 36), Color3.fromRGB(96, 90, 86))
	smoke.LightEmission = 0
	smoke.LightInfluence = 0.6
	smoke.Rate = 0
	smoke.Lifetime = NumberRange.new(1.2, 2.2)
	smoke.Speed = NumberRange.new(0.8, 2.2)
	smoke.SpreadAngle = Vector2.new(28, 20)
	smoke.EmissionDirection = Enum.NormalId.Left
	smoke.Acceleration = Vector3.new(0, 2.2, 0)
	smoke.Drag = 1.5
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-40, 40)
	smoke.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1.7) })
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(0.6, 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	smoke.Parent = holder
	return smoke
end

-- Each frame while firing by hand is on: the fire drawn from the last shovelful (Logic/Stoking.look).
-- Raises the flare while it roars and returns how far it is smothered dark (0..1); the curl of smoke,
-- the coals' colour and the roar's level and pitch follow it.
local function stokeLook(rig: Rig): number
	local at = rig.model:GetAttribute("FireAt")
	local kind = rig.model:GetAttribute("FireKind")
	local glow, smokeShare = 0, 0
	if type(at) == "number" then
		glow, smokeShare = Stoking.look(Workspace:GetServerTimeNow() - at, kind :: Stoking.Kind?)
	end
	local dim = math.max(-glow, 0)
	rig.flare = math.max(rig.flare, glow)
	local smoke = if kind ~= nil then stokeSmoke(rig) else nil
	if smoke then
		smoke.Rate = smokeLevel().curl * smokeShare
	end
	local hole = rig.firebox and rig.firebox.Parent
	if hole and hole:IsA("BasePart") then
		local base = hole:GetAttribute("StokeBaseColor")
		if typeof(base) ~= "Color3" then
			base = hole.Color
			hole:SetAttribute("StokeBaseColor", base)
		end
		-- smothered coals choke to a dull red, nearly black, under the fresh coal: a failed shovel reads
		-- from across the cab
		hole.Color = (base :: Color3):Lerp(Color3.fromRGB(40, 10, 5), 0.9 * dim)
		local roar = hole:FindFirstChild("FireboxRoar")
		local cue = AudioConfig.FireboxRoar
		if roar and roar:IsA("Sound") and cue then
			local up = math.max(glow, 0)
			roar.Volume = cue.volume * (1 + 0.45 * up - 0.55 * dim)
			roar.PlaybackSpeed = (cue.pitch or 1) * (1 + 0.08 * up - 0.06 * dim)
		end
	end
	return dim
end

local function track(model: Model, live: boolean)
	local rig = rigFor(model, live)
	table.insert(rigs, rig)
	if live then
		-- firing by hand (Config/Stoking): every shovelful scrapes. A ready or settling fire takes the coal
		-- (thrown in, the blade knocks the fire-hole ring, sparks; its glow is drawn each frame by
		-- stokeLook); a roaring fire is smothered: a dead thud, a wet hiss and a puff of dark smoke; an
		-- already smothered one only chokes out a little smoke. No sign or HUD: the fire is the read (owner, 12-08)
		model:GetAttributeChangedSignal("StokeSeq"):Connect(function()
			local hole = rig.firebox and rig.firebox.Parent
			local at = if hole and hole:IsA("BasePart") then hole.Position else nil
			local audio = Registry.AudioController
			local result = model:GetAttribute("StokeResult")
			if audio then
				audio.Play("StokeScrape", at)
			end
			task.delay(0.35, function()
				if result == "Clean" or result == "Hot" then
					if audio then
						audio.Play("StokeCoal", at)
						audio.Play("StokeDoor", at)
					end
					-- the fire is the read, sized by the coal it saved: a full shovelful throws a tongue of
					-- flame, a shower of sparks and a flash of light out of the fire-hole, a settling fire
					-- half of it, and one past the leg's limit (it saves nothing) only a flicker
					local burst = if model:GetAttribute("StokeSaved") ~= true
						then 0.2
						elseif result == "Clean" then 1
						else 0.5
					for _, emitter in rig.flames do
						emitter:Emit(math.round((if emitter.Name == "Sparks" then 18 else 8) * burst))
					end
					local flame = stokeBurst(rig, "StokeFlame")
					if flame then
						flame:Emit(math.max(math.round(16 * burst), 1))
					end
					local sparks = stokeBurst(rig, "StokeSparks")
					if sparks then
						sparks:Emit(math.round(30 * burst))
					end
					rig.flare = math.max(rig.flare, burst)
				elseif result == "Smothered" then
					if audio then
						audio.Play("StokeCoal", at, 0.8, 0.82) -- lower: the coal lands dead
						audio.Play("StokeSmother", at)
						audio.Play("StokeHiss", at)
					end
					local smoke = stokeSmoke(rig)
					if smoke then
						smoke:Emit(smokeLevel().puff)
					end
					local puff = stokeBurst(rig, "StokePuff")
					if puff then
						puff:Emit(math.ceil(smokeLevel().puff * 0.5))
					end
				elseif result == "Damped" then
					local smoke = stokeSmoke(rig)
					if smoke then
						smoke:Emit(math.ceil(smokeLevel().puff * 0.25))
					end
				end
			end)
		end)
		model:GetAttributeChangedSignal("CoalFill"):Connect(function()
			local fill: number = (model:GetAttribute("CoalFill") :: number?) or 0
			-- coal going in: the fire roars up and throws sparks
			if rig.lastFill >= 0 and fill > rig.lastFill + 0.005 then
				rig.flare = 1
				for _, emitter in rig.flames do
					emitter:Emit(if emitter.Name == "Sparks" then 26 else 10)
				end
			end
			rig.lastFill = fill
			for _, lump in rig.heap do
				lump.Transparency = if (lump:GetAttribute("CoalTier") :: number) <= fill + 0.001 then 0 else 1
			end
		end)
		-- leak anchors that stream in later (or come back as new instances) are watched too
		local function watchLeak(part: Instance)
			if part:IsA("BasePart") and part:GetAttribute("BreachAnchor") then
				part:GetAttributeChangedSignal("Breach"):Connect(function()
					updateBreaches(rig)
				end)
				part:GetAttributeChangedSignal("LeakSeverity"):Connect(function()
					updateBreaches(rig)
				end)
			end
		end
		for _, part in model:GetDescendants() do
			watchLeak(part)
		end
		model.DescendantAdded:Connect(function(part)
			watchLeak(part)
			if part:IsA("BasePart") and part:GetAttribute("Breach") == true then
				updateBreaches(rig)
			end
		end)
		-- the markers setting changes how loud and thick the leaks are
		for _, attribute in { "BrokenThingMarkers", "RunsStarted", "SettingsReady" } do
			Players.LocalPlayer:GetAttributeChangedSignal(attribute):Connect(function()
				updateBreaches(rig)
			end)
		end
	end
end

-- The live train's chimney top, where cues from the locomotive come from (DepartureClock).
function TrainVisualsController.Chimney(): BasePart?
	for _, rig in rigs do
		if rig.live and rig.smoke then
			return rig.smoke.Parent :: BasePart
		end
	end
	return nil
end

-- A line's end (Controllers/EndingController): the live train's lamps swell to `light` (Config/Endings),
-- front car first. nil puts them back.
function TrainVisualsController.EndingGlow(light: any?)
	if light == nil then
		local was = ending
		ending = nil
		if was then
			for lamp in was.order do
				local baseColor = lamp:GetAttribute("BaseColor") :: Color3?
				if baseColor and lamp.Parent then
					lamp.Color = baseColor
				end
			end
		end
		return
	end
	local order: { [PointLight]: number } = {}
	for _, rig in rigs do
		if rig.live then
			-- rank every lamp by how far back it is along the train's length
			local lamps: { PointLight } = {}
			for _, lamp in rig.lamps do
				table.insert(lamps, lamp)
			end
			for _, lamp in rig.glows do
				table.insert(lamps, lamp)
			end
			local pivot = rig.model:GetPivot()
			local function back(lamp: PointLight): number
				local parent = lamp.Parent
				local at = if parent and parent:IsA("BasePart")
					then parent.Position
					elseif parent and parent:IsA("Attachment") then parent.WorldPosition
					else pivot.Position
				return -pivot:PointToObjectSpace(at).X
			end
			table.sort(lamps, function(a, b)
				return back(a) < back(b)
			end)
			for i, lamp in lamps do
				order[lamp] = if #lamps > 1 then (i - 1) / (#lamps - 1) else 0
			end
		end
	end
	local c = light.color
	ending =
		{ light = light, color = Color3.fromRGB(c[1], c[2], c[3]), startedAt = os.clock(), order = order }
end

-- The live train's cylinder drain cocks blow once (a line's end; the hall's engine does it at rest).
function TrainVisualsController.BlowValves(count: number)
	for _, rig in rigs do
		if rig.live then
			for _, vent in rig.vents do
				vent:Emit(count)
			end
		end
	end
end

-- A puff of smoke from the live train's chimney.
function TrainVisualsController.Puff(count: number)
	for _, rig in rigs do
		if rig.live and rig.smoke then
			rig.smoke:Emit(count)
		end
	end
end

-- Studio only: Dev `sound hiss` puts a leak's steam and hiss at DevSoundAt for DEV_HISS_SECONDS,
-- shaped like a real one (shapeLeak, so it follows Broken Things Markers) (DevService).
local DEV_HISS_SECONDS = 30
local function devHiss()
	local line = (ReplicatedStorage:GetAttribute("DevSound") :: string?) or ""
	local audio = Registry.AudioController
	if string.match(line, "^(%a+)@") ~= "hiss" or audio == nil then
		return
	end
	local old = Workspace:FindFirstChild("DevLeak")
	if old then
		audio.StopLoop("breach_DevLeak") -- a newer one replaces it (same loop key)
		old:Destroy()
	end
	local part = Instance.new("Part")
	part.Name = "DevLeak"
	part.Size = Vector3.new(1, 1, 1)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Position = (ReplicatedStorage:GetAttribute("DevSoundAt") :: Vector3?) or Vector3.zero
	part:SetAttribute("LeakSeverity", 1)
	part.Parent = Workspace
	local steam = steamEmitter(part, 40)
	audio.Loop(`breach_{part.Name}`, "SteamLeak", part)
	local ends = os.clock() + DEV_HISS_SECONDS
	while os.clock() < ends and part.Parent do
		shapeLeak(part, steam)
		task.wait(0.5)
	end
	if part.Parent then
		audio.StopLoop(`breach_{part.Name}`)
		part:Destroy()
	end
end

function TrainVisualsController.Init() end

function TrainVisualsController.Start()
	if RunService:IsStudio() then
		ReplicatedStorage:GetAttributeChangedSignal("DevSound"):Connect(function()
			Safe.call("TrainVisualsController.devHiss", devHiss)
		end)
	end
	task.spawn(function()
		local train = Workspace:WaitForChild("Train", 60) :: Model?
		if train then
			track(train, true)
		end
	end)
	task.spawn(function()
		local hall = Workspace:WaitForChild("DepotHall", 60)
		local display = hall and hall:WaitForChild("DisplayTrain", 30) :: Model?
		if display then
			track(display, false)
		end
	end)

	local spinParts: { BasePart } = {}
	local spinFrames: { CFrame } = {}
	RunService.RenderStepped:Connect(function(dt: number)
		local speed = if Registry.SceneryController then Registry.SceneryController.Speed() else 0
		angle += speed / 2.8 * dt
		table.clear(spinParts)
		table.clear(spinFrames)
		for _, rig in rigs do
			local rigSpeed = if rig.live then speed else 0
			local theta = if rig.live then angle else 0
			if rig.live then
				for _, spin in rig.spins do
					local a = theta * 2.8 / spin.radius
					table.insert(spinParts, spin.part)
					if spin.pivot then
						local pivot = CFrame.new(spin.pivot)
						table.insert(
							spinFrames,
							pivot * CFrame.Angles(0, 0, -a) * pivot:Inverse() * spin.base
						)
					else
						-- about world Z through its own centre, the same way round as the spokes and rods
						local at = spin.base.Position
						table.insert(spinFrames, CFrame.Angles(0, 0, -a) * (spin.base - at) + at)
					end
				end
				for _, rod in rig.rods do
					local a = theta + rod.phase
					local offset = Vector3.new(
						rod.radius * math.cos(a) - rod.radius * math.cos(rod.phase),
						-rod.radius * math.sin(a) + rod.radius * math.sin(rod.phase),
						0
					)
					table.insert(spinParts, rod.part)
					table.insert(spinFrames, rod.base + offset)
				end
			end
			local doorsOpen = rig.model:GetAttribute("DoorsOpen") == true
			rig.doorOpen = MathX.approach(rig.doorOpen, if doorsOpen then 1 else 0, dt * 1.6)
			-- All fittings share the train's slide axis, including rotated diagonal braces.
			local origin = rig.model:GetAttribute("Origin")
			local slideAxis = (if typeof(origin) == "CFrame" then origin else rig.model:GetPivot()).RightVector
			for _, door in rig.doors do
				table.insert(spinParts, door.part)
				table.insert(
					spinFrames,
					door.base + slideAxis * (door.slide * MathX.smoothstep(0, 1, rig.doorOpen))
				)
			end
			local fittings = rig.cabFittings
			if fittings then
				fittings.LocalTransparencyModifier = if rig.doorOpen > 0.01 then 1 else 0
			end
			-- A starving engine (no coal) shows it: thin pale smoke and a dying, sputtering fire.
			local starving = rig.live and Registry.StateController.Get({ "train", "starving" }) == true
			if rig.smoke then
				rig.smoke.Rate = if starving then 1.5 + rigSpeed * 0.04 else 6 + rigSpeed * 0.3
				rig.smoke.Acceleration = Vector3.new(-rigSpeed * 0.9, 3, 0)
				rig.smoke.Color = if starving then STARVING_SMOKE else SMOKE
			end
			-- none standing or starving, up to 10 a second at cruise; the Performance setting skips them
			if rig.cinders then
				local performance = Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
				rig.cinders.Rate = if starving or performance
					then 0
					else math.clamp((rigSpeed - 30) * 0.12, 0, 10)
				rig.cinders.Acceleration = Vector3.new(-rigSpeed * 1.1, -2, 0)
			end
			local t = os.clock()
			-- the saloon's lamps burn steady, dipping briefly as the wheels cross each rail joint;
			-- its curtains swing with the ride (a lean into the curve, a jolt at the joints)
			local pace = math.clamp(rigSpeed / 110, 0, 1)
			local joint = math.max(math.sin(t * (2 + rigSpeed * 0.09)), 0) ^ 12 * pace
			-- now and then a hard joint at speed sets the saloon's crockery rattling (Config/Audio gap)
			if rig.live and joint > 0.9 and pace > 0.6 and #rig.lamps > 0 and math.random() < 0.02 then
				local lamp = rig.lamps[math.random(1, #rig.lamps)].Parent
				if Registry.AudioController and lamp and lamp:IsA("BasePart") then
					Registry.AudioController.Play(
						"SaloonCrockery",
						lamp.Position,
						nil,
						0.95 + math.random() * 0.1
					)
				end
			end
			local swell = if rig.live then ending else nil
			for i, light in rig.lamps do
				local base = (light:GetAttribute("Base") :: number?) or light.Brightness
				local scale = if Registry.HullController then Registry.HullController.LightScale(t, i) else 1
				local up = if swell
					then EndingLogic.lampAt(
						swell.light,
						os.clock() - swell.startedAt,
						swell.order[light] or 0
					)
					else 0
				light.Brightness = base
					* (0.95 + 0.05 * math.noise(t * 2.6, i * 3.1))
					* (1 - 0.18 * joint)
					* scale
					* (1 + (if swell then swell.light.scale - 1 else 0) * up)
				if swell then
					local baseColor = light:GetAttribute("BaseColor") :: Color3?
					if baseColor == nil then
						baseColor = light.Color
						light:SetAttribute("BaseColor", baseColor)
					end
					light.Color = (baseColor :: Color3):Lerp(swell.color, up)
				end
			end
			local swinging = pace > 0 and Players.LocalPlayer:GetAttribute("GraphicsQuality") ~= "Performance"
			if swinging or rig.swung then
				rig.swung = swinging
				for i, curtain in rig.curtains do
					local swing = if swinging
						then (math.noise(t * 0.8, i * 0.53) * 2.2 + joint * 1.4) * pace
						else 0
					local half = curtain.part.Size.Y / 2
					table.insert(spinParts, curtain.part)
					table.insert(
						spinFrames,
						curtain.base
							* CFrame.new(0, half, 0)
							* CFrame.Angles(math.rad(swing), 0, 0)
							* CFrame.new(0, -half, 0)
					)
				end
			end
			-- the display engine at rest in the hall blows its drain cocks now and then: a white
			-- burst from the cylinders and a short hiss
			if not rig.live and #rig.vents > 0 and t >= rig.nextBlow then
				rig.nextBlow = t + 9 + math.random() * 7
				for _, vent in rig.vents do
					vent:Emit(12)
				end
				local vent = rig.vents[1].Parent
				if Registry.AudioController and vent and vent:IsA("BasePart") then
					Registry.AudioController.Play(
						"DrainCocks",
						vent.Position,
						nil,
						0.95 + math.random() * 0.1
					)
				end
			end
			if rig.live then
				updateDoorLamps(rig, t)
			end
			rig.flare = math.max(rig.flare - dt * 0.6, 0)
			local dim = if rig.live and Stoking.on() then stokeLook(rig) else 0
			if rig.firebox then
				rig.firebox.Brightness = if starving
					then math.max(0.15 + math.noise(t * 11) * 0.9, 0.05)
					else (1.8 + math.noise(t * 6) * 0.8 + 2.4 * rig.flare) * (1 - 0.75 * dim)
			end
			for _, emitter in rig.flames do
				local base = if emitter.Name == "Sparks" then 4 else 18
				emitter.Rate = if starving
					then base * 0.15
					else base * (1 + 1.5 * rig.flare) * (1 - 0.85 * dim)
			end
			-- a failing hull flickers the lamps, then turns them to emergency red (HullController)
			local hull = Registry.HullController
			local tint = if hull then hull.LightTint() else nil
			for i, light in rig.glows do
				local base = (light:GetAttribute("Base") :: number?) or 1
				local scale = if hull then hull.LightScale(t, i) else 1
				local up = if swell
					then EndingLogic.lampAt(
						swell.light,
						os.clock() - swell.startedAt,
						swell.order[light] or 0
					)
					else 0
				light.Brightness = base
					* (0.82 + 0.3 * math.noise(t * 4.5, i * 7.1))
					* scale
					* (1 + (if swell then swell.light.scale - 1 else 0) * up)
				local color = tint or (light:GetAttribute("BaseColor") :: Color3?) or light.Color
				light.Color = if swell and tint == nil then color:Lerp(swell.color, up) else color
			end
			-- each lamp's flame follows its light: it dips with the joints, gutters with the hull, and
			-- takes the emergency tint when the lights do
			if #rig.gas > 0 then
				local tier = GrabLook.tier(Players.LocalPlayer:GetAttribute("GraphicsQuality"))
				for _, lamp in rig.gas do
					local level = if lamp.light.Enabled
						then lamp.light.Brightness / math.max(lamp.base, 0.01)
						else 0
					GasFlame.animate(lamp.flame, level, t, tier, tint)
				end
			end
		end
		if #spinParts > 0 then
			Workspace:BulkMoveTo(spinParts, spinFrames, Enum.BulkMoveMode.FireCFrameChanged)
		end
		-- cylinder puffs twice per wheel turn
		if speed > 4 and angle - lastPuff > math.pi then
			lastPuff = angle
			for _, rig in rigs do
				if rig.live then
					for _, vent in rig.vents do
						vent:Emit(6)
					end
				end
			end
		end
	end)
end

return TrainVisualsController
