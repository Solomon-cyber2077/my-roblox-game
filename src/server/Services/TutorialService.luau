--!strict
--[[
	The tutorial's bookkeeping (Logic/Tutorial, Config/Tutorial). Fixes the crew's tier when a
	run starts (its least experienced member's), notes who steps off the train, and when the
	run ends adds one to profile.tutorialRuns for each of them who stepped off at least once.
	A profile that failed to load plays as a finished tutorial and is never written.
	It also answers who is a new Hand for the route policy (Logic/Routes: fewer than NewHandRuns
	runs that reached RunEnd, profile.stats.runs), with the same rule for a profile that did not load.

	The owner (Config/Tutorial OwnerUserId, nobody else) can type in chat:
	  /tutorial reset   your count back to 0 (first-run tutorial on your next run), and a new Hand
	                    again for the route policy
	  /tutorial 2       your count set to 0..3 (and runs ended set to the same)
	It takes effect on the next run. With a profile that did not load (an unpublished place in
	Studio) it changes only this session.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Difficulty = require(Shared.Config.Difficulty)
local TutorialConfig = require(Shared.Config.Tutorial)
local Routes = require(Shared.Logic.Routes)
local RunRules = require(Shared.Logic.RunRules)
local Tutorial = require(Shared.Logic.Tutorial)
local Safe = require(Shared.Util.Safe)

local Tuning = require(Shared.Config.Tuning)

local DataService = require(script.Parent.DataService)
local NetService = require(script.Parent.NetService)
local StateService = require(script.Parent.StateService)
local Registry = require(script.Parent.Parent.Registry)

local TutorialService = {}

local steppedOff: { [Player]: boolean } = {}
local overrides: { [Player]: number } = {} -- owner dev settings for a session whose profile did not load
local endedOverrides: { [Player]: number } = {} -- the same for runs that reached RunEnd

-- Completed tutorial runs this player plays by.
function TutorialService.Runs(player: Player): number
	local override = overrides[player]
	if override == nil and DataService.IsLoaded(player) then
		local profile = DataService.GetProfile(player)
		return Tutorial.runs(true, profile and profile.tutorialRuns, nil)
	end
	return Tutorial.runs(false, nil, override)
end

-- Runs this player has seen reach RunEnd (profile.stats.runs), or nil when unknown.
local function runsEnded(player: Player): number?
	local override = endedOverrides[player]
	if override ~= nil then
		return override
	end
	if DataService.IsLoaded(player) then
		local profile = DataService.GetProfile(player)
		return if profile then profile.stats.runs or 0 else nil
	end
	return nil
end

-- A new Hand for the route policy. A profile that did not load is not one (it rides as a veteran).
function TutorialService.IsNew(player: Player): boolean
	local ended = runsEnded(player)
	return ended ~= nil and Routes.isNew(ended)
end

-- The new Hands among `players`.
function TutorialService.NewHands(players: { Player }): { Player }
	local out: { Player } = {}
	for _, player in players do
		if TutorialService.IsNew(player) then
			table.insert(out, player)
		end
	end
	return out
end

-- Whether any of `players` has never seen a run end, the tutorial ride included.
function TutorialService.AnyFirstEver(players: { Player }): boolean
	for _, player in players do
		if runsEnded(player) == 0 then
			return true
		end
	end
	return false
end

-- How many of `players` are brand-new for the First Line (Logic/Routes.isBrandNew: no line's end
-- reached yet). Studio's `/tutorial 0` counts as brand-new and any other count as not, for testing.
function TutorialService.BrandNewCount(players: { Player }): number
	local count = 0
	for _, player in players do
		local override = endedOverrides[player]
		local brandNew = false
		if override ~= nil then
			brandNew = override == 0
		elseif DataService.IsLoaded(player) then
			local profile = DataService.GetProfile(player)
			brandNew = profile ~= nil and Routes.isBrandNew(profile.stats)
		end
		if brandNew then
			count += 1
		end
	end
	return count
end

-- The players among `players` on their own first run (tier 1): E2's population.
function TutorialService.FirstRunPlayers(players: { Player }): { Player }
	local out: { Player } = {}
	for _, player in players do
		if player.Parent ~= nil and Tutorial.tier(TutorialService.Runs(player)) == 1 then
			table.insert(out, player)
		end
	end
	return out
end

-- The tier a crew of these players rides at.
function TutorialService.CrewTier(players: { Player }): number
	local list: { number } = {}
	for _, player in players do
		table.insert(list, TutorialService.Runs(player))
	end
	return Tutorial.crewTier(list)
end

-- Boarding: a crew member past the crew's tier is told the run goes at a new Hand's pace.
function TutorialService.AnnouncePace(players: { Player }, crewTier: number)
	if crewTier < 1 then
		return
	end
	for _, player in players do
		if Tutorial.tier(TutorialService.Runs(player)) ~= crewTier then
			NetService.Fire("Notify", player, "Info", Difficulty.Tutorial.NewHandPace)
		end
	end
end

local function countRun()
	-- the tutorial ride is not the first run: counted as one, it used up the first run's quiet stops and teaching
	-- Stalker (Config/Tutorial tier 1), and a newcomer's first real run began at the second run's settings
	if Registry.RunDirector.IsIntro() and not Tuning.Run.Intro.CountsAsRun then
		for player in steppedOff do
			local ended = endedOverrides[player]
			if ended ~= nil then
				endedOverrides[player] = ended + 1 -- it is still a run they have seen end
			end
		end
		table.clear(steppedOff)
		return
	end
	local runTier = Registry.RunDirector.TutorialTier()
	for player, off in steppedOff do
		local ended = endedOverrides[player]
		if ended ~= nil then
			endedOverrides[player] = ended + 1
		end
		if player.Parent then
			local profile = DataService.GetProfile(player)
			local override = overrides[player]
			if override ~= nil then
				-- an owner dev setting on a profile that did not load: this session only
				if off and Tutorial.counts(override, runTier) then
					overrides[player] = math.min(override + 1, Difficulty.Tutorial.Runs)
				end
			else
				local nextRuns = Tutorial.afterRun(
					DataService.IsLoaded(player),
					profile and profile.tutorialRuns,
					off,
					runTier
				)
				if nextRuns then
					DataService.Update(player, function(p)
						p.tutorialRuns = nextRuns
					end)
				end
			end
		end
	end
	table.clear(steppedOff)
end

local function onChatted(player: Player, message: string)
	local arg = string.match(string.lower(message), "^/tutorial%s+(%w+)")
	if arg == nil or player.UserId ~= Difficulty.Tutorial.OwnerUserId then
		return
	end
	local value = if arg == "reset" then 0 else tonumber(arg)
	if value == nil or value ~= math.floor(value) or value < 0 or value > Difficulty.Tutorial.Runs then
		NetService.Fire(
			"Notify",
			player,
			"Warning",
			`/tutorial reset, or /tutorial 0-{Difficulty.Tutorial.Runs}`
		)
		return
	end
	local runs: number = value
	if DataService.IsLoaded(player) then
		DataService.Update(player, function(p)
			p.tutorialRuns = runs
		end)
	else
		overrides[player] = runs
	end
	endedOverrides[player] = runs -- the route policy follows (runs ended this session only)
	NetService.Fire(
		"Notify",
		player,
		"Warning",
		`Tutorial runs set to {runs} (tier {Tutorial.tier(runs)} next run).`
	)
end

-- Studio's Dev `tutorial <n>`: the same owner-only setting as the chat command.
function TutorialService.DevSetRuns(player: Player, arg: string)
	onChatted(player, `/tutorial {arg}`)
end

-- A hint or teaching warning shown the first time only (the tutorial's prompts, and the ArmLost,
-- ForceLock and Flares warnings; the clutter list of 2026-11-28): true the first time `id` comes up for this player, which saves it; false after.
-- A profile that did not load shows it every time and saves nothing.
function TutorialService.Once(player: Player, id: string): boolean
	local profile = DataService.GetProfile(player)
	if profile == nil then
		return true
	end
	if profile.seenHints[id] then
		return false
	end
	DataService.Update(player, function(p)
		p.seenHints[id] = true
	end)
	return true
end

-- A tutorial-ride step for the step funnel (Services/TelemetryService TutorialStep, when present).
function TutorialService.Step(player: Player, name: string)
	local telemetry = Registry.TelemetryService
	if telemetry and telemetry.TutorialStep then
		Safe.call("TutorialService.Step", telemetry.TutorialStep, player, name)
	end
end

-- The first visit's tutorial ride (Tuning.Run.Intro): a brand-new player (no run ever, offered it at most
-- once before) joining a hall with no run under way is put straight on the train for a one-stop scripted
-- run, with the tutorial notice (private tutorial.welcome) as it pulls out. False: spawn in the hall as
-- before (a returning player, a run already going, the profile slow or unloaded).
local deciding: { [Player]: boolean } = {}

-- True while TryIntro has not yet decided for this player (LobbyService holds its auto-start).
function TutorialService.Deciding(player: Player): boolean
	return deciding[player] == true
end

-- Why the last TryIntro did not start the ride, kept on the profile (seenHints.IntroSkip_<reason>) for review.
local function skipped(player: Player, reason: string): boolean
	print(`[Tutorial] intro skipped for {player.UserId}: {reason}`)
	if DataService.IsLoaded(player) then
		DataService.Update(player, function(p)
			p.seenHints[`IntroSkip_{reason}`] = true
		end)
	end
	return false
end

-- The tutorial notice: offered while the ride is on its way out to the stop; the client shows it once its
-- loading cover is off, for Tuning.Run.Intro.NoticeSeconds (UI/TutorialWelcome). The ride does not wait
-- for it (owner 12-19: the train moves as soon as the player is aboard).
local noticeSeen: { [Player]: boolean } = {}
-- left on the tutorial ride before their notice reached the screen (a slow load): counted once it does,
-- because the tutorial funnel takes its steps in order
local departed: { [Player]: boolean } = {}
local function offerWelcome(player: Player)
	noticeSeen[player] = nil
	departed[player] = nil
	StateService.SetPrivate(player, { "tutorial", "welcome" }, true)
end

local function tryIntro(player: Player): boolean
	if not Tuning.Run.Intro.Enabled then
		return false
	end
	local profile = DataService.WaitForProfile(player, 25)
	if player.Parent == nil then
		return false
	end
	if profile == nil or not DataService.IsLoaded(player) then
		return skipped(player, if profile == nil then "no_profile" else "not_loaded")
	end
	-- a ride cut short (the player left before it ended: no run counted) is offered once more
	if profile.seenHints.IntroOfferedAgain then
		return false
	end
	if TutorialService.Runs(player) > 0 or (profile.stats.runs or 0) > 0 then
		return false
	end
	local phase = Registry.RunDirector.Phase()
	if phase ~= "Lobby" and phase ~= "Countdown" then
		return skipped(player, `phase_{phase}`)
	end
	local others = 0
	for _, other in Registry.LobbyService.ReadyPlayers() do
		if other ~= player then
			others += 1
		end
	end
	if others > 0 then
		return skipped(player, "others_ready")
	end
	local again = profile.seenHints.IntroOffered == true
	DataService.Update(player, function(p)
		p.seenHints[if again then "IntroOfferedAgain" else "IntroOffered"] = true
	end)
	if not Registry.RunDirector.LaunchIntro(player) then
		return skipped(player, "launch_refused")
	end
	offerWelcome(player)
	return true
end

function TutorialService.TryIntro(player: Player): boolean
	deciding[player] = true
	local ok, result = pcall(tryIntro, player)
	deciding[player] = nil
	if not ok then
		warn(`[Tutorial] intro failed for {player.UserId}: {result}`)
		skipped(player, "error")
		return false
	end
	return result
end

-- Mrs. Pell at the tea room (LobbyService): the tutorial ride again, for anyone in the hall while the
-- train is free. Its prompts show again (their seen marks are cleared), it goes at the first run's pace and
-- it does not count toward anyone's tutorial runs (Logic/Tutorial.counts).
local REPLAY_BUSY = "The train is spoken for at present. Ask again when it returns."
function TutorialService.Replay(player: Player): boolean
	if not Tuning.Run.Intro.Enabled or deciding[player] then
		return false
	end
	local phase = Registry.RunDirector.Phase()
	local busy = (phase ~= "Lobby" and phase ~= "Countdown")
		or Registry.CrewService.IsMember(player)
		or Registry.CarService.IsAboard(player)
	if not busy then
		for _, other in Registry.LobbyService.ReadyPlayers() do
			if other ~= player then
				busy = true
				break
			end
		end
	end
	if busy then
		NetService.Fire("Notify", player, "Info", REPLAY_BUSY)
		return false
	end
	if DataService.IsLoaded(player) then
		DataService.Update(player, function(p)
			for _, prompt in TutorialConfig.Prompts do
				if prompt.tier == 1 and not prompt.anyRun then
					p.seenHints[prompt.id] = nil
				end
			end
		end)
	end
	if not Registry.RunDirector.LaunchIntro(player) then
		NetService.Fire("Notify", player, "Info", REPLAY_BUSY)
		return false
	end
	offerWelcome(player)
	Registry.TelemetryService.Feature(player, "tutorial_replay", "used")
	return true
end

-- Studio only (DevService `intro`): the tutorial ride with its notice, without the profile checks.
function TutorialService.DevIntro(player: Player): boolean
	if not Registry.RunDirector.LaunchIntro(player) then
		return false
	end
	offerWelcome(player)
	return true
end

function TutorialService.Init() end

function TutorialService.Start()
	-- the client shows a tutorial prompt and says so; only real prompt ids are saved
	local promptIds: { [string]: boolean } = {}
	for _, prompt in TutorialConfig.Prompts do
		promptIds[prompt.id] = true
	end
	NetService.Handle("HintSeen", function(player, id: string)
		if promptIds[id] then
			TutorialService.Once(player, id)
			if Registry.RunDirector.IsIntro() then
				TutorialService.Step(player, `tip_{id}`) -- each tip a newcomer sees on the ride (Funnels.tutorial)
			end
		end
	end)
	-- the notice reached the player's screen (UI/TutorialWelcome): counted shown once per ride
	NetService.Handle("TutorialNotice", function(player)
		if StateService.GetPrivate(player, { "tutorial", "welcome" }) == true and not noticeSeen[player] then
			noticeSeen[player] = true
			TutorialService.Step(player, "welcome_shown")
			if departed[player] then
				departed[player] = nil
				TutorialService.Step(player, "ride_along")
			end
		end
	end)
	Registry.RunDirector.PhaseChanged:Connect(function(phase: string, previous: string)
		if phase == "RunEnd" then
			if Registry.RunDirector.IsIntro() then
				for _, player in Registry.CrewService.AlivePlayers() do
					TutorialService.Step(player, "finished")
				end
			end
			Safe.call("TutorialService.countRun", countRun)
		elseif phase == "Boarding" or (phase == "Lobby" and previous ~= "RunEnd") then
			table.clear(steppedOff)
		end
		-- the notice is offered only on the way out: at the stop (or a reset) it is withdrawn
		if phase ~= "Boarding" and phase ~= "Junction" and phase ~= "Cruise" then
			for _, player in Players:GetPlayers() do
				if StateService.GetPrivate(player, { "tutorial", "welcome" }) == true then
					StateService.SetPrivate(player, { "tutorial", "welcome" }, nil)
				end
			end
		end
		-- the tutorial ride has left the platform with them aboard (there is no choice to make)
		if phase == "Junction" and previous == "Boarding" and Registry.RunDirector.IsIntro() then
			for _, player in Registry.CrewService.AlivePlayers() do
				if noticeSeen[player] then
					TutorialService.Step(player, "ride_along")
				else
					departed[player] = true
				end
			end
		end
	end)
	-- who has been off the train this run
	task.spawn(function()
		while true do
			task.wait(0.5)
			if RunRules.isRunPhase(Registry.RunDirector.Phase()) then
				for _, player in Registry.CrewService.MemberPlayers() do
					local status = Registry.CrewService.Status(player)
					if status == "Afield" or status == "Straggler" then
						if not steppedOff[player] and Registry.RunDirector.IsIntro() then
							TutorialService.Step(player, "stepped_off")
						end
						steppedOff[player] = true
					elseif steppedOff[player] == nil then
						steppedOff[player] = false
					end
				end
			end
		end
	end)
	local function watch(player: Player)
		player.Chatted:Connect(function(message)
			onChatted(player, message)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		steppedOff[player] = nil
		noticeSeen[player] = nil
		departed[player] = nil
		overrides[player] = nil
		endedOverrides[player] = nil
	end)
end

return TutorialService
