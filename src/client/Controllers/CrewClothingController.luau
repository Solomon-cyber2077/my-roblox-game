--!strict

local Players = game:GetService("Players")
local ContentProvider = game:GetService("ContentProvider")

local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config.CrewClothing)
local Rules = require(Shared.Logic.CrewClothing)
local Safe = require(Shared.Util.Safe)
local Visual = require(Shared.Visual.CrewClothing)

local CrewClothingController = {}

local PRELOAD_ATTEMPTS = Config.PreloadAttempts
local PRELOAD_RETRY_SECONDS = Config.PreloadRetrySeconds

local phase = ""
local stop = 0
local tokens: { [Model]: number } = {}
local connections: { [Model]: { RBXScriptConnection } } = {}
local playerConnections: { [Player]: { RBXScriptConnection } } = {}
local refreshers: { [Model]: () -> () } = {}

local SETTING = "GraphicsQuality"
local function performance(): boolean
	return Players.LocalPlayer:GetAttribute(SETTING) == "Performance"
end

local function asset(id: number): string
	return `rbxassetid://{id}`
end

local function clear(model: Model)
	local list = connections[model]
	if list then
		for _, connection in list do
			connection:Disconnect()
		end
	end
	connections[model] = nil
	refreshers[model] = nil
	tokens[model] = nil
end

local function apply(model: Model, recipe: Config.Recipe, worn: boolean)
	if model:FindFirstChild("CrewUniform") == nil or model:GetAttribute("CrewUniformId") ~= recipe.id then
		return
	end
	local shirt = model:FindFirstChild("CrewUniformShirt")
	local pants = model:FindFirstChild("CrewUniformPants")
	if shirt == nil or not shirt:IsA("Shirt") or pants == nil or not pants:IsA("Pants") then
		return
	end
	local shirtId, pantsId = Rules.garments(recipe, worn)
	if shirtId == nil or pantsId == nil then
		return
	end
	-- only write on a change, so phones do not refetch the sheet every phase
	local shirtTemplate, pantsTemplate = asset(shirtId), asset(pantsId)
	if shirt.ShirtTemplate ~= shirtTemplate then
		shirt.ShirtTemplate = shirtTemplate
	end
	if pants.PantsTemplate ~= pantsTemplate then
		pants.PantsTemplate = pantsTemplate
	end
end

local function watch(model: Model)
	local token = (tokens[model] or 0) + 1
	clear(model)
	tokens[model] = token
	local list: { RBXScriptConnection } = {}
	connections[model] = list
	local loaded = false
	local loading = false
	local attempts = 0
	local function refresh()
		local id = model:GetAttribute("CrewUniformId")
		local recipe = if type(id) == "string" then Config.ById[id] else nil
		if recipe == nil or recipe.shirt <= 0 or recipe.pants <= 0 then
			return
		end
		-- the pieces' mesh for this client's setting (lighter ones on Performance)
		Visual.SetDetail(model, recipe, performance())
		if not Config.WearEnabled then
			return -- no worn swap, so the worn sheets are never fetched
		end
		if loaded then
			apply(model, recipe, Rules.wear(stop, phase))
			return
		end
		if loading or attempts >= PRELOAD_ATTEMPTS then
			return
		end
		loading = true
		attempts += 1
		task.defer(function()
			Safe.call("CrewClothingPreload", function()
				local success = true
				local items: { Instance } = {}
				local expected = {}
				local function expect(assetId: number)
					expected[tostring(assetId)] = false
				end
				for _, assetId in { recipe.shirt, recipe.pants, recipe.wornShirt, recipe.wornPants } do
					local garment = if #items % 2 == 0 then Instance.new("Shirt") else Instance.new("Pants")
					if garment:IsA("Shirt") then
						garment.ShirtTemplate = asset(assetId)
					else
						garment.PantsTemplate = asset(assetId)
					end
					expect(assetId)
					table.insert(items, garment)
				end
				local ok = pcall(function()
					ContentProvider:PreloadAsync(items, function(contentId, status)
						local contentKey = string.match(tostring(contentId), "%d+")
						if contentKey ~= nil and expected[contentKey] ~= nil then
							expected[contentKey] = status == Enum.AssetFetchStatus.Success
						end
						if status ~= Enum.AssetFetchStatus.Success then
							success = false
						end
					end)
				end)
				for _, item in items do
					item:Destroy()
				end
				for _, successValue in expected do
					if not successValue then
						success = false
					end
				end
				success = ok and success
				if success and tokens[model] == token and model.Parent ~= nil then
					loaded = true
					apply(model, recipe, Rules.wear(stop, phase))
				end
			end)
			loading = false
			-- a slow phone connection can miss a sheet; try again once before giving up, and until
			-- then the body keeps the clean pair the server put on
			if not loaded and attempts < PRELOAD_ATTEMPTS and tokens[model] == token then
				task.delay(PRELOAD_RETRY_SECONDS, function()
					if tokens[model] == token and model.Parent ~= nil then
						refresh()
					end
				end)
			end
		end)
	end
	refreshers[model] = refresh
	table.insert(
		list,
		model:GetAttributeChangedSignal("CrewUniformId"):Connect(function()
			watch(model)
		end)
	)
	table.insert(
		list,
		model.ChildAdded:Connect(function(child)
			if
				child.Name == "CrewUniform"
				or child.Name == "CrewUniformShirt"
				or child.Name == "CrewUniformPants"
			then
				refresh()
			end
		end)
	)
	refresh()
end

local function watchPlayer(player: Player)
	local list: { RBXScriptConnection } = {}
	playerConnections[player] = list
	table.insert(list, player.CharacterAdded:Connect(watch))
	table.insert(list, player.CharacterRemoving:Connect(clear))
	if player.Character then
		watch(player.Character)
	end
end

local function refreshLoaded()
	for model, refresh in refreshers do
		if model.Parent ~= nil then
			refresh()
		end
	end
end

function CrewClothingController.Init() end

function CrewClothingController.Start()
	if not Config.Enabled then
		return
	end
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(function(player)
		local list = playerConnections[player]
		if list then
			for _, connection in list do
				connection:Disconnect()
			end
		end
		playerConnections[player] = nil
		if player.Character then
			clear(player.Character)
		end
	end)
	Players.LocalPlayer:GetAttributeChangedSignal(SETTING):Connect(refreshLoaded)
	if not Config.WearEnabled then
		return
	end
	local state = require(script.Parent.StateController)
	state.Observe("public", { "run", "phase" }, function(value)
		phase = if type(value) == "string" then value else ""
		refreshLoaded()
	end)
	state.Observe("public", { "run", "stationsCleared" }, function(value)
		stop = if type(value) == "number" then value else 0
		refreshLoaded()
	end)
end

return CrewClothingController
