--!strict
--[[
	Walk-up errands (Config/WalkUp; rules in Logic/WalkUp). Off unless Config/WalkUp.Enabled is
	set AND every owner line slot is written; then it does nothing at all.

	  run       at Boarding, the first walk-up errand someone in the crew still needs is carried,
	            on offer (Logic/NpcQuest runs its Find rules). It shows on the tracker only once
	            someone has taken it on: no notice, no HUD line before that.
	  approach  while the train cruises, once a run at most: the resident walks over to the
	            nearest Hand who needs it and was never asked (NpcService.Approach), and that Hand
	            alone sees a caption with Reply (the WalkUp remote; WalkUpReply comes back).
	  talk      NpcService.talk asks Talk first: taking it on, handing the item over, a reminder.
	  item      hidden beside a docked stop's container, like the residents' own Find errands.

	Saved per Hand in the resident's save entry: seen[Config.seenKey(id)] and done[quest].
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config.WalkUp)
local Npcs = require(Shared.Config.Npcs)
local Quests = require(Shared.Config.NpcQuests)
local Tuning = require(Shared.Config.Tuning)
local NpcQuest = require(Shared.Logic.NpcQuest)
local NpcSave = require(Shared.Logic.NpcSave)
local RunRules = require(Shared.Logic.RunRules)
local WalkUp = require(Shared.Logic.WalkUp)
local Rng = require(Shared.Util.Rng)
local Safe = require(Shared.Util.Safe)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local NetService = require(script.Parent.NetService)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)
local StationBuilder = require(script.Parent.Parent.Builders.StationBuilder)

local WalkUpService = {}

local A = Config.Approach

local live = false
local errand: Config.Errand? = nil -- the run's walk-up errand
local rq: NpcQuest.RunQuest? = nil
local run: WalkUp.RunState? = nil
local doneAtStart: { [Player]: boolean } = {} -- had finished it before this run (a helper)
local reminded: { [Player]: boolean } = {}

local function progress(profile: Types.Profile, npcId: string): Types.NpcProgress
	local entry = profile.npcs[npcId]
	if entry == nil then
		entry = NpcSave.defaultProgress()
		profile.npcs[npcId] = entry
	end
	return entry
end

local function handOf(player: Player, e: Config.Errand): WalkUp.HandState?
	local profile = DataService.GetProfile(player)
	if
		not profile
		or Registry.RunDirector.IsIntro()
		or not WalkUp.eligible(profile.stats.nonTutorialRuns, Registry.RunDirector.TutorialTier())
	then
		return nil
	end
	local entry = progress(profile, e.npc)
	return { done = entry.done[e.quest] == true, approached = entry.seen[Config.seenKey(e.id)] == true }
end

-- Check every world pickup, including watches dropped from a pack.
function WalkUpService.CanPickUp(player: Player, itemId: string): boolean
	for _, def in Config.List do
		local quest = Quests[def.quest]
		if quest and quest.item == itemId then
			return errand == def and handOf(player, def) ~= nil
		end
	end
	return true
end

local function phase(): string
	return Registry.RunDirector.Phase()
end

local function inRun(player: Player): boolean
	return RunRules.isRunPhase(phase() :: any) and Registry.CrewService.IsMember(player)
end

local function say(player: Player, npcId: string, text: string, completed: boolean?)
	local def = Npcs.List[npcId]
	NetService.Fire("Dialogue", player, {
		npc = npcId,
		name = def.name,
		role = def.role,
		text = text,
		mabelCompletion = completed and npcId == "Mabel",
	})
end

local function accept()
	if rq and rq.status == "Offered" then
		NpcQuest.accept(rq)
		Registry.NpcService.Refresh()
	end
end

local function startRun()
	errand, rq, run = nil, nil, nil
	table.clear(doneAtStart)
	table.clear(reminded)
	local crew: { { [string]: WalkUp.HandState } } = {}
	local players = Registry.CrewService.MemberPlayers()
	for _, player in players do
		if DataService.WaitForProfile(player, 10) then
			local hands: { [string]: WalkUp.HandState } = {}
			for _, id in Config.Order do
				local hand = handOf(player, Config.List[id])
				if hand then
					hands[id] = hand
				end
			end
			table.insert(crew, hands)
		end
	end
	local id = WalkUp.runErrand(Config.Order, crew)
	if id == nil then
		return
	end
	local e = Config.List[id]
	errand = e
	rq = { npc = e.npc, quest = e.quest, stage = 0, status = "Offered", found = false }
	run = WalkUp.newRun(os.clock(), A.afterSeconds)
	for _, player in players do
		local hand = handOf(player, e)
		doneAtStart[player] = hand ~= nil and hand.done
	end
