--!strict
--[[
	The tutorial's prompts (Config/Tutorial Prompts, a rough draft the owner edits there): short
	contextual lines in the HUD's tutorial slot (UI/Hud), each shown when its moment first comes, on a
	tutorial run of its tier or later (run.tutorial, the crew's tier from TutorialService), and then never
	again for that player: profile.seenHints, saved through the HintSeen remote. A player who has already
	walked and sprinted before the run starts never gets the movement prompt. The
	skill check's prompt sits under the check itself (UI/Struggle) on every grab, from the first
	run: the slot is out of the player's eye then. The vote's sits on the ballot (UI/RouteVote).

	One at a time, queued in the data's order. The slot yields like the leak slot: it hides while
	a modal or full-screen UI is open, and a prompt's time does not run down while it is hidden.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(script.Parent.Parent.Net)
local Difficulty = require(Shared.Config.Difficulty)
local Tuning = require(Shared.Config.Tuning)
local Tutorial = require(Shared.Logic.Tutorial)
local Stoking = require(Shared.Logic.Stoking)
local Safe = require(Shared.Util.Safe)

local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local Hud = require(script.Parent.Parent.UI.Hud)
local Struggle = require(script.Parent.Parent.UI.Struggle)
local Theme = require(script.Parent.Parent.UI.Theme)
local Ui = require(script.Parent.Parent.UI.Ui)

local T = Difficulty.Tutorial
local LastLightAnchor = Tuning.LeakArrows.CabAnchor -- the Last Light's leak (TrainBuilder breachAnchor "CAB")

local TutorialController = {}

local panel: Frame? = nil
local label: TextLabel? = nil
local runId = ""
local seen: { [string]: boolean } = {}
local queue: { string } = {}
local showing: { id: string, left: number }? = nil
local restUntil = 0
local offSince: number? = nil -- os.clock() you stepped off the train at this stop
local lastStop = 0
local movedAndSprinted = false -- this session, before the movement prompt came up

-- Seen before (saved), so never shown again.
local function hintSeen(id: string): boolean
	local profile = Registry.StateController.GetPrivate({ "profile" })
	return profile ~= nil and profile.seenHints ~= nil and profile.seenHints[id] == true
end

local function markSeen(id: string)
	Net.Fire("HintSeen", id)
end

-- Touch wording when the last input was a tap, or on a touch device with no keyboard or
-- gamepad in use (a phone that has only used the thumbstick, or nothing yet).
local function onTouch(): boolean
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return true
	end
	if string.find(last.Name, "Gamepad", 1, true) then
		return false
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function keyName(): string
	if string.find(UserInputService:GetLastInputType().Name, "Gamepad", 1, true) then
		return "A"
	elseif onTouch() then
		return "TAP"
	end
	return "SPACE"
end

local function textOf(id: string): string
	for _, prompt in T.Prompts do
		if prompt.id == id then
			local text = if onTouch() and prompt.touch then prompt.touch else prompt.text
			return (string.gsub(text, "{KEY}", keyName()))
		end
	end
	return ""
end

local function build(slot: Frame)
	-- a plain dark plate: the words are the point, not the frame
	local plate = Ui.new("Frame", {
		Name = "TutorialPrompt",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
		Parent = slot,
	})
	Ui.corner(6).Parent = plate
	Ui.padding(8, 10).Parent = plate
	local text = Ui.text({
		Text = "",
		Font = Theme.Font.bodyBold,
		TextSize = 16,
		Color = Theme.Color.white,
		Size = UDim2.fromScale(1, 0),
	})
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.TextWrapped = true
	text.Parent = plate
	panel = plate :: any
	label = text
end

-- True while the slot (and the HUD around it) is on screen.
local function slotShown(): boolean
	local slot = Hud.tutorialSlot()
	local node: Instance? = slot
	while node and node:IsA("GuiObject") do
		if not node.Visible then
			return false
		end
		node = node.Parent
	end
	return slot ~= nil
end

local function happening(when: string, run: any): boolean
	local phase = Session.phase()
	local status = Session.status()
	local off = status == "Afield" or status == "Straggler"
	if when == "RunStart" then
		-- the tutorial ride is under way before Junction ends, so its first cruise counts too
		return (phase == "Boarding" or phase == "Junction" or (run.intro == true and phase == "Cruise"))
			and (run.nextStop or 1) == 1
	elseif when == "OffTrain" then
		-- off for a full second: a moment's flicker at the door as the train docks is not stepping off
		return off and offSince ~= nil and os.clock() - offSince >= 1
	elseif when == "AwayFromTrain" then
		return off and offSince ~= nil and os.clock() - offSince >= T.AwaySeconds
	elseif when == "NearEdge" then
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil or not off then
			return false
		end
		if run.intro == true and offSince ~= nil and os.clock() - offSince >= T.IntroEdgeSeconds then
			return true
		end
		for _, edge in CollectionService:GetTagged(T.EdgeTag) do
			-- on the ground plane: the rail is a tall wall (Tuning.VoidMist.WallHeight)
			local gap = edge:IsA("BasePart") and (edge.Position - root.Position) * Vector3.new(1, 0, 1)
			if gap and gap.Magnitude <= T.EdgeDistance then
				return true
			end
		end
		return false
	elseif when == "Grabbed" then
		local character = Players.LocalPlayer.Character
		return character ~= nil and character:GetAttribute("GrabStyle") ~= nil
	elseif when == "Cruise" then
		return phase == "Cruise"
	elseif when == "Stoke" then
		return phase == "Cruise" and Stoking.on()
	elseif when == "Leak" then
		local train = Registry.StateController.Get({ "train" })
		return train ~= nil and next(train.breaches or {}) ~= nil
	elseif when == "LastLightLeak" then
		local train = Registry.StateController.Get({ "train" })
		for _, breach in (train and train.breaches) or {} do
			if type(breach) == "table" and breach.anchor == LastLightAnchor then
				return true
			end
		end
		return false
	elseif when == "Seated" then
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Sit
	elseif when == "Exhausted" then
		return Registry.MovementController.IsExhausted()
	elseif when == "Junction" then
		return phase == "Junction"
	elseif when == "Full" then
		local inv = Registry.StateController.GetPrivate({ "inventory" })
		return inv ~= nil and inv.items ~= nil and inv.capacity ~= nil and #inv.items >= inv.capacity
	elseif when == "Stalked" then
		-- a Hollow holding the Stalk freeze or slipping between cover within 1.2r (Logic/Tells)
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local folder = Workspace:FindFirstChild("Hollows")
		if root == nil or folder == nil then
			return false
		end
		local range = Tuning.Stalk.WatchRadius * Tuning.Stalk.ReferenceRadius
		for _, hollow in folder:GetChildren() do
			local body = hollow:FindFirstChild("HumanoidRootPart") :: BasePart?
			if
				body
				and hollow:GetAttribute("State") == "Stalk"
				and (body.Position - root.Position).Magnitude <= range
			then
				return true
			end
		end
		return false
	elseif when == "BackAboard" then
		-- aboard again while the doors are open, having been off: the bell is the next thing
		return status == "Aboard" and phase == "Dwell" and offSince ~= nil
	end
	return false
end

-- The loading cover is off: the world is playable and the cover has faded (first/LoadingScreen).
local function coverOff(): boolean
	local player = Players.LocalPlayer
	local gui = player:FindFirstChildOfClass("PlayerGui")
	return player:GetAttribute("ClientPlayable") == true
		and (gui == nil or gui:FindFirstChild("LoadingScreen") == nil)
end

local function step(dt: number)
	if not coverOff() then
		return -- a prompt under the loading cover is a prompt nobody reads; they wait
	end
	if not movedAndSprinted and Registry.MovementController.IsSprinting() then
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		movedAndSprinted = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1
	end
	local run = Registry.StateController.Get({ "run" }) or {}
	local tier = run.tutorial or 0
	local anyRunOnly = tier < 1 -- past the tutorial runs, only the anyRun prompts still wait their first time
	if not Session.isRunActive() or not Session.isMember() then
		queue = {}
		showing = nil
		Struggle.coach("")
		if panel then
			panel.Visible = false
		end
		return
	end
	-- once per prompt per run
	if run.runId ~= runId then
		runId = run.runId or ""
		seen = {}
		queue = {}
		showing = nil
	end
	local status = Session.status()
	local stop = run.nextStop or 1
	if stop ~= lastStop then
		lastStop = stop
		offSince = nil
	end
	if offSince == nil and (status == "Afield" or status == "Straggler") then
		offSince = os.clock()
	end
	local firstStopOff = tier == 1
		and stop == 1
		and Session.phase() == "Dwell"
		and (status == "Afield" or status == "Straggler")
	local grabbed = happening("Grabbed", run) and Tutorial.inline("SkillCheck", tier) ~= nil
	Struggle.coach(if grabbed then textOf("SkillCheck") else "")
	for _, prompt in T.Prompts do
		if
			(if anyRunOnly then prompt.anyRun == true else prompt.tier <= tier)
			and (if run.intro == true then not prompt.skipIntro else not prompt.intro)
			and not prompt.inline
			and not seen[prompt.id]
			and not hintSeen(prompt.id)
			and happening(prompt.when, run)
		then
			seen[prompt.id] = true
			if prompt.id == "Move" and movedAndSprinted then
				markSeen(prompt.id) -- they already know (clutter list E1)
			elseif prompt.id == "Seated" then
				table.insert(queue, 1, prompt.id)
				showing, restUntil = nil, 0 -- stuck until they know: it goes ahead of whatever is up
			elseif prompt.id == "Loot" and firstStopOff then
				table.insert(queue, 1, prompt.id)
			else
				table.insert(queue, prompt.id)
			end
		end
	end
	local shown = slotShown()
	if shown and firstStopOff and queue[1] == "Loot" then
		showing = nil
		restUntil = 0
	end
	local current = showing
	if current then
		if shown then
			current.left -= dt
		end
		if current.left <= 0 or (current.id == "Seated" and not happening("Seated", run)) then
			showing = nil
			restUntil = os.clock() + T.PromptGap
		end
	elseif #queue > 0 and shown and os.clock() >= restUntil then
		local id = table.remove(queue, 1) :: string
		showing = { id = id, left = T.PromptSeconds }
		markSeen(id)
		if label then
			label.Text = textOf(id)
		end
	end
	if panel then
		panel.Visible = showing ~= nil
	end
end

function TutorialController.Init() end

function TutorialController.Start()
	local slot = Hud.tutorialSlot()
	if slot == nil then
		warn("TutorialController: the HUD has no tutorial slot")
		return
	end
	build(slot)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.2 then
			Safe.call("TutorialController.step", step, acc)
			acc = 0
		end
	end)
end

return TutorialController
