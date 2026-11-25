# Project Roadmap — Real-Time FPGA Audio Processing & Synthesis System

**Title:** Design and FPGA Implementation of a Real-Time Digital Audio Processing and Synthesis System  
**Platform:** Digilent Atlys (Xilinx Spartan-6 `XC6SLX45-2CSG324`) + LM4550 AC-97 Audio Codec  
**Toolchain:** Xilinx ISE 14.7 WebPACK + Icarus Verilog (`iverilog`) + GTKWave + Digilent Adept (`djtgcfg`)  
**Project Folder:** `../01_FPGA_Project/`

---

## Overall Progress Snapshot

| Phase | Scope | Status | Verification |
|---|---|---|---|
| **Phase 0** | Toolchain, Drivers & Licensing | **Done** | ISE 14.7, `djtgcfg`, `iverilog`, `gtkwave`, permanent `Xilinx.lic` |
| **Phase 1** | Base Architecture (AC-97 + DDS + Mux + VU Meter) | **Built (ready for board test)** | DDS simulated (`tb_dds_sine.vcd`); bitstream compiled (`atlys_audio_top.bit`, 0 errors) |
| **Phase 2** | 3-Band FIR Equalizer (LPF / BPF / HPF) | **Pending** | Python golden model + Verilog testbench + `DSP48A1` synthesis |
| **Phase 3** | Dynamics Processing (Noise Gate + 4:1 Compressor) | **Pending** | Simulation + hardware audio test |
| **Phase 4** | System Integration & Hardware Validation | **Pending** | Loopback measurements, latency `< 1 ms`, switch/LED tests |
| **Phase 5** | Final PFE Report (LaTeX) & Defense Slides | **Draft Spec Ready** | Update `Live_FPGA_Audio_System_Design_Atlys.tex` with measured results + 15-slide deck |

---

## Phase-by-Phase Execution Plan

### Phase 1 — Hardware Bring-Up (Do First When Board Is Connected)
**Goal:** Confirm the FPGA talks to the LM4550 codec and plays a clean sine tone.

1. Connect **PROG** micro-USB + 5 V power supply to the Atlys board, power ON.
2. Plug headphones into **J7 (Headphone-Out)**.
3. Flash the already-built bitstream:
   ```bash
   djtgcfg enum
   djtgcfg prog -d Atlys -i 0 -f "/run/media/ayoub/Data/Projects/License project/01_FPGA_Project/atlys_audio_top.bit"
   ```
4. **Verify:**
   - `LD0` solid ON (`codec_ready`)
   - `LD1` blinking at ~1.49 Hz (heartbeat)
   - `LD2..LD7` VU meter bars active
   - `SW0=0, SW7=0`: pure sine wave in headphones (`SW2:SW1` selects `440 / 880 / 1000 / 2000 Hz`)
   - `SW0=1`: live audio passthrough from Line-In (`J4`) or Mic (`J6`)
   - `SW7=1`: mute

> **Known Spartan-6 note:** If `LD0` is ON but there is no sine tone on hardware, check BitGen warning `PhysDesignRules:2410` (`RAMB8BWER` initialization errata AR#39999). Adding `(* ram_style = "distributed" *)` to `sine_lut` in `hdl/dds_sine_gen.v` fixes it immediately.

---

### Phase 2 — 3-Band FIR Equalizer (`hdl/fir_eq.v`)
**Goal:** Split audio into Low (`< 300 Hz`), Mid (`300–3000 Hz`), and High (`> 3000 Hz`) bands, apply switchable gain, and recombine.

1. **Python Design Script:** Compute signed `Q1.15` FIR coefficients at $f_s = 48\text{ kHz}$ (`scipy.signal.firwin`) and plot frequency response.
2. **Verilog Implementation:** Multiply-Accumulate (MAC) pipeline using Spartan-6 `DSP48A1` slices (running on `12.288 MHz` `ac97_bitclk`, giving 256 clock cycles between each `48 kHz` `sample_tick` — plenty of time for time-multiplexed FIR taps).
3. **Controls:** Use `SW[3]`, `SW[4]`, `SW[5]` for Low/Mid/High boost or cut.
4. **Verification:** Impulse/sine-sweep testbench in `iverilog` + compare output against Python golden reference.

---

### Phase 3 — Noise Gate & Compressor (`hdl/dynamics_proc.v`)
**Goal:** Clean up background noise and prevent clipping on live mic/line-in audio.

1. **Envelope Follower:** Track signal amplitude (similar to the peak detector in `atlys_audio_top.v`, with attack/release time constants).
2. **Noise Gate:** Attenuate samples below `-40 dBFS` ($\approx 1311$ in 18-bit unsigned magnitude).
3. **Compressor:** Apply `4:1` gain reduction above `-18 dBFS` ($\approx 16384$–$32768$ range, exact threshold set in Q-format), with `SW[6]` bypass/enable.
4. **Verification:** Testbench with quiet-to-loud amplitude ramp in GTKWave.

---

### Phase 4 — Full Verification & Measurements
**Goal:** Collect real numbers for your report and defense.

- Resource utilization from ISE MAP/PAR report (Slice LUTs, Flip-Flops, BRAMs, `DSP48A1` count).
- Timing slack from ISE Timing Report (`100 MHz` and `12.288 MHz` clocks).
- Measured end-to-end audio latency (`< 1 ms` target).
- Frequency response & dynamics plots (Python + captured/simulated data).

---

### Phase 5 — Final Report & Defense Preparation
**Goal:** Polish documentation early so there is zero pressure before the deadline.

1. Update `01_FPGA_Project/Live_FPGA_Audio_System_Design_Atlys.tex` with implemented Phase 2–3 architecture, simulation waveforms, resource tables, and hardware test results.
2. Recompile PDF (`pdflatex`).
3. Build a 15-slide defense presentation directly from the verified figures and tables.

---

## Daily Quick-Reference Commands

**Open ISE 14.7 GUI:**
```bash
Super+D -> "Xilinx ISE 14.7"
# File -> Open Project -> 01_FPGA_Project/atlys_audio.xise
```

**Build Bitstream from Terminal (faster than GUI):**
```bash
cd "/run/media/ayoub/Data/Projects/License project/01_FPGA_Project"
./scripts/build_bitstream.sh
```

**Run DDS Simulation & View Waveforms:**
```bash
cd "/run/media/ayoub/Data/Projects/License project/01_FPGA_Project"
iverilog -o sim/sim_dds hdl/dds_sine_gen.v hdl/tb/tb_dds_sine.v && vvp sim/sim_dds
gtkwave sim/tb_dds_sine.vcd &
```
