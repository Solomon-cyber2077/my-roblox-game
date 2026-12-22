--!strict
--[[
	Routes server Fx and Notify events to UI, camera, audio and world effects,
	and turns phase changes into the alerts that frame each stop.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Cosmetics = require(Shared.Config.Cosmetics)
local Foley = require(Shared.Logic.Foley)
local Tuning = require(Shared.Config.Tuning)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local Hud = require(script.Parent.Parent.UI.Hud)
local Overlay = require(script.Parent.Parent.UI.Overlay)
local BoilerGauge = require(script.Parent.Parent.UI.BoilerGauge)
local Spectate = require(script.Parent.Parent.UI.Spectate)
local Theme = require(script.Parent.Parent.UI.Theme)

local FxController = {}

local effects: Folder

local function audio(cue: string, position: Vector3?)
	local controller = Registry.AudioController
	if controller then
		controller.Play(cue, position)
	end
end

local function part(size: Vector3, cframe: CFrame, color: Color3, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.CFrame = cframe
	p.Shape = shape or Enum.PartType.Block
	p.Parent = effects
	return p
end

local function burst(
	position: Vector3,
	color: Color3,
	texture: string,
	count: number,
	speed: number,
	size: number
)
	local holder = part(Vector3.one * 0.2, CFrame.new(position), color)
	holder.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = texture
	emitter.Color = ColorSequence.new(color)
	emitter.Rate = 0
	emitter.Lifetime = NumberRange.new(0.8, 1.6)
	emitter.Speed = NumberRange.new(speed * 0.5, speed)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 2.5) })
	emitter.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	emitter.Parent = holder
	emitter:Emit(count)
	Debris:AddItem(holder, 3)
end

local function flare(position: Vector3)
	local rocket =
		part(Vector3.one * 1.2, CFrame.new(position), Color3.fromRGB(255, 70, 50), Enum.PartType.Ball)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 70, 50)
	light.Range = 60
	light.Brightness = 6
	light.Parent = rocket
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.4, 0)
	a0.Parent = rocket
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.4, 0)
	a1.Parent = rocket
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 1.2
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 120, 80), Color3.fromRGB(120, 40, 30))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.LightEmission = 1
	trail.Parent = rocket
	local apex = position + Vector3.new(0, 140, 0)
	TweenService
		:Create(
			rocket,
			TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = apex }
		)
		:Play()
	audio("FlareLaunch", position)
	task.delay(1.6, function()
		burst(
			apex,
			Color3.fromRGB(255, 90, 60),
			"rbxasset://textures/particles/sparkles_main.dds",
			120,
			40,
			1.2
		)
		TweenService:Create(light, TweenInfo.new(3), { Brightness = 0, Range = 160 }):Play()
		TweenService:Create(
			rocket,
			TweenInfo.new(3, Enum.EasingStyle.Linear),
			{ Position = apex - Vector3.new(0, 30, 0), Transparency = 1 }
		):Play()
		audio("FlareBurst", apex)
		if Registry.AtmosphereController then
			Registry.AtmosphereController.FlareFlash()
		end
		Debris:AddItem(rocket, 3.2)
	end)
end

