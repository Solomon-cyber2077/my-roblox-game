--!strict
--[[
	Client-side station effects:
	  * collapse telegraphs: a slab with a CollapseAt time cracks, glows ember red,
	    sheds dust and rumbles until it falls (pillar 3: no hit without a tell)
	  * the fog (Scenery/StationFog): a moving front evaluated locally from the
	    replicated hazard parameters, so it needs no network traffic, and the things
	    that live in it
	  * searched containers darken so the crew can read the station at a glance
	  * snow on the roofs and yard of a station in snowy country (Scenery/StationSnow)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local LightBudget = require(Shared.Logic.LightBudget)
local HazardSchedule = require(Shared.Logic.HazardSchedule)
local GrabLook = require(Shared.Logic.GrabLook)
local GasFlame = require(Shared.Visual.GasFlame)

local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local StationFog = require(script.Parent.Parent.Scenery.StationFog)
local StationSnow = require(script.Parent.Parent.Scenery.StationSnow)

type Telegraph = {
	part: BasePart,
	at: number,
	base: Color3,
	cracks: { BasePart },
	dust: ParticleEmitter,
	rumbled: boolean,
}

local StationVisualsController = {}

local ROOT_OFFSET = CFrame.new(0, -2, 6)
local EMBER = Color3.fromRGB(255, 96, 40)

local telegraphs: { [BasePart]: Telegraph } = {}
local effects: Folder
local station: Model? = nil

-- The stop's gas lamps off the platform (Builders/StationDressing: YardLamp, HangingLantern):
-- each breathes a little, and one of them, chosen by the stop, is failing and gutters now and
-- then. Never a platform SafeLight: a safe pool always reads as safe.
-- A lamp with a flame (Visual/GasFlame) moves its flame and soots its glass; an older one without
-- darkens its glowing glass instead.
type Lamp = {
	light: PointLight,
	glass: BasePart,
	base: number,
	color: Color3,
	seed: number,
	flame: GasFlame.Flame?,
}
local lamps: { Lamp } = {}
local failing: Lamp? = nil
local guttering = false -- the failing lamp is in a fit right now (its sputter plays as one starts)
local lampClockStartedAt = os.clock()
local SOOT = Color3.fromRGB(26, 20, 14)

-- On a phone (the Performance setting) only the lamps nearest the camera stay lit (Logic/LightBudget,
-- Tuning.StationPhone). Only lights this controller turned off are turned back on, so the building
-- power (BuildingVisuals) and the danger lamps (VisibilityController) keep their own say.
local SP = Tuning.StationPhone
local stationLights: { Light } = {}
local dimmed: { [Light]: boolean } = {}
-- The two settings' lamps (Tuning.StationLook.Tiers, only with StationLook on): both light only the nearest
-- lamps (the StationPhone cap); Performance steady with no shadows, Quality a gentle flicker with shadows
-- from the nearest few. Only shadows this controller turned
-- on are turned off again.
local LOOK = Tuning.StationLook
local shadowing: { [Light]: boolean } = {}
local nextPick = 0
local whispering = false

local function decor(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

local function clearTelegraph(part: BasePart)
	local entry = telegraphs[part]
	if entry then
		for _, crack in entry.cracks do
			crack:Destroy()
		end
		entry.dust:Destroy()
		if part.Parent then
			part.Color = entry.base
		end
		telegraphs[part] = nil
	end
end

local function startTelegraph(part: BasePart)
	if telegraphs[part] then
		return
	end
	local at = part:GetAttribute("CollapseAt")
	if type(at) ~= "number" then
		return
	end
	local cracks: { BasePart } = {}
	local rng = Random.new(math.floor(part.Position.X * 13 + part.Position.Z * 7))
	for _ = 1, 3 do
		local crack = Instance.new("Part")
		crack.Size = Vector3.new(rng:NextNumber(4, part.Size.X * 0.9), 0.06, 0.25)
		crack.CFrame = part.CFrame
			* CFrame.new(rng:NextNumber(-2, 2), part.Size.Y / 2 + 0.03, rng:NextNumber(-3, 3))
			* CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
		crack.Color = EMBER
		crack.Material = Enum.Material.Neon
		decor(crack)
		crack.Parent = effects
		table.insert(cracks, crack)
	end
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(120, 100, 84))
	dust.Rate = 26
	dust.Lifetime = NumberRange.new(0.8, 1.4)
	dust.Speed = NumberRange.new(1, 3)
	dust.SpreadAngle = Vector2.new(60, 60)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3.4) })
	dust.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
	dust.Parent = part
	telegraphs[part] =
		{ part = part, at = at, base = part.Color, cracks = cracks, dust = dust, rumbled = false }
