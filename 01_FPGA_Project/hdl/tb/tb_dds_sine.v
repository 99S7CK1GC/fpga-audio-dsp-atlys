`timescale 1ns / 1ps

module tb_dds_sine;
    reg        clk;
    reg        reset_n;
    reg        sample_tick;
    reg  [1:0] freq_sel;
    wire [17:0] pcm_out;

    // Instantiate DDS
    dds_sine_gen uut (
        .clk         (clk),
        .reset_n     (reset_n),
        .sample_tick (sample_tick),
        .freq_sel    (freq_sel),
        .pcm_out     (pcm_out)
    );

    // 12.288 MHz bit clock (~81.38 ns period)
    always #40.69 clk = ~clk;

    // 48 kHz sample tick strobe (every 256 bitclk cycles)
    reg [7:0] tick_counter = 8'd0;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            tick_counter <= 8'd0;
            sample_tick  <= 1'b0;
        end else begin
            tick_counter <= tick_counter + 1'b1;
            sample_tick  <= (tick_counter == 8'd0);
        end
    end

    initial begin
        $dumpfile("sim/tb_dds_sine.vcd");
        $dumpvars(0, tb_dds_sine);

        clk = 0;
        reset_n = 0;
        freq_sel = 2'b10; // 1000 Hz calibration tone

        #500;
        reset_n = 1;

        // Run simulation for 2 ms (approx 96 audio samples = 2 full cycles of 1 kHz)
        #2_000_000;

        // Switch to 440 Hz
        freq_sel = 2'b00;
        #2_000_000;

        $display("DDS Simulation completed successfully!");
        $finish;
    end
endmodule
