-- =============================================================================
-- Entity:      ac97_controller.vhd
-- Project:     Live FPGA Audio Enhancement & Synthesis System
-- Description: Master Controller for the National Semiconductor LM4550 AC-97 Codec.
--              Generates 48 kHz SYNC framing, serializes DAC playback samples,
--              deserializes ADC record samples, and executes register config FSM.
--
-- Timing Note (AC-97 Spec):
--   - SYNC rises 1 BIT_CLK before Slot 0 Bit 15 (bit_cnt = 255, 0..14).
--   - SDATA_OUT is driven on rising_edge(ac97_bitclk), sampled by LM4550 on falling edge.
--   - SDATA_IN is sampled on falling_edge(ac97_bitclk) (Slot 0 Bit 15 at bit_cnt = 0).
-- =============================================================================

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity ac97_controller is
    port (
        clk_100m    : in  std_logic;                     -- 100 MHz board clock (reset timing)
        reset_n     : in  std_logic;                     -- System reset (active-low)

        -- Physical AC-97 Bus to LM4550
        ac97_bitclk : in  std_logic;                     -- 12.288 MHz from LM4550 (Pin L13)
        ac97_sdi    : in  std_logic;                     -- Serial Data In from LM4550 (Pin T18)
        ac97_sdo    : out std_logic;                     -- Serial Data Out to LM4550 (Pin N16)
        ac97_sync   : out std_logic;                     -- 48 kHz Frame Sync to LM4550 (Pin U17)
        ac97_reset  : out std_logic;                     -- Active-Low Hardware Reset (Pin T17)

        -- Internal Audio Streaming Interface (Synchronous to ac97_bitclk)
        sample_tick : out std_logic;                     -- Pulses high for 1 bitclk at frame start
        dac_left    : in  std_logic_vector(17 downto 0); -- 18-bit DAC Left Playback Sample
        dac_right   : in  std_logic_vector(17 downto 0); -- 18-bit DAC Right Playback Sample
        adc_left    : out std_logic_vector(17 downto 0); -- 18-bit ADC Left Record Sample
        adc_right   : out std_logic_vector(17 downto 0); -- 18-bit ADC Right Record Sample
        codec_ready : out std_logic                      -- High when LM4550 reports Codec Ready
    );
end entity ac97_controller;

architecture Behavioral of ac97_controller is

    -- Internal copies of readable outputs (VHDL-93)
    signal ac97_reset_i  : std_logic := '0';
    signal bit_cnt       : unsigned(7 downto 0) := (others => '0');

    -- Register Initialization FSM signals
    signal cfg_step      : unsigned(3 downto 0) := (others => '0');
    signal frame_wait    : unsigned(15 downto 0) := (others => '0');
    signal send_reg_cmd  : std_logic := '0';
    signal reg_addr      : std_logic_vector(6 downto 0) := (others => '0');
    signal reg_data      : std_logic_vector(15 downto 0) := (others => '0');

    -- Serializer latched samples
    signal latched_dac_left  : std_logic_vector(17 downto 0) := (others => '0');
    signal latched_dac_right : std_logic_vector(17 downto 0) := (others => '0');

    -- Deserializer shift registers
    signal rx_shift_left     : std_logic_vector(17 downto 0) := (others => '0');
    signal rx_shift_right    : std_logic_vector(17 downto 0) := (others => '0');

