# Start Here: Zero-to-Project Guide (From Basic Digital Circuits)

This guide assumes **only** basic digital logic (binary/two's complement, logic gates, multiplexers, flip-flops, counters, and state machines). Every concept in your graduation project is built directly from those blocks.

---

## 1. What Is an FPGA & the Digilent Atlys Board?

### From Breadboard Logic to an FPGA
- On a breadboard, if you want a counter or a multiplexer, you wire physical `74LSxx` chips together.
- An **FPGA (Field-Programmable Gate Array)** is one chip containing thousands of programmable logic blocks:
  - **LUT (Look-Up Table):** A tiny programmable truth table (implements any `AND`, `OR`, `XOR`, `MUX` function).
  - **Flip-Flop (DFF):** Stores 1 bit on every rising clock edge (`posedge clk`).
  - **BRAM (Block RAM):** Small on-chip memory blocks.
  - **`DSP48A1` Slices:** Built-in fast hardware multipliers + adders (used later for audio filters).
- **Important mental shift:** Verilog is **not** software like C or Python. Everything inside an FPGA runs **in parallel** at the same time, because Verilog describes actual wires, gates, and flip-flops.

### Your Board: Digilent Atlys
- **Main chip:** Xilinx **Spartan-6 `XC6SLX45`** FPGA.
- **Onboard clock (`clk`, pin `L15`):** A $100\text{ MHz}$ crystal oscillator (ticks 100 million times per second).
- **User I/O you use:**
  - `sw[7:0]`: 8 slide switches (inputs: `0` = down, `1` = up).
  - `led[7:0]`: 8 green LEDs (outputs: `1` = ON, `0` = OFF).
  - `reset_n` (pin `T15`): Red push button (active-low: `0` when pressed).
- **Audio chip (`LM4550`):** Sits next to the 4 audio jacks (`J4` Line-In, `J5` Line-Out, `J6` Mic-In, `J7` Headphone-Out).

---

## 2. How Digital Audio Works (Sound $\rightarrow$ Binary $\rightarrow$ Sound)

Sound in the real world is a **continuous voltage wave** (from a microphone) or speaker vibration. Digital circuits only understand `0`s and `1`s. Converting between them takes two steps:

1. **Sampling ($f_s = 48{,}000\text{ Hz}$):**  
   We measure the voltage wave **48,000 times every second** (once every $20.83\text{ }\mu\text{s}$). Why $48\text{ kHz}$? Human hearing goes up to $\sim 20\text{ kHz}$; by the **Nyquist theorem**, you must sample at more than twice the highest frequency ($2 \times 20\text{ kHz} = 40\text{ kHz} < 48\text{ kHz}$).

2. **Quantization (18-bit Signed Two's Complement / PCM):**  
   Each snapshot is stored as an **18-bit signed binary number**:
   - `0` = silence (middle of the wave)
   - `+131,071` ($2^{17}-1$) = maximum positive peak
   - `-131,071` = maximum negative peak

### What Does the LM4550 Codec Do?
**Codec** = **Co**der / **Dec**oder. It is the translator between the analog audio jacks and the FPGA:
- **ADC (Analog-to-Digital Converter):** Turns microphone / line-in voltage into 18-bit numbers and sends them to the FPGA.
- **DAC (Digital-to-Analog Converter):** Takes 18-bit numbers from the FPGA and turns them into smooth analog voltage for your headphones (`J7`).

---

## 3. What Is the Idea of Your Project?

Your project turns the Spartan-6 FPGA into a **real-time hardware audio synthesizer and effects processor** (with $< 1\text{ ms}$ delay, no CPU or operating system):

1. **Synthesize a Test Tone (`dds_sine_gen.v`)** — *Done*  
   Generate pure musical/calibration sine waves (`440 Hz`, `880 Hz`, `1 kHz`, `2 kHz`) inside the FPGA so we can test the headphones even with no microphone plugged in.
2. **Stream Audio To/From the Codec (`ac97_controller.v`)** — *Done*  
   Wake up the `LM4550` chip and continuously exchange 18-bit audio samples at $48\text{ kHz}$.
3. **Equalize the Audio (Phase 2 — 3-Band FIR Equalizer)** — *Next*  
   Just like Bass / Mid / Treble knobs on a stereo: separate low ($<300\text{ Hz}$), middle ($300–3000\text{ Hz}$), and high ($>3000\text{ Hz}$) frequencies and let switches boost or cut each band.
4. **Clean Up & Protect the Volume (Phase 3 — Noise Gate + Compressor)** — *Next*  
   - **Noise Gate:** Automatically mutes quiet background hiss when nobody is talking.
   - **Compressor:** Automatically turns down sudden loud spikes so the audio never clips/distorts.
5. **Visual VU Meter (`atlys_audio_top.v`)** — *Done*  
   Light up `LD2..LD7` as a live volume bar graph.

---

## 4. Mapping Your Project to Basic Digital Circuits You Know

| Project Block | What It Really Is in Digital Logic |
|---|---|
| `dds_sine_gen.v` | A **24-bit adder + register** (counter that adds $M$ instead of $+1$) + a **256-entry ROM** (lookup table of sine values). |
| `ac97_controller.v` | A **256-bit shift register** (parallel-to-serial & serial-to-parallel) controlled by a **Finite State Machine (FSM)**. |
| Source Selector (`SW[0]`) | A **2-to-1 Multiplexer** choosing between `dds_pcm` (`0`) and live `adc_left/right` (`1`). |
| Mute (`SW[7]`) | A **2-to-1 Multiplexer** forcing output to `0` when `SW[7] == 1`. |
| VU Meter (`LD2..LD7`) | **Magnitude comparators** (`peak_level > threshold`) driving 6 LEDs. |
| Heartbeat (`LD1`) | A **26-bit binary counter** clocked at $100\text{ MHz}$; its MSB toggles at $\sim 1.49\text{ Hz}$ so you can visually see the FPGA is alive. |

---

## 5. Quick Self-Check (3 Questions)
1. Why is `18-bit signed` able to represent both positive and negative wave values?
2. In your own words, what is the difference between an **ADC** and a **DAC** on the `LM4550`?
3. If `SW[0] = 0` and `SW[7] = 0`, what basic digital circuit selects `dds_pcm` to go to the headphones?
