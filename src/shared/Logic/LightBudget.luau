--!strict
--[[
	Which of a stop's lamps stay lit on a phone (Controllers/StationVisualsController under the
	Performance setting): the `cap` nearest the camera, and every one within `always` studs however
	many that is, so the pool of light around the crew never goes dark.
]]

local LightBudget = {}

-- `distances[i]` is lamp i's distance from the camera; returns the set of lamps to keep lit.
function LightBudget.keep(distances: { number }, cap: number, always: number): { [number]: boolean }
	local order: { number } = {}
	for i in distances do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		return distances[a] < distances[b]
	end)
	local keep: { [number]: boolean } = {}
	for rank, i in order do
		if rank <= cap or distances[i] <= always then
			keep[i] = true
		end
	end
	return keep
end

-- Which lamps cast shadows under Quality (Tuning.StationLook.Tiers): the `cap` nearest the camera that
-- are within `reach` studs. Returns the set of lamps (by index) that cast them.
function LightBudget.shadowed(distances: { number }, cap: number, reach: number): { [number]: boolean }
	local near: { number } = {}
	for i, d in distances do
		if d <= reach then
			near[i] = d
		else
			near[i] = math.huge
		end
	end
	local out: { [number]: boolean } = {}
	for i in LightBudget.keep(near, cap, -1) do
		if near[i] <= reach then
			out[i] = true
		end
	end
	return out
end

return table.freeze(LightBudget)
