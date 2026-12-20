local Config = require(Shared.Config.Telemetry)
local Telemetry = require(Shared.Logic.Telemetry)

describe("Telemetry vocabulary", function()
	it("keeps every event under Roblox's field-combination limit", function()
		for name in Config.Events do
			expect(Telemetry.combinations(name)).toBeLessThan(Config.MaxCombinations)
		end
	end)

	it("declares every design step 0 event and the A.4 additions", function()
		for _, name in
			{
				"run_started",
				"run_joined",
				"stop_resolved",
				"stop_archetype",
				"stop_timing",
				"player_stop_resolved",
				"player_eliminated",
				"tell_exposure",
				"tell_cohort",
				"grasp",
				"grasp_shortfall",
				"run_ended",
				"run_progress",
				"player_run_outcome",
				"player_progress",
				"again_pressed",
				"session_ended",
				"quit_after_outcome",
				"first_session_timing",
				"client_fps",
				"client_fps_low",
				"client_memory",
				"client_load",
				"cohort_assigned",
				"invite_prompted",
				"save_failed",
				"stop_cues",
				"loot_to_board",
				"stop_supply",
			}
		do
			expect(Config.Events[name] ~= nil).toBe(true)
		end
	end)

	it("names a real vocabulary for every used slot, and freezes it", function()
		for _, def in Config.Events do
			expect(#def.fields).toBe(3)
			for _, vocab in def.fields do
				if vocab then
					local values = (Config.Vocab :: any)[vocab]
					expect(values ~= nil).toBe(true)
					expect(table.isfrozen(values)).toBe(true)
				end
			end
		end
	end)

	it("puts runTier on run_started and route length on run_progress", function()
		expect(Config.Events.run_started.fields[2]).toBe("RunTier")
		expect(Config.Events.run_progress.fields[3]).toBe("RouteLength")
	end)
end)

describe("Telemetry health and visit numbers", function()
	it("counts a first visit from the hall join, within limits", function()
		expect(Telemetry.visitOffset(1000, 1090, 1800)).toBe(90)
		expect(Telemetry.visitOffset(nil, 1090, 1800)).toBe(0)
		expect(Telemetry.visitOffset(1090, 1090, 1800)).toBe(0)
		expect(Telemetry.visitOffset(1000, 4000, 1800)).toBe(0)
		expect(Telemetry.visitOffset(5000, 1000, 1800)).toBe(0)
	end)

	it("buckets health readings on their edges", function()
		expect(Telemetry.fps(29.9)).toBe("25-30")
		expect(Telemetry.fps(30)).toBe("30-45")
		expect(Telemetry.fps(0)).toBe("<15")
		expect(Telemetry.fps(120)).toBe("58+")
		expect(Telemetry.memory(1999)).toBe("1600-2200")
		expect(Telemetry.load(61)).toBe("60+")
	end)

	it("sends only vocabulary fields from every phase", function()
		for _, phase in Config.Vocab.Phase do
			local scene = Telemetry.scene(phase)
			expect((Telemetry.check("client_fps", { Telemetry.fps(30), "phone", scene }))).toBe(true)
			expect((Telemetry.check("client_memory", { Telemetry.memory(900), "phone", scene }))).toBe(true)
		end
		expect(Telemetry.scene("Countdown")).toBe("hall")
		expect(Telemetry.scene("LastCall")).toBe("stop")
		expect(Telemetry.scene("Cruise")).toBe("train")
		expect((Telemetry.check("client_load", { Telemetry.load(12), "phone", "car" }))).toBe(true)
	end)
end)

describe("Telemetry.check", function()
	it("accepts fields from the vocabulary", function()
		expect((Telemetry.check("run_started", { "4", "1", "0" }))).toBe(true)
		expect((Telemetry.check("player_eliminated", { "Taken", "3", "Crawler" }))).toBe(true)
	end)

	it("accepts the journey and exit signals sent to both analytics sinks", function()
		expect((Telemetry.check("boarding_progress", { "start_accepted", "tablet", "hall" }))).toBe(true)
		expect((Telemetry.check("train_transfer", { "init_failed", "car" }))).toBe(true)
		expect((Telemetry.check("first_stop_progress", { "back_aboard", "phone", "first_run" }))).toBe(true)
		expect((Telemetry.check("run_card_action", { "again_tap_early", "desktop", "returning" }))).toBe(true)
		expect((Telemetry.check("tutorial_choice", { "skipped", "phone" }))).toBe(true)
		expect((Telemetry.check("session_exit_reason", { "Unknown", "Dwell", "unknown" }))).toBe(true)
		expect((Telemetry.check("session_exit_reason", { "voluntary", "Dwell", "phone" }))).toBe(false)
	end)

	it("rejects unknown events, values outside the list and missing fields", function()
		expect((Telemetry.check("run_begun", { "4", "1", "0" }))).toBe(false)
		expect((Telemetry.check("run_started", { "5", "1", "0" }))).toBe(false)
		expect((Telemetry.check("player_eliminated", { "Eaten", "3", "none" }))).toBe(false)
		expect((Telemetry.check("stop_resolved", { "2", "cleared" }))).toBe(false)
	end)

	it("checks funnel steps by position and name", function()
		expect((Telemetry.checkFunnel("onboarding", 1, "joined"))).toBe(true)
		expect((Telemetry.checkFunnel("onboarding", 2, "first_off_train"))).toBe(false)
		expect((Telemetry.checkFunnel("replay", 2, "second_run_started"))).toBe(true)
		expect((Telemetry.checkFunnel("nope", 1, "joined"))).toBe(false)
	end)

	it("checks each tutorial funnel step in order and keeps skipping outside the funnel", function()
		local steps = {
			"welcome_shown",
			"ride_along",
			"leak_sealed",
			"stepped_off",
			"tip_Loot",
			"tip_Light",
			"tip_Edge",
			"bell_rung",
			"finished",
		}
		for step, name in steps do
			expect((Telemetry.checkFunnel("tutorial", step, name))).toBe(true)
		end
		expect((Telemetry.checkFunnel("tutorial", 2, "tutorial_skipped"))).toBe(false)
		expect((Telemetry.checkFunnel("tutorial", 8, "finished"))).toBe(false)
	end)
end)

describe("Telemetry buckets", function()
	it("splits run minutes at 20, 30, 40 and 50, edges going up", function()
		expect(Telemetry.runDuration(0)).toBe("<20")
		expect(Telemetry.runDuration(19.99)).toBe("<20")
		expect(Telemetry.runDuration(20)).toBe("20-30")
		expect(Telemetry.runDuration(39.5)).toBe("30-40")
		expect(Telemetry.runDuration(40)).toBe("40-50")
		expect(Telemetry.runDuration(50)).toBe("50+")
	end)

	it("splits doors-open seconds at 90, 150 and 210", function()
		expect(Telemetry.doorsOpen(89.9)).toBe("<90")
		expect(Telemetry.doorsOpen(90)).toBe("90-150")
		expect(Telemetry.doorsOpen(150)).toBe("150-210")
		expect(Telemetry.doorsOpen(210)).toBe("210+")
	end)

	it("keeps a zero tell apart from a short one", function()
		expect(Telemetry.tell(0)).toBe("0")
		expect(Telemetry.tell(0.01)).toBe("0-1.5")
		expect(Telemetry.tell(1.5)).toBe("1.5-3")
		expect(Telemetry.tell(3)).toBe("3+")
	end)

	it("buckets seconds left and crewmates near", function()
		expect(Telemetry.secondsLeft(0.5)).toBe("<1")
		expect(Telemetry.secondsLeft(1)).toBe("1-2")
		expect(Telemetry.secondsLeft(2)).toBe("2+")
		expect(Telemetry.crewNear(0)).toBe("0")
		expect(Telemetry.crewNear(1)).toBe("1")
		expect(Telemetry.crewNear(3)).toBe("2+")
	end)

	it("never invents a stop number", function()
		expect(Telemetry.stop(nil)).toBe("pre")
		expect(Telemetry.stop(0)).toBe("pre")
		expect(Telemetry.stop(3)).toBe("3")
		expect(Telemetry.stop(11, 10)).toBe("10")
		expect(table.find(Config.Vocab.Stop, "between") ~= nil).toBe(true)
		expect(table.find(Config.Vocab.Stop, "village") ~= nil).toBe(true)
	end)

	it("puts every bucket output in its vocabulary", function()
		for _, minutes in { 0, 25, 35, 45, 90 } do
			expect(table.find(Config.Vocab.RunDuration, Telemetry.runDuration(minutes)) ~= nil).toBe(true)
		end
		for _, seconds in { 0, 0.4, 2, 9 } do
			expect(table.find(Config.Vocab.TellBucket, Telemetry.tell(seconds)) ~= nil).toBe(true)
		end
		for n = 0, 12 do
			expect(table.find(Config.Vocab.Stop, Telemetry.stop(n)) ~= nil).toBe(true)
		end
	end)
end)

describe("Telemetry device", function()
	local base = { touch = false, keyboard = false, mouse = false, gamepad = false, tenFoot = false }

	local function with(changes: { [string]: any }): any
		local input = table.clone(base) :: any
		for key, value in changes do
			input[key] = value
		end
		return input
	end

	it("reads phones, tablets, desktops and consoles", function()
		expect(Telemetry.classify(with({ touch = true, shortSide = 390 }))).toBe("phone")
		expect(Telemetry.classify(with({ touch = true, shortSide = 820 }))).toBe("tablet")
		expect(Telemetry.classify(with({ keyboard = true, mouse = true }))).toBe("desktop")
		expect(Telemetry.classify(with({ touch = true, keyboard = true, shortSide = 390 }))).toBe("phone")
		expect(Telemetry.classify(with({ touch = true, keyboard = true, mouse = true }))).toBe("desktop")
		expect(Telemetry.classify(with({ tenFoot = true, gamepad = true }))).toBe("console")
		expect(Telemetry.classify(base)).toBe("unknown")
	end)

	it("validates a client's report against the list", function()
		expect(Telemetry.device("phone")).toBe("phone")
		expect(Telemetry.device("toaster")).toBe("unknown")
		expect(Telemetry.device(nil)).toBe("unknown")
		expect(Telemetry.device(7)).toBe("unknown")
	end)
end)

describe("First session", function()
	it("counts a new player in the hall, then in their first car server", function()
		expect(Telemetry.firstSession(0, 0, false)).toBe(true)
		expect(Telemetry.firstSession(1, 0, true)).toBe(true)
	end)

	it("counts a car server that sees no earlier hall visit", function()
		expect(Telemetry.firstSession(0, 0, true)).toBe(true)
	end)

	it("drops a hall return, a later car server and anyone with a run", function()
		expect(Telemetry.firstSession(1, 0, false)).toBe(false)
		expect(Telemetry.firstSession(2, 0, true)).toBe(false)
		expect(Telemetry.firstSession(0, 1, false)).toBe(false)
		expect(Telemetry.firstSession(1, 1, true)).toBe(false)
	end)
end)

describe("Feature use", function()
	local Remotes = require(Shared.Net.Remotes)

	it("declares feature_use, feature_first and came_back", function()
		for _, name in { "feature_use", "feature_first", "came_back" } do
			expect(Config.Events[name] ~= nil).toBe(true)
		end
		local ok = Telemetry.check("feature_use", { "quest", "accepted", "phone" })
		expect(ok).toBe(true)
		expect((Telemetry.check("feature_use", { "jetpack", "used", "phone" }))).toBe(false)
		expect((Telemetry.check("came_back", { "seat", "yes", "1" }))).toBe(true)
	end)

	it("lets the client report only listed features, with listed actions and valid ids", function()
		local def = Remotes.List.FeatureSeen
		expect(def.direction).toBe("ToServer")
		for feature, action in Config.ClientFeatures do
			expect(table.find(Config.Vocab.Feature, feature) ~= nil).toBe(true)
			expect(table.find(Config.Vocab.FeatureAction, action) ~= nil).toBe(true)
			expect(Remotes.validate(def, feature)).toBe(true)
		end
		expect(Remotes.validate(def, "not a feature!")).toBe(false)
	end)

	it("buckets days since the first visit and the return gap", function()
		expect(Telemetry.day(86399)).toBe(0)
		expect(Telemetry.day(86400)).toBe(1)
		expect(Telemetry.sinceFirstVisit(0)).toBe("0")
		expect(Telemetry.sinceFirstVisit(1)).toBe("1-6")
		expect(Telemetry.sinceFirstVisit(6)).toBe("1-6")
		expect(Telemetry.sinceFirstVisit(7)).toBe("7+")
		expect(Telemetry.returnGap(1)).toBe("1")
		expect(Telemetry.returnGap(2)).toBe("2-6")
		expect(Telemetry.returnGap(30)).toBe("7+")
	end)
end)