end

local function complete(deliveredBy: Player)
	local e, q = errand, rq
	if e == nil or q == nil or q.status == "Done" then
		return
	end
	NpcQuest.complete(q)
	local quest = Quests[e.quest]
	for _, player in Registry.CrewService.AlivePlayers() do
		local hand = handOf(player, e)
		if hand then
			local advances = WalkUp.credit(hand).advance
			if advances then
				DataService.Update(player, function(profile)
					progress(profile, e.npc).done[e.quest] = true
				end)
			end
			if player == deliveredBy then
				say(player, e.npc, `{e.lines.thanks} {quest.story}`, true)
			elseif advances then
				say(player, e.npc, quest.story, true)
			else
				say(player, e.npc, e.lines.helper)
			end
		end
	end
	Registry.NpcService.Refresh()
end

-- The tracker's entries for this player (NpcService.publish adds them to the resident ones).
function WalkUpService.Entries(player: Player): { Types.QuestEntry }
	local e, q = errand, rq
	if not live or e == nil or q == nil or q.status == "Offered" or handOf(player, e) == nil then
		return {}
	end
	if not (inRun(player) or (phase() == "RunEnd" and Registry.CrewService.IsMember(player))) then
		return {}
	end
	return {
		{
			npc = e.npc,
			name = Npcs.List[e.npc].name,
			title = Quests[e.quest].title,
			text = NpcQuest.trackerText(q),
			status = q.status :: string,
			helper = doneAtStart[player] == true,
		},
	}
end

-- Talking to a resident (NpcService.talk, after its cooldown). True when the walk-up errand
-- answered, so her usual line is not said as well.
function WalkUpService.Talk(player: Player, npcId: string): boolean
	local e, q = errand, rq
	if not live or e == nil or q == nil or e.npc ~= npcId or not inRun(player) then
		return false
	end
	local hand = handOf(player, e)
	if hand == nil then
		return false
	end
	local item = Quests[e.quest].item :: string
	local action =
		WalkUp.talk(q.status, hand, Registry.InventoryService.Has(player, item), reminded[player] == true)
	if action == "Offer" then
		accept()
		say(player, npcId, e.lines.sought)
		return true
	elseif action == "Deliver" then
		if NpcQuest.canDeliver(q, true) and Registry.InventoryService.Consume(player, item) then
			complete(player)
			return true
		end
	elseif action == "Waiting" then
		reminded[player] = true
		say(player, npcId, e.lines.waiting)
		return true
	end
	return false
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- While the train cruises: the nearest Hand within reach of the strolling resident who needs the
-- errand and was never asked, once a run.
local function scanApproach()
	local e, q, state = errand, rq, run
	if e == nil or q == nil or state == nil or not RunRules.isTravel(phase() :: any) then
		return
	end
	local now = os.clock()
	if not WalkUp.mayApproach(state, now, q.status == "Offered") then
		return
	end
	local residents = Workspace:FindFirstChild("Residents")
	local figure = residents and residents:FindFirstChild(`Npc_{e.npc}`)
	if figure == nil or not figure:IsA("Model") then
		return
	end
	local here = figure:GetPivot().Position
	local byKey: { [string]: Player } = {}
	local candidates: { WalkUp.Candidate } = {}
	for _, player in Registry.CrewService.AlivePlayers() do
		local root = rootOf(player)
		local hand = handOf(player, e)
		if root and hand and math.abs(root.Position.Y - here.Y) < 6 then
			local key = tostring(player.UserId)
			byKey[key] = player
			table.insert(candidates, { key = key, distance = (root.Position - here).Magnitude, hand = hand })
		end
	end
	local key = WalkUp.pickTarget(candidates, A.radius)
	local player = if key then byKey[key] else nil
	if key == nil or player == nil then
		return
	end
	local target: Player = player
	local ok = Registry.NpcService.Approach(e.npc, {
		target = function(): Vector3?
			local root = if target.Parent then rootOf(target) else nil
			return if root then root.Position else nil
		end,
		stop = A.stopDistance,
		walkSeconds = A.walkSeconds,
		hold = A.captionSeconds,
		landed = function()
			if run ~= state or rq ~= q or not target.Parent then
				return
			end
			WalkUp.landed(state, key, os.clock(), A.captionSeconds)
			DataService.Update(target, function(profile)
				progress(profile, e.npc).seen[Config.seenKey(e.id)] = true
			end)
			NetService.Fire("WalkUp", target, {
				text = e.lines.approach,
			})
		end,
		cancelled = function()
			if run == state then
				WalkUp.cancel(state, os.clock(), A.retrySeconds)
			end
		end,
	})
	if ok then
		WalkUp.begin(state)
	end
