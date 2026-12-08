--!strict
-- The Supplies decisions (Config/Supplies), kept pure for the tests.

local Supplies = require(script.Parent.Parent.Config.Supplies)

local Logic = {}

-- What the hall prompt does to a reservation: packs the offered supply, or clears it.
function Logic.toggle(current: string?): string?
	if current ~= nil then
		return nil
	end
	return Supplies.Offered
end

-- What the run server does with a reservation at the player's first spawn:
--   "None"     nothing reserved (or the feature is off)
--   "Unknown"  the reserved id is no longer offered
--   "NoBrass"  not enough Brass: nothing charged
--   "Ok"       charge `supply.brass` and give `supply.item`
function Logic.settle(enabled: boolean, reserved: string?, brass: number): (string, Supplies.Supply?)
	if not enabled or reserved == nil then
		return "None", nil
	end
	local supply = Supplies.Items[reserved]
	if supply == nil then
		return "Unknown", nil
	end
	if brass < supply.brass then
		return "NoBrass", supply
	end
	return "Ok", supply
end

return table.freeze(Logic)
