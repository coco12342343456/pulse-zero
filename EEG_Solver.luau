--!strict
--!native
--[[
    PULSE ZERO — EEG BRAINWAVE TRIPLE-CONDUIT 32/32/32 SOLVER + BLACK-BOX STRIP RECORDER
    Lead Architect: jk
    Architecture:
      12-Byte Zero-GC Buffer per Patient:
        Offset 0 (f32, 4B) — Pipe 1: Dominant Frequency Conduit (Hz: Delta 0.5-4, Theta 4-8, Alpha 8-13, Beta 13-30, Gamma 30-40)
        Offset 4 (f32, 4B) — Pipe 2: Cortical Amplitude / Suppression Gain (uV scale, 0 = Isoelectric / Brain Death)
        Offset 8 (u32, 4B) — Pipe 3: [EMG/Blink Artifact (16-bit) | BIS Consciousness Index 0..100 (16-bit)]
      Black-Box Thermal Strip Backup:
        Pre-allocated Ring Buffer + instant Power-Loss / Emergency Strip Dump (no technician needed).
]]

local EEG_Solver = {}

EEG_Solver.PATIENT_STRIDE = 12
EEG_Solver.PIPE1_OFFSET = 0 -- f32: Dominant Hz
EEG_Solver.PIPE2_OFFSET = 4 -- f32: Cortical Gain (uV)
EEG_Solver.PIPE3_OFFSET = 8 -- u32: [Artifact (16-bit) | BIS Index (16-bit)]

local SCALE_100 = 100.0
local V_MAX_UV = 150.0 -- Asymptotic saturation ceiling (uV)
local TWO_PI = math.pi * 2.0

local function sanitize(x: number, fallback: number): number
	if x ~= x or x == math.huge or x == -math.huge then
		return fallback
	end
	return x
end

function EEG_Solver.asymptoticClamp(x: number, vMax: number?): number
	local lim = vMax or V_MAX_UV
	local safeX = sanitize(x, 0.0)
	local ratio = safeX / lim
	return safeX / math.sqrt(1.0 + ratio * ratio)
end

function EEG_Solver.packPipe3(artifactLevel: number, bisIndex: number): number
	local artRaw = math.clamp(math.floor(sanitize(artifactLevel, 0.0) * SCALE_100 + 0.5), 0, 65535)
	local bisRaw = math.clamp(math.floor(sanitize(bisIndex, 95.0) * SCALE_100 + 0.5), 0, 10000)
	return bit32.bor(bit32.lshift(artRaw, 16), bisRaw)
end

function EEG_Solver.unpackPipe3(packed: number): (number, number)
	local artRaw = bit32.rshift(packed, 16)
	local bisRaw = bit32.band(packed, 0xFFFF)
	return artRaw / SCALE_100, bisRaw / SCALE_100
end

function EEG_Solver.createPatientBuffer(patientCount: number): buffer
	return buffer.create(patientCount * EEG_Solver.PATIENT_STRIDE)
end

function EEG_Solver.writePatient(
	buf: buffer,
	offset: number,
	dominantHz: number,
	corticalGainUv: number,
	artifactLevel: number,
	bisIndex: number
): ()
	local hz = math.clamp(sanitize(dominantHz, 10.0), 0.0, 60.0)
	local gain = math.clamp(sanitize(corticalGainUv, 50.0), 0.0, 200.0)
	local packed = EEG_Solver.packPipe3(artifactLevel, bisIndex)

	buffer.writef32(buf, offset + EEG_Solver.PIPE1_OFFSET, hz)
	buffer.writef32(buf, offset + EEG_Solver.PIPE2_OFFSET, gain)
	buffer.writeu32(buf, offset + EEG_Solver.PIPE3_OFFSET, packed)
end

