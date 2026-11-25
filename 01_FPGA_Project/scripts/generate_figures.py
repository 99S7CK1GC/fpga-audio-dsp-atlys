#!/usr/bin/env python3
"""
Generate publication-quality diagrams for the Live FPGA Audio Enhancement System
Target: Digilent Atlys Spartan-6 XC6SLX45 + National Semiconductor LM4550 AC-97 Codec
Dependencies: pure numpy + matplotlib
"""

import os
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

output_dir = os.path.join(os.path.dirname(__file__), "..", "figures")
os.makedirs(output_dir, exist_ok=True)

# 1. AC-97 Frame Timing Diagram
def generate_ac97_timing():
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(10, 4.2), sharex=True, gridspec_kw={'height_ratios': [1, 2]})
    t = np.arange(0, 256)
    
    sync = np.zeros(256)
    sync[0:16] = 1.0
    
    ax1.step(t, sync, where='post', color='#0066cc', linewidth=2.0)
    ax1.set_ylim(-0.2, 1.3)
    ax1.set_ylabel("SYNC (48 kHz)", fontsize=10, fontweight='bold', color='#004488')
    ax1.grid(True, linestyle=':', alpha=0.6)
    ax1.set_yticks([0, 1])
    ax1.set_yticklabels(['0', '3.3V'])
    
    slots = [
        (0, 16, "Slot 0: Tag\n(Valid bits)", "#ffd1dc"),
        (16, 36, "Slot 1: Reg Addr\n(R/W + Index)", "#c1e1c1"),
        (36, 56, "Slot 2: Reg Data\n(16-bit write)", "#cbe3fb"),
        (56, 76, "Slot 3: Left Audio\n(18/20-bit PCM)", "#ffe5b4"),
        (76, 96, "Slot 4: Right Audio\n(18/20-bit PCM)", "#e6e6fa"),
        (96, 256, "Slots 5-12: Unused / Secondary Channels\n(160 bits padding)", "#f0f0f0")
    ]
    
    ax2.set_xlim(0, 256)
    ax2.set_ylim(0, 1)
    for start, end, label, color in slots:
        ax2.axvspan(start, end, facecolor=color, edgecolor='#444444', linewidth=1.2, alpha=0.85)
        mid = (start + end) / 2
        ax2.text(mid, 0.5, label, ha='center', va='center', fontsize=8.5, fontweight='semibold', rotation=0 if (end-start)>30 else 90)
        
    ax2.set_xlabel("Bit Clocks (0 to 255) @ BIT_CLK = 12.288 MHz (1 Frame = 20.833 µs / 48 kHz)", fontsize=9.5, fontweight='bold')
    ax2.set_ylabel("Serial Frame", fontsize=10, fontweight='bold', color='#004488')
    ax2.set_yticks([])
    
    fig.suptitle("LM4550 AC-97 Serial Link Frame Structure (256 Bits / 48 kHz Frame)", fontsize=11.5, fontweight='bold')
    plt.tight_layout()
    plt.savefig(os.path.join(output_dir, "ac97_frame_timing.png"), dpi=200)
    plt.close()

# 2. DDS Sine Wave Generator Architecture & Phase Accumulator
def generate_dds_plot():
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10.5, 3.8))
    
    fs = 48000
    N = 24
    M_1k = round(1000 * (2**N) / fs)
    
    n = np.arange(0, 48)
    phase_1k = (n * M_1k) % (2**N)
    sine_1k = np.sin(2 * np.pi * phase_1k / (2**N))
    
    ax1.plot(n, phase_1k / (2**N), 's--', color='#cc3300', linewidth=1.5, markersize=3.5, label='Phase θ[n] (mod 2^N)')
    ax1.set_title("DDS Phase Accumulator (f_out = 1.0 kHz)", fontsize=10.5, fontweight='bold')
    ax1.set_xlabel("Sample index n (at fs = 48 kHz, Ts = 20.8 µs)", fontsize=8.5)
    ax1.set_ylabel("Normalized Phase (0 to 1.0)", fontsize=9)
    ax1.grid(True, linestyle=':', alpha=0.6)
    ax1.legend(loc='lower right', fontsize=8.5)
    
    ax2.plot(n, sine_1k, 'o-', color='#008844', linewidth=1.8, markersize=3.5, label='Synthesized Sine Output')
    ax2.set_title("Quantized PCM Sine Output (18-bit)", fontsize=10.5, fontweight='bold')
    ax2.set_xlabel("Sample index n (at fs = 48 kHz)", fontsize=8.5)
    ax2.set_ylabel("Normalized Amplitude (-1.0 to +1.0)", fontsize=9)
    ax2.grid(True, linestyle=':', alpha=0.6)
    ax2.legend(loc='lower right', fontsize=8.5)
    
    plt.tight_layout()
    plt.savefig(os.path.join(output_dir, "dds_sine_wave.png"), dpi=200)
    plt.close()

