--!strict
--!native
--[[
    PULSE ZERO — NAVTEX CLINICAL STRIP LOGGER & ANTI-MIXUP CASE HEADER
    Lead Architect: jk
    Purpose:
      - Zero-GC Ring Buffer for ECG/EEG samples + Drug/Intervention Event Stamps
      - Anti-Mixup NAVTEX Header (ZCZC + CaseID + HN + Bed + Doctor + Timestamp)
      - Footer Checksum (NNNN + CRC16) so torn/dropped printouts can never be confused
]]

local NAVTEX_StripLogger = {}

export type EventEntry = {
	TimeSec: number,
	Tag: string, -- e.g. "DRUG", "DEFIB", "ALARM"
	Detail: string,
}

export type CaseSession = {
	CaseID: string,
	PatientHN: string,
	BedID: string,
	DoctorName: string,
	StartedAt: string,
	Buffer: buffer, -- 12 bytes/sample: f32 t, f32 ecg_mV, f32 eeg_uV
	Capacity: number,
	Cursor: number,
	Filled: number,
	Events: { EventEntry },
}

-- Lightweight 16-bit checksum (anti-tamper / torn-sheet verification)
local function computeCRC16(text: string): number
	local crc = 0xFFFF
	for i = 1, #text do
		crc = bit32.bxor(crc, string.byte(text, i))
		for _ = 1, 8 do
			if bit32.band(crc, 1) ~= 0 then
				crc = bit32.bxor(bit32.rshift(crc, 1), 0xA001)
			else
				crc = bit32.rshift(crc, 1)
			end
		end
	end
	return crc
end

function NAVTEX_StripLogger.createSession(
	patientHN: string,
	bedID: string,
	doctorName: string,
	sampleCapacity: number?
): CaseSession
	local cap = sampleCapacity or 240
	local stamp = os.date("%Y%m%d-%H%M%S") :: string
	local seedStr = patientHN .. "|" .. bedID .. "|" .. stamp
	local hash4 = string.format("%04X", computeCRC16(seedStr))
	local caseID = string.format("PZ-%s-%s-%s", bedID, stamp, hash4)

	return {
		CaseID = caseID,
		PatientHN = patientHN,
		BedID = bedID,
		DoctorName = doctorName,
		StartedAt = stamp,
		Buffer = buffer.create(cap * 12), -- 12B/sample: t(f32), ecg(f32), eeg(f32)
		Capacity = cap,
		Cursor = 0,
		Filled = 0,
		Events = {},
	}
end

-- Zero-GC sample recording
function NAVTEX_StripLogger.recordSample(session: CaseSession, t: number, ecgMv: number, eegUv: number): ()
	local off = session.Cursor * 12
	buffer.writef32(session.Buffer, off, t)
	buffer.writef32(session.Buffer, off + 4, ecgMv)
	buffer.writef32(session.Buffer, off + 8, eegUv)
	session.Cursor = (session.Cursor + 1) % session.Capacity
	if session.Filled < session.Capacity then
		session.Filled += 1
	end
end

-- Stamp a Drug / Defib / Alarm event onto the NAVTEX timeline
function NAVTEX_StripLogger.stampEvent(session: CaseSession, t: number, tag: string, detail: string): ()
	table.insert(session.Events, {
		TimeSec = t,
		Tag = tag,
		Detail = detail,
	})
end

-- Print complete NAVTEX Thermal Strip with Anti-Mixup Header & CRC16 Footer
function NAVTEX_StripLogger.printStrip(session: CaseSession, maxRows: number?): string
	local count = math.min(session.Filled, maxRows or 10)
	local lines = {}

	table.insert(lines, "============================================================")
	table.insert(lines, string.format("ZCZC %s  [PULSE ZERO NAVTEX STRIP]", session.CaseID))
	table.insert(lines, string.format("PATIENT HN : %-14s | BED : %-6s | MD : %s", session.PatientHN, session.BedID, session.DoctorName))
	table.insert(lines, string.format("START TIME : %-14s | SAMPLES : %d", session.StartedAt, session.Filled))
	table.insert(lines, "------------------------------------------------------------")

	local startIdx = (session.Cursor - count) % session.Capacity
	local eventIdx = 1
	local events = session.Events

	for i = 0, count - 1 do
		local idx = (startIdx + i) % session.Capacity
		local off = idx * 12
		local t = buffer.readf32(session.Buffer, off)
		local ecg = buffer.readf32(session.Buffer, off + 4)
		local eeg = buffer.readf32(session.Buffer, off + 8)

		-- Interleave any stamped events that occurred at or before this sample time
		while eventIdx <= #events and events[eventIdx].TimeSec <= t do
			local ev = events[eventIdx]
			table.insert(lines, string.format("[T+%06.2fs] >>> %-5s: %s <<<", ev.TimeSec, ev.Tag, ev.Detail))
			eventIdx += 1
		end

		local pos = math.clamp(math.floor(((ecg / 2.5) + 1.0) * 10.0 + 0.5), 0, 20)
		local wave = string.rep(".", pos) .. "*" .. string.rep(".", 20 - pos)
		table.insert(lines, string.format("[T+%06.2fs] ECG:%+6.2fmV | EEG:%+6.1fuV | [%s]", t, ecg, eeg, wave))
	end

	-- Flush any remaining events
	while eventIdx <= #events do
		local ev = events[eventIdx]
		table.insert(lines, string.format("[T+%06.2fs] >>> %-5s: %s <<<", ev.TimeSec, ev.Tag, ev.Detail))
		eventIdx += 1
	end

	local body = table.concat(lines, "\n")
	local crc = computeCRC16(body)
	return body .. string.format("\n------------------------------------------------------------\nNNNN [CASE: %s | HN: %s | CRC16: %04X]\n============================================================", session.CaseID, session.PatientHN, crc)
end

return NAVTEX_StripLogger
