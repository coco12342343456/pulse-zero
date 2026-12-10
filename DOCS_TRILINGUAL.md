# PULSE ZERO — Trilingual Architecture, Real-World Roadmap & Risk Assessment
**Languages:** ไทย (TH) | 中文 (ZH) | English (EN)  
**Lead Architect:** `jk`

> [!CAUTION]
> **MEDICAL DISCLAIMER / คำสงวนสิทธิ์ทางการแพทย์ / 医疗免责声明**  
> - **ไทย:** ระบบและเครื่องมือนี้เป็น **เพียงอุปกรณ์ช่วยแสดงผลและบันทึกข้อมูลเบื้องต้นเท่านั้น** ไม่สามารถวินิจฉัยโรคหรือระบุอาการทางคลินิกได้ การแปลผลและการตัดสินใจรักษาทั้งหมด **ต้องอยู่ภายใต้ดุลยพินิจของแพทย์ผู้เชี่ยวชาญเท่านั้น**
> - **中文:** 本系统及设备**仅作为辅助监测与数据记录工具**，不能用于诊断任何疾病或临床症状。所有临床判读与治疗决策**必须完全由执业医师专业判断**。
> - **English:** This system and device are **strictly assistive monitoring and data-recording tools only**. They cannot diagnose diseases or medical conditions. All clinical interpretations and treatment decisions **must be made exclusively by a licensed physician**.

---

# 🇹🇭 ภาษาไทย (THAI)

## 1. สถาปัตยกรรมหลัก (เปิดเผยครบไม่กั๊ก)
- **ECG Triple-Conduit 32/32/32 (`12 Bytes/คน`, Zero-GC):**
  - **Pipe 1 (`f32`):** `Hz = HR / 60` คุมจังหวะ P-wave ด้วย Phase Limit `phase = (t * hz) % 1.0` (0 Phase Drift ระหว่าง 30/60/120 FPS)
  - **Pipe 2 (`f32`):** `Ventricular Vector Gain` คุมความชันและความกว้าง QRS
  - **Pipe 3 (`u32`):** แพ็ก `ST_Shift` (16-bit) + `Serum K+` (16-bit) แยกโดเมนออกจาก HR 100%
  - **กฎลิมิต 3 ชั้น:** Phase Limit + Fridericia QT Shrinkage (`clamp(RR^(1/3), 0.55, 1.15)`) + Asymptotic Clamp + Einthoven Conservation Law (`Lead III = Lead II - Lead I`)
- **EEG Brainwave 32/32/32 (`12 Bytes/คน`, Zero-GC):**
  - แยกความถี่สมอง (`Delta/Theta/Alpha/Beta/Gamma`), แรงดัน `µV` (ตัด Isoelectric เมื่อ `< 0.1 µV`), และ `EMG Artifact + BIS Index (0–100)` พร้อมโหมด Burst-Suppression
- **NAVTEX Black-Box Thermal Strip Recorder:**
  - บันทึก Ring Buffer แบบ Zero-GC + ประทับตราเหตุการณ์ (`ALARM`, `DRUG`, `DEFIB`) ตามเวลาจริง พร้อมหัวกระดาษ `ZCZC <CaseID> + HN + Bed + MD` และท้ายกระดาษ `NNNN + CRC16` ป้องกันการสลับเอกสารและสั่งปริ้นทันทีเมื่อไฟดับ
- **ระดับสเกล (`32 -> 320 -> 640`):**
  - `32/32/32` (12B | `0.047 KB/s`): ดีที่สุดสำหรับเกม Real-Time
  - `320/320/320` (120B | `0.47 KB/s`): จุดหักศอกทางคลินิก (`RMSE = 0.000372 mV`)
  - `640/640/640` (240B | `0.94 KB/s`): ระดับ Telemedicine / Digital Twin ลดแบนด์วิดท์ลง 12 เท่าเทียบกับ Raw 12-Lead

