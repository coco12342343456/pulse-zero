--!strict
--!native
--[[
    PULSE ZERO — Server ECG Telemetry Broadcaster
    Constraints:
      - 12-Byte Buffer per patient
      - Bandwidth <= 0.0625 KB/s (64 Bytes/s) -> Broadcast rate <= 5 Hz (12 B * 5 Hz = 60 B/s = 0.0586 KB/s)
      - 0 Server Unanchored Parts
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ECG_Solver = require(ReplicatedStorage:WaitForChild("PulseZero"):WaitForChild("ECG_Solver"))

local BROADCAST_INTERVAL = 0.25 -- 4 Hz -> 12 Bytes * 4 Hz = 48 Bytes/s = 0.046875 KB/s (<= 0.0625 KB/s)

local pulseZeroFolder = ReplicatedStorage:WaitForChild("PulseZero")
local telemetryEvent = pulseZeroFolder:FindFirstChild("ECGTelemetry") :: RemoteEvent?
if not telemetryEvent then
	local ev = Instance.new("RemoteEvent")
	ev.Name = "ECGTelemetry"
	ev.Parent = pulseZeroFolder
	telemetryEvent = ev
end

-- Pre-allocated 12-byte buffer (Zero-GC)
local serverPatientBuf = ECG_Solver.createPatientBuffer(1)
ECG_Solver.writePatient(serverPatientBuf, 0, 72.0, 1.0, 0.0, 4.2)

-- Broadcast loop (only fires when state changes or at <= 4 Hz)
task.spawn(function()
	while true do
		if telemetryEvent then
			telemetryEvent:FireAllClients(serverPatientBuf)
		end
		task.wait(BROADCAST_INTERVAL)
	end
end)
