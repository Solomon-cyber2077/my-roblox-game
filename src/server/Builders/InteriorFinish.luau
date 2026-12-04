--!strict
--[[
	The inside of a remade enterable building (Builders/BuildingBuilder opts.remade): each room finished
	the way its use asks, so the rooms hold up to the street outside.

	  Living  a painted dado to rail height in the room's own colour, a moulded skirting in front of it
	          and a cornice round the ceiling (front rooms, parlours, bedrooms, offices, halls, stairs)
	  Tiled   glazed tiles to shoulder height and the cornice (kitchens, sculleries, the dispensary)
	  Plain   a skirting board and nothing else (stores, the boiler room, the coal store, workshops)

	Every doorway gets its architrave (both faces of a partition; only the inside of an outer wall,
	whose outside has its own frame) and every window a board inside its sill. Nothing is left where a
	wall is missing (the house stairwell open to its rooms) or where the flight stands against a wall.

	All of it is micro detail: each part is tagged Detail, so the Performance setting leaves it out
	(Controllers/DetailController) and the rooms keep their walls, floors, stairs and lamps. None of it
	collides.

	Building-local studs (Logic/BuildingGen): the frame is the building's origin on the floor.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Buildings = require(Shared.Config.Buildings)
local Kit = require(Shared.Visual.Kit)
local BuildingGen = require(Shared.Logic.BuildingGen)

local InteriorFinish = {}

local rgb = Color3.fromRGB
local M = Enum.Material

-- depths off the wall face, chosen so no two faces of neighbouring pieces lie flush
local LINING = { back = 0.02, front = 0.14 }
local SKIRT_LIVING = { back = 0.12, front = 0.3 }
local SKIRT_PLAIN = { back = 0.02, front = 0.2 }
local CORNICE = { back = 0.02, front = 0.32 }
local CORNER = 0.32 -- the side walls' pieces stop this short of the corners (the deepest piece's front)
local SKIRT_HEIGHT = 0.6
local DADO_HEIGHT = 3.1 -- under the windows' sills (Buildings.WindowSill)
local TILE_HEIGHT = 4.4
local CORNICE_HEIGHT = 0.5
local ARCH_WIDTH = 0.4 -- an architrave's face
local ARCH_PROUD = 0.2 -- how far it stands off the wall
local SILL_EAR = 0.3 -- a window board runs this far past the opening each side
local SILL_DEPTH = 0.32
local SILL_INTO = 0.03 -- its back let into the reveal, off the wall face
local SILL_THICK = 0.15
local SILL_OVER = 0.08 -- its top over the opening's sill
local CLEAR = 0.05 -- gap kept between pieces that would otherwise share a face
local SIDE_PROBE = 1 -- height over a floor (and under a ceiling) a wall must stand at to be finished
local MIN_RUN = 0.4 -- shorter runs are left bare

local WOOD = rgb(66, 46, 34) -- skirtings, architraves, window boards
local CORNICE_COLOR = rgb(206, 198, 180)
local TILE = rgb(198, 192, 172)

type Profile = { style: string, dado: Color3? }
local LIVING = "Living"
local TILED = "Tiled"
local PLAIN = "Plain"

-- each room kind's finish; any kind not listed is Plain
local BARE: Profile = { style = PLAIN }
local FINISH: { [string]: Profile } = {
	FrontRoom = { style = LIVING, dado = rgb(92, 50, 42) },
	Parlour = { style = LIVING, dado = rgb(84, 46, 40) },
	Bedroom = { style = LIVING, dado = rgb(78, 92, 80) },
	BackBedroom = { style = LIVING, dado = rgb(86, 92, 106) },
	Office = { style = LIVING, dado = rgb(50, 68, 56) },
	StaffRoom = { style = LIVING, dado = rgb(58, 66, 86) },
	Library = { style = LIVING, dado = rgb(66, 48, 36) },
	Foyer = { style = LIVING, dado = rgb(90, 68, 50) },
	TapRoom = { style = LIVING, dado = rgb(68, 44, 32) },
	Classroom = { style = LIVING, dado = rgb(94, 76, 54) },
	Ward = { style = LIVING, dado = rgb(132, 146, 134) },
	BookingOffice = { style = LIVING, dado = rgb(72, 56, 44) },
	Corridor = { style = LIVING, dado = rgb(80, 60, 44) },
	Stairwell = { style = LIVING, dado = rgb(80, 60, 44) },
	Shop = { style = LIVING, dado = rgb(64, 54, 46) },
	Kitchen = { style = TILED },
	BackKitchen = { style = TILED },
	Pharmacy = { style = TILED },
}

local function finished(part: BasePart): BasePart
	part:AddTag("Detail")
	part.CastShadow = false
	return part
end

-- The runs of [a, b] left after taking out each gap (centre, half width).
local function runs(a: number, b: number, gaps: { { number } }): { { number } }
	table.sort(gaps, function(p, q)
		return p[1] < q[1]
	end)
	local out: { { number } } = {}
	local cursor = a
	for _, g in gaps do
		local g0, g1 = g[1] - g[2], g[1] + g[2]
		if g1 > cursor and g0 < b then
			if g0 - cursor >= MIN_RUN then
				table.insert(out, { cursor, g0 })
			end
			cursor = math.max(cursor, g1)
		end
	end
	if b - cursor >= MIN_RUN then
		table.insert(out, { cursor, b })
	end
	return out
end

function InteriorFinish.build(plan: BuildingGen.Plan, parent: Instance, frame: CFrame)
	local T, P = Buildings.Wall, Buildings.Partition
	local function at(x: number, y: number, z: number): CFrame
		return frame * CFrame.new(x, y, z)
	end
	local function piece(size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): BasePart
		return finished(Kit.block(parent, size, cf, color, { material = mat, collide = false }))
	end

	-- Whether a wall stands along a room's side at height y (some piece of the plan's walls on that line).
	local function walled(rect: BuildingGen.Rect, side: string, y: number): boolean
		local alongX = side == "N" or side == "S"
		local edge = if side == "S"
			then rect.z0
			elseif side == "N" then rect.z1
			elseif side == "W" then rect.x0
			else rect.x1
		local outward = if side == "S" or side == "W" then -1 else 1
		local a, b = if alongX then rect.x0 else rect.z0, if alongX then rect.x1 else rect.z1
		for _, w in plan.walls do
			if
				w.axis == (if alongX then "X" else "Z")
				and math.abs(w.fixed - outward * w.thick / 2 - edge) < 0.05
				and w.a < b - 0.5
				and w.b > a + 0.5
				and w.y0 <= y
				and w.y1 >= y
			then
				return true
			end
		end
		return false
	end

	-- the side of the room each flight stands against (no skirting or dado there)
	local function stairSide(rect: BuildingGen.Rect): { [string]: boolean }
		local out: { [string]: boolean } = {}
		for _, s in plan.stairs do
			local inside = s.x0 >= rect.x0 - 0.01
				and s.x1 <= rect.x1 + 0.01
				and s.z0 >= rect.z0 - 0.01
				and s.z1 <= rect.z1 + 0.01
			if inside then
				local open = s.open or -1
				if s.axis == "Z" then
					out[if open > 0 then "W" else "E"] = true
					if math.abs(s.z1 - rect.z1) < 0.01 then
						out.N = true
					end
				else
					out[if open < 0 then "N" else "S"] = true
					if math.abs(s.x1 - rect.x1) < 0.01 then
						out.E = true
					end
				end
			end
		end
		return out
	end

	local rooms: { BuildingGen.Room } = table.clone(plan.rooms)
	if plan.upper then
		for _, r in plan.upper.rooms do
			table.insert(rooms, r)
		end
	end

	for _, r in rooms do
		local profile: Profile = FINISH[r.kind] or BARE
		local rect = r.rect
		local flight = stairSide(rect)
		for _, side in { "S", "N", "W", "E" } do
			local alongX = side == "N" or side == "S"
			local edge = if side == "S"
				then rect.z0
				elseif side == "N" then rect.z1
				elseif side == "W" then rect.x0
				else rect.x1
			local inward = if side == "S" or side == "W" then 1 else -1
			-- the side walls' runs stop short of the corners, so they never cross the front and back walls'
			local a = (if alongX then rect.x0 else rect.z0) + (if alongX then 0 else CORNER)
			local b = (if alongX then rect.x1 else rect.z1) - (if alongX then 0 else CORNER)
			local function place(
				a0: number,
				a1: number,
				y0: number,
				y1: number,
				depth: { back: number, front: number },
				color: Color3,
				mat: Enum.Material
			)
				local thick = depth.front - depth.back
				local off = edge + inward * (depth.back + depth.front) / 2
				local mid, len = (a0 + a1) / 2, a1 - a0
				if alongX then
					piece(Vector3.new(len, y1 - y0, thick), at(mid, (y0 + y1) / 2, off), color, mat)
				else
					piece(Vector3.new(thick, y1 - y0, len), at(off, (y0 + y1) / 2, mid), color, mat)
				end
			end

			-- the cornice round the ceiling
			if profile.style ~= PLAIN and walled(rect, side, r.top - SIDE_PROBE) then
				place(a, b, r.top - CORNICE_HEIGHT, r.top, CORNICE, CORNICE_COLOR, M.Plaster)
			end
			if flight[side] or not walled(rect, side, r.y + SIDE_PROBE) then
				continue
			end
			-- gaps: the doorways (with their architraves) and any window low enough to cut the dado
			local doorGaps: { { number } } = {}
			for _, d in r.doors do
				if d.side == side then
					table.insert(doorGaps, { d.at, d.width / 2 + ARCH_WIDTH + 2 * CLEAR })
				end
			end
			local lowGaps = table.clone(doorGaps)
			for _, w in plan.windows do
				local mine = w.room == r.id
					and (if alongX then w.axis == "X" else w.axis == "Z")
					and math.abs((if alongX then w.z else w.x) - edge) < T
				if mine and w.y0 - r.y < TILE_HEIGHT + SILL_OVER then
					table.insert(lowGaps, { if alongX then w.x else w.z, w.width / 2 + SILL_EAR + CLEAR })
				end
			end
			if profile.style == LIVING then
				for _, run in runs(a, b, lowGaps) do
					place(
						run[1],
						run[2],
						r.y,
						r.y + DADO_HEIGHT,
						LINING,
						profile.dado :: Color3,
						M.SmoothPlastic
					)
				end
				for _, run in runs(a, b, doorGaps) do
					place(run[1], run[2], r.y, r.y + SKIRT_HEIGHT, SKIRT_LIVING, WOOD, M.Wood)
				end
			elseif profile.style == TILED then
				for _, run in runs(a, b, lowGaps) do
					place(run[1], run[2], r.y, r.y + TILE_HEIGHT, LINING, TILE, M.SmoothPlastic)
				end
			else
				for _, run in runs(a, b, doorGaps) do
					place(run[1], run[2], r.y, r.y + SKIRT_HEIGHT, SKIRT_PLAIN, WOOD, M.Wood)
				end
			end
		end
	end

	-- architraves: both faces of a partition doorway, the inside face of an outer one
	local DH = Buildings.DoorHeight
	for _, d in plan.doors do
		local along = if d.axis == "X" then CFrame.identity else Kit.angles(0, 90, 0)
		local thick = if d.exterior then ARCH_PROUD else P + 2 * ARCH_PROUD
		local depth = if d.exterior then -d.outward * (T / 2 + ARCH_PROUD / 2) else 0
		-- local X runs along the wall, local Z through it (+z, or +x once turned): the same sense as `outward`
		local turnZ = depth
		local base = at(d.x, d.y, d.z) * along
		local reach = d.width / 2 + CLEAR + ARCH_WIDTH / 2
		local jamb = DH + CLEAR
		for _, side in { -1, 1 } do
			finished(
				Kit.block(
					parent,
					Vector3.new(ARCH_WIDTH, jamb, thick),
					base * CFrame.new(side * reach, jamb / 2, turnZ),
					WOOD,
					{
						material = M.Wood,
						collide = false,
					}
				)
			)
		end
		finished(
			Kit.block(
				parent,
				Vector3.new(d.width + 2 * (CLEAR + ARCH_WIDTH), ARCH_WIDTH, thick),
				base * CFrame.new(0, jamb + ARCH_WIDTH / 2, turnZ),
				WOOD,
				{ material = M.Wood, collide = false }
			)
		)
	end

	-- a board inside every window's sill
	for _, w in plan.windows do
		local along = if w.axis == "X" then CFrame.identity else Kit.angles(0, 90, 0)
		local depth = -w.outward * (T / 2 - SILL_INTO + SILL_DEPTH / 2)
		local turnZ = depth
		finished(
			Kit.block(
				parent,
				Vector3.new(w.width + 2 * SILL_EAR, SILL_THICK, SILL_DEPTH),
				at(w.x, 0, w.z) * along * CFrame.new(0, w.y0 + SILL_OVER - SILL_THICK / 2, turnZ),
				WOOD,
				{ material = M.Wood, collide = false }
			)
		)
	end
end

return table.freeze(InteriorFinish)