## 2. แนวทางต่อยอดจากเกมสู่หน้างานจริง (Game -> Real Hardware)
1. **ฝั่งรับสัญญาณ (Sensor & Encoder):** สร้าง Inverse Encoder ถอดคลื่นดิบจากหัววัด ECG/EEG/fNIRS จริงลง 3 ท่อ พร้อม Notch Filter 50/60 Hz
2. **ฝั่งบันทึกยาอัตโนมัติ (Zero-Typing):** เชื่อม **Barcode Scanner** (ยิงข้างขวดยา 0.2 วิ) หรือ **Smart Infusion Pump (HL7/Serial)** เพื่อยิง Event Stamp ลงม้วน NAVTEX อัตโนมัติ
3. **ฝั่งสำรองข้อมูลไฟดับ:** เชื่อม **ESC/POS Thermal Printer (58/80mm) + UPS 5 วินาที + SD Card** เพื่อ Dump ม้วนกราฟทันทีที่ไฟตกโดยไม่ต้องส่งช่างกู้ข้อมูล
4. **การรับรองทางคลินิก:** ต้องทดสอบกับฐานข้อมูลคนจริง (**PTB-XL / MIT-BIH**) และผ่านมาตรฐาน **IEC 60601-2-25 / อย. / FDA** ก่อนใช้จริง

## 3. การประเมินความเสี่ยง (Risk Assessment)
- **สัญญาณรบกวนจากร่างกาย (EMG / Motion / Eye-Blink):** อาจทำให้กราฟคลื่นสมองหรือ ECG เพี้ยนจนเกิดสัญญาณเตือนลวง
- **อาการทับซ้อน (Shock vs Cardiac Failure):** ปลายทางก่อนหัวใจหยุดเต้นมีลักษณะคล้ายกัน ต้องดูแนวโน้มแยก 3 ท่อประกอบการตรวจร่างกายจริง
- **คลื่นผิดปกติที่อยู่นอกโมเดล (Unseen Pathology / Pacemaker Spike):** โมเดลพารามิเตอร์อาจเกลี่ยคลื่นสั้นมากจนหายได้ จึงต้องมี **Raw Waveform Fallback** ควบคู่เสมอ
- **ข้อจำกัดสำคัญ:** **เครื่องเป็นเพียงตัวช่วยแสดงผลและบันทึกเท่านั้น ไม่สามารถวินิจฉัยโรคได้ ต้องผ่านดุลยพินิจของแพทย์เท่านั้น**

---

# 🇨🇳 中文 (CHINESE)

## 1. 核心架构（完全透明公开）
- **ECG 三通道架构 32/32/32（每患者 12 字节，零 GC）：**
  - **通道 1 (`f32`)：** `Hz = HR / 60`，采用相位极限 `phase = (t * hz) % 1.0`，彻底消除 30/60/120 FPS 之间的相位漂移。
  - **通道 2 (`f32`)：** 心室向量增益（Ventricular Vector Gain），控制 QRS 斜率与宽度。
  - **通道 3 (`u32`)：** 打包 `ST_Shift`（高 16 位）与 `血清钾 K+`（低 16 位），与心率域完全隔离。
  - **三重极限与 Einthoven 定律：** 相位极限 + Fridericia QT 收缩 (`clamp(RR^(1/3), 0.55, 1.15)`) + 渐近电压限幅 + `Lead III = Lead II - Lead I`。
- **EEG 脑电三通道 32/32/32（12 字节，零 GC）：**
  - 独立编码脑电主频（Delta/Theta/Alpha/Beta/Gamma）、微伏幅值（`< 0.1 µV` 归零）以及 `肌电伪影 + BIS 意识指数 (0–100)`，支持爆发抑制（Burst-Suppression）模式。
- **NAVTEX 黑匣子热敏纸记录仪：**
  - 零 GC 环形缓冲区实时记录波形与给药/除颤时间戳，带 `ZCZC <CaseID> + HN + 床号 + 医师` 抬头及 `NNNN + CRC16` 校验尾，防止病历混淆，断电时自动打印备份。
- **通道扩展评估 (`32 -> 320 -> 640`)：**
  - `32/32/32` (12B | `0.047 KB/s`)：最适合实时仿真与游戏。
  - `320/320/320` (120B | `0.47 KB/s`)：临床精度拐点 (`RMSE = 0.000372 mV`)。
  - `640/640/640` (240B | `0.94 KB/s`)：远程医疗/数字孪生级，较原始 12 导联节省约 12 倍带宽。

## 2. 从游戏仿真走向真实医疗硬件的路径
1. **传感器与编码器：** 开发实时逆向编码器（Inverse Encoder），配合 50/60 Hz 陷波滤波器将真实 ECG/EEG/fNIRS 信号压缩至三通道。
2. **零打字事件标记：** 对接 **条码扫描枪** 或 **智能输液泵 (HL7/串口)**，给药瞬间自动在 NAVTEX 纸带上打标。
3. **断电应急备份：** 集成 **58/80mm ESC/POS 热敏打印机 + 5 秒 UPS 备电 + SD 卡**，断电瞬间自动输出纸带，无需工程师拆机恢复。
4. **临床合规：** 必须通过真实数据库（**PTB-XL / MIT-BIH**）验证，并符合 **IEC 60601-2-25 / NMPA / FDA** 医疗器械标准。

