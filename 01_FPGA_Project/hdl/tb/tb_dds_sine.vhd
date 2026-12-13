-- =============================================================================
-- Testbench:   tb_dds_sine.vhd
-- Project:     Live FPGA Audio Enhancement & Synthesis System
-- Description: VHDL-93 testbench for dds_sine_gen (12.288 MHz bitclk, 48 kHz
--              sample_tick). Tests 1000 Hz and 440 Hz tones and verifies peak
--              amplitude.
-- =============================================================================

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_dds_sine is
end entity tb_dds_sine;

architecture sim of tb_dds_sine is
    constant CLK_HALF_PERIOD : time := 40.69 ns; -- ~12.288 MHz bitclk

    signal clk          : std_logic := '0';
    signal reset_n      : std_logic := '0';
    signal sample_tick  : std_logic := '0';
    signal freq_sel     : std_logic_vector(1 downto 0) := "10";
    signal pcm_out      : std_logic_vector(17 downto 0);

    signal tick_counter : unsigned(7 downto 0) := (others => '0');
    signal sim_done     : boolean := false;
    signal min_val      : integer := 0;
    signal max_val      : integer := 0;
begin

    -- Instantiate DDS Unit Under Test
    uut : entity work.dds_sine_gen
        port map (
            clk         => clk,
            reset_n     => reset_n,
            sample_tick => sample_tick,
            freq_sel    => freq_sel,
            pcm_out     => pcm_out
        );

    -- 12.288 MHz bit clock generator (stops cleanly when sim_done is true)
    clk_proc : process
    begin
        while not sim_done loop
            clk <= '0';
            wait for CLK_HALF_PERIOD;
            clk <= '1';
            wait for CLK_HALF_PERIOD;
        end loop;
        wait;
    end process;

    -- 48 kHz sample_tick strobe (1 cycle every 256 bitclk cycles)
    tick_proc : process(clk, reset_n)
    begin
        if reset_n = '0' then
            tick_counter <= (others => '0');
            sample_tick  <= '0';
        elsif rising_edge(clk) then
            tick_counter <= tick_counter + 1;
            if tick_counter = to_unsigned(0, 8) then
                sample_tick <= '1';
            else
                sample_tick <= '0';
            end if;
        end if;
    end process;

    -- Monitor peak and trough of pcm_out
    mon_proc : process(clk)
        variable sample_int : integer;
    begin
        if rising_edge(clk) then
            if reset_n = '1' and sample_tick = '1' then
                sample_int := to_integer(signed(pcm_out));
                if sample_int > max_val then
                    max_val <= sample_int;
                end if;
                if sample_int < min_val then
                    min_val <= sample_int;
                end if;
            end if;
        end if;
    end process;

    -- Stimulus
    stim_proc : process
    begin
        reset_n  <= '0';
        freq_sel <= "10"; -- 1000 Hz calibration tone
        wait for 500 ns;

        reset_n <= '1';
        wait for 2 ms;    -- ~96 audio samples (2 full cycles of 1 kHz)

        freq_sel <= "00"; -- Switch to 440 Hz
        wait for 2 ms;

        report "DDS Peak max = " & integer'image(max_val) &
               ", min = " & integer'image(min_val)
            severity note;

        assert max_val > 100000
            report "FAIL: DDS max_val did not exceed 100000"
            severity error;
        assert min_val < -100000
            report "FAIL: DDS min_val did not go below -100000"
            severity error;

        report "DDS Simulation completed successfully!" severity note;
        sim_done <= true;
        wait;
    end process;

end architecture sim;
