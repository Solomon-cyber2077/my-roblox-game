--!strict
--[[
	Whether a player can see a search or pickup prompt's thing: one rule for the server (before it hands
	anything over) and the client (whether the prompt shows), so the two never disagree.

	Replaces the engine's RequiresLineOfSight on these prompts. That test runs from the camera, so a
	coal bin's prompt (its floor plate, inside its walls) only showed from some angles, and a held
	search dropped whenever the camera's line clipped the container's own trim, another player or a
	Hollow: the hold restarted (owner's runs, 12-08 and 12-09). This one runs from the head, skips the
	thing's own model, people, Hollows and anything loose, and only a solid fixed part (a wall, a floor)
	blocks it, which is the through-the-wall rule the owner asked for (11-10).
]]

local Players = game:GetService("Players")

local PromptSight = {}

PromptSight.TAG = "SightPrompt"

-- The whole container or pickup that `part` belongs to: the model it is the PrimaryPart of, else its
-- nearest model.
local function ownModel(part: BasePart): Instance
	local own: Instance = part:FindFirstAncestorOfClass("Model") or part
	local up = part.Parent
	while up and up ~= workspace do
		if up:IsA("Model") and up.PrimaryPart == part then
			return up
		end
		up = up.Parent
	end
	return own
end

-- True when the hit part is not a wall: someone's body (a player or a Hollow) or a loose thing.
local function passable(hit: BasePart): boolean
	if not hit.Anchored then
		return true
	end
	local model = hit:FindFirstAncestorOfClass("Model")
	return model ~= nil and model:FindFirstChildOfClass("Humanoid") ~= nil
end

-- True when nothing solid stands between `from` and the prompt's part.
function PromptSight.clear(from: Vector3, prompt: ProximityPrompt, ignore: { Instance }?): boolean
	local parent = prompt.Parent
	if parent == nil or not parent:IsA("BasePart") then
		return false
	end
	local skip: { Instance } = { ownModel(parent) }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	if ignore then
		for _, extra in ignore do
			table.insert(skip, extra)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	-- a few passes: each body or loose thing in the way is skipped and the line is tried again
	for _ = 1, 4 do
		params.FilterDescendantsInstances = skip
		local hit = workspace:Raycast(from, parent.Position - from, params)
		if hit == nil then
			return true
		end
		if not passable(hit.Instance :: BasePart) then
			return false
		end
		table.insert(skip, hit.Instance)
	end
	return true
end

-- Where a character sees from: its head, else a little above its root.
function PromptSight.eye(character: Model): Vector3?
	local head = character:FindFirstChild("Head") :: BasePart?
	if head then
		return head.Position
	end
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if root then root.Position + Vector3.new(0, 1.5, 0) else nil
end

return PromptSight
