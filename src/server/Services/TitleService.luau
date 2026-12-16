--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local LobbyPresence = require(Shared.Logic.LobbyPresence)
local Titles = require(Shared.Config.Titles)

local DataService = require(script.Parent.DataService)
local NetService = require(script.Parent.NetService)

local TitleService = {}
local visited: { [Player]: boolean } = {}
local random = Random.new()

function TitleService.Init() end

local function transferredColor(player: Player): number?
	local join = player:GetJoinData()
	local data: any = join.TeleportData
	if
		join.SourceGameId ~= game.GameId
		or join.SourcePlaceId ~= game.PlaceId
		or type(data) ~= "table"
		or type(data.lobbyNameColors) ~= "table"
	then
		return nil
	end
	local color = data.lobbyNameColors[tostring(player.UserId)]
	return if Titles.validNameColorIndex(color) then color else nil
end

function TitleService.ColorsForTransfer(players: { Player }): { [string]: number }
	local colors: { [string]: number } = {}
	for _, player in players do
		local color = player:GetAttribute("LobbyNameColor") or transferredColor(player)
		if type(color) == "number" then
			colors[tostring(player.UserId)] = color
		end
	end
	return colors
end

local function firstLines(profile: any): number
	return if profile.stats then profile.stats.firstLines or 0 else 0
end

local function initialize(player: Player)
	local profile = DataService.GetProfile(player)
	if not profile or not visited[player] or player:GetAttribute("LobbyNameColor") then
		return
	end

	local previous = profile.lastNameColor
	local colorCount = #Titles.NameColors - (if Titles.validNameColorIndex(previous) then 1 else 0)
	local colorIndex = transferredColor(player)
		or Titles.nextNameColorIndex(previous, random:NextInteger(1, colorCount))
	-- keep a saved equip even when its title is hidden; only the worn title changes
	local equipped = Titles.ById[profile.equippedTitle]
	local titleId = if equipped then equipped.id else Titles.InitialId
	local worn = Titles.worn(titleId, DataService.Rank(player), firstLines(profile))

	DataService.Update(player, function(p)
		p.equippedTitle = titleId
		p.lastNameColor = colorIndex
	end)
	player:SetAttribute("LobbyNameColor", colorIndex)
	player:SetAttribute("LobbyTitle", if worn then worn.id else nil)
end

function TitleService.EnterLobby(player: Player)
	visited[player] = true
	initialize(player)
end

function TitleService.Start()
	DataService.ProfileLoaded:Connect(initialize)
	Players.PlayerRemoving:Connect(function(player)
		visited[player] = nil
	end)
	NetService.Handle("TitleSeen", function(player, id: string)
		local profile = DataService.GetProfile(player)
		local title = Titles.ById[id]
		if
			profile
			and title
			and LobbyPresence.isPresent(player)
			and Titles.isUnread(
				title,
				DataService.Rank(player),
				visited[player] == true,
				profile.seenHints,
				firstLines(profile)
			)
		then
			DataService.Update(player, function(p)
				p.seenHints[Titles.seenKey(id)] = true
			end)
		end
	end)
	NetService.Handle("EquipTitle", function(player, id: string)
		local profile = DataService.GetProfile(player)
		local title = Titles.ById[id]
		if
			not profile
			or not title
			or not LobbyPresence.isPresent(player)
			or not Titles.isUnlocked(
				title,
				DataService.Rank(player),
				visited[player] == true,
				firstLines(profile)
			)
			or profile.equippedTitle == id
		then
			return
		end
		DataService.Update(player, function(p)
			p.equippedTitle = id
			p.seenHints[Titles.seenKey(id)] = true
		end)
		player:SetAttribute("LobbyTitle", id)
	end)
end

return TitleService
