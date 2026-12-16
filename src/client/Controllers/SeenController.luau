--!strict
--[[
	What this client sees and does that the server can't (telemetry only): reported through the Seen
	remote (Logic/Signals ClientKinds) and kept in the session recorder by Services/TelemetryService.

	  prompt   a ProximityPrompt came up (once per prompt name per session): set against the server's
	           "interacted" records, it gives shown vs used for every hall button, loot and door
	  sign     a watched fixture (Config/Telemetry Signals.Signs) was on screen, close and unblocked for
	           SignSeconds: whether players even notice the departure board or the Outfitter
	  chat     messages this client sent in the last ChatWindowSeconds (a count, never the text)
	  error    a client script error (where it came from), once per distinct error
	  device   input type (touch, gamepad, keyboard) and the screen's short side, once
	  gfx      the Roblox graphics level, at start and on each change
	  notify   the Roblox notification opt-in, when Signals.NotifyOptIn is on

	The Outfitter reports its own shop_tab, shop_item, shop_buy and shop_refused through Report.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ScriptContext = game:GetService("ScriptContext")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local TelemetryConfig = require(Shared.Config.Telemetry)
local Signals = require(Shared.Logic.Signals)
local Net = require(script.Parent.Parent.Net)

local S = TelemetryConfig.Signals

local SeenController = {}

local sent: { [string]: boolean } = {} -- once-kinds already sent this session (the server checks too)

-- Sends one report; detail is cleaned to the remote's id rules here.
function SeenController.Report(kind: string, detail: string, value: number?)
	local rule = Signals.ClientKinds[kind]
	if rule == nil then
		return
	end
	local id = Signals.id(detail)
	local key = `{kind}|{id}`
	if rule.once then
		if sent[key] then
			return
		end
		sent[key] = true
	end
	Net.Fire("Seen", kind, id, math.clamp(value or 0, 0, 1e6))
end

local function promptName(prompt: ProximityPrompt): string
	local action = prompt:GetAttribute("Action")
	local object = if prompt.ObjectText ~= ""
		then prompt.ObjectText
		else (if prompt.Parent then prompt.Parent.Name else "-")
	return `{if type(action) == "string" then action else prompt.ActionText}_{object}`
end

-- Watched fixtures: found by name, looked up again now and then until they exist (the hall and the
-- train are built after the client starts).
local signs: { [string]: Instance? } = {}
local seenFor: { [string]: number } = {}
local lookedUpAt = -math.huge

local function findSigns(now: number)
	if now - lookedUpAt < 15 then
		return
	end
	lookedUpAt = now
	for _, name in S.Signs do
		local found = signs[name]
		if found == nil or found.Parent == nil then
			signs[name] = Workspace:FindFirstChild(name, true)
		end
	end
end

local function centreOf(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		return inst:GetPivot().Position
	end
	local part = inst:FindFirstChildWhichIsA("BasePart", true)
	return if part then part.Position else nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function visible(inst: Instance, camera: Camera): boolean
	local centre = centreOf(inst)
	if centre == nil then
		return false
	end
	local from = camera.CFrame.Position
	local offset = centre - from
	if offset.Magnitude > S.SignStuds then
		return false
	end
	local _, onScreen = camera:WorldToViewportPoint(centre)
	if not onScreen then
		return false
	end
	local character = Players.LocalPlayer.Character
	rayParams.FilterDescendantsInstances = if character then { character } else {}
	local hit = Workspace:Raycast(from, offset, rayParams)
	return hit == nil or hit.Instance == inst or hit.Instance:IsDescendantOf(inst)
end

local STEP = 0.5
local function watchSigns()
	while true do
		task.wait(STEP)
		local camera = Workspace.CurrentCamera
		if camera then
			local now = os.clock()
			findSigns(now)
			for name, inst in signs do
				if not sent[`sign|{Signals.id(name)}`] then
					if inst and inst.Parent and visible(inst, camera) then
						seenFor[name] = (seenFor[name] or 0) + STEP
						if seenFor[name] >= S.SignSeconds then
							SeenController.Report("sign", name, seenFor[name])
						end
					else
						seenFor[name] = 0
					end
				end
			end
		end
	end
end

local chatCount = 0
local function watchChat()
	local ok, service = pcall(game.GetService, game, "TextChatService")
	if ok and service then
		pcall(function()
			(service :: any).SendingMessage:Connect(function()
				chatCount += 1
			end)
		end)
	end
	while true do
		task.wait(S.ChatWindowSeconds)
		if chatCount > 0 then
			SeenController.Report("chat", "sent", chatCount)
			chatCount = 0
		end
	end
end

local errorsSent: { [string]: boolean } = {}
local function watchErrors()
	ScriptContext.Error:Connect(function(message: string, _trace: string, source: Instance?)
		local key = `{if source then source.Name else "none"}_{string.sub(message, 1, 60)}`
		if errorsSent[key] then
			return
		end
		errorsSent[key] = true
		SeenController.Report("error", key, 1)
	end)
end

local function gfxLevel(): number?
	local ok, level = pcall(function(): any
		return (UserSettings():GetService("UserGameSettings") :: any).SavedQualityLevel.Value
	end)
	return if ok and type(level) == "number" then level else nil
end

local function reportDevice()
	local camera = Workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.zero
	local input = Signals.input(
		UserInputService.TouchEnabled,
		UserInputService.GamepadEnabled,
		UserInputService.KeyboardEnabled
	)
	SeenController.Report("device", input, math.floor(math.min(size.X, size.Y)))
	local level = gfxLevel()
	if level then
		SeenController.Report("gfx", "level", level)
	end
	pcall(function()
		local settings = UserSettings():GetService("UserGameSettings") :: any
		settings:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function()
			local now = gfxLevel()
			if now then
				SeenController.Report("gfx", "level", now)
			end
		end)
	end)
end

-- After a "good run" yes on the run card: Roblox's own notification opt-in, once a session, only when
-- Signals.NotifyOptIn is on (off until notifications can actually be sent).
local askedNotify = false
function SeenController.AfterGoodRun()
	if not S.NotifyOptIn or askedNotify then
		return
	end
	askedNotify = true
	task.spawn(function()
		local ok, service = pcall(game.GetService, game, "ExperienceNotificationService")
		if not ok or service == nil then
			return
		end
		local can, allowed = pcall(function(): any
			return (service :: any):CanPromptOptInAsync()
		end)
		if can and allowed then
			pcall(function()
				local s = service :: any
				s.OptInPromptClosed:Once(function()
					SeenController.Report("notify", "closed", 0)
				end)
				s:PromptOptIn()
			end)
			SeenController.Report("notify", "shown", 0)
		end
	end)
end

function SeenController.Init() end

function SeenController.Start()
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		SeenController.Report("prompt", promptName(prompt), 0)
	end)
	watchErrors()
	task.spawn(watchSigns)
	task.spawn(watchChat)
	-- Wait for both the initial viewport and the server's session record.
	task.delay(3, function()
		local player = Players.LocalPlayer
		while player:GetAttribute("TelemetryReady") ~= true do
			player:GetAttributeChangedSignal("TelemetryReady"):Wait()
		end
		reportDevice()
	end)
end

return SeenController
