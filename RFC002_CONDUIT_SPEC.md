# PULSE ZERO — Triple-Conduit Microcurrent & Pulse Control Core
## Open Architectural Blueprint Specification (RFC-002 | Pure Blueprint — No Executable Firmware)
**Lead Architect:** `jk`  
**Document Type:** Open Reference Architecture & Protocol Specification (พิมพ์เขียวสถาปัตยกรรมสำหรับนำไปต่อยอดพัฒนาเอง)

> [!CAUTION]
> **NON-PROFIT RESEARCH BLUEPRINT & ZERO-LIABILITY DISCLAIMER**  
> เอกสารนี้เป็น **พิมพ์เขียวสถาปัตยกรรมเชิงทฤษฎีและข้อกำหนดโปรโตคอล (Specification Only)** ไม่ใช่โค้ดเฟิร์มแวร์พร้อมใช้งานและไม่ใช่เครื่องมือแพทย์ ผู้จัดทำไม่รับผิดชอบต่อความเสียหายต่ออุปกรณ์ ทรัพย์สิน หรือชีวิตในทุกกรณี ผู้ที่นำไปพัฒนาต่อยอดเป็นฮาร์ดแวร์จริง **ต้องออกแบบวงจรแยกกราวด์ตามมาตรฐาน IEC 60601-1 / IEC 60601-2-10 และผ่านการรับรองจากหน่วยงานกำกับดูแลและแพทย์ผู้เชี่ยวชาญก่อนใช้งานกับมนุษย์**

---

## 1. สถาปัตยกรรมระบบภาพรวม (Closed-Loop Reference Architecture)

```mermaid
flowchart LR
    A["12-Byte Triple-Conduit Packet (32/32/32)"] --> B["CRC16 & Watchdog Gate (<= 2 Frames)"]
    B -->|Valid| C["Phase-Locked Biphasic Controller (0 Drift)"]
    B -->|Invalid / Timeout| Z["HARD SAFE-ZERO OUTPUT (PWR_BRK# < 1ms)"]
    C --> D["Shannon Limit Guard (<= 30 uC/cm^2)"]
    D -->|Pass| E["Constant-Current DAC + H-Bridge (0.5-3.5V)"]
    D -->|Exceed| Z
    E --> F["Electrode / Tissue Load (500 Ohm - 10 kOhm)"]
    F -->|Impedance + Current Sense| G["Hardware Over-Current / Open-Short Trip (> 5mA)"]
    G -->|Fault| Z
    G -->|OK| C
    E --> H["NAVTEX ZCZC Black-Box Event Log"]
```

---

## 2. ข้อกำหนดโครงสร้างแพ็กเกจ 12 Bytes (Strict 32/32/32 Memory Map)

บังคับใช้ **Zero-Allocation (Zero-GC)** ห้ามใช้ Heap Allocation หรือ Dynamic String ในลูปควบคุม:

| Offset | Type | Pipe Name | Parameter Specification | Constraints / Formulas |
| :--- | :---: | :--- | :--- | :--- |
| `0..3` | `f32` | **Pipe 1: Timing & Frequency** | Pulse Frequency (`Hz`) | Nerve Regen: `10.0–50.0 Hz`<br>Vasodilation: `1.0–10.0 Hz` & `100.0 Hz`<br>Phase Lock: `phase = (t * freq) % 1.0` (`0.000000` drift) |
| `4..7` | `f32` | **Pipe 2: Current Target** | Constant-Current Amplitude (`mA`) | Sub-sensory Microcurrent: `0.01–0.50 mA` (`10–500 µA`)<br>Autonomic/Vascular: `0.50–5.00 mA`<br>Closed-Loop Compliance: `0.5–3.5 V` across tissue |
| `8..11` | `u32` | **Pipe 3: Waveform & Safety** | Bit-Packed Control & Integrity | Bits `0..11`: Pulse Width (`50–300 µs`)<br>Bits `12..15`: Mode / Polarity (`Charge-Balanced Biphasic` mandatory)<br>Bits `16..31`: `CRC16` Checksum (coupled with `NAVTEX ZCZC` session header) |

---

## 3. กฎความปลอดภัยฮาร์ดแวร์และซอฟต์แวร์ (Hard Safety Interlocks)

