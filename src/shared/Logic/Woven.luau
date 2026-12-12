--!strict
--[[
	Woven stops (Config/Woven): which layout a visit to a stop gets, and which station remake parts are on
	for a layout. Pure.
]]

local Shared = script.Parent.Parent
local Rng = require(Shared.Util.Rng)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local WovenConfig = require(Shared.Config.Woven)

local Woven = {}

-- The layout for a visit to `archetype` at stop `stop` of the run with `seed`: its woven twin
-- WovenConfig.Share of the time (a coin of its own per run and stop), else the stop itself.
-- `config` stands in for Config/Woven in tests.
function Woven.pick(seed: number, stop: number, archetype: string, config: any?): string
	local cfg = config or WovenConfig
	if not cfg.Enabled or stop < cfg.MinStop then
		return archetype
	end
	local twin = archetype .. cfg.Suffix
	local arch = Stations.List[twin]
	if not (arch and arch.base == archetype) then
		return archetype
	end
	local roll = Rng.new(Rng.derive(seed, "woven", stop)):next()
	return if roll < cfg.Share then twin else archetype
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
