# PULSE ZERO — Triple-Conduit Bio-Telemetry Engine (ECG / EEG / NAVTEX)

**Lead Architect:** `jk`  
**Status:** Production-Ready Core (`0 SLOP FOUND` | `0 KB GC` | `12 Bytes/Patient`)

> **NON-PROFIT PUBLIC-BENEFIT RESEARCH & LIABILITY DISCLAIMER (TH / 中文 / EN)**
>
> - **🇹🇭 ไทย:** โปรเจกต์นี้เป็น **เพียงงานวิจัยและต้นแบบภายในเกมเพื่อนำไปศึกษาและต่อยอดเท่านั้น ไม่ได้แสวงหาผลกำไร** เป็นทรัพย์สินส่วนกลางเพื่อ **สาธารณประโยชน์** เครื่องมือนี้เป็นเพียงตัวช่วยจำลอง/แสดงผล ไม่สามารถวินิจฉัยโรคได้ และต้องอยู่ภายใต้ดุลยพินิจของแพทย์เท่านั้น **หากมีผู้นำไปต่อยอดหรือใช้งานจริง ผู้จัดทำไม่รับผิดชอบในทุกกรณี หากเกิดความเสียหายต่ออุปกรณ์ ทรัพย์สิน หรือชีวิต**
> - **🇨🇳 中文:** 本项目**仅为游戏内的非营利性研究与原型项目，旨在供公众学习与进一步研究开发，属于公共共享资源，用于社会公益**。本系统仅为辅助模拟与显示工具，不能诊断疾病，所有临床判断必须由执业医师作出。**如任何人将其用于二次开发或实际应用，作者对任何情况下造成的设备损坏、财产损失或人身伤亡概不负责。**
> - **🇬🇧 English:** This project is **strictly a non-profit, game-based research prototype created for educational exploration and open public benefit (public commons)**. It is solely an assistive simulation/visualization tool, cannot diagnose diseases, and any clinical decision must be made exclusively by a licensed physician. **If anyone adapts or deploys this project in the real world, the authors assume ZERO liability under any circumstances for any damage to equipment, property, or human life.**

---

## 1. Core Architecture (Zero-GC 32/32/32 -> 640/640/640)
- **ECG Triple-Conduit ([src/Shared/ECG_Solver.luau](src/Shared/ECG_Solver.luau)):**
  - `12-Byte Buffer` (`f32` Hz, `f32` Ventricular Gain, `u32` packed `ST_Shift` + `Serum K+`)
  - **Triple Limit Convergence:** Phase Limit (`(t * hz) % 1.0`), Fridericia QT Shrinkage (`clamp(RR^(1/3), 0.55, 1.15)`), Asymptotic Voltage Clamp, and exact Einthoven Conservation Law (`Lead III = Lead II - Lead I`).
  - **Bandwidth:** `0.046875 KB/s` @ 4 Hz (`<= 0.0625 KB/s`).
- **EEG Brainwave Triple-Conduit ([src/Shared/EEG_Solver.luau](src/Shared/EEG_Solver.luau)):**
  - `12-Byte Buffer` (`f32` Dominant Hz, `f32` Cortical µV Gain, `u32` packed `EMG Artifact` + `BIS Index 0–100` with Burst-Suppression).
- **NAVTEX Black-Box Thermal Strip Recorder ([src/Shared/NAVTEX_StripLogger.luau](src/Shared/NAVTEX_StripLogger.luau)):**
  - Maritime NAVTEX-style clinical strip printer with anti-mixup `ZCZC <CaseID> + HN + Bed + MD` header, interleaved `ALARM`/`DRUG`/`DEFIB` timestamps, and `NNNN + CRC16` footer for power-loss recovery without technician intervention.

---

## 2. Quantitative Scaling Benchmark (`32 -> 3200`)
Run `python tests/scaling_benchmark_32_to_3200.py`:
- **`32/32/32` (12 B | `0.047 KB/s`):** Game / Real-Time Simulation (Zero-GC).
- **`320/320/320` (120 B | `0.469 KB/s`):** Clinical Sweet Spot (`RMSE = 0.000372 mV`, `r = 0.999999`).
- **`640/640/640` (240 B | `0.938 KB/s`):** Telemedicine / Digital Twin (~12x lower bandwidth than raw 12-lead ECG at `12 KB/s`).

---

## 3. Real-World Deployment & Extensions (Remote / Rural / Maritime)
Designed for ultra-low-cost, low-bandwidth environments (**rural clinics, mountain outposts, ambulances, and ship bridges at sea** over 2G / LoRa / Satellite):

### Prototype Hardware Stack (~2,000 – 5,000 THB)
1. **MCU:** ESP32 / STM32 (~150–300 THB) running the Zero-GC 3-conduit encoder.
2. **Bio-Front-End:** AD8232 / ADS1299 (~200–2,500 THB) + 50/60 Hz Notch Filter.
3. **Zero-Typing Event Input:** USB/Bluetooth Barcode Scanner (0.2s drug bottle scan) or Smart Infusion Pump (HL7/Serial).
4. **Power-Loss Backup:** 58/80mm ESC/POS Thermal Printer + 5-second UPS + SD Card for instant NAVTEX strip dump.

### Clinical Certification Roadmap (Before Patient Use)
- **Electrical Safety:** Medical-Grade Isolation (**IEC 60601-1 / IEC 60601-2-25**, `< 10 µA` leakage, 5 kV Defib protection).
- **Validation:** Inverse Encoder calibration against **PTB-XL / MIT-BIH** + Raw Waveform Fallback for pacemaker spikes/unseen artifacts.
- **Regulatory:** ISO 13485 + FDA / CE / Thai FDA approval.

---

## 4. Documentation, License & Project Files
- **License (MIT + Non-Medical Notice):** [LICENSE](LICENSE)
- **RFC-002 Pure Architectural Blueprint (TH / ZH / EN):** [RFC002_CONDUIT_SPEC.md](RFC002_CONDUIT_SPEC.md)
- **Trilingual Whitepaper (TH / ZH / EN):** [DOCS_TRILINGUAL.md](DOCS_TRILINGUAL.md)
- **Rojo Config:** [default.project.json](default.project.json)
- **Automated Audit & Benchmarks:** [tests/run_audit.py](tests/run_audit.py), [tests/ECG_Solver.spec.luau](tests/ECG_Solver.spec.luau), [tests/scaling_benchmark_32_to_3200.py](tests/scaling_benchmark_32_to_3200.py)
