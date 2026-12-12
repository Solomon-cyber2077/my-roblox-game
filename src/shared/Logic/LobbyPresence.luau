--!strict

local Tuning = require(script.Parent.Parent.Config.Tuning)

local origin = Vector3.new(table.unpack(Tuning.World.LobbyOrigin))
-- Includes the Hall platform and boarding cars. The route is thousands of studs away.
local radius = 420

local LobbyPresence = {}

function LobbyPresence.isPresent(player: Player): boolean
	local character = player.Character
	if
		not character
		or not character.Parent
		or character:GetAttribute("LobbyCharacter") ~= true
		or character:GetAttribute("SpawnReady") ~= true
	then
		return false
	end
	local root = character.PrimaryPart
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return root ~= nil
		and humanoid ~= nil
		and humanoid.Health > 0
		and (root.Position - origin).Magnitude < radius
end

return LobbyPresence