-- Zero-GC Dual-Hemisphere EEG Sampler -> returns (Left_uV, Right_uV)
function EEG_Solver.sampleHemispheres(buf: buffer, offset: number, t: number): (number, number)
	local hz = buffer.readf32(buf, offset + EEG_Solver.PIPE1_OFFSET)
	local gain = buffer.readf32(buf, offset + EEG_Solver.PIPE2_OFFSET)
	if gain < 0.1 or hz < 0.1 then
		return 0.0, 0.0 -- Isoelectric (Brain Death / Deep Coma Flatline)
	end

	local packed = buffer.readu32(buf, offset + EEG_Solver.PIPE3_OFFSET)
	local artifact, bis = EEG_Solver.unpackPipe3(packed)

	-- Phase-limit (0 cumulative dt drift)
	local p1 = ((t * hz) % 1.0) * TWO_PI
	local p2 = ((t * (hz * 1.618)) % 1.0) * TWO_PI
	local p3 = ((t * (hz * 0.5)) % 1.0) * TWO_PI

	-- Burst-Suppression modulation when BIS < 35 (deep anesthesia / severe hypoxia)
	local burstEnv = 1.0
	if bis < 35.0 then
		local cycle = (t * 0.25) % 1.0
		burstEnv = if cycle < (bis / 35.0) then 1.0 else 0.05
	end

	-- EMG / Eye-blink artifact (high-freq jitter)
	local emg = artifact * (math.sin(t * 173.0) * 0.6 + math.cos(t * 251.0) * 0.4)

	local rawLeft = gain * burstEnv * (0.62 * math.sin(p1) + 0.24 * math.sin(p2 + 0.7) + 0.14 * math.cos(p3)) + emg
	local rawRight = gain * burstEnv * (0.60 * math.sin(p1 + 0.18) + 0.25 * math.sin(p2 + 1.1) + 0.15 * math.cos(p3 - 0.3)) + emg * 0.9

	return EEG_Solver.asymptoticClamp(rawLeft, V_MAX_UV), EEG_Solver.asymptoticClamp(rawRight, V_MAX_UV)
end

-- =========================================================================
-- BLACK-BOX THERMAL STRIP RECORDER (Power-Loss / Emergency Instant Printout)
-- Pre-allocated Ring Buffer (Zero-GC during recording)
-- =========================================================================
export type BlackBoxStrip = {
	Buffer: buffer,
	Capacity: number,
	Cursor: number,
	Filled: number,
}

function EEG_Solver.createBlackBox(sampleCapacity: number): BlackBoxStrip
	return {
		Buffer = buffer.create(sampleCapacity * 8), -- 4B Left_uV + 4B Right_uV
		Capacity = sampleCapacity,
		Cursor = 0,
		Filled = 0,
	}
end

-- Zero-GC record into Black-Box Ring Buffer
function EEG_Solver.recordToBlackBox(bb: BlackBoxStrip, leftUv: number, rightUv: number): ()
	local byteOffset = bb.Cursor * 8
	buffer.writef32(bb.Buffer, byteOffset, leftUv)
	buffer.writef32(bb.Buffer, byteOffset + 4, rightUv)
	bb.Cursor = (bb.Cursor + 1) % bb.Capacity
	if bb.Filled < bb.Capacity then
		bb.Filled += 1
	end
end

-- Instant Thermal Strip Printout (for power-loss / BindToClose / emergency dump — no technician needed)
function EEG_Solver.dumpThermalStrip(bb: BlackBoxStrip, maxRows: number?): string
	local count = math.min(bb.Filled, maxRows or 16)
	local lines = table.create(count + 2)
	lines[1] = "=== PULSE ZERO BLACK-BOX THERMAL STRIP DUMP (EEG L/R uV) ==="
	local startIdx = (bb.Cursor - count) % bb.Capacity
	for i = 0, count - 1 do
		local idx = (startIdx + i) % bb.Capacity
		local off = idx * 8
		local l = buffer.readf32(bb.Buffer, off)
		local r = buffer.readf32(bb.Buffer, off + 4)
		local barPos = math.clamp(math.floor(((l / V_MAX_UV) + 1.0) * 10.0 + 0.5), 0, 20)
		local strip = string.rep(".", barPos) .. "*" .. string.rep(".", 20 - barPos)
		lines[i + 2] = string.format("#%03d | L:%+7.2f uV | R:%+7.2f uV | [%s]", i + 1, l, r, strip)
	end
	lines[count + 2] = "=== END OF STRIP (READY FOR PRINT / NON-VOLATILE SAVE) ==="
	return table.concat(lines, "\n")
end

return EEG_Solver
