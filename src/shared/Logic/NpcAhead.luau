--!strict
--[[
	"Ahead" errands (Config/NpcQuests kind Ahead): each cruise the resident asks for a haul from the
	stop the crew just chose at the junction. Pure: NpcService holds the run state and calls these.

	The ask is the destination's strongest haul kind, read off its loot weights (Config/Stations
	`loot`): coal, parts or relics. Tools never count: they stay in the bag and are never banked, so
	nothing measures them. Ties go to the first kind in KINDS. A sealed (mystery) destination has no
	ask (`kind = "sealed"`): the resident can't know what is down that line.

	One leg, in order:
	  turn    Cruise: the leg's ask is set (the last leg's ask, met or not, is dropped)
	  open    Dwell at that stop: from now on what the crew banks counts toward it
	  record  every deposit receipt while open adds its coal, parts or relics
	  met     the want is reached: the tracker says to tell the resident (rq.found)
	  hand    talking to the resident while met hands it in, once a leg
	The count of hand-ins a quest needs is its `count`; a standing quest (no count) is never done.
]]

local Stations = require(script.Parent.Parent.Config.Stations)

export type Kind = "coal" | "parts" | "relic"

export type Leg = {
	ask: string?, -- a Kind, "sealed", or nil before the first cruise
	station: string?, -- the destination's name, for the tracker
	leg: number?, -- the stop the ask is for
	open: boolean, -- the crew has docked at that stop: deposits count
	brought: number,
	found: boolean, -- the want is met
	handed: boolean, -- handed in this leg
	delivered: number, -- hand-ins this run
}

export type Receipt = { coal: number, parts: number, relics: number }

local NpcAhead = {}

NpcAhead.KINDS = table.freeze({ "coal", "parts", "relic" } :: { Kind })

local RECEIPT_FIELD = table.freeze({ coal = "coal", parts = "parts", relic = "relics" })

-- The kind a destination is asked for: its heaviest loot weight among KINDS, or "sealed".
function NpcAhead.kindFor(archetype: string?, sealed: boolean?): string?
	if sealed then
		return "sealed"
	end
	local arch = if archetype then Stations.List[archetype] else nil
	if arch == nil then
		return nil
	end
	local best: string?, weight = nil, 0
	for _, kind in NpcAhead.KINDS do
		local w = (arch.loot :: any)[kind] or 0
		if w > weight then
			best, weight = kind, w
		end
	end
	return best
end

function NpcAhead.newLeg(): Leg
	return { open = false, brought = 0, found = false, handed = false, delivered = 0 }
end

-- A new cruise: the ask for the stop ahead. Keeps the run's hand-in count.
function NpcAhead.turn(leg: Leg, kind: string?, station: string?, stop: number): Leg
	leg.ask = kind
	leg.station = station
	leg.leg = stop
	leg.open = false
	leg.brought = 0
	leg.found = false
	leg.handed = false
	return leg
end

-- Docked: deposits start counting once the crew is at the stop the ask is for.
function NpcAhead.open(leg: Leg, stop: number): boolean
	if leg.leg == stop and RECEIPT_FIELD[leg.ask or ""] ~= nil and not leg.handed then
		leg.open = true
	end
	return leg.open
end

-- Adds a deposit to the leg. Returns true when the receipt changed whether the want is met.
function NpcAhead.record(leg: Leg, receipt: Receipt, want: number): boolean
	local field = RECEIPT_FIELD[leg.ask or ""]
	if not leg.open or field == nil or leg.handed then
		return false
	end
	leg.brought += math.max((receipt :: any)[field] or 0, 0)
	local met = leg.brought >= want
	if met ~= leg.found then
		leg.found = met
		return true
	end
	return false
end

function NpcAhead.canHand(leg: Leg): boolean
	return leg.found and not leg.handed
end

-- Hands the leg in. Returns true when this hand-in finishes a quest of `count` hand-ins.
function NpcAhead.hand(leg: Leg, count: number?): boolean
	if not NpcAhead.canHand(leg) then
		return false
	end
	leg.handed = true
	leg.open = false
	leg.delivered += 1
	return count ~= nil and leg.delivered >= count
end

return NpcAhead
