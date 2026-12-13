// =============================================================================
// Module:      dds_sine_gen.v
// Project:     Live FPGA Audio Enhancement & Synthesis System
// Description: Direct Digital Synthesizer (Numerically Controlled Oscillator)
//              Generates calibrated 18-bit signed PCM sine wave samples at 48 kHz.
//
// Mathematical Theory:
//   Phase Accumulator (N=24 bits):
//     phase[n] = (phase[n-1] + M) mod 2^N
//     f_out = (M * f_s) / 2^N
//     For f_s = 48000 Hz, N = 24:
//       1000 Hz tone -> M = round(1000 * 2^24 / 48000) = 349525
//        440 Hz tone -> M = round(440  * 2^24 / 48000) = 153791
//        880 Hz tone -> M = round(880  * 2^24 / 48000) = 307583
//       2000 Hz tone -> M = round(2000 * 2^24 / 48000) = 699051
// =============================================================================

`timescale 1ns / 1ps

module dds_sine_gen (
    input  wire        clk,        // System clock (or 12.288 MHz bitclk)
    input  wire        reset_n,    // Active-low reset
    input  wire        sample_tick,// Strobe high for 1 cycle at 48 kHz
    input  wire [1:0]  freq_sel,   // 00: 440 Hz, 01: 880 Hz, 10: 1000 Hz, 11: 2000 Hz
    output reg  [17:0] pcm_out     // 18-bit signed PCM audio output
);

    // 24-bit Phase Accumulator
    reg [23:0] phase_acc = 24'd0;
    reg [23:0] freq_ctrl_word;

    // Select frequency tuning word M
    always @(*) begin
        case (freq_sel)
            2'b00:   freq_ctrl_word = 24'd153791; // 440 Hz (Standard Concert A)
            2'b01:   freq_ctrl_word = 24'd307583; // 880 Hz (A5)
            2'b10:   freq_ctrl_word = 24'd349525; // 1000 Hz (Calibration standard)
            2'b11:   freq_ctrl_word = 24'd699051; // 2000 Hz
            default: freq_ctrl_word = 24'd349525;
        endcase
    end

    // Accumulator advancement
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            phase_acc <= 24'd0;
        end else if (sample_tick) begin
            phase_acc <= phase_acc + freq_ctrl_word;
        end
    end

    // Sine Table Address: Top 8 bits of accumulator (256 entries in full wave)
    wire [7:0] lut_addr = phase_acc[23:16];

    // Sine Lookup Table (18-bit signed PCM: -131071 to +131071)
    // Distributed RAM avoids Spartan-6 RAMB8BWER initialization errata (AR#39999)
    (* ram_style = "distributed" *) reg signed [17:0] sine_lut [0:255];

    initial begin
        // Initialize lookup table with mathematical sine values: round(131071 * sin(2*pi*i/256))
        $readmemh("sine_lut_256.hex", sine_lut);
    end

    always @(posedge clk) begin
        if (sample_tick) begin
            pcm_out <= sine_lut[lut_addr];
        end
    end

endmodule
