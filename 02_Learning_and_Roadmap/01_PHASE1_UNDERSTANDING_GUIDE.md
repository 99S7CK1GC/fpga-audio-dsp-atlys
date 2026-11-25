# Phase 1 Study Guide — Understanding Your Current FPGA Design

Read this alongside the 3 Verilog files in `../01_FPGA_Project/hdl/` and `../01_FPGA_Project/constraints/atlys_audio.ucf`.

---

## 1. System Block Diagram (Data & Clock Flow)

```text
  100 MHz Osc (L15) ──► [Reset / Heartbeat Counter] ──► LD1 (~1.49 Hz)
  RESET Btn (T15)   ──► [ac97_controller]
                             ▲        │
  LM4550 Codec               │        ▼
   BITCLK (12.288 MHz, L13) ─┴──► sample_tick (48 kHz)
   SDATA_IN (T18) ─────────────► adc_left[17:0], adc_right[17:0]
                                       │
   SW[2:1] ──► [dds_sine_gen] ──► dds_pcm[17:0]
                                       │
   SW[0], SW[7] ───────────────► [Source Mux] ──► dac_left/right[17:0]
                                       │               │
                                       ▼               ▼
                                 [VU Peak Det]   [ac97_controller] ──► SDATA_OUT (N16)
                                       │                               SYNC (U17)
                                       ▼                               RESET (T17)
                                   LD2..LD7                         LD0 (codec_ready)
```

---

## 2. Module 1: DDS Sine Generator (`hdl/dds_sine_gen.v`)

### What is DDS (Direct Digital Synthesis)?
Instead of computing $\sin(\theta)$ in hardware (which is expensive), we store one full cycle of a sine wave in a **Lookup Table (LUT)** of 256 samples (`sine_lut_256.hex`), and step through it at a programmable speed.

### The Core Equation
$$f_{\text{out}} = \frac{M \cdot f_s}{2^N}$$

- **$f_s = 48{,}000\text{ Hz}$**: Audio sample rate (the accumulator only updates when `sample_tick` is high, once every 256 `ac97_bitclk` cycles).
- **$N = 24\text{ bits}$**: Width of `phase_acc[23:0]`. When it reaches $2^{24}$, it wraps around naturally (modulo $2^N$), which corresponds to $2\pi$ radians!
- **$M$ (`freq_ctrl_word`)**: Phase increment added on every `sample_tick`.

### Example Calculation (Verify It Yourself!)
For $f_{\text{out}} = 1000\text{ Hz}$:
$$M = \text{round}\left(\frac{1000 \times 2^{24}}{48000}\right) = \text{round}\left(\frac{16{,}777{,}216{,}000}{48000}\right) = 349{,}525$$

Check the 4 switch settings (`SW[2:1]`):
- `2'b00` → $M = 153{,}791 \Rightarrow 440\text{ Hz}$ (Concert A)
- `2'b01` → $M = 307{,}583 \Rightarrow 880\text{ Hz}$ (A5)
- `2'b10` → $M = 349{,}525 \Rightarrow 1000\text{ Hz}$ (Calibration tone)
- `2'b11` → $M = 699{,}051 \Rightarrow 2000\text{ Hz}$

### Why 24 bits if the LUT only has 256 entries?
- The LUT address is `phase_acc[23:16]` (the top **8 bits**, $2^8 = 256$).
- The bottom **16 bits** (`phase_acc[15:0]`) are **fractional phase bits**. They give frequency resolution:
  $$\Delta f = \frac{48000}{2^{24}} \approx 0.00286\text{ Hz}$$
- Each LUT entry is **18-bit signed PCM** (`-131071` to `+131071`, i.e., $\pm(2^{17}-1)$), matching the LM4550 DAC resolution.

### See It in GTKWave
```bash
gtkwave "/run/media/ayoub/Data/Projects/License project/01_FPGA_Project/sim/tb_dds_sine.vcd" &
```
1. Click `tb_dds_sine` → `dut` in the left tree.
2. Drag `pcm_out` and `phase_acc` into the Signals pane.
3. Right-click `pcm_out` → **Data Format → Signed Decimal**.
4. Right-click `pcm_out` → **Data Format → Analog → Step** (then press `Ctrl+Alt+F` to zoom fit). You will see the actual sine wave!

---

## 3. Module 2: AC-97 Controller (`hdl/ac97_controller.v`)

### Physical Facts
- The **LM4550 codec** (not the FPGA!) generates the **$12.288\text{ MHz}$ `ac97_bitclk`**.
- One audio frame is **$48\text{ kHz}$**, which equals:
  $$\frac{12{,}288{,}000\text{ Hz}}{48{,}000\text{ Hz}} = 256\text{ bits per frame}$$
- Period of one frame: $\frac{1}{48000} \approx 20.83\text{ }\mu\text{s}$.

### Frame Structure (13 Slots = 256 Bits)
- **Slot 0 (16 bits):** Tag / Valid flags (tells the codec which slots carry valid data).
- **Slot 1 (20 bits):** Control register **address** (for reading/writing LM4550 internal registers).
- **Slot 2 (20 bits):** Control register **data**.
- **Slot 3 (20 bits):** **Left audio** PCM sample (our 18-bit audio goes in the top 18 bits, lower 2 bits = 0).
- **Slot 4 (20 bits):** **Right audio** PCM sample.
- **Slots 5–12 (20 bits each):** Unused here (surround/modem slots, sent as `0`).

### Why Must the Controller Run an Init FSM?
When the LM4550 powers on or resets (`ac97_reset` low then high), its internal mixers and amplifiers are **muted by default**. Before streaming audio, our FSM writes configuration values into LM4550 registers over Slots 1 & 2 (unmuting Master Volume, Headphone/Line-Out, and setting ADC/DAC gains), then asserts `codec_ready` (`LD0`).

---

## 4. Module 3: Top-Level & Constraints (`atlys_audio_top.v` & `atlys_audio.ucf`)

### Two Clock Domains
1. **`clk` ($100\text{ MHz}$, pin `L15`)**: Runs `hb_counter[25:0]` (bit 25 toggles at $100\text{ MHz} / 2^{26} \approx 1.49\text{ Hz}$ on `LD1`) and system reset handling.
2. **`ac97_bitclk` ($12.288\text{ MHz}$, pin `L13`)**: Runs the AC-97 bit serializer/deserializer, `dds_sine_gen`, and the VU meter peak detector.

### VU Meter Peak Detector (`LD2..LD7`)
- Takes absolute value of `dac_left[17:0]` (if sign bit `dac_left[17]` is 1, negate `dac_left[16:0]`).
- **Fast attack:** If `abs_audio > peak_level`, immediately jump `peak_level <= abs_audio`.
- **Slow decay:** Otherwise subtract `64` each `sample_tick` so the LEDs fade smoothly instead of flickering invisibly at $48\text{ kHz}$.

### How to Inspect the Hardware Schematic in ISE GUI
1. Open `01_FPGA_Project/atlys_audio.xise` in **Xilinx ISE 14.7**.
2. In the **Processes** pane, double-click **Synthesize - XST**.
3. Expand **Synthesize - XST** → double-click **View RTL Schematic** → choose **Start with a schematic of the top-level block**.
4. Double-click `atlys_audio_top` to step inside and trace every module and wire!