local function flash(position: Vector3, radius: number)
	local origin = position + Vector3.new(0, 0.65, 0)
	local amber = Color3.fromRGB(255, 153, 60)
	local holder = part(Vector3.one * 0.2, CFrame.new(origin), amber)
	holder.Transparency = 1

	-- Catch the nearby silhouettes in one warm exposure, then leave the ember color hanging in soot.
	local light = Instance.new("PointLight")
	light.Range = radius * 2
	light.Brightness = 8
	light.Color = amber
	light.Parent = holder
	TweenService:Create(light, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = 0,
		Range = radius * 0.6,
	}):Play()

	local wash = Instance.new("ParticleEmitter")
	wash.Texture = "rbxasset://textures/particles/smoke_main.dds"
	wash.Rate = 0
	wash.Lifetime = NumberRange.new(0.6, 0.92)
	wash.Speed = NumberRange.new(3, 5)
	wash.SpreadAngle = Vector2.new(55, 55)
	wash.Acceleration = Vector3.new(0, 2, 0)
	wash.Drag = 3
	wash.Rotation = NumberRange.new(-180, 180)
	wash.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 213, 137)),
		ColorSequenceKeypoint.new(0.19, Color3.fromRGB(202, 103, 44)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(68, 47, 41)),
	})
	wash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(0.3, 3.1),
		NumberSequenceKeypoint.new(1, 4.2),
	})
	wash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.29),
		NumberSequenceKeypoint.new(0.3, 0.54),
		NumberSequenceKeypoint.new(1, 1),
	})
	wash.Parent = holder
	wash:Emit(if Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance" then 4 else 10)
	Debris:AddItem(holder, 1)
	audio("Flash", position)
end

-- A crewmate's ping: their light flares for GlowSeconds (not your own in Creator mode, Hud Hide),
-- your watch points at them, and a soft whistle comes from where they stand.
local function ping(userId: number)
	local pinger = Players:GetPlayerByUserId(userId)
	local character = pinger and pinger.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if pinger == nil or root == nil then
		return
	end
	local own = pinger == Players.LocalPlayer
	local P = Tuning.Ping
	if not (own and Players.LocalPlayer:GetAttribute("Hud") == "Hide") then
		local glow = Instance.new("PointLight")
		glow.Name = "PingGlow"
		glow.Color = Theme.Color.amber
		glow.Range = P.GlowRange
		glow.Brightness = P.GlowBrightness
		glow.Shadows = false
		glow.Parent = root
		TweenService
			:Create(glow, TweenInfo.new(P.GlowSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Brightness = 0,
			})
			:Play()
		task.delay(P.GlowSeconds, function()
			glow:Destroy()
		end)
	end
	if not own then
		Hud.pointCompass(root.Position)
	end
	if Registry.AudioController then
		Registry.AudioController.Play("Ping", root.Position)
	end
end

local function onFx(kind: string, data: { [string]: any }?)
	local d: { [string]: any } = data or {}
	if kind == "Ping" then
		ping(tonumber(d.userId) or 0)
		return
	end
	if kind == "Deposit" then
		-- coal shows as "+X" on the HUD's coal gauge (UI/Hud), for every crewmate's delivery
		-- parts count on screen only while a breakdown stop still wants them; otherwise the bin's sound
		-- says it, and relic Brass shows once, in the stop's total at departure (clutter list D1, A4)
		local emergency = Registry.StateController.Get({ "run", "station", "emergency" })
		if (d.parts or 0) > 0 and emergency and (emergency.found or 0) < (emergency.needed or 0) then
			Overlay.popup(`+{d.parts} PARTS`, Theme.Color.parts)
		end
		audio("Deposit")
		-- and what was delivered: coal poured into the bunker, parts tipped into the bin
		for _, cue in Foley.deposit(d.coal or 0, d.parts or 0) do
			audio(cue)
		end
	elseif kind == "Found" then
		if d.leftovers and #d.leftovers > 0 then
			Overlay.feed(
				"Warning",
				`Backpack full: {#d.leftovers} item{if #d.leftovers > 1 then "s" else ""} left on the ground.`
			)
		end
		-- what it sounds like in the hand: the first item found sets it (coal, a part, a relic)
		local first = d.items and d.items[1]
		audio(if type(first) == "string" then Foley.pickup(first) else "Loot")
	elseif kind == "Heal" then
		Overlay.pulse(Theme.Color.go, 0.5, 0.8)
		audio("Heal")
	elseif kind == "Flash" then
		flash(d.position, d.radius or 18)
	elseif kind == "Hit" then
		Overlay.pulse(Theme.Color.signal, 0.75, 0.6)
		Registry.CameraController.Shake(if d.knockback then 1.2 else 0.7)
		Registry.MovementController.ApplyHitSlow()
		if typeof(d.knockback) == "Vector3" and not Registry.GrabController.RecentlyThrown() then
			local character = Players.LocalPlayer.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				-- never faster across the ground than one knockback, however many strikes land together
				local v = root.AssemblyLinearVelocity + d.knockback
				local flat = Vector3.new(v.X, 0, v.Z)
				local cap = Vector3.new(d.knockback.X, 0, d.knockback.Z).Magnitude
				if flat.Magnitude > cap and flat.Magnitude > 0 then
					flat = flat.Unit * cap
				end
				root.AssemblyLinearVelocity =
					Vector3.new(flat.X, math.min(v.Y, math.max(d.knockback.Y, 0) + 5), flat.Z)
			end
		end
		audio("Hit")
	elseif kind == "FogTick" then
		Overlay.pulse(Color3.fromRGB(110, 120, 104), 0.35, 0.4)
	elseif kind == "MistRescue" then
		Overlay.pulse(Color3.fromRGB(58, 90, 94), 0.7, 1.2)
		audio("Hit")
	elseif kind == "HollowSpawn" then
		burst(
			d.position,
			Color3.fromRGB(24, 22, 26),
			"rbxasset://textures/particles/smoke_main.dds",
			24,
			6,
			3
		)
		audio("HollowSpawn", d.position)
	elseif kind == "Sound" then
		audio(d.cue, d.position)
	elseif kind == "Grabbed" then
		Registry.GrabController.Seized()
	elseif kind == "ShovelStrike" then
		-- the Ember Watcher's blade driven flat into the ground: a rush of air and ash dims the screen for a moment
		-- (flat, no vignette) and the lantern shudders, for crewmates within reach of it; it lands like a
		-- firebox door slammed (Config/Audio BruteStrike)
		audio("BruteStrike", d.position)
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if
			root
			and typeof(d.position) == "Vector3"
			and (root.Position - d.position).Magnitude <= (d.radius or 34)
		then
			Overlay.dim(0.45, 0.7)
			Registry.VisibilityController.Shudder(0.8)
		end
	elseif kind == "Veins" then
		Registry.GrabController.Pinned()
	elseif kind == "Pinned" or kind == "Crush" then
		-- the Ember Watcher: his pin lands, or his shovel comes down (the crunch where it lands, for everyone near)
		local victim = Players:GetPlayerByUserId(tonumber(d.victim) or 0)
		local character = victim and victim.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local at = if root then root.Position else nil
		if kind == "Pinned" then
			audio("BrutePin", at)
		else
			local landsIn = tonumber(d.landsIn) or 0.55
			if victim == Players.LocalPlayer then
				Registry.GrabController.Crushed(landsIn)
			end
			task.delay(landsIn, function()
				audio("BruteCrunch", at)
			end)
		end
	elseif kind == "Bite" then
		Registry.GrabController.Bite(
			if type(d) == "table" and type(d.damage) == "number" then d.damage else nil
		)
	elseif kind == "SkillCheck" then
		Registry.GrabController.Check(d)
	elseif kind == "SkillResult" then
		Registry.GrabController.Result(d)
	elseif kind == "BoilerCheck" then
		BoilerGauge.show(d)
	elseif kind == "BoilerResult" then
		BoilerGauge.result(d)
	elseif kind == "Pried" then
		local helper = Players:GetPlayerByUserId(d.by or 0)
		Registry.GrabController.Pried(helper)
	elseif kind == "Escaped" then
		if typeof(d.knockback) == "Vector3" then
			Registry.GrabController.Thrown(d.knockback)
		end
	elseif kind == "HollowStrike" then
		audio("HollowStrike", d.position)
	elseif kind == "Eliminated" then
		Spectate.showElimination(d.cause, d.canRescue == true)
		Registry.CameraController.Shake(0.5)
		-- Humanoid.Died owns the local death cue. The server event has no ordering
		-- guarantee, so only eliminations without a physical death use this cue.
		if d.cause == "LeftBehind" then
			audio("Eliminated")
		end
	elseif kind == "Rescued" then
		Overlay.blink(0.4)
		Spectate.hide()
	elseif kind == "NextTrainFailed" then
		Spectate.nextTrainFailed()
	elseif kind == "Flare" then
		flare(d.position)
	elseif kind == "Clutch" then
		if d.userId == Players.LocalPlayer.UserId then
			Registry.CameraController.ShakeFor(0.35, Tuning.Grasp.CameraKickSeconds)
			audio("Clutch")
		end
	elseif kind == "Purchased" then
		local def = Cosmetics.ById[d.id or ""]
		Overlay.alert(`ADDED: {string.upper(def and def.name or "ITEM")}`, Theme.Color.brassLight, 2)
		audio("Purchase")
	elseif kind == "RunSummary" and d.milestones then
		local State = Registry.StateController
		local runId = State.Get({ "run", "runId" })
		for index, name in d.milestones do
			if index > 1 then
				task.wait(3.25)
				if State.Get({ "run", "runId" }) ~= runId or State.Get({ "run", "phase" }) ~= "RunEnd" then
					break
				end
			end
			Overlay.slate(name)
		end
	end
end

local ALERT_KINDS: { [string]: Color3 } = {
	Alarm = Theme.Color.alarm,
	-- "Hull breach in the ...!": 20% smaller than the other centre lines (owner, 12-08); its hand bell
	-- comes from LeakController when the leak appears
	Breach = Theme.Color.alarm,
	Rescue = Theme.Color.sky,
}
local ALERT_SIZE: { [string]: number } = { Breach = 0.8 }

local function onNotify(kind: string, text: string)
	-- an alert is said once: the big centre line for the crew, the feed for everyone else; a stop's pay is
	-- only its popup and ring below (clutter list A3)
	if ALERT_KINDS[kind] and Session.isMember() then
		Overlay.alert(string.upper(text), ALERT_KINDS[kind], 2.6, ALERT_SIZE[kind])
	elseif kind ~= "Banked" then
		Overlay.feed(kind, text)
	end
	-- a stop's pay banked as the train leaves: a "+12 BRASS" that rises up the screen and the till's
	-- ring, so the reward is felt, not only read in the feed (owner, 11-10)
	if kind == "Banked" then
		local brass = tonumber(string.match(text, "(%d+) Brass"))
		if brass and brass > 0 then
			Overlay.popup(`+{brass} BRASS`, Theme.Color.brassLight)
			audio("BrassPop")
		end
	end
	if kind == "Alarm" or kind == "Breach" then
		audio("HullBell") -- the hand bell, not the electric alarm bell (owner, 11-10)
	elseif kind == "Elimination" then
		audio("Toll")
	end
end

local lastPhase = ""

local function onPhase(phase: string?)
	if phase == nil or phase == lastPhase then
		return
	end
	local previous = lastPhase
	lastPhase = phase
	if previous == "" then
		return
	end
	local member = Session.isMember()
	if phase == "Boarding" and member then
		Overlay.blink(1.2)
		audio("Whistle")
	elseif phase == "Lobby" and previous == "RunEnd" then
		Overlay.blink(0.8)
	end
	if not member then
		return
	end
	local station = Registry.StateController.Get({ "run", "station" })
	if phase == "Arrival" then
		local sub: { string } = {}
		local profile = Registry.StateController.GetPrivate({ "profile" })
		local runs = if profile and profile.stats then profile.stats.runs or 0 else 0
		-- the station info carries no stop number; the run's nextStop is this stop while it docks (as on
		-- the HUD ticket)
		local run = Registry.StateController.Get({ "run" })
		local stop = run and run.nextStop
		if stop and runs == 0 then
			table.insert(sub, `STOP {stop}`) -- after a first run the stop number is clutter (list D3)
		end
		-- no danger line: the route cards already show it (owner, 12-06)
		local subtitle = table.concat(sub, "  ·  ")
		Overlay.title(string.upper(station and station.name or "STATION"), subtitle, 4) -- held long enough to read on a phone
		audio("Brakes")
	elseif phase == "Dwell" then
		audio("DoorsOpen")
		if Registry.AudioController then
			Registry.AudioController.ArrivalHush() -- the brakes are done: the stop's silence first
		end
	elseif phase == "LastCall" then
		Overlay.alert("LAST CALL", Theme.Color.alarm, 3)
		audio("Whistle")
	elseif phase == "Departure" then
		-- T-0: the whistle; the station leaves when the Last Call grace ends (onDeparted)
		audio("Departure")
	end
end

-- The station actually leaves (Controllers/DepartureClock, at the end of the Last Call grace).
local function onDeparted()
	local status = Session.status()
	if status == "Afield" or status == "Straggler" then
		Overlay.alert("THE TRAIN IS LEAVING. RUN!", Theme.Color.alarm, 3)
	end
	Registry.CameraController.Shake(0.35)
end

function FxController.Init()
	effects = Instance.new("Folder")
	effects.Name = "ClientEffects"
	effects.Parent = Workspace
end

function FxController.Start()
	BoilerGauge.mount(Registry.UIController.Gui())
	Net.On("Fx", onFx)
	Net.On("Notify", onNotify)
	Registry.StateController.Observe("public", { "run", "phase" }, onPhase)
	Registry.DepartureClock.Departed:Connect(onDeparted)
end

return FxController
