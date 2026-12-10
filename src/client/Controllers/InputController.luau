--!strict
--[[
	The player's input, summed over Tuning.Telemetry.TrailWindowSeconds and sent to the session recorder
	(Services/TelemetryService InputSummary): how far the camera turned, jumps, taps and clicks, key
	presses, and the seconds the game window was out of focus. A window with all zeros is a player who
	is not touching the game. Nothing here changes play.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage").Shared
local Tuning = require(Shared.Config.Tuning)
local Net = require(script.Parent.Parent.Net)

local T = Tuning.Telemetry

local InputController = {}

local turn, jumps, taps, keys, away = 0, 0, 0, 0, 0
local focused = true
local lastLook: Vector3? = nil

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.StateChanged:Connect(function(_, new)
			if new == Enum.HumanoidStateType.Jumping then
				jumps += 1
			end
		end)
	end
end

function InputController.Init() end

function InputController.Start()
	UserInputService.InputBegan:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			taps += 1
		elseif kind == Enum.UserInputType.Keyboard or kind == Enum.UserInputType.Gamepad1 then
			keys += 1
		end
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		focused = false
	end)
	UserInputService.WindowFocused:Connect(function()
		focused = true
	end)
	RunService.RenderStepped:Connect(function(dt)
		if not focused then
			away += dt
		end
		local camera = Workspace.CurrentCamera
		if camera then
			local look = camera.CFrame.LookVector
			if lastLook then
				local dot = math.clamp(look:Dot(lastLook), -1, 1)
				turn += math.deg(math.acos(dot))
			end
			lastLook = look
		end
	end)
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	task.spawn(function()
		while true do
			task.wait(T.TrailWindowSeconds)
			Net.Fire("InputSummary", math.min(turn, 36000), jumps, taps, keys, math.min(away, 600))
			turn, jumps, taps, keys, away = 0, 0, 0, 0, 0
		end
	end)
end

return InputController