end

local function onReply(player: Player)
	local e, q, state = errand, rq, run
	if e == nil or q == nil or state == nil or not inRun(player) or handOf(player, e) == nil then
		return
	end
	if WalkUp.reply(state, tostring(player.UserId), os.clock(), A.replyGrace) and q.status == "Offered" then
		accept()
		say(player, e.npc, e.lines.reply)
	end
end

-- Hides the keepsake beside one of the docked station's ground containers (as NpcService hides
-- the residents' own Find items), seeded by the run so every server agrees.
local function hideItem()
	local q = rq
	local built: StationBuilder.Built? = Registry.StationService.Built()
	local stop = Registry.RunDirector.NextStop()
	if q == nil or built == nil or not NpcQuest.shouldSpawn(q, stop) then
		return
	end
	local far: { StationBuilder.ContainerHandle }, any: { StationBuilder.ContainerHandle } = {}, {}
	for _, handle in built.containers do
		if handle.def.y == nil and handle.def.zone ~= "Safe" then
			table.insert(any, handle)
			if handle.def.zone == "Far" then
				table.insert(far, handle)
			end
		end
	end
	local pool = if #far > 0 then far else any
	if #pool == 0 then
		return
	end
	table.sort(pool, function(a: StationBuilder.ContainerHandle, b: StationBuilder.ContainerHandle)
		return a.def.id < b.def.id
	end)
	local seed = (StateService.Get({ "run", "seed" }) :: number?) or 0
	local rng = Rng.new(Rng.derive(seed, "walkup", q.quest, stop))
	local handle: StationBuilder.ContainerHandle = rng:pick(pool)
	local angle = rng:range(0, math.pi * 2)
	local offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * Tuning.Npc.ItemOffset
	Registry.LootService.DropAt(Quests[q.quest].item :: string, handle.promptPart.Position + offset)
end

-- Someone in the crew carrying the item changes the tracker line.
local function scanFound()
	local q = rq
	if q == nil or q.status ~= "Active" then
		return
	end
	local item = Quests[q.quest].item :: string
	local found = false
	for _, player in Registry.CrewService.MemberPlayers() do
		if Registry.InventoryService.Has(player, item) then
			found = true
			break
		end
	end
	if found ~= q.found then
		q.found = found
		Registry.NpcService.Refresh()
	end
end

local function onPhase(nextPhase: string)
	if nextPhase == "Boarding" then
		task.spawn(Safe.call, "WalkUpService.startRun", startRun)
	elseif nextPhase == "Dwell" then
		Safe.call("WalkUpService.hideItem", hideItem)
	elseif nextPhase == "RunEnd" then
		if rq then
			NpcQuest.finish(rq) -- nothing saved: an unfinished errand comes back next run
		end
		run = nil
		Registry.NpcService.Refresh()
	elseif nextPhase == "Lobby" then
		errand, rq, run = nil, nil, nil
		Registry.NpcService.Refresh()
	end
end

function WalkUpService.Init()
	local on, why = WalkUp.live()
	live = on
	if Config.Enabled and not on then
		warn(`[WalkUp] stays off: {why}`)
	end
end

function WalkUpService.Start()
	if not live then
		return
	end
	NetService.Handle("WalkUpReply", function(player)
		Safe.call("WalkUpService.reply", onReply, player)
	end)
	Registry.RunDirector.PhaseChanged:Connect(onPhase)
	Players.PlayerRemoving:Connect(function(player)
		doneAtStart[player] = nil
		reminded[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(A.scanSeconds)
			Safe.call("WalkUpService.scanApproach", scanApproach)
			Safe.call("WalkUpService.scanFound", scanFound)
		end
	end)
end

return WalkUpService