end

-- Lamps and lights are scanned when the stop arrives and picked up as they replicate later (a far
-- yard lamp, its light or its flame can land after the scan): each one is counted once.
local lampOf: { [BasePart]: Lamp } = {}
local counted: { [Light]: boolean } = {}
local lateAdded: RBXScriptConnection? = nil

local function addLight(d: Instance)
	if
		d:IsA("Light")
		and d.Name ~= "DangerLight"
		and d.Parent
		and d.Parent:IsA("BasePart")
		and not counted[d]
	then
		counted[d] = true
		table.insert(stationLights, d)
	end
end

local function addLamp(d: Instance): Lamp?
	if not (d:IsA("BasePart") and (d.Name == "YardLamp" or d.Name == "HangingLantern")) then
		return nil
	end
	local known = lampOf[d]
	if known then
		if known.flame == nil then
			known.flame = GasFlame.find(d, known.seed)
		end
		return nil
	end
	local light = d:FindFirstChildOfClass("PointLight")
	if light == nil then
		return nil
	end
	local lamp = {
		light = light,
		glass = d,
		base = light.Brightness,
		color = d.Color,
		seed = #lamps * 1.37,
		flame = GasFlame.find(d, #lamps * 1.37),
	}
	table.insert(lamps, lamp)
	lampOf[d] = lamp
	return lamp
end

-- Descendants handled per frame when a stop arrives: a stop is ~30,000 instances, and walking them all
-- in one frame was a hitch on phones as each stop opened.
local SCAN_SLICE = 3000

local function hookSlab(descendant: Instance)
	if descendant:IsA("BasePart") and descendant.Name == "Top" and descendant:GetAttribute("SlabId") then
		descendant:GetAttributeChangedSignal("CollapseAt"):Connect(function()
			startTelegraph(descendant)
		end)
		descendant:GetAttributeChangedSignal("Collapsed"):Connect(function()
			local entry = telegraphs[descendant]
			if entry and Registry.AudioController then
				Registry.AudioController.Play("Collapse", descendant.Position)
			end
			clearTelegraph(descendant)
		end)
	elseif descendant:IsA("Model") and descendant:GetAttribute("ContainerKind") then
		local container = descendant
		container:GetAttributeChangedSignal("Searched"):Connect(function()
			for _, part in container:GetDescendants() do
				if part:IsA("BasePart") then
					part.Color = part.Color:Lerp(Color3.new(0, 0, 0), 0.45)
				end
			end
		end)
	end
end

-- One pass over the stop, a slice a frame: lights, lamps, slabs and containers.
local function scanStation(model: Model)
	table.clear(stationLights)
	table.clear(counted)
	table.clear(dimmed)
	table.clear(shadowing)
	table.clear(lamps)
	table.clear(lampOf)
	failing = nil
	guttering = false
	if lateAdded then
		lateAdded:Disconnect()
	end
	-- Keep the scan's pick while it is streamed in. A late lamp can take over if none is present.
	lateAdded = model.DescendantAdded:Connect(function(d: Instance)
		addLight(d)
		local lamp = addLamp(d)
		if d.Parent then
			lamp = addLamp(d.Parent) or lamp
		end
		if lamp and (failing == nil or not failing.glass:IsDescendantOf(model)) then
			failing = lamp
			guttering = false
		end
	end)
	local yard: { Lamp } = {}
	for i, d in model:GetDescendants() do
		addLight(d)
		local lamp = addLamp(d)
		if lamp and lamp.glass.Name == "YardLamp" then
			table.insert(yard, lamp)
		end
		hookSlab(d)
		if i % SCAN_SLICE == 0 then
			task.wait()
			if station ~= model then
				return
			end
		end
	end
	local pool = if #yard > 0 then yard else lamps
	if #pool > 0 then
		local h = 0
		for i = 1, #model.Name do
			h = (h * 31 + string.byte(model.Name, i)) % 9973
		end
		failing = pool[h % #pool + 1]
	end
end

local function budgetLights(now: number)
	if now < nextPick then
		return
	end
	nextPick = now + SP.LightPeriod
	local phone = Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
	local camera = Workspace.CurrentCamera
	local distances: { number } = {}
	if camera then
		local eye = camera.CFrame.Position
		for i, light in stationLights do
			local part = light.Parent
			distances[i] = if part and part:IsA("BasePart")
				then (part.Position - eye).Magnitude
				else math.huge
		end
	end
	if LOOK.Enabled then
		local cast = if phone or camera == nil
			then {}
			else LightBudget.shadowed(distances, LOOK.Tiers.ShadowCap, LOOK.Tiers.ShadowReach)
		for i, light in stationLights do
			if cast[i] then
				if not light.Shadows then
					light.Shadows = true
					shadowing[light] = true
				end
			elseif shadowing[light] then
				light.Shadows = false
				shadowing[light] = nil
			end
		end
	end
	-- StationLook on: both settings light only the nearest lamps (pools with dark between them)
	if not (phone or LOOK.Enabled) or camera == nil then
		for light in dimmed do
			light.Enabled = true
		end
		table.clear(dimmed)
		return
	end
	local keep = LightBudget.keep(distances, SP.LightCap, SP.LightAlways)
	for i, light in stationLights do
		if keep[i] then
			if dimmed[light] then
				light.Enabled = true
				dimmed[light] = nil
			end
		elseif light.Enabled then
			light.Enabled = false
			dimmed[light] = true
		end
	end
end

local function updateLamps(now: number)
	local setting = Players.LocalPlayer:GetAttribute("GraphicsQuality")
	local tier = GrabLook.tier(setting)
	-- StationLook on: Performance burns steady (no breathing, no guttering fit, no sputter)
	local steady = LOOK.Enabled and setting == "Performance"
	local T = LOOK.Tiers
	for _, lamp in lamps do
		if lamp.glass.Parent == nil then
			continue
		end
		local level = if steady
			then T.Steady * T.PhoneLift
			elseif LOOK.Enabled then T.Steady + T.Flicker * math.noise(now * 1.7, lamp.seed)
			else 0.96 + 0.04 * math.noise(now * 1.7, lamp.seed)
		if lamp == failing and not steady then
			level *= 0.85 + 0.1 * math.noise(now * 5, lamp.seed)
			-- now and then a fit of guttering: it catches, drops near out and catches again
			local fit = math.noise(now * 0.4, lamp.seed + 9.1) > 0.22
			if fit then
				level *= if math.noise(now * 15, lamp.seed + 3.3) > 0.05 then 1 else 0.2
			end
			-- a sputter as a fit starts, only while the doors are open (never in the hush after the brakes)
			local phase = Session.phase()
			if
				fit
				and not guttering
				and (phase == "Dwell" or phase == "LastCall")
				and Registry.AudioController
			then
				Registry.AudioController.Play("GasSputter", lamp.glass.Position)
			end
			guttering = fit
		end
		lamp.light.Brightness = lamp.base * level
		if lamp.flame then
			GasFlame.animate(lamp.flame, level, now, tier)
		else
			lamp.glass.Color = lamp.color:Lerp(SOOT, (1 - level) * 0.8)
		end
	end
end

local function watchStation(model: Model)
	station = model
	StationSnow.dress(model, string.sub(model.Name, 9), model)
	scanStation(model)
end

local function onChild(child: Instance)
	if child:IsA("Model") and string.sub(child.Name, 1, 8) == "Station_" then
		-- Wait for the assembly to stream in before scanning it.
		task.delay(0.5, function()
			if child.Parent then
				watchStation(child)
			end
		end)
	end
end

function StationVisualsController.Init()
	effects = Instance.new("Folder")
	effects.Name = "StationEffects"
	effects.Parent = Workspace

	StationFog.build(effects)
end

function StationVisualsController.Start()
	CollectionService:GetInstanceAddedSignal("ActiveStation"):Connect(onChild)
	for _, child in CollectionService:GetTagged("ActiveStation") do
		onChild(child)
	end

	RunService.RenderStepped:Connect(function(dt: number)
		local now = Session.now()
		if station and station.Parent then
			-- Noise needs a small elapsed value to preserve changes between frames.
			updateLamps(os.clock() - lampClockStartedAt)
			budgetLights(os.clock())
		end
		-- telegraph pulses
		for part, entry in telegraphs do
			if part.Parent == nil then
				clearTelegraph(part)
			else
				local remaining = entry.at - now
				local urgency = 1 - math.clamp(remaining / 2.2, 0, 1)
				local wave = 0.5 + 0.5 * math.sin(now * (8 + urgency * 14))
				part.Color = entry.base:Lerp(EMBER, 0.25 + 0.45 * wave * urgency)
				if not entry.rumbled and Registry.AudioController then
					entry.rumbled = true
					Registry.AudioController.Play("Rumble", part.Position)
				end
			end
		end

		-- the fog
		local phase = Session.phase()
		local info = Registry.StateController.Get({ "run", "station" })
		local root = station and station.Parent and station.PrimaryPart
		local open = phase == "Dwell" or phase == "LastCall" or phase == "Departure"
		if info and root and open then
			local run = Registry.StateController.Get({ "run" }) or {}
			-- the fog stops where the station actually left (the end of the Last Call grace)
			local frozenAt = info.lastCallEndsAt or run.phaseStartedAt or now
			local t = (if phase == "Departure" then math.min(now, frozenAt) else now) - info.startedAt
			local geo = { depth = info.depth, safe = Tuning.World.SafeStrip }
			local frame = root.CFrame * ROOT_OFFSET:Inverse()
			local camera = Workspace.CurrentCamera
			StationFog.update({
				station = frame,
				length = info.length,
				depth = info.depth,
				front = HazardSchedule.fogFront(info.hazards, geo, t),
				waiting = math.clamp(t / math.max(HazardSchedule.fogStartTime(info.hazards), 1), 0, 1),
				camera = frame:PointToObjectSpace(camera.CFrame.Position),
				archetype = info.archetype,
				now = now,
			}, dt)
			local anchor = StationFog.anchor()
			if not whispering and anchor and Registry.AudioController then
				whispering = true
				Registry.AudioController.Loop("fogWhisper", "FogWhisper", anchor)
			end
		else
			StationFog.clear()
			if whispering and Registry.AudioController then
				whispering = false
				Registry.AudioController.StopLoop("fogWhisper")
			end
		end
	end)
end

-- Station-local depth of the fog front right now, or nil when there is none.
function StationVisualsController.FogDepth(): number?
	local info = Registry.StateController.Get({ "run", "station" })
	local phase = Session.phase()
	if info == nil or not (phase == "Dwell" or phase == "LastCall" or phase == "Departure") then
		return nil
	end
	return HazardSchedule.fogFront(
		info.hazards,
		{ depth = info.depth, safe = Tuning.World.SafeStrip },
		Session.now() - info.startedAt
	)
end

-- Station-local position of a world point, when a station is present.
function StationVisualsController.ToLocal(position: Vector3): Vector3?
	local root = station and station.Parent and station.PrimaryPart
	if root == nil then
		return nil
	end
	return (root.CFrame * ROOT_OFFSET:Inverse()):PointToObjectSpace(position)
end

return StationVisualsController
