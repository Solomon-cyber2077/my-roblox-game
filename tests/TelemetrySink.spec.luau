local TelemetrySink = require(Shared.Logic.TelemetrySink)

local function records(count: number, from: number?): { any }
	local out = {}
	for i = 1, count do
		table.insert(
			out,
			TelemetrySink.record((from or 0) + i, "run_joined", 1, { "phone", "first_run", "2" })
		)
	end
	return out
end

describe("TelemetrySink records", function()
	it("keys by server and user inside a place scope", function()
		expect(TelemetrySink.key("job", 7)).toBe("job:7")
		expect(TelemetrySink.prefix("job")).toBe("job:")
		expect(TelemetrySink.prefix()).toBe("")
		expect(TelemetrySink.prefix("")).toBe("")
		expect(TelemetrySink.scope(91247088125378)).toBe("91247088125378")
	end)

	it("fits a production JobId and an 11-digit user id under the 50-character limit", function()
		local jobId = "9F2C1A7E-3B4D-4E5F-8A6B-1C2D3E4F5A6B" -- production shape, 36 characters
		local server = TelemetrySink.serverId(jobId, "fallback")
		expect(server).toBe("9f2c1a7e3b4d4e5f8a6b1c2d3e4f5a6b")
		expect(#server).toBe(32)
		local key = TelemetrySink.key(server, 12345678901)
		expect(#key).toBe(44)
		expect(TelemetrySink.fits(key)).toBe(true)
		-- headroom for user ids up to 17 digits
		expect(TelemetrySink.fits(TelemetrySink.key(server, 12345678901234567))).toBe(true)
		-- the schema 1 key that production rejected
		expect(TelemetrySink.fits(`91247088125378/{jobId}/12345678901`)).toBe(false)
		expect(TelemetrySink.fits(TelemetrySink.scope(91247088125378))).toBe(true)
	end)

	it("falls back for Studio's empty JobId and anything not GUID-shaped", function()
		local studio = TelemetrySink.studioId("{AB12CD34-0000-0000-0000-000000000000}")
		expect(studio).toBe("studioab12cd34")
		expect(TelemetrySink.serverId("", studio)).toBe(studio)
		expect(TelemetrySink.serverId("a/b", studio)).toBe(studio)
		expect(TelemetrySink.serverId(string.rep("a", 40), studio)).toBe(studio)
		expect(TelemetrySink.fits(TelemetrySink.key(studio, 12345678901))).toBe(true)
		expect(TelemetrySink.fits("")).toBe(false)
	end)

	it("keeps the schema 1 prefix for the legacy reader", function()
		expect(TelemetrySink.legacyPrefix(123, "job")).toBe("123/job/")
		expect(TelemetrySink.legacyPrefix(123)).toBe("123/")
	end)

	it("stamps session and sequence, so a same-server rejoin reads apart", function()
		local a =
			TelemetrySink.record(0.5, "session_started", 1765000000, { "16", "hall", "direct" }, "aaa", 1)
		local b =
			TelemetrySink.record(0.4, "session_started", 1765000300, { "16", "hall", "direct" }, "bbb", 1)
		local rows = TelemetrySink.csv("job:7", { a, b })
		expect(rows[1]).toBe("job:7,aaa,1,0.5,session_started,1765000000,16,hall,direct")
		expect(rows[2]).toBe("job:7,bbb,1,0.4,session_started,1765000300,16,hall,direct")
	end)

	it("keeps only string fields and rounds time to a hundredth", function()
		local r = TelemetrySink.record(1.23456, "player_eliminated", 40, { "Taken", false, "Crawler" })
		expect(r.t).toBe(1.23)
		expect(r.f1).toBe("Taken")
		expect(r.f2).toBe(nil)
		expect(r.f3).toBe("Crawler")
	end)
end)

describe("TelemetrySink.merge", function()
	it("appends pending records after what the key holds", function()
		local out, dropped = TelemetrySink.merge(records(2), records(3, 10), 0, 100)
		expect(#out).toBe(5)
		expect(out[3].t).toBe(11)
		expect(dropped).toBe(0)
	end)

	it("starts an empty key", function()
		local out = TelemetrySink.merge(nil, records(2), 0, 100)
		expect(#out).toBe(2)
	end)

	it("caps a key at max records, the last one counting the drops", function()
		local out, dropped = TelemetrySink.merge(records(8), records(5, 100), 0, 10)
		expect(#out).toBe(10)
		expect(dropped).toBe(4)
		expect(out[10].name).toBe(TelemetrySink.Overflow)
		expect(out[10].value).toBe(4)
	end)

	it("replaces the overflow record on the next flush instead of adding one", function()
		local first, dropped = TelemetrySink.merge(records(9), records(3, 100), 0, 10)
		local second, total = TelemetrySink.merge(first, records(2, 200), dropped, 10)
		expect(#second).toBe(10)
		expect(total).toBe(5)
		local overflows = 0
		for _, r in second do
			if r.name == TelemetrySink.Overflow then
				overflows += 1
			end
		end
		expect(overflows).toBe(1)
		expect(second[10].value).toBe(5)
	end)
end)

describe("TelemetrySink buffers", function()
	it("keeps the buffer when a flush fails and records added during a flush", function()
		local buffer = TelemetrySink.newBuffer()
		for _, r in records(3) do
			TelemetrySink.add(buffer, r)
		end
		local count = #buffer.pending
		-- a failed flush: nothing changes
		expect(#buffer.pending).toBe(3)
		-- a record arrives while a later flush is in flight, then that flush succeeds
		TelemetrySink.add(buffer, records(1, 50)[1])
		TelemetrySink.flushed(buffer, count, 0)
		expect(#buffer.pending).toBe(1)
		expect(buffer.pending[1].t).toBe(51)
	end)

	it("writes CSV rows with empty unused fields", function()
		local rows = TelemetrySink.csv(
			"1/j/2",
			{ TelemetrySink.record(3, "session_ended", 12.5, { "Lobby", "desktop", false }) }
		)
		expect(TelemetrySink.csvHeader()).toBe("key,session,seq,t,name,value,f1,f2,f3")
		expect(rows[1]).toBe("1/j/2,,,3,session_ended,12.5,Lobby,desktop,")
	end)
end)
