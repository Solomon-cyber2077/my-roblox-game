--!strict
--[[
	Which pieces of a stop its light arriving copy keeps (ArrivalController): the lamps
	nearest the track, everything of any size along the platform (posts, signs, benches), then whatever
	looks largest from a carriage window. What lies under the train is left out.
]]

local StillArrival = {}

export type Piece = { size: Vector3, depth: number, light: boolean }
export type Pick = { index: number, lit: boolean }

local WINDOW = 12 -- studs from the platform edge back to the eye
local UNDER_TRAIN = -8
local NEAR = 32 -- studs back from the edge that count as the platform
local NEAR_FACE = 0.3 -- square studs: smaller than this is not missed while it moves
local NEAR_SHARE = 0.65 -- of the pieces, at most

-- How much of the view its largest face takes: its area over the distance squared.
function StillArrival.weight(piece: Piece): number
	local s = piece.size
	local least = math.min(s.X, s.Y, s.Z)
	local face = if least <= 0 then 0 else s.X * s.Y * s.Z / least
	local distance = math.max(piece.depth, 0) + WINDOW
	return face / (distance * distance)
end

function StillArrival.choose(pieces: { Piece }, limit: number, lamps: number, depth: number): { Pick }
	local lit: { number } = {}
	local near: { number } = {}
	local rest: { number } = {}
	local weights: { [number]: number } = {}
	for index, piece in pieces do
		if piece.depth <= depth and piece.depth > UNDER_TRAIN then
			local weight = StillArrival.weight(piece)
			weights[index] = weight
			local distance = math.max(piece.depth, 0) + WINDOW
			if piece.light then
				table.insert(lit, index)
			elseif piece.depth <= NEAR and weight * distance * distance >= NEAR_FACE then
				table.insert(near, index)
			else
				table.insert(rest, index)
			end
		end
	end
	table.sort(lit, function(a, b)
		local da, db = pieces[a].depth, pieces[b].depth
		return if da == db then a < b else da < db
	end)
	local function heavier(a: number, b: number): boolean
		return if weights[a] == weights[b] then a < b else weights[a] > weights[b]
	end
	table.sort(near, heavier)
	local share = math.floor(limit * NEAR_SHARE)
	for i = #near, share + 1, -1 do
		table.insert(rest, near[i])
		near[i] = nil
	end
	table.sort(rest, heavier)
	local picks: { Pick } = {}
	for i = 1, math.min(lamps, #lit, limit) do
		table.insert(picks, { index = lit[i], lit = true })
	end
	for _, index in near do
		if #picks >= limit then
			break
		end
		table.insert(picks, { index = index, lit = false })
	end
	for _, index in rest do
		if #picks >= limit then
			break
		end
		table.insert(picks, { index = index, lit = false })
	end
	return picks
end

return table.freeze(StillArrival)
