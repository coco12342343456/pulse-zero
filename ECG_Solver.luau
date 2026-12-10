--!strict
--!native
--[[
    PULSE ZERO — ECG TRIPLE-CONDUIT 32/32/32 SOLVER
    Lead Architect: jk
    Architecture: 12-Byte Zero-GC Buffer + Triple Limit Convergence + Einthoven Conservation Law

    Memory Layout (12 Bytes / Patient):
      Offset 0 (f32, 4B) — Pipe 1: Pacemaker & Atrial Conduit -> Hz = HR / 60
      Offset 4 (f32, 4B) — Pipe 2: Ventricular Axis Conduit   -> Ventricular Vector Gain
      Offset 8 (u32, 4B) — Pipe 3: Repolarization & Ion Conduit
                           Upper 16 bits: ST_Shift (fixed-point, scale 1000, bias 32768)
                           Lower 16 bits: Serum K+ (fixed-point, scale 1000, range 0..65.535 mmol/L)
]]

local ECG_Solver = {}

-- Constants
ECG_Solver.PATIENT_STRIDE = 12 -- 12 Bytes per patient
ECG_Solver.PIPE1_OFFSET = 0    -- f32: Hz = HR / 60
ECG_Solver.PIPE2_OFFSET = 4    -- f32: Ventricular Vector Gain
ECG_Solver.PIPE3_OFFSET = 8    -- u32: [ST_Shift (16-bit) | Serum K+ (16-bit)]

local ST_SCALE = 1000.0
local ST_BIAS = 32768
local K_SCALE = 1000.0
local K_BASELINE = 4.2 -- Normal Serum K+ (mmol/L)
local V_MAX = 3.5      -- Asymptotic voltage ceiling (mV)

local QT_MIN = 0.55
local QT_MAX = 1.15
local CUBE_ROOT_EXP = 1.0 / 3.0

-- Guard against NaN / Inf inputs
local function sanitize(x: number, fallback: number): number
	if x ~= x or x == math.huge or x == -math.huge then
		return fallback
	end
	return x
end

-- Voltage Saturation Limit (Asymptotic Clamp):
-- V_out(x) = V_max * (x / sqrt(1 + (x / V_max)^2))
function ECG_Solver.asymptoticClamp(x: number, vMax: number?): number
	local lim = vMax or V_MAX
	local safeX = sanitize(x, 0.0)
	local ratio = safeX / lim
	return lim * (safeX / math.sqrt(1.0 + ratio * ratio))
end

-- QT Shrinkage Limit (Fridericia):
-- qtScale = clamp(RR ^ (1/3), 0.55, 1.15)
function ECG_Solver.computeQtScale(hz: number): number
	local safeHz = math.max(sanitize(hz, 1.0), 1e-4)
	local rr = 1.0 / safeHz
	return math.clamp(rr ^ CUBE_ROOT_EXP, QT_MIN, QT_MAX)
end

-- Phase Limit (lim dt -> 0):
-- phase = (t * (HR / 60)) % 1.0  (Zero cumulative dt drift)
function ECG_Solver.computePhase(t: number, hz: number): number
	local safeT = sanitize(t, 0.0)
	local safeHz = math.max(sanitize(hz, 1.0), 0.0)
	return (safeT * safeHz) % 1.0
end

-- Pack Pipe 3 (u32): Upper 16-bit ST_Shift, Lower 16-bit Serum K+
function ECG_Solver.packPipe3(stShiftMv: number, serumK: number): number
	local stRaw = math.clamp(math.floor(sanitize(stShiftMv, 0.0) * ST_SCALE + 0.5) + ST_BIAS, 0, 65535)
	local kRaw = math.clamp(math.floor(sanitize(serumK, K_BASELINE) * K_SCALE + 0.5), 0, 65535)
	return bit32.bor(bit32.lshift(stRaw, 16), kRaw)
end

-- Unpack Pipe 3 (u32) -> (stShiftMv, serumK)
function ECG_Solver.unpackPipe3(packed: number): (number, number)
	local stRaw = bit32.rshift(packed, 16)
	local kRaw = bit32.band(packed, 0xFFFF)
	return (stRaw - ST_BIAS) / ST_SCALE, kRaw / K_SCALE
end

-- Allocate a Zero-GC contiguous buffer for N patients (N * 12 bytes)
function ECG_Solver.createPatientBuffer(patientCount: number): buffer
	return buffer.create(patientCount * ECG_Solver.PATIENT_STRIDE)
end

-- Write all 3 pipes into a patient's 12-byte slot
function ECG_Solver.writePatient(
	buf: buffer,
	patientOffset: number,
	hrBpm: number,
	ventricularGain: number,
	stShiftMv: number,
	serumK: number
): ()
	local hz = math.max(sanitize(hrBpm, 60.0), 0.0) / 60.0
	local gain = math.clamp(sanitize(ventricularGain, 1.0), 0.1, 4.0)
	local packedIon = ECG_Solver.packPipe3(stShiftMv, serumK)

	buffer.writef32(buf, patientOffset + ECG_Solver.PIPE1_OFFSET, hz)
	buffer.writef32(buf, patientOffset + ECG_Solver.PIPE2_OFFSET, gain)
	buffer.writeu32(buf, patientOffset + ECG_Solver.PIPE3_OFFSET, packedIon)
