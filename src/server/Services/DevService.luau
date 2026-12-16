--!strict
--[[
	Studio-only developer console. In a live server this service does nothing
	and the Dev remote does not exist.

	From the client command bar:
	  game.ReplicatedStorage.Remotes.Dev:FireServer("skip")
	Commands:
	  skip                 end the current phase now
	  warp <seconds>       move the station clock forward (hazards and timer)
	  god                  toggle: no damage, no falling, never left behind
	  search               search the nearest unsearched container
	  tp train|edge|mid|far  move to the train or a station zone
	  give <itemId>        put an item in your backpack
	  hollow [kind]        spawn a Hollow near you (Stalker, Crawler or Brute)
	  grab [kind]          a Hollow seizes you at once (a station must be docked)
	  coal <n> / parts <n> set train stores
	  state                print run, crew, train and backpack to the output
	  sky <hour> | sky     pin every client's sky to an hour (26 is two in the morning), or free it
	  omen <kind>          every client sees an omen now: Hush, TallOnes, Blink, Bleed or Eye
	  strike               a lightning strike now
	  mystery              the next ballot has a mystery ticket (at a junction, the ballot reopens with one)
	  npcreset [npc|all]   wipe your saved story with one resident (Mabel) or all of them
	  fakevote <option> [n]  n made-up voters (not in the game) stamp that ticket of the open ballot
	  sound hiss|creak|alarm  play that hull sound through the game's own code: the hiss as a leak
	                       6 studs ahead of you for 30 s (walk away to hear it fall off), the
	                       creak and alarm as at the Emergency tier
	  experiment <E1|E2> <arm|auto>  force an experiment's arm on the next runs (E1 Short|Long,
	                       E2 Sighting|None); auto goes back to the hash (Config/Experiments)
	  mist preset <Teal|Slate|Amber>  recolour the void mist on every client (2 s fade)
	  mist outlines        toggle boxes round the edge rails and their mist zones
	  mist debug           toggle the void mist's debug: the current's label on every client and
	                       MistService's summary every 60 s
	  mist summary         print the void mist's session counts now (docs/direction/void-mist/QA.md)

	The sky commands set attributes on ReplicatedStorage that AtmosphereController reads in
	Studio only (DevSkyHour, DevOmen, DevStrike); `sound` sets DevSound and DevSoundAt, read by
	HullController and TrainVisualsController.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Experiments = require(Shared.Config.Experiments)
local VoidMist = require(Shared.Logic.VoidMist)
local Items = require(Shared.Config.Items)
local Tuning = require(Shared.Config.Tuning)

local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)
local HollowBuilder = require(script.Parent.Parent.Builders.HollowBuilder)
local PhotoCommand = require(script.Parent.Parent.Tools.PhotoCommand)

-- Every state each kind can be posed in (Design step 3), for the photo's IK report.
local POSE_STATES: { { state: string, extra: { [string]: any } } } = {
	{ state = "Prowl", extra = {} },
	{ state = "Stalk", extra = {} },
	{ state = "Stalk", extra = { frozen = true } },
	{ state = "Hunt", extra = {} },
	{ state = "Hunt", extra = { coil = true } },
	{ state = "Windup", extra = {} },
	{ state = "Recover", extra = {} },
	{ state = "Dormant", extra = {} },
	{ state = "Emerge", extra = {} },
	{ state = "Repelled", extra = {} },
	{ state = "Reel", extra = {} },
	{ state = "Stunned", extra = {} },
}

local PHOTO = {
	kinds = HollowBuilder.Kinds,
	spawn = function(kind: string, cframe: CFrame)
		return (HollowBuilder.build(cframe, kind))
	end,
	-- the furthest any hand or foot falls short, over every state at a sweep of speeds and phases
	report = function(model: Model, kind: string): string
		local HollowPoses = require(StarterPlayer.StarterPlayerScripts.Client.Animation.HollowPoses) :: any
		local rig = HollowPoses.rigOf(model)
		local worst, posed = 0, 0
		for _, entry in POSE_STATES do
			for speed = 0, 30, 6 do
				for phase = 0, 6.2, 0.8 do
					local input = {
						state = entry.state,
						elapsed = phase / 6.2 * 1.5,
						speed = speed,
						phase = phase,
						now = 100,
						seed = 7,
						emerge = "Rise",
						stunned = false,
						windup = 0.3,
						grabTime = 0,
					}
					for key, value in entry.extra do
						(input :: any)[key] = value
					end
					HollowPoses.pose(rig, input)
					worst = math.max(worst, HollowPoses.shortfall())
					posed += 1
				end
			end
		end
		return `{kind} IK shortfall {string.format("%.2f", worst)} studs over {#POSE_STATES} states ({posed} poses)`
	end,
}

