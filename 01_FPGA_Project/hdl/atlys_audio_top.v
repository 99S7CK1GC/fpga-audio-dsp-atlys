// =============================================================================
// Module:      atlys_audio_top.v
// Project:     Live FPGA Audio Enhancement & Synthesis System
// Board:       Digilent Atlys Spartan-6 XC6SLX45-2CSG324
// Description: Top-level integration wiring the LM4550 AC-97 controller,
//              DDS Sine Generator, Source Selector Mux, and LED VU meter.
// =============================================================================

`timescale 1ns / 1ps

module atlys_audio_top (
    // Clock and Reset
    input  wire        clk,          // 100 MHz oscillator (Pin L15)
    input  wire        reset_n,      // Active-low Red Reset Button (Pin T15)
    
    // Physical AC-97 Interface to LM4550 Codec
    input  wire        ac97_bitclk,  // 12.288 MHz bit clock from LM4550 (Pin L13)
    input  wire        ac97_sdi,     // Serial Data In from LM4550 (Pin T18)
    output wire        ac97_sdo,     // Serial Data Out to LM4550 (Pin N16)
    output wire        ac97_sync,    // 48 kHz Frame Sync to LM4550 (Pin U17)
    output wire        ac97_reset,   // Active-low reset to LM4550 (Pin T17)
    
    // User Control Interface
    input  wire [7:0]  sw,           // 8 Slide Switches
                                     // SW[0]: 0 = DDS Sine Wave Tone, 1 = Live Audio Passthrough
                                     // SW[2:1]: DDS Tone (00: 440Hz, 01: 880Hz, 10: 1kHz, 11: 2kHz)
                                     // SW[7]: Mute (1 = Mute sound)
    input  wire [4:0]  btn,          // 5 Push Buttons [btnc, btnu, btnl, btnd, btnr]
    
    // Visual Monitoring
    output wire [7:0]  led           // 8 Green User LEDs (LD0 - LD7)
                                     // LD[0]: Codec Initialized & Ready
                                     // LD[1]: 1 Hz Heartbeat Blinker
                                     // LD[7:2]: 6-level Audio Peak VU Meter
);

    // -------------------------------------------------------------------------
    // 1. Internal Signals
    // -------------------------------------------------------------------------
    wire        sample_tick;
    wire        codec_ready;
    wire [17:0] adc_left;
    wire [17:0] adc_right;
    wire [17:0] dds_pcm;
    reg  [17:0] dac_left;
    reg  [17:0] dac_right;
    reg  [25:0] hb_counter = 26'd0;

    // -------------------------------------------------------------------------
    // 2. Direct Digital Synthesizer (DDS Sine Wave Generator)
    // -------------------------------------------------------------------------
    dds_sine_gen u_dds (
        .clk         (ac97_bitclk),
        .reset_n     (ac97_reset),
        .sample_tick (sample_tick),
        .freq_sel    (sw[2:1]),
        .pcm_out     (dds_pcm)
    );

    // -------------------------------------------------------------------------
    // 2b. Optional Tense Pulsing Siren (SW[3] = 1)
    // -------------------------------------------------------------------------
    reg [15:0] siren_div = 16'd0;
    reg        siren_sq  = 1'b0;
    wire       siren_hi  = hb_counter[22]; // Alternates pitch ~6 times/sec
    wire [15:0] siren_period = siren_hi ? 16'd4654 : 16'd6981; // ~1320 Hz / ~880 Hz at 12.288 MHz
    always @(posedge ac97_bitclk or negedge reset_n) begin
        if (!reset_n) begin
            siren_div <= 16'd0;
            siren_sq  <= 1'b0;
        end else if (siren_div >= siren_period) begin
            siren_div <= 16'd0;
            siren_sq  <= ~siren_sq;
        end else begin
            siren_div <= siren_div + 1'b1;
        end
    end
    wire [17:0] siren_pcm = siren_sq ? 18'sd65535 : -18'sd65535;

    // -------------------------------------------------------------------------
    // 3. Audio Source Multiplexer
    // -------------------------------------------------------------------------
    always @(*) begin
        if (sw[7]) begin
            // Mute active
            dac_left  = 18'sd0;
            dac_right = 18'sd0;
        end else if (sw[3]) begin
            // SW[3] == 1: Tense Pulsing Siren
            dac_left  = siren_pcm;
            dac_right = siren_pcm;
        end else if (!sw[0]) begin
            // SW[0] == 0: Direct Digital Synthesis Sine Wave Test Tone
            dac_left  = dds_pcm;
            dac_right = dds_pcm;
        end else begin
            // SW[0] == 1: Live Audio In from ADC (Mic or Line-In)
            dac_left  = adc_left;
            dac_right = adc_right;
        end
    end

    // -------------------------------------------------------------------------
    // 4. LM4550 AC-97 Codec Controller
    // -------------------------------------------------------------------------
    ac97_controller u_ac97 (
        .clk_100m    (clk),
        .reset_n     (reset_n),
        .ac97_bitclk (ac97_bitclk),
        .ac97_sdi    (ac97_sdi),
        .ac97_sdo    (ac97_sdo),
        .ac97_sync   (ac97_sync),
        .ac97_reset  (ac97_reset),
        .sample_tick (sample_tick),
        .dac_left    (dac_left),
        .dac_right   (dac_right),
        .adc_left    (adc_left),
        .adc_right   (adc_right),
        .codec_ready (codec_ready)
    );

    // -------------------------------------------------------------------------
    // 5. Diagnostics: 1 Hz Heartbeat Blinker on 100 MHz clock
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            hb_counter <= 26'd0;
        end else begin
            hb_counter <= hb_counter + 1'b1;
        end
    end
    wire heartbeat = hb_counter[25]; // Toggles at ~1.49 Hz

    // -------------------------------------------------------------------------
    // 6. Audio Level Peak Detector & 6-LED VU Meter
    // -------------------------------------------------------------------------
    // Compute absolute value of active audio sample |dac_left|
    wire [16:0] abs_audio = dac_left[17] ? (-dac_left[16:0]) : dac_left[16:0];
    reg  [16:0] peak_level = 17'd0;

    // Peak detector with slow exponential decay for smooth visual feedback
    always @(posedge ac97_bitclk or negedge reset_n) begin
        if (!reset_n) begin
            peak_level <= 17'd0;
        end else if (sample_tick) begin
            if (abs_audio > peak_level) begin
                peak_level <= abs_audio; // Fast attack
            end else if (peak_level > 17'd64) begin
                peak_level <= peak_level - 17'd64; // Slow decay
            end
        end
    end

    // 6-level LED Bar (Thresholds scaled across 17-bit amplitude: 0 to 65535+)
    wire vu_bar_0 = (peak_level > 17'd1024);
    wire vu_bar_1 = (peak_level > 17'd4096);
    wire vu_bar_2 = (peak_level > 17'd16384);
    wire vu_bar_3 = (peak_level > 17'd32768);
    wire vu_bar_4 = (peak_level > 17'd65536);
    wire vu_bar_5 = (peak_level > 17'd98304);

    // -------------------------------------------------------------------------
    // 7. LED Output Assignments
    // -------------------------------------------------------------------------
    assign led[0] = codec_ready; // LD0: Codec initialized & ready
    assign led[1] = heartbeat;   // LD1: System alive heartbeat
    assign led[2] = vu_bar_0;    // LD2: Level -36 dB
    assign led[3] = vu_bar_1;    // LD3: Level -24 dB
    assign led[4] = vu_bar_2;    // LD4: Level -12 dB
    assign led[5] = vu_bar_3;    // LD5: Level -6 dB
    assign led[6] = vu_bar_4;    // LD6: Level -3 dB
    assign led[7] = vu_bar_5;    // LD7: Peak / Clip Warning

endmodule
