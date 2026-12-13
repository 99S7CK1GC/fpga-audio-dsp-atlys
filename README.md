# Design and FPGA Implementation of a Real-Time Digital Audio Processing and Synthesis System

Licence Graduation Project (PFE) targeting the **Digilent Atlys** development board (**Xilinx Spartan-6 `XC6SLX45-2CSG324`**) and **LM4550 AC-97 Audio Codec** (`48 kHz`, 18-bit signed PCM, `12.288 MHz` bit clock). Both **VHDL** (primary) and **Verilog** RTL implementations are included under Xilinx ISE 14.7.

---

## System Architecture

```mermaid
flowchart LR
    CLK["100 MHz System Clock (L15)"] --> HB["Heartbeat ~1.49 Hz (LD1)"]
    CLK --> AC97["ac97_controller (256-bit frames @ 48 kHz)"]

    BCLK["12.288 MHz ac97_bitclk (L13)"] --> DDS["dds_sine_gen (24-bit NCO, 256-entry LUT)"]
    BCLK --> SIREN["Pulsing Siren (SW3, 2-FF CDC sync)"]
    BCLK --> AC97

    AC97 -- "adc_left / adc_right (18-bit)" --> MUX["Source Mux (SW7 Mute > SW3 Siren > SW0)"]
    DDS -- "440 / 880 / 1000 / 2000 Hz" --> MUX
    SIREN --> MUX

    MUX -- "dac_left / dac_right (18-bit)" --> AC97
    MUX --> VU["6-LED Peak VU Meter (LD2 - LD7)"]
    AC97 -- "ac97_sdo / ac97_sync / ac97_reset" --> CODEC["LM4550 AC-97 Codec"]
    CODEC -- "ac97_sdi" --> AC97
```

---

## Hardware Controls & Pin Mapping

Verified from [atlys_audio.ucf](01_FPGA_Project/constraints/atlys_audio.ucf) and [atlys_audio_top.vhd](01_FPGA_Project/hdl/atlys_audio_top.vhd):

### Slide Switches (`SW`)

| Switch | Pin | Function |
|---|---|---|
| `SW0` | `A10` | Audio source select: `0` = DDS sine generator, `1` = Live AC-97 ADC loopback |
| `SW2:SW1` | `C14`, `D14` | DDS tone select: `00` = `440 Hz`, `01` = `880 Hz`, `10` = `1000 Hz`, `11` = `2000 Hz` |
| `SW3` | `P15` | Pulsing siren test tone (`1` = enable siren, overrides `SW0`) |
| `SW7` | `E4` | Master mute (`1` = mute DAC output, highest priority) |

### User LEDs (`LD`)

| LED | Pin | Signal / Threshold |
|---|---|---|
| `LD0` | `U18` | `codec_ready` (LM4550 initialization complete) |
| `LD1` | `M14` | `~1.49 Hz` heartbeat (`100 MHz` clock alive) |
| `LD2–LD7` | `N14`, `L14`, `M13`, `D4`, `P16`, `N12` | 6-segment peak-hold VU meter (`-36 dB` up to peak clip) |

### Clocks, Reset & AC-97 Interface

| Signal | Pin | Direction | Description |
|---|---|---|---|
| `clk` | `L15` | `in` | `100 MHz` system oscillator |
| `reset_n` | `T15` | `in` | Active-low system reset (`M0/RESET` button) |
| `ac97_bitclk` | `L13` | `in` | `12.288 MHz` AC-97 bit clock from LM4550 |
| `ac97_sdi` | `T18` | `in` | Serial data in (LM4550 → FPGA) |
| `ac97_sdo` | `N16` | `out` | Serial data out (FPGA → LM4550) |
| `ac97_sync` | `U17` | `out` | `48 kHz` AC-97 frame sync |
| `ac97_reset` | `T17` | `out` | Active-low hardware reset to LM4550 |

---

## Repository Structure

