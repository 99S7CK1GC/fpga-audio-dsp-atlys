`timescale 1ns / 1ps

module tb_atlys_top;
    reg clk;
    reg reset_n;
    reg [7:0] sw;
    reg [4:0] btn;
    wire [7:0] led;

    // Instantiate Unit Under Test (UUT)
    atlys_top uut (
        .clk(clk),
        .reset_n(reset_n),
        .sw(sw),
        .btn(btn),
        .led(led)
    );

    // 100 MHz clock generation (10 ns period)
    always #5 clk = ~clk;

    initial begin
        $dumpfile("tb_atlys_top.vcd");
        $dumpvars(0, tb_atlys_top);

        clk = 0;
        reset_n = 0;
        sw = 8'h00;
        btn = 5'h00;

        #100;
        reset_n = 1; // Release reset

        #200;
        sw = 8'b1100_1010;
        btn = 5'b00101;

        #500;
        $display("Simulation complete. LED state = %b", led);
        $finish;
    end
endmodule