begin

    ac97_reset <= ac97_reset_i;

    -- -------------------------------------------------------------------------
    -- 1. Hardware Reset Generation (Hold LM4550 reset low for 2 ms at power-up)
    -- -------------------------------------------------------------------------
    rst_proc : process(clk_100m, reset_n)
        variable rst_counter : unsigned(19 downto 0) := (others => '0');
    begin
        if reset_n = '0' then
            rst_counter  := (others => '0');
            ac97_reset_i <= '0';
        elsif rising_edge(clk_100m) then
            if rst_counter < to_unsigned(200000, 20) then -- 2 ms at 100 MHz
                rst_counter  := rst_counter + 1;
                ac97_reset_i <= '0';
            else
                ac97_reset_i <= '1';
            end if;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 2. 256-Bit Frame Counter (Operates on 12.288 MHz bitclk)
    -- -------------------------------------------------------------------------
    frame_cnt_proc : process(ac97_bitclk, ac97_reset_i)
    begin
        if ac97_reset_i = '0' then
            bit_cnt     <= (others => '0');
            ac97_sync   <= '0';
            sample_tick <= '0';
        elsif rising_edge(ac97_bitclk) then
            bit_cnt <= bit_cnt + 1;

            -- SYNC rises 1 BIT_CLK before Slot 0 Bit 15: high on bit_cnt = 255, 0..14
            if bit_cnt = to_unsigned(255, 8) or bit_cnt < to_unsigned(15, 8) then
                ac97_sync <= '1';
            else
                ac97_sync <= '0';
            end if;

            -- Strobe sample_tick at bit 0 of each frame
            if bit_cnt = to_unsigned(0, 8) then
                sample_tick <= '1';
            else
                sample_tick <= '0';
            end if;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 3. Register Initialization State Machine
    -- -------------------------------------------------------------------------
    cfg_fsm_proc : process(ac97_bitclk, ac97_reset_i)
    begin
        if ac97_reset_i = '0' then
            cfg_step     <= (others => '0');
            frame_wait   <= (others => '0');
            send_reg_cmd <= '0';
            reg_addr     <= (others => '0');
            reg_data     <= (others => '0');
        elsif rising_edge(ac97_bitclk) then
            if bit_cnt = to_unsigned(255, 8) then
                case to_integer(cfg_step) is
                    when 0 => -- Wait 1000 frames for codec PLL to lock (~20 ms)
                        if frame_wait < to_unsigned(1000, 16) then
                            frame_wait <= frame_wait + 1;
                        else
                            frame_wait <= (others => '0');
                            cfg_step   <= to_unsigned(1, 4);
                        end if;
                    when 1 => -- Reg 0x26: Powerdown Control (0x0000 = Power ON all)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0100110"; -- 0x26
                        reg_data     <= x"0000";
                        cfg_step     <= to_unsigned(2, 4);
                    when 2 => -- Reg 0x02: Master Volume (0 dB, unmuted)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0000010"; -- 0x02
                        reg_data     <= x"0000";
                        cfg_step     <= to_unsigned(3, 4);
                    when 3 => -- Reg 0x04: Headphone Volume (0 dB, unmuted)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0000100"; -- 0x04
                        reg_data     <= x"0000";
                        cfg_step     <= to_unsigned(4, 4);
                    when 4 => -- Reg 0x18: PCM Out Volume (0 dB, unmuted)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0011000"; -- 0x18
                        reg_data     <= x"0808";
                        cfg_step     <= to_unsigned(5, 4);
                    when 5 => -- Reg 0x1A: Record Select (0x0404 = Line-In)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0011010"; -- 0x1A
                        reg_data     <= x"0404";
                        cfg_step     <= to_unsigned(6, 4);
                    when 6 => -- Reg 0x1C: Record Gain (+12 dB)
                        send_reg_cmd <= '1';
                        reg_addr     <= "0011100"; -- 0x1C
                        reg_data     <= x"0808";
                        cfg_step     <= to_unsigned(7, 4);
                    when 7 => -- Pause 16 frames, then refresh config loop
                        send_reg_cmd <= '0';
                        if frame_wait < to_unsigned(16, 16) then
                            frame_wait <= frame_wait + 1;
                        else
                            frame_wait <= (others => '0');
                            cfg_step   <= to_unsigned(1, 4);
                        end if;
                    when others =>
                        send_reg_cmd <= '0';
                end case;
            end if;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 4. Serializer: Outgoing Data Stream (driven on rising_edge(ac97_bitclk))
    -- -------------------------------------------------------------------------
    tx_proc : process(ac97_bitclk, ac97_reset_i)
        variable b : integer range 0 to 255;
    begin
        if ac97_reset_i = '0' then
            ac97_sdo          <= '0';
            latched_dac_left  <= (others => '0');
            latched_dac_right <= (others => '0');
        elsif rising_edge(ac97_bitclk) then
            b := to_integer(bit_cnt);
            case b is
                -- Slot 0: Tag Phase (bits 0 to 15)
                when 0 => ac97_sdo <= '1';          -- Frame Valid
                when 1 => ac97_sdo <= send_reg_cmd; -- Slot 1 Valid
                when 2 => ac97_sdo <= send_reg_cmd; -- Slot 2 Valid
                when 3 => ac97_sdo <= '1';          -- Slot 3 (Left PCM) Valid
                when 4 => ac97_sdo <= '1';          -- Slot 4 (Right PCM) Valid
                when 5 to 15 => ac97_sdo <= '0';

                -- Slot 1: Command Address (bits 16 to 35)
                when 16 => ac97_sdo <= '0';         -- Read/Write (0 = Write)
                when 17 to 23 =>
                    ac97_sdo <= reg_addr(23 - b);
                when 24 to 35 => ac97_sdo <= '0';

                -- Slot 2: Command Data (bits 36 to 55)
                when 36 to 51 =>
                    ac97_sdo <= reg_data(51 - b);
                when 52 to 55 => ac97_sdo <= '0';

                -- Slot 3: Left Audio PCM (bits 56 to 75, 18 bits MSB first)
                when 56 =>
                    ac97_sdo          <= dac_left(17);
                    latched_dac_left  <= dac_left;
                    latched_dac_right <= dac_right;
                when 57 to 73 =>
                    ac97_sdo <= latched_dac_left(73 - b);
                when 74 to 75 => ac97_sdo <= '0';

                -- Slot 4: Right Audio PCM (bits 76 to 95, 18 bits MSB first)
                when 76 to 93 =>
                    ac97_sdo <= latched_dac_right(93 - b);
                when 94 to 95 => ac97_sdo <= '0';

                -- Slots 5 to 12: Unused padding
                when others => ac97_sdo <= '0';
            end case;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 5. Deserializer: Incoming Data Stream (sampled on falling_edge(ac97_bitclk))
    -- -------------------------------------------------------------------------
    rx_proc : process(ac97_bitclk, ac97_reset_i)
        variable b : integer range 0 to 255;
    begin
        if ac97_reset_i = '0' then
            rx_shift_left  <= (others => '0');
            rx_shift_right <= (others => '0');
            adc_left       <= (others => '0');
            adc_right      <= (others => '0');
            codec_ready    <= '0';
        elsif falling_edge(ac97_bitclk) then
            b := to_integer(bit_cnt);

            -- Slot 0 Bit 15: Codec Ready flag from LM4550
            if b = 0 then
                codec_ready <= ac97_sdi;
            end if;

            -- Slot 3 (bits 56 to 73): Left Audio ADC
            if b >= 56 and b <= 73 then
                rx_shift_left <= rx_shift_left(16 downto 0) & ac97_sdi;
            elsif b = 74 then
                adc_left <= rx_shift_left;
            end if;

            -- Slot 4 (bits 76 to 93): Right Audio ADC
            if b >= 76 and b <= 93 then
                rx_shift_right <= rx_shift_right(16 downto 0) & ac97_sdi;
            elsif b = 94 then
                adc_right <= rx_shift_right;
            end if;
        end if;
    end process;

end architecture Behavioral;
