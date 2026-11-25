# Supervisor / Teacher Defense Q&A Cheat Sheet

Keep these answers sharp, honest, and grounded in what is actually built and verified in `01_FPGA_Project/`.

---

### Q1: What have you implemented so far, and what works right now?
**Answer:**  
"Phase 1 of the architecture is implemented in Verilog, simulated, and compiled to a Spartan-6 bitstream (`atlys_audio_top.bit`) with 0 errors and all timing constraints met:
- `ac97_controller.v`: 256-bit/frame AC-97 serializer/deserializer at `12.288 MHz` (`48 kHz` frame rate) with an initialization FSM for the LM4550 codec registers.
- `dds_sine_gen.v`: 24-bit phase accumulator + 256-entry 18-bit signed sine LUT (`440 / 880 / 1000 / 2000 Hz`), verified in `iverilog` + GTKWave (`tb_dds_sine.vcd`).
- `atlys_audio_top.v`: Integrates the source mux (`SW0`: DDS vs. live ADC passthrough, `SW7`: mute), `1.49 Hz` heartbeat LED, and a 6-LED peak VU meter.  
Next step is flashing to the Atlys board and then implementing the 3-band FIR equalizer."

---

### Q2: Why did you choose Xilinx ISE 14.7 instead of Vivado?
**Answer:**  
"The Digilent Atlys board uses a **Spartan-6 (`XC6SLX45-2CSG324`)**. Xilinx Vivado only supports 7-series and newer FPGAs — it does not support Spartan-6 at all. ISE 14.7 WebPACK is the official Xilinx toolchain for Spartan-6."

---

### Q3: Why is `ac97_bitclk` an `input` to the FPGA instead of an `output`?
**Answer:**  
"In the AC-97 standard, the codec (LM4550) is the clock master for the serial link: it derives `12.288 MHz` from its onboard `24.576 MHz` crystal and sends `BITCLK` into the FPGA (`Pin L13`). The FPGA synchronizes to `BITCLK` and drives `SYNC` (`48 kHz`) and `SDATA_OUT` back to the codec."

---

### Q4: How does your DDS generate exact audio frequencies like 440 Hz and 1000 Hz?
**Answer:**  
"Using a 24-bit phase accumulator updated at `sample_tick` ($f_s = 48\text{ kHz}$):
$$f_{\text{out}} = \frac{M \cdot f_s}{2^{24}}$$
For $1000\text{ Hz}$, $M = 349{,}525$. Only the top 8 bits address the 256-sample sine LUT (`sine_lut_256.hex`), while the lower 16 bits provide fractional phase precision ($\Delta f \approx 0.00286\text{ Hz}$)."

---

### Q5: How do you handle two different clocks (`100 MHz` and `12.288 MHz`)?
**Answer:**  
"The `100 MHz` clock (`clk`) only drives system reset and the heartbeat counter (`LD1`). All audio-path modules (`ac97_controller`, `dds_sine_gen`, and the VU peak detector) run synchronously in the `12.288 MHz` `ac97_bitclk` domain, gated by a single-cycle `48 kHz` `sample_tick` enable. Both clocks are constrained in `atlys_audio.ucf` and pass static timing analysis (`+6.223 ns` and `+35.711 ns` setup slack)."

---

### Q6: How is this different from a standard AC-97 lab (like Lab 7)?
**Answer:**  
"A standard AC-97 lab only wires `ADC -> DAC` (talk-through) with basic volume control. In my project, the AC-97 controller is just the I/O front-end; the core contribution is the **real-time DSP & synthesis pipeline** inserted between `ADC/DDS` and `DAC` (DDS tone generator, 6-LED peak VU meter, and the upcoming 3-band FIR equalizer + noise gate + compressor using Spartan-6 `DSP48A1` slices)."

---

### Q7: Why did you use 18-bit signed PCM instead of 16-bit or 24-bit?
**Answer:**  
"The LM4550 AC-97 codec natively supports up to **18-bit** DAC/ADC resolution, and Spartan-6 `DSP48A1` slices have an **18×18 signed multiplier** natively. Matching the data path to 18-bit signed two's complement avoids wasting DSP48A1 resources while preserving the codec's full dynamic range (~108 dB theoretical)."

---

### Q8: How will you fit a multi-tap 3-band FIR filter without running out of DSP slices?
**Answer:**  
"Audio updates at $48\text{ kHz}$, while `ac97_bitclk` runs at $12.288\text{ MHz}$. That gives **256 clock cycles per audio sample** (`12.288 MHz / 48 kHz = 256`). Instead of building 30+ parallel multipliers, we can **time-multiplex** a single `DSP48A1` Multiply-Accumulate (MAC) unit per band over 32–64 clock cycles and still finish well under $5\text{ }\mu\text{s}$ (way below the $20.8\text{ }\mu\text{s}$ sample period)."
