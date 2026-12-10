--!strict
--[[
	Where the run's haul lies on the saloon tables (Config/HaulTable). Pure: no instances.

	  pieces     run.log + config -> the pieces to show, in stop order (oldest first), each stop
	             giving its valuables (the very ones banked), then its relics (the very ones banked when the log names them; picked from
	             Relics by the stop when it only counts them), then its parts (one per PartsEach), then one coal lump or sack,
	             at most PerStop a stop, and the whole list cut to the cap (oldest kept)
	  slots      config + run seed -> every free cell on the tables, tables in order, the cells of
	             each table in a seeded order (the same run always lays out the same way)
	  footprint  an item id -> the radius of its model's ground footprint at scale 1
	  layout     run.log + config + seed + quality -> one placement per piece: item, train-space
	             x/z on a table top, yaw, scale. Piece i always takes slot i, so a new stop adds
	             pieces and never moves the ones already down.
]]

local Shared = script.Parent.Parent
local Items = require(Shared.Config.Items)

local HaulTable = {}

export type Rect = { x0: number, x1: number, z0: number, z1: number }
export type Config = {
	Enabled: boolean,
	TopY: number,
	Tables: { Rect },
	Cell: number,
	Scale: number,
	Cap: { Quality: number, Performance: number },
	PerStop: number,
	PartsEach: number,
	SackAt: number,
	Relics: { string },
	Parts: { string },
	Lump: string,
	Sack: string,
}
export type Haul = {
	coal: number,
	parts: number,
	relics: number,
	downs: number?,
	relicIds: { string }?,
	valuableIds: { string }?,
}
export type Entry = { stop: number, haul: Haul? }
export type Piece = { key: string, item: string, stop: number }
export type Slot = { x: number, z: number }
export type Placement = {
	key: string,
	item: string,
	stop: number,
	x: number,
	z: number,
	yaw: number, -- degrees about the table's up axis
	scale: number,
}

local MARGIN = 0.03 -- studs kept clear between a piece's footprint and its cell's edge

-- A small integer hash: the same inputs always give the same number in [0, 2^32).
local function hash(...: number): number
	local h = 2166136261
	for _, n in { ... } do
		h = bit32.bxor(h, bit32.band(math.floor(n), 0xFFFFFFFF))
		h = (h * 16777619) % 4294967296
		h = bit32.bxor(h, bit32.rshift(h, 15))
	end
	return h
end

-- The same hash as a fraction in [0, 1).
local function unit(...: number): number
	return hash(...) / 4294967296
end

local function pick(list: { string }, ...: number): string
	return list[hash(...) % #list + 1]
end

function HaulTable.pieces(log: { Entry }?, config: Config, cap: number): { Piece }
	local out: { Piece } = {}
	if log == nil then
		return out
	end
	for _, entry in log do
		local h = entry.haul
		if h ~= nil then
			local stopPieces: { string } = {}
			-- the valuables first: the stop's prize, the very ones banked
			local worth: { string } = h.valuableIds or {}
			for _, id in worth do
				if Items[id] then
					table.insert(stopPieces, id)
				end
			end
			local named = h.relicIds
			if named and #named > 0 then
				for _, id in named do
					if Items[id] then
						table.insert(stopPieces, id)
					end
				end
			else
				for k = 1, math.max(h.relics, 0) do
					table.insert(stopPieces, pick(config.Relics, entry.stop, 1, k))
				end
			end
			for k = 1, math.ceil(math.max(h.parts, 0) / config.PartsEach) do
				table.insert(stopPieces, pick(config.Parts, entry.stop, 2, k))
			end
			if h.coal >= config.SackAt then
				table.insert(stopPieces, config.Sack)
			elseif h.coal > 0 then
				table.insert(stopPieces, config.Lump)
			end
			for k = 1, math.min(#stopPieces, config.PerStop) do
				if #out >= cap then
					return out
				end
				table.insert(out, { key = `{entry.stop}:{k}`, item = stopPieces[k], stop = entry.stop })
			end
		end
	end
	return out
end

function HaulTable.slots(config: Config, seed: number): { Slot }
	local out: { Slot } = {}
	for t, rect in config.Tables do
		local cols = math.floor((rect.x1 - rect.x0) / config.Cell + 1e-6)
		local rows = math.floor((rect.z1 - rect.z0) / config.Cell + 1e-6)
		-- the grid centred in the rect
		local left = rect.x0 + ((rect.x1 - rect.x0) - cols * config.Cell) / 2 + config.Cell / 2
		local near = rect.z0 + ((rect.z1 - rect.z0) - rows * config.Cell) / 2 + config.Cell / 2
		local cells: { { slot: Slot, order: number } } = {}
		for c = 0, cols - 1 do
			for r = 0, rows - 1 do
				table.insert(cells, {
					slot = { x = left + c * config.Cell, z = near + r * config.Cell },
					order = hash(seed, t, c, r),
				})
			end
		end
		table.sort(cells, function(a, b)
			return a.order < b.order
		end)
		for _, cell in cells do
			table.insert(out, cell.slot)
		end
	end
	return out
end

function HaulTable.footprint(itemId: string): number
	local def = Items[itemId]
	assert(def, `unknown item {itemId}`)
	local radius = 0
	for _, prim in def.model do
		local offset = prim.offset or { 0, 0, 0 }
		-- any rotation can turn a part's longest side flat, so take its full half-diagonal
		local half = math.sqrt(prim.size[1] ^ 2 + prim.size[2] ^ 2 + prim.size[3] ^ 2) / 2
		radius = math.max(radius, math.sqrt(offset[1] ^ 2 + offset[3] ^ 2) + half)
	end
	return radius
end

function HaulTable.cap(config: Config, quality: string?): number
	return if quality == "Performance" then config.Cap.Performance else config.Cap.Quality
end

function HaulTable.layout(log: { Entry }?, config: Config, seed: number, quality: string?): { Placement }
	local slots = HaulTable.slots(config, seed)
	local pieces = HaulTable.pieces(log, config, math.min(HaulTable.cap(config, quality), #slots))
	local out: { Placement } = {}
	local room = config.Cell / 2 - MARGIN
	for i, piece in pieces do
		local slot = slots[i]
		local reach = HaulTable.footprint(piece.item)
		local scale = math.min(config.Scale, room / reach)
		-- a little play inside the cell, never past its edge
		local play = math.max(room - reach * scale, 0)
		local angle = unit(seed, piece.stop, i, 7) * math.pi * 2
		local distance = unit(seed, piece.stop, i, 11) * play
		table.insert(out, {
			key = piece.key,
			item = piece.item,
			stop = piece.stop,
			x = slot.x + math.cos(angle) * distance,
			z = slot.z + math.sin(angle) * distance,
			yaw = math.floor(unit(seed, piece.stop, i, 13) * 360),
			scale = scale,
		})
	end
	return out
end

return table.freeze(HaulTable)
