--!strict
--[[
	The Depot Hall's gas lamps (Builders/LobbyBuilder gasGlass): the same flame as the station's
	yard lamps and hanging lanterns (Visual/GasFlame), kept burning steady with a small flicker.
	StationVisualsController only looks after a docked stop's lamps, so without this the hall's
	flames stood still. Only while the camera is near the hall.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local GasFlame = require(Shared.Visual.GasFlame)
local GrabLook = require(Shared.Logic.GrabLook)
local Tuning = require(Shared.Config.Tuning)

local ORIGIN = Vector3.new(table.unpack(Tuning.World.LobbyOrigin))
local NEAR = 400 -- studs from the hall's origin within which the flames move

local LobbyLampsController = {}

local flames: { [BasePart]: GasFlame.Flame } = {}
local count = 0

local function add(part: Instance)
	if part:IsA("BasePart") and part.Name == "HangingLantern" and flames[part] == nil then
		local flame = GasFlame.find(part, count * 1.37 + 0.4)
		if flame then
			count += 1
			flames[part] = flame
		end
	end
end

local function watch(hall: Instance)
	for _, d in hall:GetDescendants() do
		add(d)
	end
	hall.DescendantAdded:Connect(function(d)
		task.defer(add, d)
	end)
	hall.DescendantRemoving:Connect(function(d)
		if d:IsA("BasePart") then
			flames[d] = nil
		end
	end)
end

function LobbyLampsController.Init() end

function LobbyLampsController.Start()
	local hall = Workspace:FindFirstChild("DepotHall")
	if hall then
		watch(hall)
	else
		Workspace.ChildAdded:Connect(function(child)
			if child.Name == "DepotHall" then
				watch(child)
			end
		end)
	end
	RunService.RenderStepped:Connect(function()
		local camera = Workspace.CurrentCamera
		if camera == nil or (camera.CFrame.Position - ORIGIN).Magnitude > NEAR then
			return
		end
		local tier = GrabLook.tier(Players.LocalPlayer:GetAttribute("GraphicsQuality"))
		local now = os.clock()
		for _, flame in flames do
			GasFlame.animate(flame, 1, now, tier)
		end
	end)
end

return LobbyLampsController