### 3.1 สมการแกนหลัก 5 สมการสำหรับท่อ 12 Bytes (Core Mathematical Model)
1. **Phase-Locked Timing (`Pipe 1`):** $\phi(t) = (t \cdot f) \bmod 1.0$
2. **Lapicque's Strength-Duration (`Pipe 2`):** $I(\text{PW}) = I_{rh}\left(1 + \frac{\tau_c}{\text{PW}}\right)$ (หา Sweet Spot ระหว่างกระแสกับความกว้างพัลส์)
3. **Charge-Balanced Biphasic (`Pipe 3`):** $Q_{net} = \int_0^{t_1} I_{pos}(t)\,dt - \int_{t_1}^{t_2} I_{neg}(t)\,dt = 0$ หรือ $I_{pos}\cdot \text{PW}_{pos} = I_{neg}\cdot \text{PW}_{neg}$
4. **Shannon Limit (`Pipe 3` Interlock):** $\log_{10}(Q/A) = k - \log_{10}(Q)$ และ $D = \frac{I \cdot \text{PW}}{A} \le 30\ \mu\text{C/cm}^2$ ($k \approx 1.5 - 1.85$)
5. **Closed-Loop Tissue Impedance (`Pipe 2` Feedback):** $V_{out}(t) = I_{target} \cdot \left(R_s + \frac{R_p}{1 + j\omega R_p C_p}\right)$ (คุม $V_{out}$ ให้อยู่ในช่วง `0.5–3.5 V`)

### 3.2 ข้อกำหนด Interlock บังคับ (ห้ามข้ามเด็ดขาด)

ผู้ที่นำพิมพ์เขียวนี้ไปพัฒนาต่อ **ต้องบังคับใช้ทั้ง 4 ชั้นในระดับฮาร์ดแวร์และเฟิร์มแวร์ (ห้ามข้ามเด็ดขาด):**

1. **Charge-Balanced Biphasic Mandate:**
   - ประจุสุทธิใน 1 รอบพัลส์ต้องเท่ากับศูนย์: $Q_+ + Q_- = 0$ (พัลส์บวกตามด้วยพัลส์ลบขนาดประจุเท่ากัน 100% + DC-blocking series capacitor เพื่อป้องกัน Electrolysis สะสมในเนื้อเยื่อ)
2. **Shannon Limit Guard (Charge Density Ceiling):**
   - คำนวณความหนาแน่นประจุต่อพื้นที่ขั้วสัมผัส $A$ ($\text{cm}^2$) แบบเรียลไทม์:
     $$D = \frac{I \cdot PW}{A} \le 30\ \mu\text{C/cm}^2\ \text{ต่อเฟส}$$
   - หาก $D > 30\ \mu\text{C/cm}^2$ ให้ตัดเอาต์พุตลง `0` ทันที
3. **Hardware Over-Current & Open/Short Trip (`PWR_BRK# < 1 ms`):**
   - หากกระแสเกิน **`5.00 mA`** หรือความต้านทานผิวหนังหลุดช่วง (`< 500 Ω` Short / `> 10 kΩ` Open) วงจรฮาร์ดแวร์ต้องทริป `PWR_BRK#` ตัดไฟภายใน **`< 1 ms`** โดยไม่รอซอฟต์แวร์
4. **Watchdog & CRC16 Safe-Zero:**
   - หากแพ็กเกจ 12 Bytes ตรวจ `CRC16` ไม่ผ่าน หรือขาดการอัปเดตเกิน **2 รอบเฟรม** ให้เข้าสู่ **Safe-Zero Output** ทันที

---

## 4. รายการโมดูลและตารางทดสอบที่ผู้ต่อยอดต้องสร้างเอง (Implementer Checklist)

| โมดูลที่ผู้ต่อยอดต้องเขียนเอง | เงื่อนไขการทดสอบที่ต้องผ่าน (Verification Criteria) |
| :--- | :--- |
| **1. Packet Codec (`12B`)** | เข้ารหัส/ถอดรหัส Zero-GC, ตรวจ `CRC16` พังต้อง Drop ทันที |
| **2. Biphasic Pulse Generator** | ทดสอบโหมด `10–500 µA` และ `0.5–5.0 mA`, วัด Net DC Charge = `0` |
| **3. Impedance Feedback Loop** | จำลองโหลดแปรผัน `500 Ω – 10 kΩ`, แรงดันคร่อมต้องคงที่ในช่วง `0.5–3.5 V` |
| **4. Safety Watchdog & Trip** | จำลอง Short (`< 500 Ω`), Open (`> 10 kΩ`), Over-Current (`> 5 mA`), Shannon Limit (`> 30 µC/cm²`) -> ต้องตัดลง `0` ภายใน `< 1 ms` ทุกเคส |
| **5. NAVTEX Black-Box Logger** | บันทึกทุกพัลส์และเหตุการณ์ทริปพร้อม `ZCZC + CaseID + CRC16` เพื่อตรวจสอบย้อนหลัง |