end

-- Fast Gaussian pulse helper (inlined by --!native)
local function gaussian(phase: number, center: number, sigma: number): number
	local d = (phase - center) / sigma
	return math.exp(-0.5 * d * d)
end

-- Zero-GC 3-Lead ECG Sampler (returns Lead I, Lead II, Lead III on stack)
-- Enforces:
--   1. Phase Limit: phase = (t * hz) % 1.0
--   2. QT Shrinkage Limit (Fridericia): qtScale = clamp(RR^(1/3), 0.55, 1.15)
--   3. Voltage Saturation Limit: asymptoticClamp
--   4. Einthoven Conservation Law: Lead III = Lead II - Lead I
function ECG_Solver.sampleLeads(buf: buffer, patientOffset: number, t: number): (number, number, number)
	-- Read 3 Conduits (12 Bytes total, 0 allocations)
	local hz = buffer.readf32(buf, patientOffset + ECG_Solver.PIPE1_OFFSET)
	local vGain = buffer.readf32(buf, patientOffset + ECG_Solver.PIPE2_OFFSET)
	local packedIon = buffer.readu32(buf, patientOffset + ECG_Solver.PIPE3_OFFSET)
	local stShift, serumK = ECG_Solver.unpackPipe3(packedIon)

	-- 1. Phase Limit (lim dt -> 0)
	local phase = (t * hz) % 1.0

	-- 2. QT Shrinkage Limit (Fridericia)
	local qtScale = ECG_Solver.computeQtScale(hz)

	-- Pipe 1: Atrial P-wave (fixed early cycle window [0.08..0.20])
	local pWave = 0.16 * gaussian(phase, 0.14, 0.022)

	-- Pipe 2: Ventricular QRS Complex (controlled by Ventricular Vector Gain)
	-- Higher gain sharpens slope and slightly modulates QRS width
	local qrsSigma = 0.011 / math.clamp(math.sqrt(vGain), 0.6, 1.6)
	local qWave = -0.14 * vGain * gaussian(phase, 0.275, qrsSigma * 0.85)
	local rWave = 1.35 * vGain * gaussian(phase, 0.300, qrsSigma)
	local sWave = -0.26 * vGain * gaussian(phase, 0.325, qrsSigma * 0.90)
	local qrsComplex = qWave + rWave + sWave

	-- Pipe 3: Repolarization & Ion Conduit (ST Shift + Hyperkalemia T-wave)
	-- Completely isolated from Pipe 1 (HR/Hz)
	local kDelta = serumK - K_BASELINE
	local kHyper = math.max(kDelta, 0.0)
	-- T-wave peaks higher and narrows as Serum K+ increases (sensitive to 0.1 mmol/L steps)
	local tAmp = 0.30 * (1.0 + 0.55 * kHyper + 0.12 * kHyper * kHyper)
	local tSigmaBase = 0.044 * qtScale
	local tSigma = tSigmaBase / (1.0 + 0.32 * kHyper)
	-- T-wave center anchored after QRS using Fridericia qtScale so it never collides with next P-wave
	-- Max T center at qtScale=1.15 is 0.30 + 0.28 * 1.15 = 0.622 (well before wrap to 0.14)
	-- Min T center at qtScale=0.55 is 0.30 + 0.28 * 0.55 = 0.454 (cleanly separated from QRS & next P)
	local tCenter = 0.300 + 0.260 * qtScale
	local tWave = tAmp * gaussian(phase, tCenter, tSigma)

	-- ST segment elevation/depression window between S-wave and T-wave
	local stCenter = 0.300 + 0.115 * qtScale
	local stSigma = 0.045 * qtScale
	local stComponent = stShift * gaussian(phase, stCenter, stSigma)

	-- Synthesize Lead II (primary axis) and Lead I (lateral axis projection)
	local rawLeadII = pWave + qrsComplex + stComponent + tWave
	local rawLeadI = (0.72 * pWave) + (0.68 * rWave + 0.55 * qWave + 0.45 * sWave) + (0.65 * stComponent) + (0.74 * tWave)

	-- 3. Voltage Saturation Limit (Asymptotic Clamp)
	local leadI = ECG_Solver.asymptoticClamp(rawLeadI, V_MAX)
	local leadII = ECG_Solver.asymptoticClamp(rawLeadII, V_MAX)

	-- 4. Einthoven Conservation Law: Lead III = Lead II - Lead I (always exact)
	local leadIII = leadII - leadI

	return leadI, leadII, leadIII
end

return ECG_Solver
