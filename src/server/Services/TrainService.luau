--!strict
--[[
	The train: its shared stores (through Logic/Ledger), coal burn per leg,
	hull breaches, the workshop, the signal mast, doors, livery and its seats
	(step up onto one to sit, Logic/SeatStep; jump to stand).
	The train never moves; see StationService for the moving world.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Difficulty = require(Shared.Config.Difficulty)
local Tuning = require(Shared.Config.Tuning)
local UpgradesConfig = require(Shared.Config.Upgrades)
local CrewChest = require(Shared.Logic.CrewChest)
local LeakAlert = require(Shared.Logic.LeakAlert)
local Leaks = require(Shared.Logic.Leaks)
local Ledger = require(Shared.Logic.Ledger)
local Stoking = require(Shared.Logic.Stoking)
local StokingConfig = require(Shared.Config.Stoking)
local RunRules = require(Shared.Logic.RunRules)
local SkillCheck = require(Shared.Logic.SkillCheck)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

local NetService = require(script.Parent.NetService)
local SeatWatch = require(script.Parent.SeatWatch)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)
local RailingPilot = require(script.Parent.Parent.Builders.RailingPilot)
local Limewash = require(script.Parent.Parent.Builders.Limewash)
local TrainBuilder = require(script.Parent.Parent.Builders.TrainBuilder)

type Train = Types.TrainState

local TrainService = {
	UpgradeBought = Signal.new() :: Signal.Signal<string, number>,
}

local built: TrainBuilder.Built
local train: Train = Ledger.newTrain()
-- this trip: its coal, and its leaks (Logic/Leaks) as burst times in seconds of travel
type Leg = {
	cost: number,
	seconds: number,
	burned: number,
	elapsed: number,
	bursts: { number },
	patchedAt: number?, -- the leg's `elapsed` when a leak was last patched (Leaks.PatchRest)
	opened: number,
	cap: number,
	base: number, -- the cost planned at the start: each shovelful saves a share of it (Logic/Stoking)
	fire: Stoking.Fire,
	near: boolean?, -- the tutorial ride: open the leak beside the newcomer
}
local leg: Leg? = nil
local stokePrompt: ProximityPrompt? = nil
local stokeSeq = 0
-- the fireman at the fire-hole (Config/Stoking.Stance): one at a time, and when they last threw
local stoker: Player? = nil
local stokerAt = 0
local stokeRng = Random.new()
local breachSeq = 0
local lastBreachCar: string? = nil -- the car the last breach opened in (openBreach)
local strainPress: (Player, number, number) -> () -- boiler strain presses (defined with StrainBegin)
local breachPrompts: { [string]: { prompt: ProximityPrompt, anchor: BasePart } } = {}
local pendingBursts = 0 -- leaks asked for while standing (a timed Breakdown): they burst once moving
local LEAK_TAG = "Leak" -- every open leak's anchor carries it: the HUD and markers count these
local rng = Random.new()
local lastPublished = ""
local safeGlows: { PointLight } = {}

local function publish(force: boolean?)
	-- integrity keeps its fraction (Ledger.drain); the crew sees it in tenths. Coal burns a little
	-- every tick while running; the HUD shows whole units, so only a whole unit re-sends the train
	local signature =
		`{math.floor(train.coal)}|{train.parts}|{math.floor(train.integrity * 10)}|{train.coalMax}|{train.starving}|{Ledger.breachCount(
			train
		)}|{table.concat(train.chest, ",")}`
	if force or signature ~= lastPublished then
		lastPublished = signature
		StateService.Set({ "train" }, train)
		built.model:SetAttribute("CoalFill", math.clamp(train.coal / math.max(train.coalMax, 1), 0, 1))
	end
end

local function makePrompt(
	parent: BasePart,
	action: string,
	objectText: string,
	actionText: string,
	hold: number
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt:SetAttribute("Action", action)
	prompt.Parent = parent
	return prompt
end

local function notifyAll(kind: string, text: string)
	NetService.FireAll("Notify", kind, text)
end

local function isAboard(player: Player): boolean
	return Registry.CrewService.IsAboard(player)
end

local function closeBreach(id: string)
	local entry = breachPrompts[id]
	if entry then
		entry.prompt:Destroy()
		entry.anchor:SetAttribute("Breach", false)
		entry.anchor:SetAttribute("LeakId", nil)
		entry.anchor:RemoveTag(LEAK_TAG)
		breachPrompts[id] = nil
	end
end

local function patchBreach(player: Player, id: string)
	if not isAboard(player) then
		return
	end
	local nextTrain, ok, reason = Ledger.patchBreach(train, id)
	if not ok then
		if reason == "Parts" then
			NetService.Fire(
				"Notify",
				player,
				"Warning",
				`You need {Difficulty.Leaks.PatchParts} part{if Difficulty.Leaks.PatchParts == 1
					then ""
					else "s"} to patch a leak.`
			)
		end
		return
	end
	train = nextTrain
	closeBreach(id)
	if leg then
		leg.patchedAt = leg.elapsed
	end
	publish(true)
	Registry.TelemetryService.Act(player, "fixed", "breach")
	if Registry.RunDirector.IsIntro() then
		Registry.TutorialService.Step(player, "leak_sealed")
	end
end

local function openBreach(nearPlayer: boolean?)
	-- never the car of the last breach, nor a car already leaking: one car breached twice in a row,
	-- the second right as the first was patched (owner, 12-10: "This should NEVER happen")
	local leaking: { [string]: boolean } = {}
	for _, anchor in built.breachAnchors do
		if anchor:GetAttribute("Breach") == true then
			leaking[LeakAlert.car(anchor:GetAttribute("BreachAnchor") :: string)] = true
		end
	end
	local free: { BasePart } = {}
	for _, anchor in built.breachAnchors do
		local car = LeakAlert.car(anchor:GetAttribute("BreachAnchor") :: string)
		if anchor:GetAttribute("Breach") ~= true and car ~= lastBreachCar and not leaking[car] then
			table.insert(free, anchor)
		end
	end
	if #free == 0 then
		return
	end
	local anchor = free[rng:NextInteger(1, #free)]
	if nearPlayer then
		-- the tutorial ride: the free leak point closest to the crew's first living member
		local crew = Registry.CrewService.AlivePlayers()
		local root = crew[1] and crew[1].Character and crew[1].Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local best = math.huge
			for _, candidate in free do
				local gap = (candidate.Position - root.Position).Magnitude
				if gap < best then
					anchor, best = candidate, gap
				end
			end
		end
	end
	lastBreachCar = LeakAlert.car(anchor:GetAttribute("BreachAnchor") :: string)
	breachSeq += 1
	local id = `B{breachSeq}`
	local name = anchor:GetAttribute("BreachAnchor") :: string
	train = Ledger.openBreach(train, id, name, Workspace:GetServerTimeNow())
	anchor:SetAttribute("Breach", true)
	anchor:SetAttribute("LeakId", id)
	anchor:AddTag(LEAK_TAG)
	anchor:SetAttribute("LeakSeverity", 1)
	local prompt = makePrompt(
		anchor,
		"Breach",
		"Steam leak",
		`Patch ({Difficulty.Leaks.PatchParts} part{if Difficulty.Leaks.PatchParts == 1 then "" else "s"})`,
		Difficulty.Leaks.PatchHold
	)
	prompt.Triggered:Connect(function(player)
		patchBreach(player, id)
	end)
	breachPrompts[id] = { prompt = prompt, anchor = anchor }
	publish(true)
	-- the centre line, drawn 20% smaller than other alerts (owner, 12-08: "20% smaller"); the client rings
	-- the hand bell for a new leak (LeakController)
	notifyAll("Breach", `Hull breach in the {LeakAlert.car(name)}!`)
	Registry.TelemetryService.Beat("leak")
end

local function endStance()
	local player = stoker
	stoker = nil
	local character = player and player.Character
	if character then
		character:SetAttribute("Stoking", nil)
	end
	if built then
		built.model:SetAttribute("Stoker", nil)
	end
end

local function tick(dt: number)
	local phase = Registry.RunDirector.Phase()
	-- the fireman steps back when the cruise ends, they leave the footplate or the game, or stand idle
	local fireman = stoker
	if fireman then
		local character = fireman.Character
		if
			phase ~= "Cruise"
			or leg == nil
			or fireman.Parent == nil
			or character == nil
			or character:GetAttribute("Stoking") ~= true
			or character:GetAttribute("GrabStyle") ~= nil
			or not isAboard(fireman)
			or Workspace:GetServerTimeNow() - stokerAt > StokingConfig.Stance.Idle
		then
			endStance()
		end
	end
	if not RunRules.isRunPhase(phase) then
		return
	end
	if stokePrompt then
		stokePrompt.Enabled = leg ~= nil and phase == "Cruise" and stoker == nil
	end
	if leg and phase == "Cruise" then
		local amount = math.min(leg.cost / leg.seconds * dt, leg.cost - leg.burned)
		if amount > 0 then
			leg.burned += amount
			train = Ledger.burn(train, amount)
		end
	end
	-- leaks burst and the hull drains only while the train is running (never at the vote or a stop)
	local current = leg
	local breakdown = Registry.BreakdownService
	local share = if breakdown then breakdown.SpeedShare() else 1
	if current and RunRules.hullDrains(phase) and share > 0 then
		-- leaks burst by distance travelled: a limping train reaches them later
		current.elapsed += dt * share
		local due = current.bursts[1]
		local burst = Leaks.next(
			due ~= nil and current.elapsed >= due,
			pendingBursts,
			Ledger.breachCount(train),
			Leaks.openCap(#Registry.CrewService.MemberPlayers()),
			current.elapsed - (current.patchedAt or -math.huge)
		)
		-- the grace after a successful repair: open leaks hold and none burst (they wait)
		local held = breakdown ~= nil and breakdown.InGrace()
		if
			burst ~= nil
			and not held
			and current.opened < (if burst == "Waiting" then Difficulty.Leaks.Cap else current.cap)
		then
			table.remove(current.bursts, 1) -- a strain's leak takes a planned one's place
			if burst == "Waiting" then
				pendingBursts -= 1
			end
			current.opened += 1
			openBreach(current.near)
		end
		-- the tutorial ride keeps its own short pace, so its one leak is felt
		local pace = if current.near then current.seconds else Leaks.drainSeconds(current.seconds)
		train = Ledger.drain(train, dt, pace, held)
		-- how bad each leak has got, for its steam and hiss (TrainVisualsController)
		for id, breach in train.breaches do
			local entry = breachPrompts[id]
			if entry then
				local severity = Leaks.severity(breach.age or 0, pace)
				entry.anchor:SetAttribute("LeakSeverity", math.floor(severity * 10 + 0.5) / 10)
			end
		end
	end
	publish()
end

-- SafeLight parts (Config/Tutorial) along the train's platform side, one every SAFE_SPACING studs
-- of its length. HollowService keeps Hollows out of their radius while the tutorial lights them.
local SAFE_SPACING = 24
local function safeLights()
	local light = Difficulty.Tutorial.SafeLight
	local lo, hi = math.huge, -math.huge
	for _, volume in { built.carVolume, built.cabVolume } do
		local half = volume.size.X / 2
		lo = math.min(lo, volume.cframe.Position.X - half)
		hi = math.max(hi, volume.cframe.Position.X + half)
	end
	local count = math.max(math.floor((hi - lo) / SAFE_SPACING), 1)
	for i = 0, count do
		local x = lo + (hi - lo) * i / count
		local part = Instance.new("Part")
		part.Name = "SafeLight"
		part.Size = Vector3.new(1, 1, 1)
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CFrame = TrainService.Origin() * CFrame.new(x, 9, Tuning.World.PlatformEdgeZ)
		part:SetAttribute("Radius", light.TrainRadius)
		part:AddTag(light.Tag)
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 196, 120)
		glow.Brightness = 0.9
		glow.Range = 22
		glow.Shadows = false
		glow.Enabled = false
		glow.Parent = part
		table.insert(safeGlows, glow)
		part.Parent = built.model
	end
end

-- Every seat: step up onto it and you sit, jump to stand (SeatWatch); no prompt, so brushing past does nothing.
local function seatPrompts()
	SeatWatch.watch("TrainService.seat", built.seats, Tuning.Lobby.SeatRetouchDelay)
end

function TrainService.Init()
	built = TrainBuilder.build(TrainService.Origin(), Workspace)
	Limewash.train(built.model, TrainService.Origin()) -- the platform side's lining (Config/Surfaces)
	RailingPilot.build(TrainService.Origin())
	built.model:SetAttribute("DoorsOpen", false)
	-- the same boxes as IsInside, for each client's own door threshold (Controllers/ThresholdController)
	local volumes = Instance.new("Configuration")
	volumes.Name = "TrainVolumes"
	volumes:SetAttribute("CarCFrame", built.carVolume.cframe)
	volumes:SetAttribute("CarSize", built.carVolume.size)
	volumes:SetAttribute("CabCFrame", built.cabVolume.cframe)
	volumes:SetAttribute("CabSize", built.cabVolume.size)
	volumes.Parent = ReplicatedStorage
	seatPrompts()
	safeLights()
	makePrompt(built.workbench, "Workshop", "Workbench", "Upgrades", 0)
	-- the crew chest: E opens it (UI/CrewChest); stowing and taking go through ChestStow/ChestTake
	makePrompt(built.chest, "Chest", "Crew chest", "Open", 0)
	local mastPrompt = makePrompt(built.mast, "Flare", "Signal mast", "Fire signal flare", 0.6)
	mastPrompt.Triggered:Connect(function(player)
		TrainService.FireFlare(player)
	end)
	local bellPrompt =
		makePrompt(built.bell, "Bell", "Departure bell", "Ring departure bell", Tuning.Grasp.BellHold)
	bellPrompt.MaxActivationDistance = Tuning.Grasp.BellDistance
	-- its own keys: the route board's tickets use E with OnePerButton, so a bell on E hid a ticket
	bellPrompt.KeyboardKeyCode = Enum.KeyCode.R
	bellPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	bellPrompt.Triggered:Connect(function(player)
		TrainService.RingBell(player)
	end)
	-- firing by hand (Config/Stoking): a quiet hold at the fire-hole, shown only during a cruise
	local fireHole = built.model:FindFirstChild("Firebox", true)
	if Stoking.on() and fireHole and fireHole:IsA("BasePart") then
		local prompt = makePrompt(fireHole, "Stoke", "Firebox", "Stoke", StokingConfig.Hold)
		prompt.MaxActivationDistance = StokingConfig.Reach
		prompt.Enabled = false
		prompt.Triggered:Connect(function(player)
			TrainService.EnterStance(player)
		end)
		stokePrompt = prompt
		-- a door each way between the workshop and the footplate: the tender has no corridor, so without
		-- it nobody could reach the firebox once the train has left a stop
		local function footplateDoor(name: string, x: number, objectText: string, toX: number, faceX: number)
			local anchor = Instance.new("Part")
			anchor.Name = name
			anchor.Size = Vector3.new(0.2, 2, 2)
			anchor.CFrame = TrainService.Origin() * CFrame.new(x, 3.5, 0)
			anchor.Anchored = true
			anchor.CanCollide = false
			anchor.CanQuery = false
			anchor.CanTouch = false
			anchor.Transparency = 1
			anchor.Parent = built.model
			local door = makePrompt(anchor, "Footplate", objectText, "Go through", StokingConfig.DoorHold)
			-- its own keys and always shown, like the bell: on E with OnePerButton a leak's patch at the
			-- workshop front hid the door, and at the cab the door would hide the firebox's Stoke
			door.KeyboardKeyCode = Enum.KeyCode.F
			door.GamepadKeyCode = Enum.KeyCode.ButtonL1
			door.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
			-- on a phone the door's own chip is tapped (UI/Prompts), so the thumb's button stays on Stoke
			door:SetAttribute("TapChip", true)
			door.Triggered:Connect(function(player)
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				-- never a way out of a Hollow's grab, and not for the dead
				if
					character == nil
					or not isAboard(player)
					or character:GetAttribute("GrabStyle") ~= nil
					or humanoid == nil
					or humanoid.Health <= 0
				then
					return
				end
				character:PivotTo(
					TrainService.Origin() * CFrame.lookAt(Vector3.new(toX, 3, 0), Vector3.new(faceX, 3, 0))
				)
			end)
		end
		footplateDoor("FootplateDoor", 19.3, "Footplate", 57, 64)
		-- two studs inside the cab: on the bulkhead itself the camera, pressed against it from the fire
		-- side, never had it on screen
		footplateDoor("WorkshopDoor", 54.8, "Workshop", 16.5, 0)
	end
	TrainService.SetDoors(false)
	publish(true)
end

function TrainService.Start()
	NetService.Handle("StokeThrow", function(player, bed: number)
		TrainService.Stoke(player, bed)
	end)
	NetService.Handle("StokeLeave", function(player)
		if stoker == player then
			endStance()
		end
	end)
	NetService.Handle("BuyUpgrade", function(player, upgradeId: string)
		TrainService.BuyUpgrade(player, upgradeId)
	end, isAboard)
	NetService.Handle("BoilerPress", function(player, id: number, pressedAt: number)
		strainPress(player, id, pressedAt)
	end, isAboard)
	NetService.Handle("ChestStow", function(player, slot: number)
		TrainService.ChestStow(player, slot)
	end, isAboard)
	NetService.Handle("ChestTake", function(player, itemId: string)
		TrainService.ChestTake(player, itemId)
	end, isAboard)
	NetService.Handle("RepairHull", function(player)
		TrainService.RepairHull(player)
	end, isAboard)

	task.spawn(function()
		while true do
			local dt = task.wait(Tuning.Train.TickSeconds)
			tick(dt)
		end
	end)
end

-- Train space (TrainBuilder): x along the track, y = 0 the floor, +Z the platform side.
function TrainService.Origin(): CFrame
	return CFrame.new(0, Tuning.World.FloorY, 0)
end

function TrainService.Model(): Model
	return built.model
end

function TrainService.Get(): Train
	return table.clone(train)
end

function TrainService.Integrity(): number
	return train.integrity
end

-- Sets the hull (a breakdown rally's repair, Services/BreakdownService), never past the max.
function TrainService.SetIntegrity(value: number)
	local nextTrain = table.clone(train)
	nextTrain.integrity = math.clamp(value, 0, train.integrityMax)
	train = nextTrain
	publish(true)
end

-- Spends `parts` from the stores (the Emergency Village's repair). False when there are not enough.
function TrainService.SpendParts(parts: number): boolean
	local nextTrain, ok = Ledger.spend(train, parts)
	if ok then
		train = nextTrain
		publish(true)
	end
	return ok
end

-- Where leaks burst, one or two per car (BreachAnchor attribute names the car).
function TrainService.BreachAnchors(): { BasePart }
	return table.clone(built.breachAnchors)
end

-- The departure bell (Design step 4): a living crew member aboard, at the rope, during Dwell. The server
-- checks phase, proximity and eligibility (RunDirector.ShortenStop). True if the clock shortened.
function TrainService.RingBell(player: Player): (boolean, string?)
	if
		Registry.RunDirector.Phase() ~= "Dwell"
		or not Registry.CrewService.IsAlive(player)
		or not isAboard(player)
	then
		return false, "not_ready"
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if
		root == nil
		or ((root :: BasePart).Position - built.bell.Position).Magnitude > Tuning.Grasp.BellDistance
	then
		return false, "too_far"
	end
	local accepted, why = Registry.RunDirector.ShortenStop(player)
	if accepted then
		NetService.FireAll("Fx", "Sound", { cue = "WarnBell", position = built.bell.Position })
		if Registry.RunDirector.IsIntro() then
			Registry.TutorialService.Step(player, "bell_rung")
		end
	end
	return accepted, why
end

-- Where the bell rope hangs (Studio checks).
function TrainService.BellPosition(): Vector3
	return built.bell.Position
end

function TrainService.GraspRails(): { BasePart }
	return table.clone(built.graspRails)
end

function TrainService.SpawnPoint(index: number): CFrame
	return built.spawnPoints[(index - 1) % #built.spawnPoints + 1]
end

function TrainService.IsInside(position: Vector3): boolean
	for _, volume in { built.carVolume, built.cabVolume } do
		local p = volume.cframe:PointToObjectSpace(position)
		local half = volume.size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
			return true
		end
	end
	return false
end

function TrainService.SetDoors(open: boolean)
	built.model:SetAttribute("DoorsOpen", open)
	for _, blocker in built.doorBlockers do
		blocker.CanCollide = not open
	end
end

function TrainService.ResetForRun()
	Registry.HaulService.Reset()
	for id in breachPrompts do
		closeBreach(id)
	end
	train = Ledger.newTrain()
	leg = nil
	pendingBursts = 0
	publish(true)
end

-- The train's safe lights glow while the tutorial lights them (HollowService.Configure).
function TrainService.SetSafeGlow(on: boolean)
	for _, glow in safeGlows do
		glow.Enabled = on
	end
end

-- Bursts one steam leak (a timed Breakdown): now if the train is running, otherwise as soon as
-- it next is, since leaks only burst while moving. False if no spot is free right now.
function TrainService.OpenBreach(): boolean
	if not RunRules.hullDrains(Registry.RunDirector.Phase()) then
		if pendingBursts == 0 then
			notifyAll("Warning", "The boiler wasn't bled in time. Steam will leak once the train moves.")
		end
		pendingBursts += 1
		return true
	end
	local before = Ledger.breachCount(train)
	openBreach()
	return Ledger.breachCount(train) > before
end

--[[
	Boiler strain (Config/TimedEvents Breakdown): during a stop the boiler in the Last Light builds
	pressure. One crew member at a time bleeds it at the firebox (UI/BoilerGauge).
	Press while the marker crosses the zone. Relief.Hits hits ease it;
	a miss costs one back. Not eased by the event's end: Breaks steam leaks burst once moving.
	The server picks each check and judges each press (Logic/SkillCheck.pressTime/tolerance).
]]
type Strain = {
	need: number,
	done: number,
	relief: { [string]: number },
	prompt: ProximityPrompt?,
	player: Player?,
	check: SkillCheck.Check?,
	eased: boolean,
}
local strain: Strain? = nil
local strainSeq = 0

local function strainCheck(s: Strain, delay: number)
	local player = s.player
	if player == nil or s.eased or strain ~= s then
		return
	end
	strainSeq += 1
	local r = s.relief
	local check = {
		id = strainSeq,
		startsAt = Workspace:GetServerTimeNow() + delay,
		sweep = r.Sweep,
		zoneStart = rng:NextNumber(r.ZoneFrom, r.ZoneTo),
		zoneWidth = r.Zone,
		greatWidth = 0,
	}
	s.check = check
	NetService.Fire("Fx", player, "BoilerCheck", { check = check, done = s.done, need = s.need })
	-- no press during the sweep counts as a miss
	task.delay(delay + check.sweep + 0.4, function()
		if strain == s and s.check == check and not s.eased then
			-- the one at the valve left, died, was grabbed or walked off: it is free for anyone again
			local fireHole = built.model:FindFirstChild("Firebox", true) :: BasePart?
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local gone = player.Parent == nil
				or not Registry.CrewService.IsAlive(player)
				or Registry.HollowService.IsHeld(player)
				or root == nil
				or (fireHole ~= nil and (root.Position - fireHole.Position).Magnitude > r.Reach + 4)
			if gone then
				s.player, s.check = nil, nil
				if s.prompt then
					s.prompt.Enabled = true
				end
				if player.Parent then
					NetService.Fire(
						"Fx",
						player,
						"BoilerResult",
						{ result = "Left", done = s.done, need = s.need }
					)
				end
				return
			end
			s.done = math.max(s.done - 1, 0)
			NetService.Fire("Fx", player, "BoilerResult", { result = "Miss", done = s.done, need = s.need })
			strainCheck(s, r.AfterMiss)
		end
	end)
end

function TrainService.StrainBegin(relief: { [string]: number })
	TrainService.StrainEnd()
	local s: Strain = { need = relief.Hits, done = 0, relief = relief, eased = false }
	strain = s
	built.model:SetAttribute("BoilerStrain", true)
	local fireHole = built.model:FindFirstChild("Firebox", true)
	if fireHole and fireHole:IsA("BasePart") then
		local prompt = makePrompt(fireHole, "Strain", "Boiler", "Bleed pressure", 0)
		prompt.MaxActivationDistance = relief.Reach
		prompt.Triggered:Connect(function(player)
			local current = s.player
			local busy = current ~= nil
				and current.Parent ~= nil
				and Registry.CrewService.IsAlive(current)
				and not Registry.HollowService.IsHeld(current)
			if strain ~= s or s.eased or (busy and current ~= player) or not isAboard(player) then
				return
			end
			s.player = player
			prompt.Enabled = false -- one at the valve at a time
			strainCheck(s, 0.5)
		end)
		s.prompt = prompt
	end
end

strainPress = function(player: Player, id: number, pressedAt: number)
	local s = strain
	local check = s and s.check
	if s == nil or check == nil or s.player ~= player or check.id ~= id or s.eased then
		return
	end
	local fireHole = built.model:FindFirstChild("Firebox", true) :: BasePart?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if fireHole and root and (root.Position - fireHole.Position).Magnitude > s.relief.Reach + 4 then
		-- walked off the valve: it is free for anyone again
		s.player, s.check = nil, nil
		if s.prompt then
			s.prompt.Enabled = true
		end
		NetService.Fire("Fx", player, "BoilerResult", { result = "Left", done = s.done, need = s.need })
		return
	end
	local now = Workspace:GetServerTimeNow()
	local at = SkillCheck.pressTime(pressedAt, now, SkillCheck.tolerance(player:GetNetworkPing())) or now
	local angle = SkillCheck.angleAt(check, at)
	local hit = angle >= check.zoneStart and angle <= check.zoneStart + check.zoneWidth
	s.check = nil
	if hit then
		s.done += 1
	else
		s.done = math.max(s.done - 1, 0)
	end
	if s.done >= s.need then
		s.eased = true
		built.model:SetAttribute("BoilerStrain", nil)
		if s.prompt then
			s.prompt:Destroy()
			s.prompt = nil
		end
		NetService.Fire("Fx", player, "BoilerResult", { result = "Eased", done = s.done, need = s.need })
		notifyAll("Info", `{player.DisplayName} bled the boiler. Pressure holding.`)
		Registry.TelemetryService.Act(player, "fixed", "boiler strain")
		return
	end
	NetService.Fire(
		"Fx",
		player,
		"BoilerResult",
		{ result = if hit then "Good" else "Miss", done = s.done, need = s.need }
	)
	strainCheck(s, if hit then s.relief.AfterHit else s.relief.AfterMiss)
end

-- Ends the strain; true if the crew eased it in time.
function TrainService.StrainEnd(): boolean
	local s = strain
	strain = nil
	if s == nil then
		return true
	end
	if s.prompt then
		s.prompt:Destroy()
	end
	if s.player and not s.eased then
		NetService.Fire("Fx", s.player, "BoilerResult", { result = "Over", done = s.done, need = s.need })
	end
	built.model:SetAttribute("BoilerStrain", nil)
	return s.eased
end

-- A trip of `km` and `seconds` toward a stop of difficulty `d` whose Long Line level is `stop`
-- (Logic/Routes.level; stop 1 is level 1 on both lines): plans its leaks (none on a first run's
-- first cruise: `tutorialTier`).
function TrainService.BeginLeg(
	km: number,
	seconds: number,
	stop: number,
	d: number,
	tutorialTier: number?,
	scripted: boolean?
)
	-- the tutorial ride's first leg: exactly one leak, a third of the way, beside the newcomer
	local count = if scripted then 1 else Leaks.count(stop, d, train.upgrades, rng:NextNumber(), tutorialTier)
	local shares = Leaks.shares(count, function()
		return rng:NextNumber(-1, 1)
	end)
	local bursts = {}
	for _, share in shares do
		table.insert(bursts, share * math.max(seconds, 1))
	end
	if scripted then
		bursts = { math.max(seconds, 1) / 3 }
	end
	table.sort(bursts)
	local cost = Ledger.legCoalCost(train, km)
	built.model:SetAttribute("FireAt", nil)
	built.model:SetAttribute("FireKind", nil)
	leg = {
		cost = cost,
		base = cost,
		fire = Stoking.newFire(),
		seconds = math.max(seconds, 1),
		burned = 0,
		elapsed = 0,
		bursts = bursts,
		opened = 0,
		cap = if scripted then 1 else Leaks.cap(stop, tutorialTier),
		near = scripted,
	}
end

-- Settles the leg's full coal cost even if the tick loop came up a little short. With firing by hand
-- on (Config/Stoking), returns the coal the leg really burned for its ticket; otherwise nil.
function TrainService.EndLeg(): number?
	local burned: number? = nil
	if leg then
		local remaining = leg.cost - leg.burned
		if remaining > 0 then
			train = Ledger.burn(train, remaining)
		end
		burned = if Stoking.on() then leg.cost else nil
		leg = nil
		pendingBursts = 0 -- a strain is owed only on the ride right after it
	end
	if stokePrompt then
		stokePrompt.Enabled = false
	end
	endStance()
	publish()
	return burned
end

-- One shovelful on the fire (Logic/Stoking), only during a cruise and only from someone aboard. The fire
-- is the crew's: read wrong it smothers or only scrapes and saves nothing. Clients draw the fire from the
-- train model's FireAt (server time) / FireKind, and play each shovelful from StokeSeq / StokeResult
-- (TrainVisualsController); no notice or HUD.
-- Takes your place at the fire-hole (Config/Stoking.Stance), if nobody else is firing.
function TrainService.EnterStance(player: Player)
	local character = player.Character
	if
		not Stoking.on()
		or leg == nil
		or Registry.RunDirector.Phase() ~= "Cruise"
		or not isAboard(player)
		or character == nil
		or (stoker ~= nil and stoker ~= player)
	then
		return
	end
	stoker = player
	stokerAt = Workspace:GetServerTimeNow()
	character:SetAttribute("Stoking", true)
	built.model:SetAttribute("Stoker", player.UserId)
	if built.model:GetAttribute("ThinBed") == nil then
		built.model:SetAttribute("ThinBed", Stoking.nextThin(nil, stokeRng:NextNumber()))
	end
	if stokePrompt then
		stokePrompt.Enabled = false
	end
end

-- One shovelful thrown from the stance onto `bed` (1..Stance.Beds) of the grate.
function TrainService.Stoke(player: Player, bed: number)
	local current = leg
	if
		not Stoking.on()
		or current == nil
		or Registry.RunDirector.Phase() ~= "Cruise"
		or not isAboard(player)
		or stoker ~= player
		or type(bed) ~= "number"
		or bed < 1
		or bed > StokingConfig.Stance.Beds
	then
		return
	end
	-- one swing at a time (Config/Stoking.Swing): the body is still throwing the last shovelful
	local character = player.Character
	local swingAt = character and character:GetAttribute("StokeAt")
	local now = Workspace:GetServerTimeNow()
	if type(swingAt) == "number" and now - swingAt < StokingConfig.Swing.Seconds then
		return
	end
	if character then
		character:SetAttribute("StokeAt", now)
	end
	local fire: Stoking.Fire, result: Stoking.Result, saves: boolean = Stoking.shovel(current.fire, now)
	-- where it landed: a ready fire only takes it in full on the bed that burns thin
	local thin = built.model:GetAttribute("ThinBed")
	result = Stoking.aim(result, bed == thin)
	stokerAt = now
	if character then
		character:SetAttribute("StokeBed", bed)
	end
	if result == "Clean" or result == "Hot" then
		built.model:SetAttribute(
			"ThinBed",
			Stoking.nextThin(if type(thin) == "number" then thin else nil, stokeRng:NextNumber())
		)
	end
	current.fire = fire
	local share = if saves then Stoking.share(result) else 0
	if share > 0 then
		current.cost -= Stoking.saving(current.base, current.cost - current.burned, share)
	end
	stokeSeq += 1
	built.model:SetAttribute("FireAt", fire.lastAt)
	built.model:SetAttribute("FireKind", fire.kind)
	built.model:SetAttribute("StokeResult", result)
	-- the fire's burst is sized by whether it saved coal (TrainVisualsController)
	built.model:SetAttribute("StokeSaved", share > 0)
	built.model:SetAttribute("StokeSeq", stokeSeq)
	Registry.TelemetryService.Feature(player, "stoking", "used")
	Registry.TelemetryService.Act(player, "used", `firebox {string.lower(result)}`)
end

-- Parts brought aboard since the server started (never goes down): the Emergency Village counts what the
-- crew carried in, not the bunker's balance, so patching leaks there no longer counts against them
local partsBroughtIn = 0

function TrainService.Deposit(cargo: { string }): Ledger.Receipt
	local nextTrain, receipt = Ledger.deposit(train, cargo)
	train = nextTrain
	partsBroughtIn += receipt.parts
	publish(true)
	return receipt
end

function TrainService.PartsBroughtIn(): number
	return partsBroughtIn
end

function TrainService.Derived(): Ledger.Derived
	return Ledger.derived(train)
end

function TrainService.BuyUpgrade(player: Player, upgradeId: string)
	local phase = Registry.RunDirector.Phase()
	if not RunRules.isRunPhase(phase) then
		return
	end
	local nextTrain, ok, reason = Ledger.buyUpgrade(train, upgradeId)
	if not ok then
		local messages = {
			Parts = "Not enough parts for that upgrade.",
			Maxed = "That upgrade is already fully fitted.",
		}
		NetService.Fire("Notify", player, "Warning", messages[reason or ""] or "That upgrade is unavailable.")
		return
	end
	train = nextTrain
	-- bought mid-trip: the leg already planned works with the new level at once
	local current = leg
	if current then
		if upgradeId == "ArmorPlating" then
			current.bursts = Leaks.thin(current.bursts, 1, rng:NextNumber())
		elseif upgradeId == "FireboxBaffles" then
			current.cost = Ledger.refitLegCost(current.cost, current.burned, 1)
		end
	end
	local level = Ledger.level(train, upgradeId)
	publish(true)
	if upgradeId == "PorterSatchels" then
		-- the extra slot is live for every crew member the moment it is fitted
		Registry.InventoryService.RefreshCapacity()
	end
	local def = UpgradesConfig.List[upgradeId]
	notifyAll(
		"Upgrade",
		`{player.DisplayName} fitted {def.name}{if #def.costs > 1 then " " .. string.rep("I", level) else ""}.`
	)
	TrainService.UpgradeBought:Fire(upgradeId, level)
	Registry.TelemetryService.Feature(player, "workbench", "bought")
	Registry.TelemetryService.Act(player, "upgraded", `{upgradeId} {level}`)
end

-- The crew chest (Logic/CrewChest): only in a run, aboard and within reach of it.
local function nearChest(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return RunRules.isRunPhase(Registry.RunDirector.Phase())
		and root ~= nil
		and (root.Position - built.chest.Position).Magnitude <= Tuning.CrewChest.Reach
end

local CHEST_REFUSALS: { [string]: string } = {
	NotStorable = "Only flares, tonics and flame flasks go in the crew chest.",
	Full = "The crew chest is full.",
	NoRoom = "No room in your backpack.",
}

function TrainService.ChestStow(player: Player, slot: number)
	if not nearChest(player) then
		return
	end
	local chest, inv, reason = CrewChest.stow(train.chest, Registry.InventoryService.Get(player), slot)
	if reason then
		if CHEST_REFUSALS[reason] then
			NetService.Fire("Notify", player, "Warning", CHEST_REFUSALS[reason])
		end
		return
	end
	local nextTrain = table.clone(train)
	nextTrain.chest = chest
	train = nextTrain
	Registry.InventoryService.Set(player, inv)
	publish(true)
	Registry.TelemetryService.Feature(player, "crew_chest", "used")
end

function TrainService.ChestTake(player: Player, itemId: string)
	if not nearChest(player) then
		return
	end
	local chest, inv, reason = CrewChest.take(train.chest, Registry.InventoryService.Get(player), itemId)
	if reason then
		if CHEST_REFUSALS[reason] then
			NetService.Fire("Notify", player, "Warning", CHEST_REFUSALS[reason])
		end
		return
	end
	local nextTrain = table.clone(train)
	nextTrain.chest = chest
	train = nextTrain
	Registry.InventoryService.Set(player, inv)
	publish(true)
	Registry.TelemetryService.Feature(player, "crew_chest", "used")
end

-- The crew chest's part (InjuryService puts "Treat wounds" on it) and its contents.
function TrainService.ChestPart(): BasePart?
	return if built then built.chest else nil
end

function TrainService.ChestItems(): { string }
	return train.chest
end

-- Spends one `itemId` from the crew chest (InjuryService's treatment). False when none is left.
function TrainService.ChestUse(itemId: string): boolean
	local index = table.find(train.chest, itemId)
	if index == nil then
		return false
	end
	local nextTrain = table.clone(train)
	nextTrain.chest = table.clone(train.chest)
	table.remove(nextTrain.chest, index)
	train = nextTrain
	publish(true)
	return true
end

-- Workbench "Repair hull": the server checks the run, the parts and the hull (Ledger.repairHull).
function TrainService.RepairHull(player: Player)
	if not RunRules.isRunPhase(Registry.RunDirector.Phase()) then
		return
	end
	local hull = Difficulty.Hull
	local nextTrain, ok, reason = Ledger.repairHull(train)
	if not ok then
		NetService.Fire(
			"Notify",
			player,
			"Warning",
			if reason == "Full"
				then "The hull is already sound."
				else `A hull repair takes {hull.RepairParts} parts.`
		)
		return
	end
	for id in breachPrompts do
		closeBreach(id) -- the leaks it sealed lose their prompt and mark
	end
	train = nextTrain
	publish(true)
	Registry.TelemetryService.Feature(player, "hull_repair", "used")
	Registry.TelemetryService.Act(player, "fixed", "hull")
end

function TrainService.FireFlare(player: Player)
	local phase = Registry.RunDirector.Phase()
	if phase ~= "Dwell" and phase ~= "LastCall" then
		NetService.Fire(
			"Notify",
			player,
			"Warning",
			"Flares only work while the train is standing at a station."
		)
		return
	end
	if not Registry.CrewService.IsAlive(player) then
		return
	end
	if not Registry.InventoryService.Has(player, "Flare") then
		NetService.Fire(
			"Notify",
			player,
			"Warning",
			"You need a Signal Flare. Search the far side of stations."
		)
		return
	end
	if Registry.CrewService.RescuableCount() == 0 then
		NetService.Fire("Notify", player, "Warning", "Nobody is waiting to be brought back.")
		return
	end
	Registry.InventoryService.Consume(player, "Flare")
	local rescued = Registry.CrewService.Rescue(player)
	NetService.FireAll(
		"Fx",
		"Flare",
		{ position = built.mastLamp.Position, by = player.UserId, count = rescued }
	)
end

-- Studio developer console: overwrite a store directly.
function TrainService.DevSet(key: string, value: number)
	local nextTrain = table.clone(train)
	if key == "coal" then
		nextTrain.coal = math.clamp(value, 0, nextTrain.coalMax)
		nextTrain.starving = nextTrain.coal <= 0
	elseif key == "parts" then
		nextTrain.parts = math.max(value, 0)
	end
	train = nextTrain
	publish(true)
end

-- Paints the crew's livery and names it on the models (`CrewLivery`), so a client whose player wears
-- the issued livery shows this one and a client whose player wears their own repaints over it
-- (Controllers/LiveryController).
function TrainService.ApplyLivery(look: { [string]: any }, id: string?)
	TrainBuilder.applyLivery(built.model, look)
	built.model:SetAttribute("CrewLivery", id)
	local display = Registry.LobbyService.DisplayTrain()
	if display then
		TrainBuilder.applyLivery(display, look)
		display:SetAttribute("CrewLivery", id)
	end
end

function TrainService.ClearBreaches()
	for id in breachPrompts do
		closeBreach(id)
	end
	local nextTrain = table.clone(train)
	nextTrain.breaches = {}
	train = nextTrain
	pendingBursts = 0
	publish(true)
end

return TrainService