local DevService = {}

local function root(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function teleport(player: Player, cframe: CFrame)
	local character = player.Character
	if character then
		character:PivotTo(cframe)
	end
end

local Commands: { [string]: (Player, { string }) -> () } = {}

Commands.skip = function()
	Registry.RunDirector.ForceAdvance()
end

Commands.intro = function(player)
	print("[Dev] intro", Registry.TutorialService.DevIntro(player))
end

Commands.warp = function(_, args)
	Registry.RunDirector.DevWarp(tonumber(args[1]) or 10)
end

Commands.god = function(player)
	local on = not player:GetAttribute("DevGod")
	player:SetAttribute("DevGod", on)
	print(`[Dev] god mode {if on then "on" else "off"} for {player.Name}`)
end

-- limb loss (Config/Injury): flip the feature flag for this Studio session, or tear an arm off
-- without a rescue to look at the rest
Commands.limbs = function()
	local on = Registry.InjuryService.DevToggle()
	print(`[Dev] limb loss {if on then "on" else "off"}`)
end

-- Downed (Config/Downed): flip it for this Studio session. It needs limb loss on too (`limbs`): the rescue tears an arm
Commands.downed = function()
	local on = not (ReplicatedStorage:GetAttribute("DownedDev") == true)
	ReplicatedStorage:SetAttribute("DownedDev", on)
	print(`[Dev] downed {if on then "on" else "off"} (needs limbs on)`)
end

Commands.tear = function(player)
	Registry.InjuryService.DevTear(player)
	print(
		`[Dev] tear: {player.Name} now missing "{player.Character and player.Character:GetAttribute(
			"MissingArms"
		) or ""}"`
	)
end

Commands.search = function(player)
	local ok = Registry.LootService.DevSearchNearest(player)
	print(`[Dev] search nearest: {ok}`)
end

Commands.tp = function(player, args)
	local where = args[1] or "train"
	if where == "train" then
		teleport(player, Registry.TrainService.SpawnPoint(1))
		return
	end
	local info = Registry.StationService.Info()
	if info == nil then
		print("[Dev] no station")
		return
	end
	local depth = if where == "edge"
		then 12
		elseif where == "mid" then info.depth * 0.55
		else info.depth * 0.85
	local position = Registry.StationService.ToWorld(0, 4 + Registry.StationService.Ground(0, depth), depth)
	teleport(player, CFrame.new(position))
end

Commands.give = function(player, args)
	local itemId = args[1]
	if itemId and Items[itemId] then
		local leftovers = Registry.InventoryService.Give(player, { itemId })
		print(`[Dev] give {itemId}: {if #leftovers == 0 then "ok" else "backpack full"}`)
	else
		print(`[Dev] unknown item {itemId}`)
	end
end

Commands.hollow = function(player, args)
	local r = root(player)
	if r then
		local localPos = Registry.StationService.ToLocal(r.Position)
		local spawned = Registry.HollowService.TrySpawn(localPos.X + 10, localPos.Z + 30, args[1])
		print(`[Dev] hollow spawned: {spawned}`)
	end
end

-- `doors`: whether this stop's Hollows can force doors, and where its shut locked doors are.
Commands.doors = function()
	local shut = {}
	for _, part in Workspace:GetDescendants() do
		if part.Name == "LockedDoor" and part:IsA("BasePart") and part.CanCollide then
			local p = part.Position
			table.insert(shut, `{p.X // 1},{p.Y // 1},{p.Z // 1}`)
		end
	end
	print(
		`[Dev] doors: forcing={Registry.BuildingService.IsForcingStop()} shut={#shut} {table.concat(shut, " ")}`
	)
end

-- `stalker [kind] [studs]`: an ordinary Hollow that far in front of you (default 30), prowling.
Commands.stalker = function(player, args)
	local ok = Registry.HollowService.DevSpawnAt(player, args[1], tonumber(args[2]) or 30)
	print(`[Dev] stalker: {ok}`)
end

-- `tutorial <reset|0-3>`: the owner's tutorial-run count, as the /tutorial chat command sets it.
Commands.tutorial = function(player, args)
	Registry.TutorialService.DevSetRuns(player, args[1] or "reset")
end

-- `experiment <E1|E2> <arm|auto>`: the arm later runs use (Logic/Experiments).
Commands.experiment = function(_player, args)
	local def = Experiments[args[1] or ""]
	if type(def) ~= "table" or def.arms == nil then
		print("[Dev] experiment E1 Short|Long|auto, or E2 Sighting|None|auto")
		return
	end
	local arm = args[2]
	if arm == nil or arm == "auto" or not table.find(def.arms, arm) then
		Registry.RunDirector.DevForceArm(def.id, nil)
		print(`[Dev] {def.id}: back to the hash (enabled={def.enabled})`)
	else
		Registry.RunDirector.DevForceArm(def.id, arm)
		print(`[Dev] {def.id}: next runs use {arm}`)
	end
end

-- `grasp [studs]`: the server holds you that far from the doorway rail and tries a grasp (Studio).
Commands.grasp = function(player, args)
	print(`[Dev] grasp: {Registry.GraspService.DevAttempt(player, tonumber(args[1]) or 2)}`)
end

-- `bell`: stand at the departure bell's rope and ring it (the same checks as its prompt).
Commands.bell = function(player)
	local character = player.Character
	if character then
		character:PivotTo(CFrame.new(Registry.TrainService.BellPosition() + Vector3.new(1.5, 0, 0)))
	end
	task.wait(0.3)
	local ok, why = Registry.TrainService.RingBell(player)
	print(`[Dev] bell: {ok} {why or ""}`)
end

Commands.grab = function(player, args)
	print(`[Dev] grab: {Registry.HollowService.DevGrab(player, args[1])}`)
end

-- Lineup of every Hollow kind on open ground, frozen and labelled, for screenshots.
-- `photo` builds it, `photo clear` removes it; the slash-photo chat command does the same.
Commands.photo = function(player, args)
	if args[1] == "clear" then
		PhotoCommand.clear()
	elseif args[1] == "stalk" then
		PhotoCommand.run(player, PHOTO, "Stalk")
	elseif args[1] then
		-- `photo <State> [coil|frozen]`, e.g. `photo Hunt coil`, `photo Windup`, `photo Stalk frozen`
		PhotoCommand.run(player, PHOTO, args[1], args[2])
	else
		PhotoCommand.run(player, PHOTO)
	end
end

-- A steam leak bursts now while the train runs, or as soon as it next does.
Commands.leak = function()
	Registry.TrainService.OpenBreach()
end

-- The hull to a percent (a breakdown's floor is Difficulty.Hull.Floor).
Commands.hull = function(_, args)
	Registry.TrainService.SetIntegrity(tonumber(args[1]) or 100)
end

Commands.coal = function(_, args)
	Registry.TrainService.DevSet("coal", tonumber(args[1]) or 50)
end

Commands.parts = function(_, args)
	Registry.TrainService.DevSet("parts", tonumber(args[1]) or 20)
end

Commands.state = function(player)
	local run = StateService.Get({ "run" }) or {}
	print(
		`[Dev] phase={run.phase} nextStop={run.nextStop} cleared={run.stationsCleared} endsIn={string.format(
			"%.1f",
			(run.phaseEndsAt or 0) - workspace:GetServerTimeNow()
		)}`
	)
	for key, entry in StateService.Get({ "crew" }) or {} do
		print(`[Dev] crew {key} {entry.name} {entry.status} cause={entry.cause} load={entry.load}`)
	end
	local train = StateService.Get({ "train" }) or {}
	print(`[Dev] train coal={train.coal}/{train.coalMax} parts={train.parts} hull={train.integrity}`)
	local inv = Registry.InventoryService.Get(player)
	print(`[Dev] backpack {table.concat(inv.items, ", ")} ({#inv.items} items, capacity {inv.capacity})`)
	local r = root(player)
	if r then
		local localPos = Registry.StationService.ToLocal(r.Position)
		print(
			`[Dev] position {r.Position} stationLocal={localPos} hollows={Registry.HollowService.Count()} safeStrip={Tuning.World.SafeStrip}`
		)
	end
end

Commands.sky = function(_, args)
	local hour = tonumber(args[1])
	ReplicatedStorage:SetAttribute("DevSkyHour", hour)
	print(`[Dev] sky {if hour then `pinned at {hour}` else "follows the run"}`)
end

Commands.mist = function(_, args)
	local sub = args[1]
	if sub == "preset" then
		local name = VoidMist.preset(args[2])
		Workspace:SetAttribute("MistPreset", name)
		print(`[Dev] mist preset {name}`)
	elseif sub == "outlines" then
		print(`[Dev] mist outlines {if Registry.MistService.ToggleOutlines() then "on" else "off"}`)
	elseif sub == "debug" then
		local on = not ReplicatedStorage:GetAttribute("DevMistDebug")
		ReplicatedStorage:SetAttribute("DevMistDebug", on)
		print(`[Dev] mist debug {if on then "on" else "off"}`)
	elseif sub == "summary" then
		Registry.MistService.PrintSummary()
	else
		print("[Dev] mist preset <name> | outlines | debug | summary")
	end
end

Commands.omen = function(_, args)
	local kind = args[1] or "Blink"
	for _, spec in Tuning.Sky.Omens do
		if spec.kind == kind then
			ReplicatedStorage:SetAttribute("DevOmen", `{kind}@{workspace:GetServerTimeNow() + 0.5}`)
			print(`[Dev] omen {kind}`)
			return
		end
	end
	print(`[Dev] unknown omen {kind}`)
end

Commands.strike = function()
	ReplicatedStorage:SetAttribute("DevStrike", workspace:GetServerTimeNow() + 0.2)
end

-- `station Halt`: the next ballot offers only that stop (the one open now, if a vote is on, is
-- not changed; skip through it).
Commands.station = function(_, args)
	local Stations = require(ReplicatedStorage.Shared.Config.Stations)
	local id = args[1]
	if id and Stations.List[id] then
		Registry.RunDirector.DevForceArchetype(id)
	end
end

Commands.mystery = function()
	Registry.RunDirector.DevForceMystery()
end

Commands.fakevote = function(_, args)
	local option = tonumber(args[1]) or 1
	for i = 1, tonumber(args[2]) or 1 do
		Registry.RouteService.DevVote(tostring(-900 - i), option)
	end
end

Commands.sound = function(player, args)
	local kind = args[1]
	if kind ~= "hiss" and kind ~= "creak" and kind ~= "alarm" then
		print("[Dev] sound hiss|creak|alarm")
		return
	end
	local r = root(player)
	ReplicatedStorage:SetAttribute(
		"DevSoundAt",
		if r then r.Position + r.CFrame.LookVector * 6 + Vector3.new(0, 1.5, 0) else Vector3.zero
	)
	ReplicatedStorage:SetAttribute("DevSound", `{kind}@{workspace:GetServerTimeNow()}`)
	print(`[Dev] sound {kind}`)
end

-- `telemetry` prints this server's sink id; `telemetry flush` writes the buffers now; `telemetry dump
-- [serverId]` prints the sink's records (every server of this place, or one) as CSV rows.
Commands.telemetry = function(_, args)
	local telemetry = Registry.TelemetryService
	if args[1] == "dump" then
		telemetry.Dump(args[2], args[3])
	elseif args[1] == "flush" then
		telemetry.FlushAll()
		print("[Dev] telemetry flush started")
	else
		print(`[Dev] telemetry server {telemetry.ServerId()}`)
	end
end

Commands.npcreset = function(player, args)
	local npcId = if args[1] == nil or args[1] == "all" then nil else args[1]
	local ok = Registry.NpcService.DevReset(player, npcId)
	print(`[Dev] npcreset {npcId or "all"}: {if ok then "done" else "refused"}`)
end

function DevService.IsGod(player: Player): boolean
	return RunService:IsStudio() and player:GetAttribute("DevGod") == true
end

function DevService.Init()
	if not RunService:IsStudio() then
		return
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = "Dev"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	remote.OnServerEvent:Connect(function(player, line)
		if type(line) ~= "string" then
			return
		end
		local words = string.split(line, " ")
		local name = table.remove(words, 1) or ""
		local command = Commands[name]
		if command then
			local ok, err = (pcall :: any)(command, player, words)
			if not ok then
				warn(`[Dev] {name} failed: {err}`)
			end
		else
			print(`[Dev] unknown command {name}`)
		end
	end)
	PhotoCommand.bindChat(PHOTO)
	print("[Dev] Studio developer console ready: Remotes.Dev:FireServer('state')")
end

function DevService.Start()
	if RunService:IsStudio() then
		Players.PlayerAdded:Connect(function(player)
			player:SetAttribute("DevGod", false)
		end)
	end
end

return DevService
