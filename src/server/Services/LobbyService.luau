--!strict
--[[
	The Depot Hall: ready-ups, lobby spawning, kiosk prompts and late joining.
	A player is "in the lobby" whenever they are not a live crew member and not
	aboard a boarding car (CarService); car players are ready by being aboard.
	Ready is per player: the hall's run takes only the players who pressed Ready, so one
	player can go solo while the rest of the hall stays put.
	The host (the lobby player who has been in the server longest) picks the opt-in
	run tier, up to the lowest tier any hall player has unlocked.
	The run card's AGAIN (Logic/Again, Design step 5): pressed during RunEnd it is queued and applied
	after ResetReady; the hall then holds its countdown until the run's present members are all
	ready or 12 s pass with one ready. DEPOT leaves that player unready. A player who chose AGAIN waits
	aboard the train, not in the hall, until the next run boards (DEPOT sends them back to the hall).
	The line (Logic/Routes, Design step 10): with a new Hand in the hall the length is fixed and the hall
	is told so; otherwise each hall player may vote Short or Long (`VoteLine`), and the run counts
	its crew's votes at Boarding (a tie or none: Long). INVITE presses are logged (`Invited`).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Difficulty = require(Shared.Config.Difficulty)
local Supplies = require(Shared.Config.Supplies)
local Tuning = require(Shared.Config.Tuning)
local Again = require(Shared.Logic.Again)
local Routes = require(Shared.Logic.Routes)
local RunTier = require(Shared.Logic.RunTier)
local Safe = require(Shared.Util.Safe)
local Types = require(Shared.Types)

local LobbyBuilder = require(script.Parent.Parent.Builders.LobbyBuilder)
local NetService = require(script.Parent.NetService)
local SeatWatch = require(script.Parent.SeatWatch)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)

local LobbyService = {}

local built: LobbyBuilder.Built? = nil
local ready: { [Player]: boolean } = {}
local spawnIndex = 0
local crewOverride: { Player }? = nil
local joinOrder: { Player } = {}
local selectedTier = Difficulty.RunTier.Default
local published: Types.LobbyTier? = nil
local card: Again.Card? = nil -- the ended run's AGAIN/DEPOT card
local cardAt = 0 -- os.clock() it opened
local cardOutcome = "aborted"
local aboardAgain: { [Player]: number } = {} -- chose AGAIN: waiting on the train for the next run (their seat)
local lineVotes: { [Player]: string } = {} -- "Short" or "Long"
local publishedLine = ""
local touchedReady: { [Player]: boolean } = {} -- pressed START or CANCEL this visit: no auto-start

local function publishReady()
	local map: { [string]: boolean } = {}
	for player, isReady in ready do
		if isReady then
			map[tostring(player.UserId)] = true
		end
	end
	StateService.Set({ "lobby", "ready" }, map)
end

local function presentIds(): { [number]: boolean }
	local out: { [number]: boolean } = {}
	for _, player in Players:GetPlayers() do
		out[player.UserId] = true
	end
	return out
end

local function readyIds(): { [number]: boolean }
	local out: { [number]: boolean } = {}
	for player, isReady in ready do
		if isReady and player.Parent ~= nil then
			out[player.UserId] = true
		end
	end
	return out
end

-- The card's state for the clients (UI/RunCard): who may press, who chose what, the ready count.
local function publishAgain()
	if card == nil then
		StateService.Set({ "lobby", "again" }, nil)
		return
	end
	local readyCount, of = Again.count(card, presentIds(), readyIds())
	local eligible: { [string]: boolean } = {}
	for id in card.eligible do
		eligible[tostring(id)] = true
	end
	local chose: { [string]: string } = {}
	for id in card.pressed do
		chose[tostring(id)] = "again"
	end
	for id in card.declined do
		chose[tostring(id)] = "depot"
	end
	StateService.Set(
		{ "lobby", "again" },
		{ ready = readyCount, of = of, eligible = eligible, chose = chose }
	)
end

-- First visit: a player who has never finished a tutorial run, is still idle in the hall and has not
-- touched START or CANCEL is readied (Tuning.Lobby.FirstVisitAutoStart), as if they pressed START.
local function autoStart(player: Player)
	if player.Parent == nil then
		return
	end
	StateService.SetPrivate(player, { "lobby", "autoStartAt" }, nil)
	if ready[player] or touchedReady[player] then
		return
	end
	if Registry.TutorialService.Deciding(player) then
		-- the tutorial ride is still being decided: try again shortly
		task.delay(1, Safe.call, "LobbyService.autoStart", autoStart, player)
		return
	end
	local phase = Registry.RunDirector.Phase()
	if phase ~= "Lobby" and phase ~= "Countdown" then
		return
	end
	if Registry.CrewService.IsMember(player) or Registry.CarService.IsAboard(player) then
		return
	end
	-- the profile in use (a stored one, or the fresh one a store outage or Studio gives)
	local profile = Registry.DataService.GetProfile(player)
	-- only a player who has never played a run: a returning player with no counted tutorial run (one who
	-- never stepped off, or only rode Mrs. Pell's replay) arrives in the hall and stays there
	if profile == nil or (profile.tutorialRuns or 0) > 0 or (profile.stats.runs or 0) > 0 then
		return
	end
	ready[player] = true
	publishReady()
	publishAgain()
	Registry.TelemetryService.Feature(player, "auto_start", "used")
end

local function prompt(part: BasePart, action: string, objectText: string, actionText: string)
	local p = Instance.new("ProximityPrompt")
	p.ActionText = actionText
	p.ObjectText = objectText
	p.HoldDuration = 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Style = Enum.ProximityPromptStyle.Custom
	p:SetAttribute("Action", action)
	p.Parent = part
end

local function crewMax(crew: { Player }): number
	local unlocked: { number } = {}
	for _, player in crew do
		table.insert(unlocked, Registry.DataService.UnlockedTier(player))
	end
	return RunTier.crewMax(unlocked)
end

-- The longest-present player in the hall.
local function host(): Player?
	for _, player in joinOrder do
		if
			player.Parent ~= nil
			and not Registry.CrewService.IsMember(player)
			and not Registry.CarService.IsAboard(player)
			and aboardAgain[player] == nil -- waiting on the train, without the hall's panel
		then
			return player
		end
	end
	return nil
end

local function publishTier()
	local max = crewMax(LobbyService.LobbyPlayers())
	local h = host()
	local info: Types.LobbyTier =
		{ selected = math.min(selectedTier, max), max = max, host = if h then tostring(h.UserId) else nil }
	local last = published
	if last and last.selected == info.selected and last.max == info.max and last.host == info.host then
		return
	end
	published = info
	StateService.Set({ "lobby", "tier" }, info)
end

-- lobby.line: is the hall's line fixed by a new Hand, and the hall's votes.
local function publishLine()
	local hall = LobbyService.LobbyPlayers()
	local votes: { [string]: string } = {}
	local short, long = 0, 0
	for _, player in hall do
		local vote = lineVotes[player]
		if vote then
			votes[tostring(player.UserId)] = vote
			if vote == "Short" then
				short += 1
			else
				long += 1
			end
		end
	end
	local anyNew = #Registry.TutorialService.NewHands(hall) > 0
	local firstLine = Routes.firstLine(Registry.TutorialService.BrandNewCount(hall), #hall)
	local route, fixed = Routes.decide(anyNew, nil, short, long, firstLine)
	local line: Types.LobbyLine = { fixed = fixed, route = route, short = short, long = long, votes = votes }
	local key = `{fixed}|{route}|{short}|{long}`
	for id, vote in votes do
		key ..= `|{id}={vote}`
	end
	if key == publishedLine then
		return
	end
	publishedLine = key
	StateService.Set({ "lobby", "line" }, line)
end

function LobbyService.Init()
	local origin = Tuning.World.LobbyOrigin
	built = LobbyBuilder.build(CFrame.new(origin[1], origin[2], origin[3]), Workspace)
	local b = built :: LobbyBuilder.Built
	prompt(b.outfitter, "Outfitter", "Outfitter", "Browse")
	prompt(b.ledger, "Ledger", "Service Record", "Read")
	if Supplies.Enabled then
		-- the Supplies counter: the ticket booth set into the back wall, its counter top (owner, 12-08: the
		-- prompt floated by the board; "repurpose the stand that is inside the wall")
		local spot = Instance.new("Part")
		spot.Name = "SuppliesPrompt"
		spot.Anchored = true
		spot.CanCollide = false
		spot.CanQuery = false
		spot.CanTouch = false
		spot.Transparency = 1
		spot.Size = Vector3.new(2, 2, 2)
		spot.CFrame = b.booth.CFrame * CFrame.new(0, 1.2, -0.4)
		spot.Parent = b.board.Parent
		local offered = Supplies.Items[Supplies.Offered]
		-- short action text; each player's own client swaps it to "Unpack" once they have packed (UI/Lobby)
		prompt(spot, "Supplies", `Supplies · {offered.brass} Brass`, `Pack {offered.name}`)
		local packPrompt = spot:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
		packPrompt.Triggered:Connect(function(player)
			Registry.ShopService.ToggleSupply(player)
		end)
	end
	-- Mrs. Pell at the tea room rides anyone through the tutorial again (owner 12-19: "make the tutorial
	-- possible when going to the guy at the cafe"); TutorialService.Replay decides
	if Tuning.Run.Intro.Enabled then
		local spot = Instance.new("Part")
		spot.Name = "TutorialPrompt"
		spot.Anchored = true
		spot.CanCollide = false
		spot.CanQuery = false
		spot.CanTouch = false
		spot.Transparency = 1
		spot.Size = Vector3.new(2, 2, 2)
		spot.CFrame = b.teaRoom:GetPivot() + Vector3.new(0, 1.5, 0)
		spot.Parent = b.board.Parent
		prompt(spot, "Tutorial", "Mrs. Pell · Tea Rooms", "Tutorial")
		local tutorialPrompt = spot:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
		tutorialPrompt.Triggered:Connect(function(player)
			Registry.TutorialService.Replay(player)
		end)
	end
	-- every chair and bench in the hall: step up onto it and you sit, jump to stand (SeatWatch)
	SeatWatch.watch("LobbyService.seat", b.seats, Tuning.Lobby.SeatRetouchDelay)
	StateService.Set({ "lobby" }, { ready = {}, origin = origin })
	publishTier()
end

function LobbyService.Start()
	NetService.Handle("SetReady", function(player, isReady: boolean)
		ready[player] = isReady
		touchedReady[player] = true
		StateService.SetPrivate(player, { "lobby", "autoStartAt" }, nil)
		-- CANCEL while waiting aboard for AGAIN leaves the AGAIN group and goes back to the hall
		local current = card
		if not isReady and aboardAgain[player] and current then
			Again.depot(current, player.UserId)
			task.spawn(LobbyService.Spawn, player)
		end
		publishReady()
		publishAgain()
		if isReady then
			Registry.TelemetryService.BoardingProgress(player, "start_accepted")
		end
	end, function(player)
		local phase = Registry.RunDirector.Phase()
		return (phase == "Lobby" or phase == "Countdown")
			and not Registry.CrewService.IsMember(player)
			and not Registry.CarService.IsAboard(player)
	end)

	NetService.Handle("Again", function(player, again: boolean)
		local current = card
		if current == nil then
			return
		end
		local phase = Registry.RunDirector.Phase()
		if again then
			local accepted, now = Again.press(current, player.UserId, phase ~= "RunEnd", os.clock())
			if accepted then
				Registry.TelemetryService.AgainPressed(player, os.clock() - cardAt, cardOutcome)
			end
			if now then
				ready[player] = true
				publishReady()
				if not aboardAgain[player] then
					task.spawn(LobbyService.Spawn, player) -- a late AGAIN in the hall goes aboard too
				end
			end
		else
			Again.depot(current, player.UserId)
			ready[player] = nil
			publishReady()
			if aboardAgain[player] then
				task.spawn(LobbyService.Spawn, player) -- back to the hall
			end
		end
		publishAgain()
	end, function(player)
		local phase = Registry.RunDirector.Phase()
		return (phase == "RunEnd" or phase == "Lobby" or phase == "Countdown")
			and not Registry.CarService.IsAboard(player)
	end)

	NetService.Handle("VoteLine", function(player, route: string)
		if route ~= "Short" and route ~= "Long" then
			return
		end
		lineVotes[player] = route
		publishLine()
		Registry.TelemetryService.Feature(player, "line_vote", "used")
	end, function(player)
		local phase = Registry.RunDirector.Phase()
		return (phase == "Lobby" or phase == "Countdown")
			and not Registry.CrewService.IsMember(player)
			and not Registry.CarService.IsAboard(player)
	end)

	-- the INVITE buttons (UI/Lobby, UI/RunCard) report a prompt they opened
	NetService.Handle("Invited", function(player, source: string)
		if source == "depot" or source == "runcard" then
			Registry.TelemetryService.InvitePrompted(player, source)
		end
	end)

	NetService.Handle("SetRunTier", function(player, tier: number)
		selectedTier = RunTier.clamp(tier)
		publishTier()
		Registry.TelemetryService.Feature(player, "run_tier", "changed")
	end, function(player)
		local phase = Registry.RunDirector.Phase()
		return (phase == "Lobby" or phase == "Countdown") and host() == player
	end)

	Players.PlayerRemoving:Connect(function(player)
		ready[player] = nil
		lineVotes[player] = nil
		aboardAgain[player] = nil
		touchedReady[player] = nil
		task.defer(publishLine)
		task.defer(publishAgain) -- a leaving member drops out of the AGAIN count
		local index = table.find(joinOrder, player)
		if index then
			table.remove(joinOrder, index)
		end
		publishReady()
	end)
	local function scheduleAutoStart(player: Player)
		local after = Tuning.Lobby.FirstVisitAutoStart
		if after > 0 then
			StateService.SetPrivate(player, { "lobby", "autoStartAt" }, Workspace:GetServerTimeNow() + after)
			task.delay(after, Safe.call, "LobbyService.autoStart", autoStart, player)
		end
	end
	-- the client's loading screen lifted (Services/TelemetryService BoardStep "playable"): a newcomer
	-- is readied soon after, not on the join clock alone
	function LobbyService.Playable(player: Player)
		local after = Tuning.Lobby.FirstVisitPlayableStart
		if after and after > 0 then
			task.delay(after, Safe.call, "LobbyService.autoStart", autoStart, player)
		end
	end
	-- every arrival takes the same path, including players already in the server when this runs
	-- (the first player of a fresh server can arrive before PlayerAdded is connected):
	-- a brand-new player rides the tutorial at once (TutorialService.TryIntro); everyone else the hall
	local function arrive(player: Player)
		table.insert(joinOrder, player)
		task.spawn(function()
			if not Registry.TutorialService.TryIntro(player) and player.Parent then
				LobbyService.Spawn(player)
			end
		end)
		scheduleAutoStart(player)
	end
	Players.PlayerAdded:Connect(arrive)
	for _, player in Players:GetPlayers() do
		arrive(player)
	end

	-- profiles load, players join, leave and come home from runs: keep the host and cap current
	task.spawn(function()
		while true do
			task.wait(Difficulty.RunTier.LobbyRefreshSeconds)
			Safe.call("LobbyService.publishTier", publishTier)
			Safe.call("LobbyService.publishLine", publishLine)
		end
	end)
end

function LobbyService.DisplayTrain(): Model?
	return if built then built.displayTrain else nil
end

function LobbyService.DisplayCabins(): { LobbyBuilder.Cabin }
	return if built then built.displayCabins else {}
end

function LobbyService.Board(): BasePart?
	return if built then built.board else nil
end

function LobbyService.SpawnPoint(): CFrame
	local b = built :: LobbyBuilder.Built
	spawnIndex = spawnIndex % #b.spawnPoints + 1
	return b.spawnPoints[spawnIndex]
end

-- Loads a fresh character in the hall, or aboard the train for a player who chose AGAIN on the open
-- run card (they wait there for the next run instead of passing through the hall).
function LobbyService.Spawn(player: Player)
	local current = card
	local id = player.UserId
	if current and not current.closed and current.pressed[id] and not current.declined[id] then
		local seat = aboardAgain[player]
		if seat == nil then
			-- the lowest seat nobody waiting aboard has
			local taken: { [number]: boolean } = {}
			for _, n in aboardAgain do
				taken[n] = true
			end
			seat = 1
			while taken[seat] do
				seat += 1
			end
			aboardAgain[player] = seat
		end
		Registry.CrewService.LoadCharacterAt(player, Registry.TrainService.SpawnPoint(seat :: number))
		return
	end
	aboardAgain[player] = nil
	if Registry.CrewService.LoadCharacterAt(player, LobbyService.SpawnPoint(), true) then
		Registry.TitleService.EnterLobby(player)
	end
end

function LobbyService.LobbyPlayers(): { Player }
	local out: { Player } = {}
	for _, player in Players:GetPlayers() do
		if not Registry.CrewService.IsMember(player) and not Registry.CarService.IsAboard(player) then
			table.insert(out, player)
		end
	end
	return out
end

function LobbyService.LobbyCount(): number
	return #LobbyService.LobbyPlayers()
end

-- Counts exactly the players TakeCrew would take, so a countdown never ends with nobody ready
-- (which would send the whole hall).
function LobbyService.ReadyCount(): number
	return #LobbyService.ReadyPlayers()
end

-- The run tier for this crew: the host's pick, capped by what every member has unlocked.
-- The crew's line votes at Boarding: Short, Long.
function LobbyService.LineVotes(crew: { Player }): (number, number)
	local short, long = 0, 0
	for _, player in crew do
		local vote = lineVotes[player]
		if vote == "Short" then
			short += 1
		elseif vote == "Long" then
			long += 1
		end
	end
	return short, long
end

function LobbyService.TierFor(crew: { Player }): number
	return math.min(selectedTier, crewMax(crew))
end

-- The hall players who pressed Ready.
function LobbyService.ReadyPlayers(): { Player }
	local out: { Player } = {}
	for _, player in LobbyService.LobbyPlayers() do
		if ready[player] then
			table.insert(out, player)
		end
	end
	return out
end

-- The crew for the next Boarding: a launching car's players if one was set, else the hall's
-- ready players (the whole hall only if nobody is ready, as when a dev command starts a run).
function LobbyService.SetCrew(crew: { Player })
	crewOverride = crew
end

function LobbyService.TakeCrew(): { Player }
	local readied = LobbyService.ReadyPlayers()
	local crew = crewOverride or (if #readied > 0 then readied else LobbyService.LobbyPlayers())
	crewOverride = nil
	-- the run is leaving: the last card is done
	card = nil
	-- anyone left waiting aboard who is not in this crew goes back to the hall (the crew is reloaded aboard)
	local stray: { Player } = {}
	for player in aboardAgain do
		if player.Parent ~= nil and not table.find(crew, player) then
			table.insert(stray, player)
		end
	end
	table.clear(aboardAgain)
	publishAgain()
	for _, player in stray do
		task.spawn(LobbyService.Spawn, player)
	end
	return crew
end

-- RunEnd: the card for this run's present members (alive or eliminated).
function LobbyService.OpenCard(players: { Player }, outcome: string)
	local ids: { number } = {}
	for _, player in players do
		if player.Parent ~= nil then
			table.insert(ids, player.UserId)
		end
	end
	card = Again.card(ids)
	cardAt = os.clock()
	cardOutcome = outcome
	publishAgain()
end

-- Enter.Lobby, after ResetReady: queued AGAIN presses become ready now (and start the 12 s wait).
function LobbyService.ApplyAgain()
	local current = card
	if current == nil then
		return
	end
	for _, id in Again.apply(current, os.clock()) do
		local player = Players:GetPlayerByUserId(id)
		if player then
			ready[player] = true
		end
	end
	publishReady()
	publishAgain()
end

-- Whether the hall holds its countdown for an AGAIN crew still readying.
function LobbyService.HoldCountdown(): boolean
	return Again.hold(card, presentIds(), readyIds(), os.clock())
end

-- After a run in a car server: the players to send to a public hall now (Logic/Again).
function LobbyService.CarLeavers(waitOver: boolean): { Player }
	local readied = readyIds()
	local out: { Player } = {}
	for _, player in Players:GetPlayers() do
		if Again.leaves(card, player.UserId, readied, waitOver) then
			table.insert(out, player)
		end
	end
	return out
end

function LobbyService.ClearReady(player: Player)
	ready[player] = nil
	publishReady()
end

function LobbyService.ResetReady()
	table.clear(ready)
	publishReady()
end

return LobbyService