## 3. 风险评估
- **生理伪影风险（肌电/眨眼/体动）：** 可能导致脑电或心电波形失真与误报。
- **症状重叠风险（休克 vs 心力衰竭）：** 终末期波形高度相似，必须结合三通道趋势与临床体格检查。
- **模型外异常波形（起搏器脉冲/罕见心律失常）：** 参数化模型可能平滑掉极窄脉冲，真实设备必须保留**原始波形回退机制（Raw Fallback）**。
- **核心声明：** **本设备仅为辅助显示与记录工具，无法诊断疾病，所有医疗判断必须由执业医师作出。**

---

# 🇬🇧 ENGLISH

## 1. Core Architecture (Full Transparency)
- **ECG Triple-Conduit 32/32/32 (`12 Bytes/patient`, Zero-GC):**
  - **Pipe 1 (`f32`):** `Hz = HR / 60` with Phase Limit `phase = (t * hz) % 1.0` (0 phase drift across 30/60/120 FPS).
  - **Pipe 2 (`f32`):** Ventricular Vector Gain controlling QRS slope and width.
  - **Pipe 3 (`u32`):** Packed `ST_Shift` (upper 16-bit) + `Serum K+` (lower 16-bit), fully isolated from heart rate.
  - **Triple Limit Convergence & Einthoven Law:** Phase Limit + Fridericia QT Shrinkage (`clamp(RR^(1/3), 0.55, 1.15)`) + Asymptotic Voltage Clamp + exact `Lead III = Lead II - Lead I`.
- **EEG Brainwave 32/32/32 (`12 Bytes/patient`, Zero-GC):**
  - Encodes dominant frequency (`Delta/Theta/Alpha/Beta/Gamma`), cortical amplitude (`µV`, flatline `< 0.1 µV`), and `EMG Artifact + BIS Index (0–100)` with Burst-Suppression modulation.
- **NAVTEX Black-Box Thermal Strip Recorder:**
  - Zero-GC ring buffer logging live ECG/EEG waveforms interleaved with `ALARM`/`DRUG`/`DEFIB` timestamps, stamped with anti-mixup `ZCZC <CaseID> + HN + Bed + MD` header and `NNNN + CRC16` footer for instant power-loss printouts.
- **Scaling Benchmark (`32 -> 320 -> 640`):**
  - `32/32/32` (12B | `0.047 KB/s`): Optimal for real-time game/simulation.
  - `320/320/320` (120B | `0.47 KB/s`): Clinical elbow (`RMSE = 0.000372 mV`, $r = 0.999999$).
  - `640/640/640` (240B | `0.94 KB/s`): Telemedicine / Digital Twin tier (~12x bandwidth reduction vs raw 12-lead ECG).

## 2. Roadmap: From Game Simulation to Real-World Hardware
1. **Sensor & Inverse Encoder:** Build a real-time encoder with 50/60 Hz notch filtering to map raw ECG/EEG/fNIRS electrodes into the 3-conduit buffer.
2. **Zero-Typing Event Stamping:** Connect **USB/Bluetooth Barcode Scanners** or **Smart Infusion Pumps (HL7/Serial)** to stamp drug events automatically onto the NAVTEX strip.
3. **Power-Loss Backup:** Pair with an **ESC/POS 58/80mm Thermal Printer + 5-second UPS + SD Card** to auto-dump the last 10–30 seconds upon power failure with zero technician intervention.
4. **Clinical Validation:** Benchmark against real clinical datasets (**PTB-XL / MIT-BIH**) and certify under **IEC 60601-2-25 / FDA / local regulatory standards**.

## 3. Risk Assessment
- **Physiological Artifacts (EMG / Motion / Eye-Blink):** High-amplitude muscle noise can distort EEG/ECG traces and trigger false alarms.
- **Overlapping Syndromes (Shock vs Primary Cardiac Failure):** Terminal trajectories converge; 3-conduit trends must always be paired with physical examination.
- **Unseen Pathology / Pacemaker Spikes:** Parametric models may smooth out ultra-narrow spikes; real clinical deployments must include a **Raw Waveform Fallback**.
- **Mandatory Limitation:** **This device is strictly an assistive tool only. It cannot diagnose diseases or conditions; all medical decisions must be made solely by a licensed physician.**
