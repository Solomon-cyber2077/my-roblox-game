--!strict
--[[
	Life at a remade stop (Tuning.StationLife), on this client only: crows and what the wind moves, made from
	the life kit (ReplicatedStorage.LifeKit, Config/StationLife) at the marks Builders/StationLife leaves (Attachments
	named "Life"). None of it collides or is queried, and the server never sees it.

	  Crow     perched: looks about in quick snaps, calls now and then from far off. A crewmate within CrewStartle or a Hollow
	           within HollowStartle puts it up (the Hollow from further: the warning); its roost follows, and a
	           roost nearby a moment later. It climbs away, flies off out of sight and comes back to its perch
	           when nothing is near it. Wings and an alarm call as a roost goes up.
	  Shutter  a loose leaf worked by the wind, banging against the wall or the frame
	  Sign     the inn's board swinging on its bracket, its iron hinge creaking at the ends of a swing
	  Gate     a gate on its pier, creaking open and shut, its latch rattling when it swings to
	  Tarp     torn canvas over a broken window, its strips flapping
	  Drip     a gutter's end dripping (the drops are Quality only; the sound plays in both settings)
	  Pane     the wind whistling through a broken pane, louder in a gust
	  Creak    an empty house's timbers groaning in a gust

	One gust curve per stop (Logic/StationLife.gust, from the server clock), so everyone sees the same gust
	go through. A shutter or gate stands off anyone in its sweep, as if they held it.

	Phones (Performance): only the crows (Tuning.StationLife.PhoneKinds), fewer of them, without the idle head
	turns, within PhoneRange; they still take off (they warn). Everything the wind moves, and its sounds, is
	Quality only. A change of setting rebuilds the stop's life.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config.StationLife)
local Life = require(Shared.Logic.StationLife)
local Tuning = require(Shared.Config.Tuning)
local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)

local GATE_CREAKS = { "GateCreak", "GateCreak2", "GateCreak3" } -- three takes (owner's picks 11-19)

local StationLifeController = {}

type Item = {
	kind: string,
	mark: Attachment,
	seed: number,
	parts: { [string]: BasePart },
	-- crows
	roost: number?,
	order: number?,
	state: string?, -- perch, fly, away, back
	since: number?, -- os.clock() when the state began
	upAt: number?, -- a take-off scheduled for this clock
	returnAt: number?,
	flyFrame: CFrame?,
	nextCall: number?,
	-- props
	raw: number?, -- the last raw swing (bangs, latches)
	angle: number?,
	vel: number?,
	nextSound: number?,
	loop: string?,
}

local cfg = Tuning.StationLife
local folder: Folder? = nil
local items: { Item } = {}
local station: Model? = nil
local gustSeed = 0 -- the lowest mark seed at the stop: every client reads the same
local alarmed: { [number]: number } = {} -- a roost's last alarm call

local function audio(): any
	return Registry.AudioController
end

local function phone(): boolean
	local detail = Registry.DetailController
	return detail ~= nil and detail.Hidden()
end

-- a kit piece, cloned, or nil when it isn't loaded
local function piece(name: string, scale: Vector3?): BasePart?
	local kit = ReplicatedStorage:FindFirstChild("LifeKit")
	local template = kit and kit:FindFirstChild(name)
	if template == nil or not template:IsA("BasePart") then
		return nil
	end
	local part = template:Clone()
	if scale then
		part.Size = part.Size * scale
	end
	part:SetAttribute("Scale", scale or Vector3.one)
	part.Parent = folder
	return part
end

-- the frame a piece's mesh sits at, given its anchor's frame
local function at(part: BasePart, name: string, anchor: CFrame): CFrame
	local def = Config.Pieces[name]
	local s = part:GetAttribute("Scale") :: Vector3? or Vector3.one
	local cf = anchor * CFrame.new(def.centre[1] * s.X, def.centre[2] * s.Y, def.centre[3] * s.Z)
	return if Config.ImportTurn then cf * CFrame.Angles(0, math.pi, 0) else cf
end

local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function clear()
	for _, item in items do
		for _, part in item.parts do
			part:Destroy()
		end
		if item.loop then
			audio().StopLoop(item.loop)
		end
	end
	table.clear(items)
end

local function add(mark: Attachment)
	local kind = mark:GetAttribute("Kind")
	if typeof(kind) ~= "string" then
		return
	end
	if phone() and not cfg.PhoneKinds[kind] then
		return
	end
	local item: Item =
		{ kind = kind, mark = mark, seed = (mark:GetAttribute("Seed") :: number?) or 0, parts = {} }
	if kind == "Crow" then
		item.order = (mark:GetAttribute("Order") :: number?) or 1
		if phone() and (item.order :: number) > cfg.PhoneCrows then
			return
		end
		item.roost = (mark:GetAttribute("Roost") :: number?) or 0
		local size = Vector3.one * cfg.CrowScale
		local perch, head = piece("CrowPerch", size), piece("CrowHead", size)
		if not perch or not head then
			return
		end
		item.parts.perch, item.parts.head = perch, head
		for _, name in { "CrowFly", "CrowArmL", "CrowArmR", "CrowHandL", "CrowHandR" } do
			local p = piece(name, size)
			if not p then
				perch:Destroy()
				head:Destroy()
				return
			end
			p.Parent = nil -- hidden until it flies
			item.parts[name] = p
		end
		item.state = "perch"
		item.since = os.clock()
		item.nextCall = os.clock() + cfg.CallEvery[1] + math.random() * (cfg.CallEvery[2] - cfg.CallEvery[1])
	elseif kind == "Shutter" then
		local w = (mark:GetAttribute("Width") :: number?) or 2
		local h = (mark:GetAttribute("Height") :: number?) or 5
		local leaf = piece("Shutter", Vector3.new(w / 2, h / 5, 1))
		if not leaf then
			return
		end
		item.parts.leaf = leaf
	elseif kind == "Sign" then
		local arm, board = piece("SignArm"), piece("SignBoard")
		if not arm or not board then
			return
		end
		item.parts.arm, item.parts.board = arm, board
	elseif kind == "Gate" then
		local leaf = piece("Gate")
		if not leaf then
			return
		end
		item.parts.leaf = leaf
	elseif kind == "Tarp" then
		local w = (mark:GetAttribute("Width") :: number?) or 4
		local h = (mark:GetAttribute("Height") :: number?) or 5
		local batten = piece("TarpBatten", Vector3.new((w + 0.4) / 4.4, 1, 1))
		if not batten then
			return
		end
		item.parts.batten = batten
		for i, name in Config.TarpStrips do
			local def = Config.Pieces[name]
			local strip = piece(name, Vector3.new(w / 3 / def.size[1] * 1.08, h / 5, 1))
			if strip then
				item.parts[`strip{i}`] = strip
			end
		end
	elseif kind == "Drip" then
		if not phone() then
			local drops = Instance.new("ParticleEmitter")
			drops.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			drops.Color = ColorSequence.new(Color3.fromRGB(170, 184, 196))
			drops.LightEmission = 0.2
			drops.Size = NumberSequence.new(0.07)
			drops.Transparency = NumberSequence.new(0.35)
			drops.Speed = NumberRange.new(0)
			drops.Acceleration = Vector3.new(0, -Workspace.Gravity * 0.3, 0)
			local fall = (mark:GetAttribute("Fall") :: number?) or 8
			drops.Lifetime = NumberRange.new(math.sqrt(2 * fall / (Workspace.Gravity * 0.3)))
			drops.Rate = 0.8 + (item.seed % 7) * 0.15
			drops.Parent = mark
		end
		item.nextSound = os.clock() + math.random() * 3
	end
	table.insert(items, item)
end

local function watch(model: Model)
	clear()
	station = model
	gustSeed = math.huge
	for _, d in model:GetDescendants() do
		if d:IsA("Attachment") and d.Name == "Life" then
			add(d)
			gustSeed = math.min(gustSeed, (d:GetAttribute("Seed") :: number?) or 0)
		end
	end
	if gustSeed == math.huge then
		gustSeed = 0
	end
end

-- crewmates' and Hollows' roots
local function roots(): ({ Vector3 }, { Vector3 })
	local crew, hollows = {}, {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			table.insert(crew, root.Position)
		end
	end
	local folderH = Workspace:FindFirstChild("Hollows")
	if folderH then
		for _, hollow in folderH:GetChildren() do
			local root = hollow:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				table.insert(hollows, root.Position)
			end
		end
	end
	return crew, hollows
end

local function nearest(p: Vector3, list: { Vector3 }): (number, Vector3?)
	local best, which = math.huge, nil
	for _, q in list do
		local d = (q - p).Magnitude
		if d < best then
			best, which = d, q
		end
	end
	return best, which
end

-- (u, v) offsets in a hinge's plane of everyone near it, height-checked against the leaf
local function inSweep(hinge: CFrame, reach: number, height: number, crew: { Vector3 }): { { number } }
	local out = {}
	for _, p in crew do
		local q = hinge:PointToObjectSpace(p)
		if q.Y > -3 and q.Y < height + 2 and math.abs(q.X) < reach + 2 and math.abs(q.Z) < reach + 2 then
			table.insert(out, { q.X, q.Z })
		end
	end
	return out
end

local function crowFrames(item: Item, anchor: CFrame, clock: number, now: number, lite: boolean)
	local parts = item.parts
	local state = item.state
	local since = item.since :: number
	if state == "perch" then
		local yaw, bob = 0, 0
		if not lite then
			yaw, bob = Life.head(now, item.seed)
		end
		local body = anchor * CFrame.Angles(math.rad(-8) * bob, 0, 0)
		parts.perch.CFrame = at(parts.perch, "CrowPerch", body)
		local neck = body
			* CFrame.new(v3(Config.PerchNeck) * cfg.CrowScale)
			* CFrame.Angles(math.rad(-14) * bob, yaw, 0)
		parts.head.CFrame = at(parts.head, "CrowHead", neck)
		return
	end
	if state == "away" then
		return
	end
	-- flying out (t forward) or back (t running down to zero, landing)
	local away = cfg.Away
	local t = if state == "fly" then clock - since else math.max(0, away - (clock - since))
	local frame = item.flyFrame :: CFrame
	local x, y, z, _, bank = Life.flight(t, item.seed)
	local x2, y2, z2 = Life.flight(t + 0.05, item.seed)
	local here = frame * Vector3.new(x, y, -z)
	local ahead = frame * Vector3.new(x2, y2, -z2)
	if state == "back" then
		here, ahead = here, here + (here - ahead)
	end
	local body = CFrame.lookAt(here, ahead) * CFrame.Angles(0, 0, if state == "back" then -bank else bank)
	local arm, hand = Life.wings(t, item.seed)
	parts.CrowFly.CFrame = at(parts.CrowFly, "CrowFly", body)
	parts.head.CFrame = at(parts.head, "CrowHead", body * CFrame.new(v3(Config.FlyNeck) * cfg.CrowScale))
	for _, side in { -1, 1 } do
		local tag = if side > 0 then "R" else "L"
		local s = Config.Shoulder
		local k = cfg.CrowScale
		local shoulder = body
			* CFrame.new(side * s[1] * k, s[2] * k, s[3] * k)
			* CFrame.Angles(0, 0, side * arm)
		parts[`CrowArm{tag}`].CFrame = at(parts[`CrowArm{tag}`], `CrowArm{tag}`, shoulder)
		local wrist = shoulder * CFrame.new(side * Config.Wrist * k, 0, 0) * CFrame.Angles(0, 0, side * hand)
		parts[`CrowHand{tag}`].CFrame = at(parts[`CrowHand{tag}`], `CrowHand{tag}`, wrist)
	end
end

local FLY = { "CrowFly", "CrowArmL", "CrowArmR", "CrowHandL", "CrowHandR" }

local function show(item: Item, flying: boolean, perched: boolean)
	item.parts.perch.Parent = if perched then folder else nil
	item.parts.head.Parent = if perched or flying then folder else nil
	for _, name in FLY do
		item.parts[name].Parent = if flying then folder else nil
	end
end

local function takeOff(item: Item, clock: number, threat: Vector3?, anchor: CFrame)
	local p = anchor.Position
	local dir = if threat then Vector3.new(p.X - threat.X, 0, p.Z - threat.Z) else Vector3.zero
	if dir.Magnitude < 0.5 then
		local a = (item.seed % 360) * math.pi / 180
		dir = Vector3.new(math.cos(a), 0, math.sin(a))
	end
	item.flyFrame = CFrame.lookAt(p, p + dir.Unit)
	item.state = "fly"
	item.since = clock
	item.upAt = nil
	show(item, true, false)
	audio().Play("CrowWings", p, 0.8 + 0.4 * math.random(), 0.9 + 0.2 * math.random())
end

local function step()
	local model = station
	if model == nil or model.Parent == nil or #items == 0 then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local clock = os.clock()
	local now = Session.now()
	local lite = phone()
	local range = if lite then cfg.PhoneRange else cfg.Range
	local eye = camera.CFrame.Position
	local gust = Life.gust(now, gustSeed, cfg.Gust.Every, cfg.Gust.Calm)
	local crew, hollows = roots()
	local A = audio()
	local raised: { [number]: { at: number, threat: Vector3? } } = {}

	for _, item in items do
		local mark = item.mark
		if mark.Parent == nil then
			continue
		end
		local anchor = mark.WorldCFrame
		local near = (anchor.Position - eye).Magnitude < range
		local kind = item.kind
		if kind == "Crow" then
			local p = anchor.Position
			if item.state == "perch" then
				local dc, wc = nearest(p, crew)
				local dh, wh = nearest(p, hollows)
				if item.upAt == nil and Life.startled(dc, dh, cfg.CrewStartle, cfg.HollowStartle) then
					item.upAt = clock + math.random() * 0.25
					raised[item.roost :: number] =
						{ at = clock, threat = if dh < cfg.HollowStartle then wh else wc }
				end
				if item.upAt and clock >= item.upAt then
					local threat = if dh < dc then wh else wc
					takeOff(item, clock, threat, anchor)
					-- the roost's alarm, once as it goes up
					local roost = item.roost :: number
					if clock - (alarmed[roost] or -math.huge) > 3 then
						alarmed[roost] = clock
						A.Play(
							if math.random() < 0.5 then "CrowAlarm" else "CrowAlarm2",
							p,
							1,
							0.95 + 0.1 * math.random()
						)
					end
				elseif clock >= (item.nextCall :: number) then
					item.nextCall = clock
						+ cfg.CallEvery[1]
						+ math.random() * (cfg.CallEvery[2] - cfg.CallEvery[1])
					local away = (p - eye).Magnitude
					if away >= cfg.CallFrom and away < 90 then
						A.Play(
							if math.random() < 0.5 then "CrowCall" else "CrowCall2",
							p,
							0.8,
							0.95 + 0.1 * math.random()
						)
					end
				end
			elseif item.state == "fly" and clock - (item.since :: number) > cfg.Away then
				item.state = "away"
				item.since = clock
				item.returnAt = clock + cfg.Return[1] + math.random() * (cfg.Return[2] - cfg.Return[1])
				show(item, false, false)
			elseif item.state == "away" and clock >= (item.returnAt :: number) then
				local dc = nearest(anchor.Position, crew)
				local dh = nearest(anchor.Position, hollows)
				if dc > cfg.CrewStartle * 1.3 and dh > cfg.HollowStartle * 1.3 then
					item.state = "back"
					item.since = clock
					local a = ((item.seed * 7) % 360) * math.pi / 180
					item.flyFrame = CFrame.lookAt(p, p + Vector3.new(math.cos(a), 0, math.sin(a)))
					show(item, true, false)
				else
					item.returnAt = clock + 10
				end
			elseif item.state == "back" and clock - (item.since :: number) >= cfg.Away then
				item.state = "perch"
				item.since = clock
				show(item, false, true)
			end
			crowFrames(item, anchor, clock, now, lite or not near)
		elseif kind == "Shutter" then
			local side = (mark:GetAttribute("Side") :: number?) or -1
			local w = (mark:GetAttribute("Width") :: number?) or 2
			local h = (mark:GetAttribute("Height") :: number?) or 5
			local hinge = if side > 0 then anchor * CFrame.Angles(0, math.pi, 0) else anchor
			local open = 2.95
			if near or item.angle == nil then
				local raw = Life.shutterRaw(now, item.seed, gust, open)
				if item.raw and Life.hit(item.raw, raw, 0.08, open) and near then
					A.Play(
						if gust > 0.6 and math.random() < 0.4 then "ShutterRattle" else "ShutterBang",
						hinge * Vector3.new(w / 2, h / 2, 0)
					)
				end
				item.raw = raw
				local angle = math.clamp(raw, 0.08, open)
				-- in the hinge's plane: u along the shut leaf, v out from the wall
				local pts = inSweep(hinge, w, h, crew)
				if #pts > 0 then
					local flipped = {}
					for _, q in pts do
						table.insert(flipped, { q[1], if side > 0 then -q[2] else q[2] })
					end
					angle = Life.clear(angle, w, flipped, 0.08, open, 1.1)
				end
				item.angle = angle
			end
			local a = item.angle :: number
			item.parts.leaf.CFrame =
				at(item.parts.leaf, "Shutter", hinge * CFrame.Angles(0, (if side > 0 then 1 else -1) * a, 0))
		elseif kind == "Gate" then
			local open = (mark:GetAttribute("Open") :: number?) or 1.5
			if near or item.angle == nil then
				local raw = Life.gateRaw(now, item.seed, gust, open)
				local angle = math.clamp(raw, 0, open)
				local pts = inSweep(anchor, 4.2, 4.2, crew) -- the gate opens toward +Z of its hinge
				if #pts > 0 then
					angle = Life.clear(angle, 4.2, pts, 0, open, 1.1)
				end
				local before = item.angle or angle
				local vel = (angle - before)
				if near then
					if item.raw and Life.hit(item.raw, raw, 0, open) and raw <= 0 then
						A.Play("GateRattle", anchor * Vector3.new(4, 2, 0))
					elseif
						item.vel
						and math.sign(vel) ~= math.sign(item.vel)
						and math.abs(item.vel) > 0.004
						and clock >= (item.nextSound or 0)
					then
						A.Play(
							GATE_CREAKS[math.random(1, #GATE_CREAKS)],
							anchor.Position + Vector3.new(0, 2, 0),
							0.6 + 0.6 * gust
						)
						item.nextSound = clock + 2.5
					end
				end
				item.raw, item.vel, item.angle = raw, vel, angle
			end
			item.parts.leaf.CFrame =
				at(item.parts.leaf, "Gate", anchor * CFrame.Angles(0, -(item.angle :: number), 0))
		elseif kind == "Sign" then
			local swing = if near or item.angle == nil
				then Life.sign(now, item.seed, gust)
				else item.angle :: number
			if near and item.angle then
				local vel = swing - (item.angle :: number)
				if
					item.vel
					and math.sign(vel) ~= math.sign(item.vel)
					and gust > 0.35
					and clock >= (item.nextSound or 0)
				then
					A.Play(
						if math.random() < 0.6 then "SignHinge" else "ChainCreak",
						anchor * Vector3.new(0, 0, 2.5),
						0.5 + 0.6 * gust
					)
					item.nextSound = clock + 1.2
				end
				item.vel = vel
			end
			item.angle = swing
			item.parts.arm.CFrame = at(item.parts.arm, "SignArm", anchor)
			item.parts.board.CFrame = at(
				item.parts.board,
				"SignBoard",
				anchor * CFrame.new(v3(Config.SignEyes)) * CFrame.Angles(0, 0, swing)
			)
		elseif kind == "Tarp" then
			local w = (mark:GetAttribute("Width") :: number?) or 4
			item.parts.batten.CFrame = at(item.parts.batten, "TarpBatten", anchor * CFrame.new(0, 0.1, 0))
			for i = 1, 3 do
				local strip = item.parts[`strip{i}`]
				if strip then
					local theta = if near or item.angle == nil
						then Life.tarp(now, item.seed, gust, i)
						else 0.15
					local top = anchor
						* CFrame.new((i - 2) * w / 3, -0.05, 0.05 * i)
						* CFrame.Angles(-theta, 0, 0)
					strip.CFrame = at(strip, Config.TarpStrips[i], top)
				end
			end
			item.angle = gust
			local key = `lifeTarp{item.seed}`
			if near and (anchor.Position - eye).Magnitude < 45 then
				if item.loop == nil then
					A.Loop(key, "TarpFlap", item.parts.batten)
					item.loop = key
				end
				local sound = A.LoopSound(key)
				if sound then
					sound.Volume = 0.7 * (0.25 + 0.75 * gust)
				end
			elseif item.loop then
				A.StopLoop(key)
				item.loop = nil
			end
		elseif kind == "Pane" then
			local key = `lifePane{item.seed}`
			if (anchor.Position - eye).Magnitude < 40 then
				if item.loop == nil then
					A.Loop(key, "PaneWind", mark)
					item.loop = key
				end
				local sound = A.LoopSound(key)
				if sound then
					sound.Volume = 0.9 * (0.3 + 0.7 * gust)
					sound.PlaybackSpeed = 0.9 + 0.25 * gust
				end
			elseif item.loop then
				A.StopLoop(key)
				item.loop = nil
			end
		elseif kind == "Drip" then
			if clock >= (item.nextSound or 0) then
				item.nextSound = clock + 1.1 + math.random() * 2.6
				local fall = (mark:GetAttribute("Fall") :: number?) or 8
				local ground = anchor.Position - Vector3.new(0, fall, 0)
				if (ground - eye).Magnitude < 28 then
					A.Play(
						if math.random() < 0.5 then "GutterDrip" else "GutterDrip2",
						ground,
						0.7 + 0.5 * math.random()
					)
				end
			end
		elseif kind == "Creak" then
			if gust > 0.55 and clock >= (item.nextSound or 0) and (anchor.Position - eye).Magnitude < 32 then
				item.nextSound = clock + 8 + math.random() * 12
				A.Play(
					if math.random() < 0.5 then "TimberGroan" else "TimberGroan2",
					anchor.Position,
					0.6 + 0.5 * gust
				)
			end
		end
	end

	-- a roost that went up takes its own with it (within Follow), and a roost nearby a moment later
	for roost, info in raised do
		local origin: Vector3? = nil
		for _, item in items do
			if item.kind == "Crow" and item.roost == roost and item.state == "perch" then
				origin = origin or item.mark.WorldPosition
				if item.upAt == nil then
					item.upAt = info.at + math.random() * cfg.Follow
				end
			end
		end
		if origin then
			for _, item in items do
				if
					item.kind == "Crow"
					and item.roost ~= roost
					and item.state == "perch"
					and item.upAt == nil
				then
					if (item.mark.WorldPosition - origin).Magnitude < cfg.Chain then
						item.upAt = info.at + cfg.ChainDelay + math.random() * cfg.Follow
					end
				end
			end
		end
	end
end

function StationLifeController.Init() end

function StationLifeController.Start()
	if not cfg.Enabled then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = "StationLife"
	holder.Parent = Workspace
	folder = holder
	local function onChild(child: Instance)
		if child:IsA("Model") and string.sub(child.Name, 1, 8) == "Station_" then
			-- wait for the assembly to stream in before reading its marks
			task.delay(1, function()
				if child.Parent then
					watch(child)
				end
			end)
		end
	end
	CollectionService:GetInstanceAddedSignal("ActiveStation"):Connect(onChild)
	Players.LocalPlayer:GetAttributeChangedSignal("GraphicsQuality"):Connect(function()
		-- after DetailController has applied the new setting
		task.defer(function()
			local model = station
			if model and model.Parent then
				watch(model)
			end
		end)
	end)
	CollectionService:GetInstanceRemovedSignal("ActiveStation"):Connect(function(child)
		if child == station then
			clear()
			station = nil
		end
	end)
	for _, child in CollectionService:GetTagged("ActiveStation") do
		onChild(child)
	end
	RunService.RenderStepped:Connect(step)
end

return StationLifeController
