--!strict
--[[
	Which pieces of a stop its light arriving copy keeps (ArrivalController): the largest faces within
	reach of the track, and the lamps nearest it.
]]

local StillArrival = {}

export type Piece = { size: Vector3, depth: number, light: boolean }
export type Pick = { index: number, lit: boolean }

-- The largest face, in square studs, less the further back it stands.
function StillArrival.weight(piece: Piece): number
	local s = piece.size
	local least = math.min(s.X, s.Y, s.Z)
	local face = if least <= 0 then 0 else s.X * s.Y * s.Z / least
	return face / (1 + math.max(piece.depth, 0) / 60)
end

function StillArrival.choose(pieces: { Piece }, limit: number, lamps: number, depth: number): { Pick }
	local lit: { number } = {}
	local rest: { number } = {}
	for index, piece in pieces do
		if piece.depth <= depth then
			table.insert(if piece.light then lit else rest, index)
		end
	end
	table.sort(lit, function(a, b)
		local da, db = pieces[a].depth, pieces[b].depth
		return if da == db then a < b else da < db
	end)
	local weights: { [number]: number } = {}
	for _, index in rest do
		weights[index] = StillArrival.weight(pieces[index])
	end
	table.sort(rest, function(a, b)
		return if weights[a] == weights[b] then a < b else weights[a] > weights[b]
	end)
	local picks: { Pick } = {}
	for i = 1, math.min(lamps, #lit, limit) do
		table.insert(picks, { index = lit[i], lit = true })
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
