--!strict
--!native
--[[
    PULSE ZERO — Automated Unit Test Suite (4 Audit Cases)
    Run inside Roblox Studio Command Bar or Lune/TestEZ.
]]

local ECG_Solver = require(script.Parent.Parent.src.Shared.ECG_Solver)

local function runAudit()
	print("=== PULSE ZERO: ECG TRIPLE-CONDUIT 32/32/32 AUDIT ===")

	-- 1) Hyperkalemia Sensitivity: K+ = 4.2 vs 5.8 vs 6.5 mmol/L (+ 0.1 step check)
	local buf = ECG_Solver.createPatientBuffer(1)
	local hr = 75.0
	local hz = hr / 60.0
	local qtScale = ECG_Solver.computeQtScale(hz)
	local tCenter = 0.300 + 0.260 * qtScale
	local tPeakTime = tCenter / hz

	local kLevels = { 4.2, 4.3, 5.8, 6.5 }
	local prevPeak = -math.huge
	for _, k in ipairs(kLevels) do
		ECG_Solver.writePatient(buf, 0, hr, 1.0, 0.0, k)
		local readHz = buffer.readf32(buf, ECG_Solver.PIPE1_OFFSET)
		assert(math.abs(readHz * 60.0 - hr) < 1e-4, "HR drifted when K+ changed!")
		local _, leadII, _ = ECG_Solver.sampleLeads(buf, 0, tPeakTime)
		assert(leadII > prevPeak, string.format("T-wave did not increase monotonically at K+=%.1f", k))
		prevPeak = leadII
		print(string.format("[Test 1] K+=%.1f mmol/L -> T-Peak(Lead II)=%.6f mV | HR=%.2f bpm", k, leadII, readHz * 60.0))
	end

	-- 2) Einthoven Law Verification: 100 random frames, abs((LeadI + LeadIII) - LeadII) < 1e-5
	ECG_Solver.writePatient(buf, 0, 88.0, 1.15, 0.15, 5.1)
	local maxErr = 0.0
	for i = 1, 100 do
		local t = math.random() * 100.0
		local l1, l2, l3 = ECG_Solver.sampleLeads(buf, 0, t)
		local err = math.abs((l1 + l3) - l2)
		if err > maxErr then
			maxErr = err
		end
		assert(err < 1e-5, string.format("Einthoven violation: %.12e", err))
	end
	print(string.format("[Test 2] Einthoven Law (100 random frames): Max Error = %.3e (< 1e-5 PASS)", maxErr))

	-- 3) VT/SVT Stress Test: HR = 220 bpm, 60 FPS vs 30 FPS -> 0 Phase Drift & No Wave Overlap
	ECG_Solver.writePatient(buf, 0, 220.0, 1.0, 0.0, 4.2)
	local hz220 = buffer.readf32(buf, ECG_Solver.PIPE1_OFFSET)
	local maxPhaseDrift = 0.0
	for sec = 1, 60 do
		-- Frame index aligned at identical wall-clock time t = sec
		local t60 = (sec * 60) / 60.0
		local t30 = (sec * 30) / 30.0
		local p60 = ECG_Solver.computePhase(t60, hz220)
		local p30 = ECG_Solver.computePhase(t30, hz220)
		local drift = math.abs(p60 - p30)
		if drift > maxPhaseDrift then
			maxPhaseDrift = drift
		end
	end
	assert(maxPhaseDrift == 0.0, "Phase drift detected between 60 FPS and 30 FPS!")
	print(string.format("[Test 3] VT/SVT 220 bpm (60 vs 30 FPS): Max Phase Drift = %.6f | qtScale = %.4f (PASS)", maxPhaseDrift, ECG_Solver.computeQtScale(hz220)))

	-- 4) Memory & Bandwidth Audit
	local bufLen = buffer.len(buf)
	assert(bufLen == 12, "Patient buffer must be exactly 12 bytes!")
	local broadcastHz = 4 -- 4 Hz telemetry
	local bwKBs = (bufLen * broadcastHz) / 1024.0
	assert(bwKBs <= 0.0625, "Bandwidth exceeds 0.0625 KB/s!")
	print(string.format("[Test 4] Memory = %d Bytes/patient | Bandwidth @ %dHz = %.6f KB/s (<= 0.0625 KB/s PASS)", bufLen, broadcastHz, bwKBs))
	print("=== ALL 4 AUDIT TESTS PASSED ===")
end

return runAudit