---

# 🇨🇳 中文摘要 (CHINESE — 纯架构蓝图规范)

> **免责声明：** 本文档仅为**非营利性架构蓝图与协议规范（不含可执行刺激固件）**。主动电刺激属于高风险能量输出（不同于被动 ECG/EEG 波形监测），任何二次开发均须严格遵守 **IEC 60601-1 / IEC 60601-2-10** 医疗电气安全标准并由执业医师评估，作者对设备或人身损害概不负责。

- **12 字节三通道内存布局（零 GC）：**
  - **通道 1 (`0..3`, `f32`)：** 脉冲频率 (`10–50 Hz` 神经修复 / `1–10 Hz & 100 Hz` 血管舒张)，相位锁定 `phase = (t * freq) % 1.0`（零漂移）。
  - **通道 2 (`4..7`, `f32`)：** 恒流目标幅值（微电流 `10–500 µA` / 自主神经与血管 `0.50–5.00 mA`），闭环组织阻抗反馈控制电压在 `0.5–3.5 V`。
  - **通道 3 (`8..11`, `u32`)：** 脉宽 (`50–300 µs`) + 强制**电荷平衡双相波 ($Q_+ + Q_- = 0$)** + `CRC16` 校验与 `NAVTEX ZCZC` 黑匣子记录。
- **强制硬件安全联锁：**
  1. **Shannon 极限保护：** 实时电荷密度 $D \le 30\ \mu\text{C/cm}^2$，超限立即归零。
  2. **过流与开短路保护 (`PWR_BRK# < 1 ms`)：** 电流 `> 5.00 mA` 或阻抗超出 `500 Ω – 10 kΩ` 时，硬件在 `< 1 ms` 内强制断电。
  3. **看门狗与 CRC16：** 校验失败或连续丢失 `> 2` 帧时自动进入 `Safe-Zero` 安全归零状态。

---

# 🇬🇧 ENGLISH SUMMARY (PURE ARCHITECTURAL BLUEPRINT — RFC-002)

> **DISCLAIMER:** This document is a **non-profit theoretical architecture blueprint and protocol specification only (NO executable stimulation firmware)**. Unlike passive wave scanning (ECG/EEG), active electrical stimulation delivers energy into tissue and carries significantly higher safety/regulatory risk. Any real-world hardware implementation MUST comply with **IEC 60601-1 / IEC 60601-2-10** and physician oversight. The authors assume **ZERO liability** for any damage to equipment, property, or human life.

- **12-Byte Triple-Conduit Memory Map (Zero-GC):**
  - **Pipe 1 (`0..3`, `f32`):** Pulse Frequency (`10–50 Hz` nerve regeneration; `1–10 Hz & 100 Hz` vasodilation), phase-locked via `phase = (t * freq) % 1.0` (`0.000000` drift).
  - **Pipe 2 (`4..7`, `f32`):** Constant-Current Target (`10–500 µA` sub-sensory microcurrent; `0.50–5.00 mA` vascular/autonomic) with closed-loop tissue impedance compliance (`0.5–3.5 V`).
  - **Pipe 3 (`8..11`, `u32`):** Pulse Width (`50–300 µs`) + mandatory **Charge-Balanced Biphasic** ($Q_+ + Q_- = 0$) + `CRC16` checksum & `NAVTEX ZCZC` black-box logging.
- **Mandatory Hard Safety Interlocks:**
  1. **Shannon Limit Guard:** Real-time charge density $D \le 30\ \mu\text{C/cm}^2$ per phase; instant zero-cutoff if exceeded.
  2. **Hardware Over-Current & Open/Short Trip (`PWR_BRK# < 1 ms`):** Immediate hardware trip if current `> 5.00 mA` or load falls outside `500 Ω – 10 kΩ`.
  3. **Watchdog & CRC16 Safe-Zero:** Corrupt CRC or `> 2` missed frames forces immediate `Safe-Zero` output.
