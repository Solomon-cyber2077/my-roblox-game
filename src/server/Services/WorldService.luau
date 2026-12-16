--!strict
--[[
	World setup that must exist before anything else: collision groups and
	character loading policy. Lighting belongs to the client: AtmosphereController
	builds the sky, atmosphere and post effects and drives the time of day. The one
	exception is the Depot Hall's base light (Tuning.Sky.Hall), written once here: Lighting
	replicates, so a joining client shows the warm hall before its scripts have run, and a
	place whose saved Lighting is the bright default can never flash it.
]]

local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)
local LandMeshes = require(script.Parent.Parent.Builders.LandMeshes)
local TreeCrowns = require(script.Parent.Parent.Builders.TreeCrowns)

local WorldService = {}

local GROUPS =
	{ "Players", "Train", "Station", "Hollows", "Debris", "Pickups", "EdgeRail", "Passengers", "Residents" }

local function setupCollisionGroups()
	for _, name in GROUPS do
		pcall(function()
			PhysicsService:RegisterCollisionGroup(name)
		end)
	end
	local rules: { { string } } = {
		{ "Players", "Players" }, -- nobody can block a doorway with their body
		{ "Station", "Train" }, -- the moving station slides past the static train
		{ "Hollows", "Hollows" },
		-- two hall passengers meeting head-on pushed each other up into the roof (owner, 12-04): they
		-- pass through each other, and still bump into the crew
		{ "Passengers", "Passengers" },
		{ "Hollows", "Players" }, -- a Hollow can never stand on (or be blocked by) the crew
		-- the residents (Mabel and the rest) never block the crew in a narrow car (owner's phone run, 12-08)
		{ "Residents", "Players" },
		{ "Hollows", "Train" },
		{ "Debris", "Train" },
		{ "Debris", "Station" },
		{ "Debris", "Hollows" },
		-- the sinkhole edge's rail stops the crew walking off; Hollows climb up over it
		{ "EdgeRail", "Hollows" },
		{ "EdgeRail", "Train" },
		{ "EdgeRail", "Debris" },
	}
	for _, pair in rules do
		PhysicsService:CollisionGroupSetCollidable(pair[1], pair[2], false)
	end
	-- sight-only cover (the station remake's hedges and thickets): every ray and body passes through it
	-- except a Hollow's eyes, which cast in their own group (HollowService)
	local cover, eyes = Tuning.SightCover.Group, Tuning.SightCover.Eyes
	for _, name in { cover, eyes } do
		pcall(function()
			PhysicsService:RegisterCollisionGroup(name)
		end)
	end
	for _, name in { "Default", table.unpack(GROUPS) } do
		PhysicsService:CollisionGroupSetCollidable(cover, name, false)
	end
	PhysicsService:CollisionGroupSetCollidable(cover, cover, false)
end

local function clearTemplate()
	-- A fresh Baseplate place ships with these; the game builds its own world.
	for _, name in { "Baseplate", "SpawnLocation" } do
		local existing = Workspace:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		terrain:Clear()
	end
end

function WorldService.Init()
	Players.CharacterAutoLoads = false
	StarterPlayer.CharacterWalkSpeed = 16
	StarterPlayer.CharacterJumpHeight = Tuning.Crew.JumpHeight
	StarterPlayer.CharacterUseJumpPower = false
	setupCollisionGroups()
	clearTemplate()
	local hall = Tuning.Sky.Hall
	Lighting.Ambient = Color3.fromRGB(hall.Ambient[1], hall.Ambient[2], hall.Ambient[3])
	Lighting.OutdoorAmbient = Color3.fromRGB(hall.Outdoor[1], hall.Outdoor[2], hall.Outdoor[3])
	Lighting.Brightness = hall.Brightness
	Lighting.ExposureCompensation = hall.Exposure
	Lighting.ClockTime = hall.Clock
	Lighting.EnvironmentDiffuseScale = 0
end

function WorldService.Start()
	TreeCrowns.publish()
	LandMeshes.publish()
end

-- Puts every part of a character in the Players collision group.
function WorldService.TagCharacter(character: Model)
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Players"
		end
	end
	character.DescendantAdded:Connect(function(part)
		if part:IsA("BasePart") then
			part.CollisionGroup = "Players"
		end
	end)
end

return WorldService
