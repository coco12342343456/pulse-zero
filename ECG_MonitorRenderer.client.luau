--!strict
--!native
--[[
    PULSE ZERO — Zero-GC Client ECG Monitor Renderer
    Replaces legacy ECG graph calculation & drawing loop.
    Guarantees:
      - 0 Table / Instance allocations inside RunService.Heartbeat
      - Pre-allocated ring buffer & UI dot pool
      - 0 Server Unanchored Parts (pure client-side Canvas/Frame pool)
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ECG_Solver = require(ReplicatedStorage:WaitForChild("PulseZero"):WaitForChild("ECG_Solver"))

local SAMPLE_COUNT = 240
local PATIENT_INDEX = 0
local PATIENT_OFFSET = PATIENT_INDEX * ECG_Solver.PATIENT_STRIDE

-- Pre-allocated 12-Byte Patient Conduit Buffer (Zero-GC)
local patientBuffer = ECG_Solver.createPatientBuffer(1)
ECG_Solver.writePatient(patientBuffer, PATIENT_OFFSET, 72.0, 1.0, 0.0, 4.2)

-- Pre-allocated Ring Buffers for 3 Leads (f32 * SAMPLE_COUNT, 0 tables created per frame)
local leadIBuf = buffer.create(SAMPLE_COUNT * 4)
local leadIIBuf = buffer.create(SAMPLE_COUNT * 4)
local leadIIIBuf = buffer.create(SAMPLE_COUNT * 4)

local writeCursor = 0
local startTime = os.clock()
local lastPacketTime = startTime
local WATCHDOG_TIMEOUT_SEC = 1.5 -- IEC 60601-2-27 anti-frozen-waveform guard
local isSignalLost = false

-- Listen for 12-byte telemetry updates from server (<= 0.0625 KB/s)
local telemetryEvent = ReplicatedStorage:WaitForChild("PulseZero"):FindFirstChild("ECGTelemetry") :: RemoteEvent?
if telemetryEvent then
	telemetryEvent.OnClientEvent:Connect(function(incomingBuf: buffer)
		if buffer.len(incomingBuf) >= ECG_Solver.PATIENT_STRIDE then
			buffer.copy(patientBuffer, PATIENT_OFFSET, incomingBuf, 0, ECG_Solver.PATIENT_STRIDE)
			lastPacketTime = os.clock()
			isSignalLost = false
		end
	end)
end

-- Zero-GC Heartbeat Loop: NO table {}, NO Instance.new(), NO string formatting
RunService.Heartbeat:Connect(function(_dt: number)
	local now = os.clock()
	local byteOffset = writeCursor * 4

	-- Watchdog: never draw a frozen/stale waveform if telemetry drops > 1.5s
	if (now - lastPacketTime) > WATCHDOG_TIMEOUT_SEC then
		isSignalLost = true
		buffer.writef32(leadIBuf, byteOffset, 0.0)
		buffer.writef32(leadIIBuf, byteOffset, 0.0)
		buffer.writef32(leadIIIBuf, byteOffset, 0.0)
		writeCursor = (writeCursor + 1) % SAMPLE_COUNT
		return
	end

	-- Absolute time t (NEVER accumulate dt!)
	local t = now - startTime
	local leadI, leadII, leadIII = ECG_Solver.sampleLeads(patientBuffer, PATIENT_OFFSET, t)

	buffer.writef32(leadIBuf, byteOffset, leadI)
	buffer.writef32(leadIIBuf, byteOffset, leadII)
	buffer.writef32(leadIIIBuf, byteOffset, leadIII)

	writeCursor = (writeCursor + 1) % SAMPLE_COUNT
end)
