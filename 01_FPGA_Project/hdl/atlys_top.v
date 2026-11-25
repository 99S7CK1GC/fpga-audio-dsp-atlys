// =============================================================================
// Project: Digilent Atlys Spartan-6 XC6SLX45 Starter Blink & Switch Test
// Board:   Digilent Atlys (XC6SLX45-2CSG324)
// Clock:   100 MHz oscillator on Pin L15
// =============================================================================

`timescale 1ns / 1ps

module atlys_top (
    input  wire       clk,        // 100 MHz onboard oscillator (Pin L15)
    input  wire       reset_n,    // Active-low Red Reset button (Pin T15)
    input  wire [7:0] sw,         // 8 Slide Switches (SW0 - SW7)
    input  wire [4:0] btn,        // 5 Push Buttons [btnc, btnu, btnl, btnd, btnr]
    output wire [7:0] led         // 8 Green User LEDs (LD0 - LD7)
);

    // 27-bit counter for clock division (100 MHz -> ~0.74 Hz for bit 26)
    reg [26:0] counter = 27'd0;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            counter <= 27'd0;
        end else begin
            counter <= counter + 1'b1;
        end
    end

    // LED assignments:
    // - LD0: Heartbeat blink (~0.74 Hz from bit 26)
    // - LD1: Faster blink (~1.49 Hz from bit 25)
    // - LD2..LD7: Interactive feedback controlled by switches XOR'd with buttons
    assign led[0] = counter[26];
    assign led[1] = counter[25];
    assign led[2] = sw[2] ^ btn[0]; // btn[0] = btnc
    assign led[3] = sw[3] ^ btn[1]; // btn[1] = btnu
    assign led[4] = sw[4] ^ btn[2]; // btn[2] = btnl
    assign led[5] = sw[5] ^ btn[3]; // btn[3] = btnd
    assign led[6] = sw[6] ^ btn[4]; // btn[4] = btnr
    assign led[7] = sw[7];

endmodule
