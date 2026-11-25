# Phase 2 & 3 Preview — DSP Theory You Will Implement Next

Use this guide to understand the math *before* we write the Verilog for Phases 2 and 3.

---

## 1. Fixed-Point Arithmetic (`Q1.15`) on FPGA

FPGAs don't natively run IEEE-754 floating-point cheaply, so real-time audio DSP uses **fixed-point integers**:

- **`Q1.15` format (16-bit signed):**
  - 1 sign bit + 15 fractional bits.
  - Represents numbers in $[-1.0,\; +1.0 - 2^{-15}]$.
  - Conversion from float $c$: $c_{\text{fixed}} = \text{round}(c \times 2^{15}) = \text{round}(c \times 32768)$.
- **Multiplying 18-bit audio (`Q1.17`) by `Q1.15` coefficient:**
  - Product is $18 + 16 = 34\text{ bits}$ (`Q2.32`).
  - To return to `Q1.17` (18-bit audio), we arithmetically shift right by 15 bits (`>>> 15`) and saturate/clamp if needed.
  - Why does this fit Spartan-6 perfectly? Each **`DSP48A1`** slice has a native **18×18 signed multiplier** + **48-bit accumulator**!

---

## 2. Phase 2: 3-Band FIR Equalizer

### Equation
An $N$-tap Finite Impulse Response (FIR) filter computes:
$$y[n] = \sum_{k=0}^{N-1} h[k] \cdot x[n - k]$$

- $x[n]$: current 18-bit audio sample
- $x[n-k]$: past samples stored in a delay line (shift register or small Block RAM)
- $h[k]$: filter coefficients (`Q1.15`)

### Why FIR instead of IIR?
1. **Guaranteed stability:** No feedback poles, so fixed-point rounding can never cause oscillation.
2. **Linear phase (symmetric coefficients):** Preserves audio waveform timing/phase across frequencies.

### 3-Band Architecture
We split the input $x[n]$ into three parallel bands at $f_s = 48\text{ kHz}$:
1. **Low-Pass Filter (LPF):** $f_c = 300\text{ Hz}$ (bass)
2. **Band-Pass Filter (BPF):** $300\text{ Hz}–3000\text{ Hz}$ (vocals / midrange)
3. **High-Pass Filter (HPF):** $f_c = 3000\text{ Hz}$ (treble)

Then recombine with switchable gains ($G_L, G_M, G_H$ controlled by `SW[5:3]`):
$$y_{\text{eq}}[n] = G_L \cdot y_{\text{LPF}}[n] + G_M \cdot y_{\text{BPF}}[n] + G_H \cdot y_{\text{HPF}}[n]$$

### Time-Multiplexed MAC Trick
Because $f_{\text{clk}} = 12.288\text{ MHz}$ and $f_s = 48\text{ kHz}$, we have **256 clock cycles** per sample. A 64-tap FIR filter only needs 64 cycles on **1 `DSP48A1` slice**!

---

## 3. Phase 3: Dynamics Processing (Noise Gate + Compressor)

### Step A — Envelope Detector
Measures the short-term amplitude $E[n]$ of the audio signal (already started in `atlys_audio_top.v`'s VU peak detector):
- **Attack:** fast rise when $|x[n]| > E[n-1]$
- **Release:** slow decay when $|x[n]| \le E[n-1]$

### Step B — Noise Gate
Silences low-level background hiss when nobody is speaking/playing:
- If $E[n] < T_{\text{gate}}$ (e.g., `-40 dBFS` $\approx 1311$ in 18-bit): attenuate output (multiply by $0$ or smooth gain ramp).
- Else: pass at unity gain ($1.0$).

### Step C — 4:1 Dynamic Range Compressor
Prevents loud peaks from clipping while keeping quiet parts audible:
- If $E[n] \le T_{\text{comp}}$ (e.g., `-18 dBFS`): gain $= 1.0$.
- If $E[n] > T_{\text{comp}}$: reduce excess above threshold by $4:1$:
  $$y_{\text{env}} = T_{\text{comp}} + \frac{E[n] - T_{\text{comp}}}{4}$$
  *(Division by 4 in hardware is a free bit-shift `>>> 2`!)*
