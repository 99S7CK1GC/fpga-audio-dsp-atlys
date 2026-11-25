# Design and FPGA Implementation of a Real-Time Digital Audio Processing and Synthesis System

Licence Graduation Project (PFE) targeting the **Digilent Atlys** development board (**Xilinx Spartan-6 `XC6SLX45-2CSG324`**) and **LM4550 AC-97 Audio Codec** (`48 kHz`, 18-bit signed PCM).

## Repository Structure

```text
.
├── 01_FPGA_Project/              # Complete Xilinx ISE 14.7 FPGA project
│   ├── atlys_audio.xise          # Native ISE 14.7 project file
│   ├── hdl/                      # Verilog RTL modules + testbenches
│   │   ├── atlys_audio_top.v     # Top-level (mux, VU meter, heartbeat, wiring)
│   │   ├── ac97_controller.v     # 256-bit/frame AC-97 controller + LM4550 init FSM
│   │   ├── dds_sine_gen.v        # 24-bit phase-accumulator DDS sine generator
│   │   └── tb/tb_dds_sine.v      # DDS testbench
│   ├── constraints/              # Pin & timing constraints (atlys_audio.ucf)
│   ├── scripts/                  # Build automation & figure generation scripts
│   ├── figures/                  # Technical plots for report
│   └── Live_FPGA_Audio_System_Design_Atlys.{tex,pdf}
└── 02_Learning_and_Roadmap/      # Study guides, roadmap & defense Q&A (MD + PDF)
    ├── 00_PROJECT_ROADMAP.pdf
    ├── 01_PHASE1_UNDERSTANDING_GUIDE.pdf
    ├── 02_TEACHER_DEFENSE_QA.pdf
    ├── 03_PHASE2_3_DSP_PREVIEW.pdf
    └── lab7_audio_ac97.pdf
```

## Project Progress

| Phase | Scope | Status | Progress |
|---|---|---|---|
| **0** | Toolchain & Licensing (ISE 14.7, `djtgcfg`, `iverilog`, `gtkwave`) | Done | 100% |
| **1** | Base System (`ac97_controller`, `dds_sine_gen`, `atlys_audio_top`, bitstream built) | Ready for board flash | 85% |
| **2** | 3-Band FIR Equalizer (`DSP48A1` MAC, `Q1.15` coefficients) | Planned | 0% |
| **3** | Dynamics Processing (Noise Gate + 4:1 Compressor) | Planned | 0% |
| **4** | Hardware & Loopback Verification (`< 1 ms` latency) | Planned | 0% |
| **5** | Final LaTeX Report & Defense Slides | Draft ready | 35% |
| **Total** | | | **~40%** |

## Quick Start

### Build Bitstream (Xilinx ISE 14.7)
```bash
cd 01_FPGA_Project
./scripts/build_bitstream.sh
```

### Simulate DDS Sine Generator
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
