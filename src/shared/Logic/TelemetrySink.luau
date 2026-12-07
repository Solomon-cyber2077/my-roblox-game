--!strict
--[[
	The durable playtest sink (Design step 0, Gate G1): every telemetry call is also kept as a record in a
	DataStore, one key per player per server, so a closed playtest can be read back after its servers have
	shut down. Pure: Services/TelemetryService owns the buffers and the store; this module holds the key,
	record, buffer, cap and CSV rules.

	Schema 2 keys: the store is scoped to the place (`scope`), and a key is `<serverId>:<userId>`. The
	server id is the JobId with its dashes removed (32 characters) or, in Studio, `studio` plus 8 hex
	characters, so every key fits Roblox's 50-character limit (a 36-character JobId inside the old
	`<placeId>/<jobId>/<userId>` key did not, and production rejected every write). Each connection gets
	its own session id and a sequence number per record, so a rejoin to the same server reads apart.

	A buffer collects records until a flush. A flush merges what is pending onto what the key
	already holds; a failed flush leaves the buffer as it was. A key never holds more than `max`
	records: the last place is kept for one `sink_overflow` record whose value counts the dropped ones.
]]

local TelemetrySink = {}

export type Record = {
	t: number, -- seconds since the player joined this server
	name: string,
	value: number,
	f1: string?,
	f2: string?,
	f3: string?,
	s: string?, -- session: one connection to this server (schema 2)
	q: number?, -- sequence within the session, from 1
}

export type Buffer = {
	pending: { Record },
	dropped: number, -- records dropped past the cap so far (this key)
}

TelemetrySink.Overflow = "sink_overflow"

TelemetrySink.Schema = 2
TelemetrySink.MaxName = 50 -- Roblox's limit for a key name and a scope

-- The server part of a key: a JobId without dashes (lower case, letters and digits only, at most 32
-- characters), or `fallback` when the JobId is empty or not that shape (Studio has no JobId).
function TelemetrySink.serverId(jobId: string, fallback: string): string
	local id = string.lower((string.gsub(jobId, "-", "")))
	if id == "" or #id > 32 or string.find(id, "[^%w]") then
		return fallback
	end
	return id
end

-- Studio's stand-in server id from a GUID: `studio` and its first 8 hex characters.
function TelemetrySink.studioId(guid: string): string
	return `studio{string.sub(string.lower((string.gsub(guid, "[^%w]", ""))), 1, 8)}`
end

function TelemetrySink.scope(placeId: number): string
	return tostring(placeId)
end

function TelemetrySink.key(serverId: string, userId: number): string
	return `{serverId}:{userId}`
end

function TelemetrySink.prefix(serverId: string?): string
	return if serverId and serverId ~= "" then `{serverId}:` else ""
end

function TelemetrySink.fits(name: string): boolean
	return #name > 0 and #name <= TelemetrySink.MaxName
end

-- The schema 1 prefix, kept only so `telemetry dump v1` can read what Studio wrote before.
function TelemetrySink.legacyPrefix(placeId: number, serverId: string?): string
	return if serverId then `{placeId}/{serverId}/` else `{placeId}/`
end

function TelemetrySink.newBuffer(): Buffer
	return { pending = {}, dropped = 0 }
end

function TelemetrySink.record(
	t: number,
	name: string,
	value: number,
	fields: { string | false }?,
	session: string?,
	seq: number?
): Record
	local f = fields or {}
	local function slot(i: number): string?
		local v = f[i]
		return if type(v) == "string" then v else nil
	end
	return {
		t = math.floor(t * 100 + 0.5) / 100,
		name = name,
		value = value,
		f1 = slot(1),
		f2 = slot(2),
		f3 = slot(3),
		s = session,
		q = seq,
	}
end

function TelemetrySink.add(buffer: Buffer, record: Record)
	table.insert(buffer.pending, record)
end

--[[
	What the key holds after a flush: `stored` (the key's current value, or nil) with `pending`
	appended, at most `max` records. A trailing overflow record is replaced by one counting every
	drop so far (`dropped` from earlier flushes plus this one's). Returns the new value and the new
	total of dropped records.
]]
function TelemetrySink.merge(
	stored: { Record }?,
	pending: { Record },
	dropped: number,
	max: number
): ({ Record }, number)
	local out: { Record } = {}
	local base: { Record } = stored or {}
	for _, record in base do
		if record.name ~= TelemetrySink.Overflow then
			table.insert(out, record)
		end
	end
	local room = math.max(max - 1, 0) -- the last place is the overflow record's
	local total = dropped
	for _, record in pending do
		if #out < room then
			table.insert(out, record)
		else
			total += 1
		end
	end
	if total > 0 then
		local last = pending[#pending]
		table.insert(out, {
			t = if last then last.t else 0,
			name = TelemetrySink.Overflow,
			value = total,
		})
	end
	return out, total
end

-- After a successful flush of the first `count` pending records: drop them, keep any added since.
function TelemetrySink.flushed(buffer: Buffer, count: number, dropped: number)
	local rest: { Record } = {}
	for i = count + 1, #buffer.pending do
		table.insert(rest, buffer.pending[i])
	end
	buffer.pending = rest
	buffer.dropped = dropped
end

function TelemetrySink.csvHeader(): string
	return "key,session,seq,t,name,value,f1,f2,f3"
end

function TelemetrySink.csv(key: string, records: { Record }): { string }
	local rows: { string } = {}
	for _, r in records do
		table.insert(
			rows,
			table.concat({
				key,
				r.s or "",
				if r.q then tostring(r.q) else "",
				tostring(r.t),
				r.name,
				tostring(r.value),
				r.f1 or "",
				r.f2 or "",
				r.f3 or "",
			}, ",")
		)
	end
	return rows
end

return table.freeze(TelemetrySink)
