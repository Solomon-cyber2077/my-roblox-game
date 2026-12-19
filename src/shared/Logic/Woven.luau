--!strict
--[[
	Woven stops (Config/Woven): which layout a visit to a stop gets, and which station remake parts are on
	for a layout. Pure.
]]

local Shared = script.Parent.Parent
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local WovenConfig = require(Shared.Config.Woven)

local Woven = {}

-- The layout for a visit to `archetype` at stop `stop`: its woven twin whenever it is one of the half
-- replaced (cfg.Bases), else the stop itself. Fixed, not a coin: a replaced stop's old layout is out of
-- rotation. `seed` is kept for the callers; `config` stands in for Config/Woven in tests.
function Woven.pick(_seed: number, stop: number, archetype: string, config: any?): string
	local cfg = config or WovenConfig
	if not cfg.Enabled or stop < cfg.MinStop then
		return archetype
	end
	local twin = archetype .. cfg.Suffix
	local arch = Stations.List[twin]
	if not (arch and arch.base == archetype and table.find(cfg.Bases, archetype)) then
		return archetype
	end
	return twin
end

-- Which half of the split the layout `id` belongs to, for telemetry: "woven" (a twin),
-- "old" (a stop in the rotation, kept old), or nil when the split is off or the stop is
-- neither (a village, the tutorial). Also returns the base stop's id.
function Woven.group(id: string, config: any?): (string?, string)
	local cfg = config or WovenConfig
	local base = Stations.baseOf(id)
	if not cfg.Enabled or id == "Tutorial" then
		return nil, base -- the tutorial's stop is laid out woven but is neither half of the split
	end
	if Stations.isTwin(id) then
		return "woven", base
	end
	local arch = Stations.List[id]
	if arch and arch.weight > 0 and table.find(Stations.Order, id) and not table.find(cfg.Bases, id) then
		return "old", base
	end
	return nil, base
end

-- Whether the station remake's `part` is on for the layout `id` (a twin adds WovenConfig.Parts and
-- takes the remake's switches from its base). `remake` (optional) overrides the parts, as in LayoutGen.
function Woven.part(id: string, part: string, remake: { [string]: boolean }?): boolean
	if remake then
		return remake[part] == true
	end
	local cfg = Tuning.StationRemake
	if not (cfg.Enabled and cfg.Archetypes[Stations.baseOf(id)] == true) then
		return false
	end
	return cfg.Parts[part] == true or (Stations.isTwin(id) and WovenConfig.Parts[part] == true)
end

return Woven
