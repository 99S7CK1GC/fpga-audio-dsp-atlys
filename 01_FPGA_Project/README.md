# Live FPGA Audio Enhancement & Synthesis System
## Licence Graduation Project (PFE) --- System Engineering Guide

* **Candidate:** Ayoub  
* **Academic Level:** Licence in Electronics / Computer Engineering  
* **Target Hardware Platform:** **Digilent Atlys** Development Board  
* **FPGA:** Xilinx Spartan-6 **XC6SLX45-2CSG324C**  
* **Audio Codec:** National Semiconductor / TI **LM4550** (18-bit AC-97 Audio Codec)  
* **Official Specification PDF:** [Live_FPGA_Audio_System_Design_Atlys.pdf](file:///run/media/ayoub/Data/Projects/License%20project/Live_FPGA_Audio_System_Design_Atlys.pdf) (Compiled with Tectonic, replaces legacy DE2 draft)

---

## 1. Executive Summary & Specification Update

The original draft specification (`fpga_audio_system_design_original_de2.pdf`) assumed an **Altera DE2 board** with a **Wolfson WM8731 codec** (which requires an I2C master for control registers and an I2S bus for streaming).

Because you have the **Digilent Atlys Spartan-6 board**, the system has been upgraded to take full advantage of the onboard **LM4550 AC-97 Audio Codec**:
1. **Zero External I2C Overhead:** AC-97 uses a synchronous **5-wire time-multiplexed serial bus**. Both control registers (volume, mux selection, gain) and 48 kHz stereo audio samples are carried across the *same* serial link.
2. **Dedicated Test Signal Source:** Includes an autonomous **Direct Digital Synthesizer (DDS)** to generate calibrated pure sine waves ($440\,\text{Hz}, 880\,\text{Hz}, 1\,\text{kHz}, 2\,\text{kHz}$) for testing, frequency response validation, and board bring-up.
3. **Ultra-Low Latency DSP Engine:** Sample-by-sample pipelined execution in hardware ($< 1\,\text{ms}$ total roundtrip delay).

---

## 2. System Architecture

```
                  +-------------------------------------------------------------+
                  |               Digilent Atlys Spartan-6 FPGA                 |
                  |                                                             |
[Microphone In]   |   +-------------------+              +------------------+   |   [Headphones Out]
  (Pink Jack)  -->|-->|                   |  Raw 18-bit  |                  |-->|-->  (Black Jack)
                  |   |  AC-97 Controller |--ADC Samples>|   Audio Source   |   |
[Line In Jack] -->|-->|  (FSM & Framing)  |              |    Multiplexer   |   |   [Line Out Jack]
  (Blue Jack)     |   |                   |<--DAC Samples|   (Live vs Sine) |-->|-->  (Green Jack)
                  |   +-------------------+      |       +------------------+   |
                  |             ^                |                 ^            |
                  |             | 5-Wire AC-97   |                 | SW[0]      |
                  |             v                |       +---------+--------+   |
                  |   +-------------------+      |       |  DDS Sine Wave   |   |
                  |   | LM4550 Codec (IC3)|      |       |  Generator (NCO) |   |
                  |   +-------------------+      |       +------------------+   |
                  |                              |                 |            |
                  |                              v                 v            |
                  |                     +-----------------------------------+   |
                  |                     | Pipelined Audio Enhancement Chain |   |
                  |                     |  - 3-Band FIR Equalizer (Low/Mid) |   |
                  |                     |  - Noise Gate (Hiss Suppression)  |   |
                  |                     |  - Dynamic Range Compressor       |   |
                  |                     +-----------------------------------+   |
                  |                                      |                      |
                  |                                      v                      |
                  |                             +------------------+            |
                  |                             |  6-LED VU Meter  |===========>| 8 Onboard LEDs
                  |                             +------------------+            | (LD0 to LD7)
                  +-------------------------------------------------------------+
```

### The 5-Wire AC-97 Physical Link

The LM4550 codec is driven by an onboard $24.576\,\text{MHz}$ crystal oscillator. It divides this clock by 2 to supply the FPGA with a synchronous **$12.288\,\text{MHz}$ `BIT_CLK`**.
* Each frame contains exactly **256 bit slots**:
  $$\frac{12{,}288{,}000\,\text{Hz}}{48{,}000\,\text{Hz}} = 256\,\text{bits per frame}$$
* Frame duration is $T_{frame} = \frac{1}{48000} \approx 20.833\,\mu\text{s}$.
* The FPGA asserts `SYNC` high for the first 16 bits of each frame.

![AC-97 Frame Timing](file:///run/media/ayoub/Data/Projects/License%20project/figures/ac97_frame_timing.png)

* **Slot 0 (Bits 0–15):** Frame Tag (identifies valid slots).
* **Slot 1 (Bits 16–35):** Register Command Address (Read/Write + 7-bit index).
* **Slot 2 (Bits 36–55):** Register Command Data (16-bit payload).
* **Slot 3 (Bits 56–75):** Left Audio PCM (18-bit signed sample).
* **Slot 4 (Bits 76–95):** Right Audio PCM (18-bit signed sample).

---

## 3. Mathematical Foundations (`@teacher` Explanation)

### A. Direct Digital Synthesis (Sine Wave Generation)
Instead of computing trigonometric Taylor series or floating-point approximations on the FPGA, we use a **phase accumulator**:
$$\theta[n] = (\theta[n-1] + M) \pmod{2^N}$$
* Where $N = 24\,\text{bits}$, and $M$ is the **Frequency Control Word**.
* Since one cycle of $2\pi$ corresponds to an accumulation of $2^N$, the synthesized frequency is:
  $$f_{out} = \frac{M \cdot f_s}{2^N} \implies M = \mathrm{round}\left( \frac{f_{out} \cdot 2^N}{f_s} \right)$$
* For $f_s = 48\,\text{kHz}$:
  * **$1{,}000\,\text{Hz}$ Calibration Tone:** $M = \mathrm{round}\left( \frac{1000 \cdot 16777216}{48000} \right) = \mathbf{349525}$
  * **$440\,\text{Hz}$ (Concert Pitch A4):** $M = \mathrm{round}\left( \frac{440 \cdot 16777216}{48000} \right) = \mathbf{153791}$
  * **$880\,\text{Hz}$ (A5):** $M = \mathrm{round}\left( \frac{880 \cdot 16777216}{48000} \right) = \mathbf{307583}$
  * **$2{,}000\,\text{Hz}$:** $M = \mathrm{round}\left( \frac{2000 \cdot 16777216}{48000} \right) = \mathbf{699051}$

The upper 8 bits of the accumulator index an 18-bit signed sine lookup table ($256$ entries):
![DDS Sine Wave](file:///run/media/ayoub/Data/Projects/License%20project/figures/dds_sine_wave.png)

---

### B. 3-Band FIR Filter Equalizer
Audio samples pass through three parallel finite impulse response (FIR) filters:
$$y[n] = \sum_{k=0}^{P-1} b_k \cdot x[n-k]$$
1. **Low-Pass Filter (Bass):** $f_c = 300\,\text{Hz}$
2. **Band-Pass Filter (Mids):** $300\,\text{Hz} \le f \le 3{,}000\,\text{Hz}$
3. **High-Pass Filter (Treble):** $f_c = 3{,}000\,\text{Hz}$

The composite equalized output is given by:
$$y_{EQ}[n] = g_{low} y_{LP}[n] + g_{mid} y_{BP}[n] + g_{high} y_{HP}[n]$$

![FIR Equalizer Bode Plot](file:///run/media/ayoub/Data/Projects/License%20project/figures/fir_eq_bode.png)

---

### C. Noise Gate & Dynamic Range Compressor
* **Noise Gate:** Calculates audio amplitude $|x[n]|$. If $|x[n]| < \text{Threshold}$ (e.g. $-40\,\text{dBFS}$), the gate attenuates the output to suppress microphone background hiss.
* **Compressor:** When loud passages exceed the compression threshold (e.g. $-18\,\text{dBFS}$), gain is reduced with a $4:1$ ratio, avoiding digital clipping and ear fatigue.

![Dynamics Transfer Curves](file:///run/media/ayoub/Data/Projects/License%20project/figures/dynamics_transfer_curves.png)

---

## 4. Quartus (Windows) to Xilinx / Linux Transition Guide

| Concept | Quartus / Intel (Windows) | Xilinx / Digilent (Linux) |
| :--- | :--- | :--- |
| **Project File** | `.qpf` (Quartus Project File) | `.xise` (Xilinx ISE Project) |
| **Pin Assignments** | `.qsf` (`set_location_assignment PIN_...`) | `.ucf` (`NET "sig" LOC = "PIN" \| IOSTANDARD = ...;`) |
| **Compilation Stages** | Analysis & Synthesis $\to$ Fitter $\to$ Assembler | Synthesis (XST) $\to$ Translate $\to$ Map $\to$ PAR $\to$ BitGen |
| **Programming File** | `.sof` (SRAM Object File) | `.bit` (Bitstream File) |
| **Programming Tool** | Quartus Programmer / USB-Blaster | Digilent Adept CLI: `djtgcfg enum` & `djtgcfg prog` |
| **Simulation** | ModelSim / QuestaSim | **Icarus Verilog (`iverilog`)** + **GTKWave** |

---

## 5. Physical Pinout on Digilent Atlys (`constraints/atlys_audio.ucf`)

| Signal Name | Spartan-6 Pin | Direction | Standard | Description |
| :--- | :--- | :--- | :--- | :--- |
| `clk` | **`L15`** | Input | `LVCMOS33` | 100 MHz Onboard System Oscillator |
| `reset_n` | **`T15`** | Input | `LVCMOS33` | Red Pushbutton (Active-Low Reset) |
| `ac97_bitclk` | **`L13`** | Input | `LVCMOS33` | 12.288 MHz Bit Clock from LM4550 Codec |
| `ac97_sdi` | **`T18`** | Input | `LVCMOS33` | Serial Data In (ADC Samples to FPGA) |
| `ac97_sdo` | **`N16`** | Output | `LVCMOS33` | Serial Data Out (DAC Samples from FPGA) |
| `ac97_sync` | **`U17`** | Output | `LVCMOS33` | 48 kHz Frame Sync Pulse |
| `ac97_reset` | **`T17`** | Output | `LVCMOS33` | Active-Low Hardware Reset to LM4550 |
| `sw[0]` | **`A10`** | Input | `LVCMOS33` | Audio MUX: `0` = DDS Sine Tone, `1` = Live Audio In |
| `sw[2:1]` | **`C14, D14`** | Input | `LVCMOS33` | Tone Select: `00`: 440 Hz, `01`: 880 Hz, `10`: 1 kHz, `11`: 2 kHz |
| `sw[7]` | **`E4`** | Input | `LVCMOS33` | Audio Mute switch |
| `led[0]` | **`U18`** | Output | `LVCMOS25` | Codec Ready Indicator (Solid ON when initialized) |
| `led[1]` | **`M14`** | Output | `LVCMOS25` | 1 Hz Heartbeat Blinker |
| `led[7:2]` | **`N12..N14`** | Output | `LVCMOS25/33`| 6-Level Audio Peak / VU Meter Bar |

---

## 6. Project Directory Map

```
/run/media/ayoub/Data/Projects/License project/
├── Live_FPGA_Audio_System_Design_Atlys.pdf  <-- Upgraded, publication-quality PDF
├── Live_FPGA_Audio_System_Design_Atlys.tex  <-- LaTeX source (compiled with Tectonic)
├── README.md                                <-- This comprehensive engineering guide
├── constraints/
│   ├── atlys_audio.ucf                      <-- Active audio project pin constraints
│   └── atlys_master.ucf                     <-- Full board master pin reference
├── figures/
│   ├── ac97_frame_timing.png                <-- Frame timing visual diagram
│   ├── dds_sine_wave.png                    <-- DDS accumulator & sine output
│   ├── fir_eq_bode.png                      <-- 3-band equalizer frequency response
│   └── dynamics_transfer_curves.png         <-- Gate & compressor transfer curves
├── hdl/
│   ├── ac97_controller.v                    <-- LM4550 AC-97 Link & FSM controller
│   ├── dds_sine_gen.v                       <-- 18-bit Direct Digital Synthesizer
│   ├── atlys_audio_top.v                    <-- Top-level integration & VU meter
│   ├── sine_lut_256.hex                     <-- Mathematical sine wave lookup table
│   └── tb/
│       ├── tb_dds_sine.v                    <-- Testbench for DDS simulation
│       └── tb_atlys_top.v                   <-- Top-level simulation testbench
└── scripts/
    ├── generate_figures.py                  <-- Diagram generation script (NumPy/Matplotlib)
    └── install_tools_and_rules.sh           <-- Automated Linux udev & tools installer
```

---

## 7. How to Execute Milestone 1 (Step-by-Step)

### Step 1: Run One-Time Driver & Tool Setup
In your terminal, run:
```bash
cd "/run/media/ayoub/Data/Projects/License project/scripts"
chmod +x install_tools_and_rules.sh
./install_tools_and_rules.sh
```

### Step 2: Verify JTAG Enumeration
Confirm your board is detected:
```bash
djtgcfg enum
djtgcfg init -d Atlys
```
Expected output: Target 0 is identified as `XC6SLX45` (IDCODE `0x44008093`).

### Step 3: Run HDL Simulation Locally
Simulate the DDS Sine Wave Generator:
```bash
cd "/run/media/ayoub/Data/Projects/License project"
iverilog -o sim/sim_dds hdl/dds_sine_gen.v hdl/tb/tb_dds_sine.v
vvp sim/sim_dds
gtkwave sim/tb_dds_sine.vcd
```
You will see the 18-bit sine wave oscillate smoothly at $1{,}000\,\text{Hz}$ and switch to $440\,\text{Hz}$!

### Step 4: Physical Test on Hardware
1. Connect your headphones to the **Black 3.5mm Headphone Jack** (`J7` labeled `HP`) or speakers to the **Green Line-Out Jack** (`J5`).
2. Program the synthesized bitstream to the FPGA:
   ```bash
   djtgcfg prog -d Atlys -i 0 -f atlys_audio_top.bit
   ```
3. Set `SW[0] = 0` (DDS mode) and `SW[2:1] = 10` (1 kHz tone).
4. `LD0` turns solid green (codec ready), `LD1` blinks at 1 Hz (heartbeat), and you will hear a clean, pure $1{,}000\,\text{Hz}$ sine wave in your headphones!
