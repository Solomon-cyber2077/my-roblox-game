--!strict
--[[
	Hides a search or pickup prompt (tagged by LootService) while a solid wall stands between the
	player's head and its thing, by the same rule the server checks (Logic/PromptSight). It hides the
	prompt for this player only, by dropping its reach to 0 here; the server's copy is untouched.

	A prompt being held is never hidden, and a wall has to stand in the way for two checks running
	before it hides, so a hold doesn't drop on a glancing line (the pause the owner kept hitting).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PromptSight = require(ReplicatedStorage.Shared.Logic.PromptSight)
local Safe = require(ReplicatedStorage.Shared.Util.Safe)

local PromptSightGate = {}

local STEP = 0.15 -- seconds between checks
local NEAR = 6 -- studs past a prompt's reach that are still checked, so it is ready as you walk up

local held: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local blocked: { [ProximityPrompt]: number } = setmetatable({}, { __mode = "k" }) :: any

local function reachOf(prompt: ProximityPrompt): number
	local reach = prompt:GetAttribute("Reach")
	return if type(reach) == "number" then reach else 8
end

local function show(prompt: ProximityPrompt, visible: boolean)
	local reach = if visible then reachOf(prompt) else 0
	if prompt.MaxActivationDistance ~= reach then
		prompt.MaxActivationDistance = reach
	end
end

local function check()
	local character = Players.LocalPlayer.Character
	local eye = character and PromptSight.eye(character)
	for _, prompt in CollectionService:GetTagged(PromptSight.TAG) do
		if not prompt:IsA("ProximityPrompt") or not prompt.Enabled then
			continue
		end
		local parent = prompt.Parent
		if eye == nil or parent == nil or not parent:IsA("BasePart") then
			continue
		end
		if (parent.Position - eye).Magnitude > reachOf(prompt) + NEAR then
			blocked[prompt] = nil
			continue
		end
		if held[prompt] or PromptSight.clear(eye, prompt) then
			blocked[prompt] = nil
			show(prompt, true)
		else
			local count = (blocked[prompt] or 0) + 1
			blocked[prompt] = count
			if count >= 2 then
				show(prompt, false)
			end
		end
	end
end

function PromptSightGate.start()
	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		held[prompt] = true
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt)
		held[prompt] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(STEP)
			local ok = Safe.call("PromptSightGate.check", check)
			if not ok then
				task.wait(2)
			end
		end
	end)
end

return PromptSightGate