```text
.
├── 01_FPGA_Project/                              # Xilinx ISE 14.7 FPGA project
│   ├── atlys_audio.xise                          # Native ISE 14.7 project file
│   ├── hdl/                                      # VHDL (primary) & Verilog RTL + testbenches
│   │   ├── atlys_audio_top.{vhd,v}               # Top-level (source mux, siren, VU meter, heartbeat)
│   │   ├── ac97_controller.{vhd,v}               # 256-bit/frame AC-97 controller + LM4550 init FSM
│   │   ├── dds_sine_gen.{vhd,v}                  # 24-bit phase-accumulator DDS sine generator
│   │   ├── sine_lut_256.hex                      # 256-entry 18-bit sine LUT
│   │   └── tb/
│   │       ├── tb_dds_sine.{vhd,v}               # DDS testbench (VHDL & Verilog)
│   │       └── tb_atlys_top.v                    # Top-level testbench
│   ├── constraints/                              # Pin & timing constraints (atlys_audio.ucf)
│   ├── scripts/                                  # Build automation & figure generation scripts
│   ├── figures/                                  # Technical plots for report
│   └── Live_FPGA_Audio_System_Design_Atlys.{tex,pdf}
└── 02_Learning_and_Roadmap/                      # Study guides & reference material
    ├── 00_STEP_BY_STEP_LEARNING_ROADMAP.pdf
    ├── fpga_audio_system_design_original_de2.pdf
    └── lab7_audio_ac97.pdf
```

---

## Project Progress

| Phase | Scope | Status | Progress |
|---|---|---|---|
| **0** | Toolchain & Licensing (ISE 14.7, `djtgcfg`, `iverilog`, `ghdl`, `gtkwave`) | Done | 100% |
| **1** | Base System (VHDL & Verilog RTL: `ac97_controller`, `dds_sine_gen`, `atlys_audio_top`, bitstream ready) | Ready for board flash | 85% |
| **2** | 3-Band FIR Equalizer (`DSP48A1` MAC, `Q1.15` coefficients) | Planned | 0% |
| **3** | Dynamics Processing (Noise Gate + 4:1 Compressor) | Planned | 0% |
| **4** | Hardware & Loopback Verification (`< 1 ms` latency) | Planned | 0% |
| **5** | Final LaTeX Report & Defense Slides | Draft ready | 35% |
| **Total** | | | **~40%** |

---

## Technical Figures

| AC-97 Frame Timing | DDS Sine Wave |
| :---: | :---: |
| ![AC-97 Frame Timing](01_FPGA_Project/figures/ac97_frame_timing.png) | ![DDS Sine Wave](01_FPGA_Project/figures/dds_sine_wave.png) |
| **3-Band FIR EQ Bode Plot** | **Dynamics Transfer Curves** |
| ![FIR EQ Bode](01_FPGA_Project/figures/fir_eq_bode.png) | ![Dynamics Transfer Curves](01_FPGA_Project/figures/dynamics_transfer_curves.png) |

---

## Quick Start

### Build Bitstream (Xilinx ISE 14.7)

```bash
cd 01_FPGA_Project
./scripts/build_bitstream.sh
```

### Simulate DDS Sine Generator

**VHDL (`ghdl` + `gtkwave`):**
```bash
cd 01_FPGA_Project
ghdl -a hdl/dds_sine_gen.vhd hdl/tb/tb_dds_sine.vhd
ghdl -e tb_dds_sine
ghdl -r tb_dds_sine --vcd=sim/tb_dds_sine_vhdl.vcd --stop-time=5ms
gtkwave sim/tb_dds_sine_vhdl.vcd &
```

**Verilog (`iverilog` + `vvp` + `gtkwave`):**
```bash
cd 01_FPGA_Project
iverilog -o sim/sim_dds hdl/dds_sine_gen.v hdl/tb/tb_dds_sine.v
vvp sim/sim_dds
gtkwave sim/tb_dds_sine.vcd &
```

### Flash to Digilent Atlys Board

```bash
djtgcfg enum
djtgcfg prog -d Atlys -i 0 -f 01_FPGA_Project/atlys_audio_top.bit
```
