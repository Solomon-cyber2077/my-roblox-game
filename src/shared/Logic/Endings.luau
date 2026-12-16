--!strict
--[[
	How a line's end is recorded (Config/Endings). Pure.

	  countsAsVictory(route)     whether a line's end is entered as a victory (the First Line's is not:
	                             it is stats.firstLines, so Last Stop Gold stays with the 5 and 10)
]]

local EndingLogic = {}

function EndingLogic.countsAsVictory(route: string?): boolean
	return route ~= "First"
end

return table.freeze(EndingLogic)
