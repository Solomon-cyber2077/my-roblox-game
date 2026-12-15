--!strict
--[[
	Every player sees the train (and the hall's display train) in their own livery when they wear
	one; a player in the issued livery sees the crew's pick, which the server paints and names in
	the models' `CrewLivery` attribute (CosmeticService.ChooseLivery). Owner 12-15: "make each
	player see their own". Buyers always see what they paid for, and crewmates without a livery
	still see the buyers' paint.

	The paint is local: Color and Material set on a client never replicate (Visual/Livery). The
	place streams instances, so parts that arrive later are painted as they come, and a server
	repaint (the crew's pick changing) is painted over again.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Cosmetics = require(Shared.Config.Cosmetics)
local Catalog = require(Shared.Logic.Catalog)
local Livery = require(Shared.Visual.Livery)
local Safe = require(Shared.Util.Safe)

local Registry = require(script.Parent.Parent.Registry)

local LiveryController = {}

-- seconds after a server repaint to paint once more, in case the server's colours land after its
-- `CrewLivery` attribute
local REPAINT_AGAIN = 1

type Painted = { model: Model, id: string? }
local painted: { Painted } = {}

-- the player's own livery, or nil when they wear the issued one or may not use theirs
local function ownLivery(): (string?, boolean)
	local player = Players.LocalPlayer
	local isStudio = RunService:IsStudio()
	if Cosmetics.Hidden.Livery then
		return nil, false
	end
	if Catalog.devUnlocked(player.UserId, isStudio) then
		local override = player:GetAttribute("DevCosmetic_Livery")
		if type(override) == "string" and Cosmetics.ById[override] then
			return override, true
		end
	end
	local profile = Registry.StateController.GetPrivate({ "profile" }) or {}
	local id = (profile.equipped or {}).Livery
	if type(id) ~= "string" then
		return nil, false
	end
	return id, Catalog.canUse(profile.owned or {}, id, player.UserId, isStudio)
end

local function showFor(model: Model): Cosmetics.CosmeticDef
	local ownId, usable = ownLivery()
	return Cosmetics.ById[Catalog.liveryToShow(ownId, usable, model:GetAttribute("CrewLivery"))]
end

-- force: paint even when the shown livery is unchanged (the server has just repainted)
local function refresh(entry: Painted, force: boolean)
	local def = showFor(entry.model)
	if def == nil or (entry.id == def.id and not force) then
		return
	end
	entry.id = def.id
	Livery.apply(entry.model, def.look)
end

local function track(model: Model)
	local entry: Painted = { model = model, id = nil }
	table.insert(painted, entry)
	refresh(entry, true)
	model:GetAttributeChangedSignal("CrewLivery"):Connect(function()
		Safe.call("LiveryController.crew", refresh, entry, true)
		task.delay(REPAINT_AGAIN, function()
			Safe.call("LiveryController.crewAgain", refresh, entry, true)
		end)
	end)
	model.DescendantAdded:Connect(function(part)
		if part:IsA("BasePart") and entry.id then
			local def = Cosmetics.ById[entry.id]
			if def then
				Livery.paint(part, def.look, Livery.colors(def.look))
			end
		end
	end)
	model.Destroying:Connect(function()
		local index = table.find(painted, entry)
		if index then
			table.remove(painted, index)
		end
	end)
end

function LiveryController.Init() end

function LiveryController.Start()
	Registry.StateController.Observe("private", { "profile" }, function()
		for _, entry in painted do
			Safe.call("LiveryController.profile", refresh, entry, false)
		end
	end)
	Players.LocalPlayer:GetAttributeChangedSignal("DevCosmetic_Livery"):Connect(function()
		for _, entry in painted do
			Safe.call("LiveryController.dev", refresh, entry, false)
		end
	end)
	task.spawn(function()
		local train = Workspace:WaitForChild("Train", 60) :: Model?
		if train then
			track(train)
		end
	end)
	task.spawn(function()
		local hall = Workspace:WaitForChild("DepotHall", 60)
		local display = hall and hall:WaitForChild("DisplayTrain", 30) :: Model?
		if display then
			track(display)
		end
	end)
end

return LiveryController
