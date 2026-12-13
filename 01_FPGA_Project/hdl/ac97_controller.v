// =============================================================================
// Module:      ac97_controller.v
// Project:     Live FPGA Audio Enhancement & Synthesis System
// Description: Master Controller for the National Semiconductor LM4550 AC-97 Codec
//              Generates 48 kHz SYNC framing, serializes DAC playback samples,
//              deserializes ADC record samples, and executes register config FSM.
//
// Interface:
//   - ac97_bitclk: 12.288 MHz clock driven by LM4550
//   - ac97_sync:   48 kHz frame synchronization output (High for first 16 bits)
//   - ac97_sdo:    Serial data out (FPGA -> Codec)
//   - ac97_sdi:    Serial data in  (Codec -> FPGA)
//   - ac97_reset:  Active-low hardware reset to Codec
// =============================================================================

`timescale 1ns / 1ps

module ac97_controller (
    input  wire        clk_100m,      // 100 MHz board clock (for reset timing)
    input  wire        reset_n,       // System reset (active-low)
    
    // Physical AC-97 Bus to LM4550
    input  wire        ac97_bitclk,   // 12.288 MHz from LM4550 (Pin L13)
    input  wire        ac97_sdi,      // Serial Data In from LM4550 (Pin T18)
    output reg         ac97_sdo,      // Serial Data Out to LM4550 (Pin N16)
    output reg         ac97_sync,     // 48 kHz Frame Sync to LM4550 (Pin U17)
    output reg         ac97_reset,    // Active-Low Hardware Reset (Pin T17)
    
    // Internal Audio Streaming Interface (Synchronous to ac97_bitclk)
    output reg         sample_tick,   // Pulses high for 1 bitclk at start of new frame
    input  wire [17:0] dac_left,      // 18-bit DAC Left Playback Sample
    input  wire [17:0] dac_right,     // 18-bit DAC Right Playback Sample
    output reg  [17:0] adc_left,      // 18-bit ADC Left Record Sample
    output reg  [17:0] adc_right,     // 18-bit ADC Right Record Sample
    output reg         codec_ready    // High when initialization sequence completes
);

    // -------------------------------------------------------------------------
    // 1. Hardware Reset Generation (Hold LM4550 reset low for > 1 µs at power-up)
    // -------------------------------------------------------------------------
    reg [19:0] rst_counter = 20'd0;
    always @(posedge clk_100m or negedge reset_n) begin
        if (!reset_n) begin
            rst_counter <= 20'd0;
            ac97_reset  <= 1'b0;
        end else begin
            if (rst_counter < 20'd200_000) begin // 2 ms delay at 100 MHz
                rst_counter <= rst_counter + 1'b1;
                ac97_reset  <= 1'b0;
            end else begin
                ac97_reset  <= 1'b1; // De-assert reset (Codec active)
            end
        end
    end

    // -------------------------------------------------------------------------
    // 2. 256-Bit Frame Counter (Operates on 12.288 MHz bitclk)
    // -------------------------------------------------------------------------
    reg [7:0] bit_cnt = 8'd0;
    
    always @(posedge ac97_bitclk or negedge ac97_reset) begin
        if (!ac97_reset) begin
            bit_cnt     <= 8'd0;
            ac97_sync   <= 1'b0;
            sample_tick <= 1'b0;
        end else begin
            bit_cnt <= bit_cnt + 1'b1;
            
            // SYNC is HIGH during Slot 0 (bits 0 to 15), LOW otherwise
            if (bit_cnt >= 8'd0 && bit_cnt < 8'd16) begin
                ac97_sync <= 1'b1;
            end else begin
                ac97_sync <= 1'b0;
            end
            
            // Strobe sample_tick at bit 0 of each frame
            sample_tick <= (bit_cnt == 8'd0);
        end
    end

    // -------------------------------------------------------------------------
    // 3. Register Initialization State Machine
    // -------------------------------------------------------------------------
    // Configures LM4550 internal registers during the first frames:
    //   - Reg 0x02: Master Volume (0x0000 = 0 dB / unmuted)
    //   - Reg 0x04: Headphone Volume (0x0000 = 0 dB / unmuted)
    //   - Reg 0x1A: Record Select (0x0000 = Mic In, or 0x0404 = Line In)
    //   - Reg 0x1C: Record Gain (0x0F0F = +22.5 dB gain)
    // -------------------------------------------------------------------------
    reg [3:0]  cfg_step = 4'd0;
    reg [15:0] frame_wait = 16'd0;
    reg        send_reg_cmd = 1'b0;
    reg [6:0]  reg_addr;
    reg [15:0] reg_data;

    always @(posedge ac97_bitclk or negedge ac97_reset) begin
        if (!ac97_reset) begin
            cfg_step     <= 4'd0;
            frame_wait   <= 16'd0;
            send_reg_cmd <= 1'b0;
            reg_addr     <= 7'd0;
            reg_data     <= 16'd0;
        end else if (bit_cnt == 8'd255) begin // At end of each frame
            case (cfg_step)
                4'd0: begin // Wait 1000 frames for codec PLL to lock (~20 ms)
                    if (frame_wait < 16'd1000) begin
                        frame_wait <= frame_wait + 1'b1;
                    end else begin
                        frame_wait <= 16'd0;
                        cfg_step   <= 4'd1;
                    end
                end
                4'd1: begin // Reg 0x26: Powerdown Control (0x0000 = Power ON all)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h26;
                    reg_data     <= 16'h0000;
                    cfg_step     <= 4'd2;
                end
                4'd2: begin // Reg 0x02: Master Volume (0 dB, unmuted)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h02;
                    reg_data     <= 16'h0000;
                    cfg_step     <= 4'd3;
                end
                4'd3: begin // Reg 0x04: Headphone Volume (0 dB, unmuted)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h04;
                    reg_data     <= 16'h0000;
                    cfg_step     <= 4'd4;
                end
                4'd4: begin // Reg 0x18: PCM Out Volume (0 dB, unmuted)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h18;
                    reg_data     <= 16'h0808;
                    cfg_step     <= 4'd5;
                end
                4'd5: begin // Reg 0x1A: Record Select (0x0404 = Line-In)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h1A;
                    reg_data     <= 16'h0404;
                    cfg_step     <= 4'd6;
                end
                4'd6: begin // Reg 0x1C: Record Gain (+12 dB)
                    send_reg_cmd <= 1'b1;
                    reg_addr     <= 7'h1C;
                    reg_data     <= 16'h0808;
                    cfg_step     <= 4'd7;
                end
                4'd7: begin // Pause 16 frames, then refresh config loop
                    send_reg_cmd <= 1'b0;
                    if (frame_wait < 16'd16) begin
                        frame_wait <= frame_wait + 1'b1;
                    end else begin
                        frame_wait <= 16'd0;
                        cfg_step   <= 4'd1;
                    end
                end
                default: begin
                    send_reg_cmd <= 1'b0;
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 4. Serializer: Outgoing Data Stream (SDATA_OUT driven on rising edge, sampled by LM4550 on falling edge)
    // -------------------------------------------------------------------------
    reg [17:0] latched_dac_left;
    reg [17:0] latched_dac_right;

    always @(posedge ac97_bitclk or negedge ac97_reset) begin
        if (!ac97_reset) begin
            ac97_sdo          <= 1'b0;
            latched_dac_left  <= 18'd0;
            latched_dac_right <= 18'd0;
        end else begin
            case (bit_cnt)
                // --- Slot 0: Tag Phase (bits 0 to 15) ---
                8'd0:  ac97_sdo <= 1'b1;          // Bit 0: Frame Valid
                8'd1:  ac97_sdo <= send_reg_cmd;  // Bit 1: Slot 1 (Command Addr Valid)
                8'd2:  ac97_sdo <= send_reg_cmd;  // Bit 2: Slot 2 (Command Data Valid)
                8'd3:  ac97_sdo <= 1'b1;          // Bit 3: Slot 3 (Left PCM Valid)
                8'd4:  ac97_sdo <= 1'b1;          // Bit 4: Slot 4 (Right PCM Valid)
                8'd5, 8'd6, 8'd7, 8'd8, 8'd9, 8'd10, 8'd11, 8'd12, 8'd13, 8'd14, 8'd15:
                       ac97_sdo <= 1'b0;

                // --- Slot 1: Command Address (bits 16 to 35) ---
                8'd16: ac97_sdo <= 1'b0;          // Bit 16: Read/Write (0 = Write)
                8'd17: ac97_sdo <= reg_addr[6];
                8'd18: ac97_sdo <= reg_addr[5];
                8'd19: ac97_sdo <= reg_addr[4];
                8'd20: ac97_sdo <= reg_addr[3];
                8'd21: ac97_sdo <= reg_addr[2];
                8'd22: ac97_sdo <= reg_addr[1];
                8'd23: ac97_sdo <= reg_addr[0];
                8'd24, 8'd25, 8'd26, 8'd27, 8'd28, 8'd29, 8'd30, 8'd31, 8'd32, 8'd33, 8'd34, 8'd35:
                       ac97_sdo <= 1'b0;

                // --- Slot 2: Command Data (bits 36 to 55) ---
                8'd36: ac97_sdo <= reg_data[15];
                8'd37: ac97_sdo <= reg_data[14];
                8'd38: ac97_sdo <= reg_data[13];
                8'd39: ac97_sdo <= reg_data[12];
                8'd40: ac97_sdo <= reg_data[11];
                8'd41: ac97_sdo <= reg_data[10];
                8'd42: ac97_sdo <= reg_data[9];
                8'd43: ac97_sdo <= reg_data[8];
                8'd44: ac97_sdo <= reg_data[7];
                8'd45: ac97_sdo <= reg_data[6];
                8'd46: ac97_sdo <= reg_data[5];
                8'd47: ac97_sdo <= reg_data[4];
                8'd48: ac97_sdo <= reg_data[3];
                8'd49: ac97_sdo <= reg_data[2];
                8'd50: ac97_sdo <= reg_data[1];
                8'd51: ac97_sdo <= reg_data[0];
                8'd52, 8'd53, 8'd54, 8'd55:
                       ac97_sdo <= 1'b0;

                // --- Slot 3: Left Audio PCM (bits 56 to 75, 18 bits MSB first) ---
                8'd56: begin
                    ac97_sdo          <= dac_left[17];
                    latched_dac_left  <= dac_left;
                    latched_dac_right <= dac_right;
                end
                8'd57: ac97_sdo <= latched_dac_left[16];
                8'd58: ac97_sdo <= latched_dac_left[15];
                8'd59: ac97_sdo <= latched_dac_left[14];
                8'd60: ac97_sdo <= latched_dac_left[13];
                8'd61: ac97_sdo <= latched_dac_left[12];
                8'd62: ac97_sdo <= latched_dac_left[11];
                8'd63: ac97_sdo <= latched_dac_left[10];
                8'd64: ac97_sdo <= latched_dac_left[9];
                8'd65: ac97_sdo <= latched_dac_left[8];
                8'd66: ac97_sdo <= latched_dac_left[7];
                8'd67: ac97_sdo <= latched_dac_left[6];
                8'd68: ac97_sdo <= latched_dac_left[5];
                8'd69: ac97_sdo <= latched_dac_left[4];
                8'd70: ac97_sdo <= latched_dac_left[3];
                8'd71: ac97_sdo <= latched_dac_left[2];
                8'd72: ac97_sdo <= latched_dac_left[1];
                8'd73: ac97_sdo <= latched_dac_left[0];
                8'd74, 8'd75: ac97_sdo <= 1'b0;

                // --- Slot 4: Right Audio PCM (bits 76 to 95, 18 bits MSB first) ---
                8'd76: ac97_sdo <= latched_dac_right[17];
                8'd77: ac97_sdo <= latched_dac_right[16];
                8'd78: ac97_sdo <= latched_dac_right[15];
                8'd79: ac97_sdo <= latched_dac_right[14];
                8'd80: ac97_sdo <= latched_dac_right[13];
                8'd81: ac97_sdo <= latched_dac_right[12];
                8'd82: ac97_sdo <= latched_dac_right[11];
                8'd83: ac97_sdo <= latched_dac_right[10];
                8'd84: ac97_sdo <= latched_dac_right[9];
                8'd85: ac97_sdo <= latched_dac_right[8];
                8'd86: ac97_sdo <= latched_dac_right[7];
                8'd87: ac97_sdo <= latched_dac_right[6];
                8'd88: ac97_sdo <= latched_dac_right[5];
                8'd89: ac97_sdo <= latched_dac_right[4];
                8'd90: ac97_sdo <= latched_dac_right[3];
                8'd91: ac97_sdo <= latched_dac_right[2];
                8'd92: ac97_sdo <= latched_dac_right[1];
                8'd93: ac97_sdo <= latched_dac_right[0];
                8'd94, 8'd95: ac97_sdo <= 1'b0;

                // --- Slots 5 to 12: Unused padding ---
                default: ac97_sdo <= 1'b0;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 5. Deserializer: Incoming Data Stream (SDATA_IN sampled on rising bitclk)
    // -------------------------------------------------------------------------
    reg [17:0] rx_shift_left;
    reg [17:0] rx_shift_right;

    always @(posedge ac97_bitclk or negedge ac97_reset) begin
        if (!ac97_reset) begin
            rx_shift_left  <= 18'd0;
            rx_shift_right <= 18'd0;
            adc_left       <= 18'd0;
            adc_right      <= 18'd0;
            codec_ready    <= 1'b0;
        end else begin
            // Sample Slot 0 Bit 15 (Codec Ready flag from LM4550 on bit_cnt == 2)
            if (bit_cnt == 8'd2) begin
                codec_ready <= ac97_sdi;
            end

            // Sample Slot 3 (bits 56 to 73: Left Audio ADC)
            if (bit_cnt >= 8'd56 && bit_cnt <= 8'd73) begin
                rx_shift_left <= {rx_shift_left[16:0], ac97_sdi};
            end else if (bit_cnt == 8'd74) begin
                adc_left <= rx_shift_left;
            end

            // Sample Slot 4 (bits 76 to 93: Right Audio ADC)
            if (bit_cnt >= 8'd76 && bit_cnt <= 8'd93) begin
                rx_shift_right <= {rx_shift_right[16:0], ac97_sdi};
            end else if (bit_cnt == 8'd94) begin
                adc_right <= rx_shift_right;
            end
        end
    end

endmodule
