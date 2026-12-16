--!strict
--[[
	Downed (docs/direction/2026-10-29-downed-sol-final-pass.md, numbers from docs/direction/2026-10-30-downed-direction.md): when a lethal Hollow
	hold runs out on someone with an arm left, the crew gets one readable chance to tear them free while the Hollow
	drags them away. Every value is a starting candidate for the simulator (`lune run downed`), not a measurement.

	Enabled is the feature flag. It stays false whatever the checks say until the owner turns it on, and it needs
	Config/Injury.Enabled too (the rescue tears an arm).
]]

return table.freeze({
	Enabled = false,

	BleedSeconds = 20, -- one fixed deadline from entry; never extended, never paused
	BleedCandidates = table.freeze({ 15, 20, 25 }), -- swept by `lune run downed`

	-- movement (studs a second, absolute: not shares of a walk speed)
	DragSpeed = 4, -- the assigned Hollow pulls the victim away from the train this fast at most
	CrawlSpeed = 3, -- the victim crawling against it: full opposition leaves ~1 stud a second of drag
	MissDragMult = 1.1, -- after a missed rescue the Hollow pulls harder (4.4 studs a second), for the rest of the session

	-- easier than the ordinary rescue (Config/Injury.Rescue): the victim's life rides on one crewmate's thumb
	Rescue = table.freeze({
		Beats = table.freeze({ 0.8, 1.6 }),
		Window = 0.25,
		CompensationMax = 0.15,
		Length = 2.0, -- the last beat's window plus CompensationMax, so a laggy press on it still lands
	}),
	-- a miss reopens the slot once, for anyone, if at least this much bleed is left. A second retry for a lone rescuer
	-- was tried (2026-12-14) and changed nothing: in 428 simulated entries no pull failed on a beat; every loss was
	-- nobody arriving in time
	RetryFloor = 4,

	-- a successful rescue, on both of them; does not stack
	Adrenaline = table.freeze({ Seconds = 15, SpeedMult = 1.15, StaminaRegenMult = 1.5 }),

	-- each kind's face-down grab (Config/Grabs), so the Hollow's hands meet the body as the audit checks them
	DragGrab = table.freeze({ Stalker = "Drag", Crawler = "Latch", Brute = "Slam" }),
	Settle = 0.45, -- seconds the Hollow takes to throw the body down and turn for the fog

	-- the victim's view, in studs from the body: behind the head's line, off to one side, above, and looking past
	-- the head toward the train; Ease is how fast it settles
	Camera = table.freeze({ Back = 1.5, Side = 6, Up = 7, Ahead = 4, Ease = 3 }),

	-- how the crew finds them
	Beacon = table.freeze({ Color = table.freeze({ 235, 240, 245 }), Pulse = 0.8 }), -- bone white: amber means the train
	Heartbeat = table.freeze({ Bpm = 60, Radius = 50 }),
})
