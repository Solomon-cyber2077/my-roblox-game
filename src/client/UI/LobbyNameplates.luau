--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local LobbyPresence = require(Shared.Logic.LobbyPresence)
local Titles = require(Shared.Config.Titles)

local PlusPin = require(script.Parent.PlusPin)
local TitleNameplate = require(script.Parent.TitleNameplate)
local Ui = require(script.Parent.Ui)

type Plate = {
	gui: BillboardGui,
	name: string,
	title: unknown,
	color: unknown,
	setContent: (Player, Titles.Title?) -> (),
}

local LobbyNameplates = {}

local function createPlate(player: Player, head: BasePart): Plate
	local gui: BillboardGui = Ui.new("BillboardGui", {
		Name = "LobbyNameplate",
		Size = UDim2.fromOffset(TitleNameplate.Width, TitleNameplate.Height),
		StudsOffsetWorldSpace = Vector3.new(0, 1.65, 0),
		AlwaysOnTop = false,
		LightInfluence = 0,
		MaxDistance = 42,
		Enabled = false,
		Parent = head,
	})
	local name, setContent = TitleNameplate.mount(gui, 1)
	PlusPin.beside(name, 12)(player)
	return { gui = gui, name = "", setContent = setContent, title = nil, color = nil }
end

function LobbyNameplates.mount()
	local viewer = Players.LocalPlayer
	local plates: { [Player]: Plate } = {}
	local elapsed = 0
	Players.PlayerRemoving:Connect(function(player)
		local plate: Plate? = plates[player]
		if plate then
			plate.gui:Destroy()
			plates[player] = nil
		end
	end)
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		local show = viewer:GetAttribute("Hud") ~= "Hide" and LobbyPresence.isPresent(viewer)
		if not show then
			for player, plate in plates do
				plate.gui:Destroy()
				plates[player] = nil
			end
		end
		if not show or elapsed < 0.1 then
			return
		end
		elapsed = 0
		for _, player in Players:GetPlayers() do
			if player == viewer then
				continue
			end
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			local present = head and head:IsA("BasePart") and LobbyPresence.isPresent(player)
			local plate: Plate? = plates[player]
			if plate and (not present or plate.gui.Parent ~= head) then
				plate.gui:Destroy()
				plates[player] = nil
				plate = nil
			end
			if not present or not head or not head:IsA("BasePart") then
				continue
			end
			local visiblePlate = plate or createPlate(player, head)
			plates[player] = visiblePlate
			local id = player:GetAttribute("LobbyTitle")
			local color = player:GetAttribute("LobbyNameColor")
			if
				id ~= visiblePlate.title
				or color ~= visiblePlate.color
				or player.DisplayName ~= visiblePlate.name
			then
				local title = if type(id) == "string" then Titles.ById[id] else nil
				visiblePlate.setContent(player, title)
				visiblePlate.title = id
				visiblePlate.color = color
				visiblePlate.name = player.DisplayName
			end
			visiblePlate.gui.Enabled = true
		end
	end)
end

return LobbyNameplates