# 3. 3-Band FIR Equalizer Frequency Response (Pure NumPy Sinc Filter)
def generate_eq_bode():
    fs = 48000
    N_taps = 65
    m = np.arange(N_taps) - (N_taps - 1) / 2
    
    # Low-pass filter (fc = 300 Hz)
    fc_low = 300 / fs
    h_low = 2 * fc_low * np.sinc(2 * fc_low * m) * np.hamming(N_taps)
    h_low /= np.sum(h_low)
    
    # High-pass filter (fc = 3000 Hz)
    fc_high = 3000 / fs
    h_low_for_high = 2 * fc_high * np.sinc(2 * fc_high * m) * np.hamming(N_taps)
    h_low_for_high /= np.sum(h_low_for_high)
    h_high = -h_low_for_high
    h_high[(N_taps - 1) // 2] += 1.0
    
    # Band-pass filter (300 Hz to 3000 Hz)
    delta = np.zeros(N_taps)
    delta[(N_taps - 1) // 2] = 1.0
    h_mid = delta - h_low - h_high
    
    # Compute frequency response via FFT
    n_fft = 4096
    freqs = np.linspace(0, fs / 2, n_fft // 2 + 1)
    
    H_low = np.abs(np.fft.rfft(h_low, n_fft))
    H_mid = np.abs(np.fft.rfft(h_mid, n_fft))
    H_high = np.abs(np.fft.rfft(h_high, n_fft))
    
    plt.figure(figsize=(9, 3.8))
    plt.semilogx(freqs, 20 * np.log10(H_low + 1e-6), label='Low Band (Bass < 300 Hz)', color='#cc2200', linewidth=2)
    plt.semilogx(freqs, 20 * np.log10(H_mid + 1e-6), label='Mid Band (300 Hz - 3 kHz)', color='#008800', linewidth=2)
    plt.semilogx(freqs, 20 * np.log10(H_high + 1e-6), label='High Band (Treble > 3 kHz)', color='#0055cc', linewidth=2)
    
    plt.title("3-Band Audio Equalizer Frequency Response (fs = 48 kHz)", fontsize=11, fontweight='bold')
    plt.xlabel("Frequency [Hz]", fontsize=9.5)
    plt.ylabel("Magnitude [dB]", fontsize=9.5)
    plt.grid(True, which="both", ls=":", alpha=0.6)
    plt.ylim(-45, 5)
    plt.xlim(20, 20000)
    plt.axvline(300, color='gray', linestyle='--', alpha=0.7)
    plt.axvline(3000, color='gray', linestyle='--', alpha=0.7)
    plt.legend(loc='lower left', fontsize=8.5)
    plt.tight_layout()
    plt.savefig(os.path.join(output_dir, "fir_eq_bode.png"), dpi=200)
    plt.close()

# 4. Compressor & Noise Gate Transfer Curve
def generate_dynamics_curves():
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(9.5, 3.8))
    
    in_db = np.linspace(-60, 0, 200)
    
    # Noise Gate: Threshold = -40 dB
    gate_thresh = -40
    gate_out = np.where(in_db < gate_thresh, in_db - 30, in_db)
    
    ax1.plot(in_db, in_db, 'k--', alpha=0.5, label='1:1 Unity Gain')
    ax1.plot(in_db, gate_out, color='#990099', linewidth=2.2, label='Noise Gate Active')
    ax1.axvline(gate_thresh, color='#cc0000', linestyle=':', label='Threshold (-40 dB)')
    ax1.set_title("Noise Gate Transfer Function", fontsize=10.5, fontweight='bold')
    ax1.set_xlabel("Input Level [dBFS]", fontsize=8.5)
    ax1.set_ylabel("Output Level [dBFS]", fontsize=8.5)
    ax1.grid(True, linestyle=':', alpha=0.6)
    ax1.legend(loc='upper left', fontsize=8)
    
    # Compressor: Threshold = -18 dB, Ratio = 4:1
    comp_thresh = -18
    ratio = 4.0
    comp_out = np.where(in_db > comp_thresh, comp_thresh + (in_db - comp_thresh)/ratio, in_db)
    
    ax2.plot(in_db, in_db, 'k--', alpha=0.5, label='1:1 Unity Gain')
    ax2.plot(in_db, comp_out, color='#e65c00', linewidth=2.2, label='Compressed (4:1)')
    ax2.axvline(comp_thresh, color='#cc0000', linestyle=':', label='Threshold (-18 dB)')
    ax2.set_title("Compressor Transfer Function", fontsize=10.5, fontweight='bold')
    ax2.set_xlabel("Input Level [dBFS]", fontsize=8.5)
    ax2.set_ylabel("Output Level [dBFS]", fontsize=8.5)
    ax2.grid(True, linestyle=':', alpha=0.6)
    ax2.legend(loc='upper left', fontsize=8)
    
    plt.tight_layout()
    plt.savefig(os.path.join(output_dir, "dynamics_transfer_curves.png"), dpi=200)
    plt.close()

if __name__ == "__main__":
    print("Generating figures...")
    generate_ac97_timing()
    generate_dds_plot()
    generate_eq_bode()
    generate_dynamics_curves()
    print("All figures successfully created in:", output_dir)
