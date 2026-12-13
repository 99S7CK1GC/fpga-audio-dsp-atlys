-- =============================================================================
-- Entity:      atlys_audio_top.vhd
-- Project:     Live FPGA Audio Enhancement & Synthesis System
-- Board:       Digilent Atlys Spartan-6 XC6SLX45-2CSG324
-- Description: Top-level integration wiring the LM4550 AC-97 controller,
--              DDS Sine Generator, Source Selector Mux, and LED VU meter.
-- =============================================================================

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity atlys_audio_top is
    port (
        -- Clock and Reset
        clk         : in  std_logic;                    -- 100 MHz oscillator (Pin L15)
        reset_n     : in  std_logic;                    -- Active-low Red Reset Button (Pin T15)

        -- Physical AC-97 Interface to LM4550 Codec
        ac97_bitclk : in  std_logic;                    -- 12.288 MHz bit clock (Pin L13)
        ac97_sdi    : in  std_logic;                    -- Serial Data In (Pin T18)
        ac97_sdo    : out std_logic;                    -- Serial Data Out (Pin N16)
        ac97_sync   : out std_logic;                    -- 48 kHz Frame Sync (Pin U17)
        ac97_reset  : out std_logic;                    -- Active-low reset to LM4550 (Pin T17)

        -- User Control Interface
        sw          : in  std_logic_vector(7 downto 0); -- 8 Slide Switches
        btn         : in  std_logic_vector(4 downto 0); -- 5 Push Buttons

        -- Visual Monitoring
        led         : out std_logic_vector(7 downto 0)  -- 8 Green User LEDs (LD0 - LD7)
    );
end entity atlys_audio_top;

architecture Behavioral of atlys_audio_top is

    signal sample_tick  : std_logic;
    signal codec_ready  : std_logic;
    signal ac97_reset_i : std_logic;
    signal adc_left     : std_logic_vector(17 downto 0);
    signal adc_right    : std_logic_vector(17 downto 0);
    signal dds_pcm      : std_logic_vector(17 downto 0);
    signal dac_left     : std_logic_vector(17 downto 0);
    signal dac_right    : std_logic_vector(17 downto 0);

    -- Heartbeat counter on 100 MHz clock
    signal hb_counter   : unsigned(25 downto 0) := (others => '0');

    -- Optional pulsing siren (SW3 = 1) with 2-FF CDC synchronizer
    signal siren_hi_sync : std_logic_vector(1 downto 0) := (others => '0');
    signal siren_div     : unsigned(15 downto 0) := (others => '0');
    signal siren_sq      : std_logic := '0';
    signal siren_period  : unsigned(15 downto 0);
    signal siren_pcm     : std_logic_vector(17 downto 0);

    -- Peak detector for VU meter
    signal abs_audio    : unsigned(16 downto 0);
    signal peak_level   : unsigned(16 downto 0) := (others => '0');

begin

    ac97_reset <= ac97_reset_i;

    -- -------------------------------------------------------------------------
    -- 1. Direct Digital Synthesizer (DDS Sine Wave Generator)
    -- -------------------------------------------------------------------------
    u_dds : entity work.dds_sine_gen
        port map (
            clk         => ac97_bitclk,
            reset_n     => ac97_reset_i,
            sample_tick => sample_tick,
            freq_sel    => sw(2 downto 1),
            pcm_out     => dds_pcm
        );

    -- -------------------------------------------------------------------------
    -- 2. Optional Tense Pulsing Siren (SW3 = 1)
    -- -------------------------------------------------------------------------
    siren_period <= to_unsigned(4654, 16) when siren_hi_sync(1) = '1'
                    else to_unsigned(6981, 16);

    siren_proc : process(ac97_bitclk, reset_n)
    begin
        if reset_n = '0' then
            siren_hi_sync <= (others => '0');
            siren_div     <= (others => '0');
            siren_sq      <= '0';
        elsif rising_edge(ac97_bitclk) then
            -- 2-FF synchronizer for hb_counter(22) crossing 100 MHz -> 12.288 MHz
            siren_hi_sync <= siren_hi_sync(0) & hb_counter(22);

            if siren_div >= siren_period then
                siren_div <= (others => '0');
                siren_sq  <= not siren_sq;
            else
                siren_div <= siren_div + 1;
            end if;
        end if;
    end process;

    siren_pcm <= std_logic_vector(to_signed(65535, 18)) when siren_sq = '1'
                 else std_logic_vector(to_signed(-65535, 18));

    -- -------------------------------------------------------------------------
    -- 3. Audio Source Multiplexer
    -- -------------------------------------------------------------------------
    mux_proc : process(sw, siren_pcm, dds_pcm, adc_left, adc_right)
    begin
        if sw(7) = '1' then
            dac_left  <= (others => '0');
            dac_right <= (others => '0');
        elsif sw(3) = '1' then
            dac_left  <= siren_pcm;
            dac_right <= siren_pcm;
        elsif sw(0) = '0' then
            dac_left  <= dds_pcm;
            dac_right <= dds_pcm;
        else
            dac_left  <= adc_left;
            dac_right <= adc_right;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 4. LM4550 AC-97 Codec Controller
    -- -------------------------------------------------------------------------
    u_ac97 : entity work.ac97_controller
        port map (
            clk_100m    => clk,
            reset_n     => reset_n,
            ac97_bitclk => ac97_bitclk,
            ac97_sdi    => ac97_sdi,
            ac97_sdo    => ac97_sdo,
            ac97_sync   => ac97_sync,
            ac97_reset  => ac97_reset_i,
            sample_tick => sample_tick,
            dac_left    => dac_left,
            dac_right   => dac_right,
            adc_left    => adc_left,
            adc_right   => adc_right,
            codec_ready => codec_ready
        );

    -- -------------------------------------------------------------------------
    -- 5. Diagnostics: ~1.49 Hz Heartbeat Blinker on 100 MHz clock
    -- -------------------------------------------------------------------------
    hb_proc : process(clk, reset_n)
    begin
        if reset_n = '0' then
            hb_counter <= (others => '0');
        elsif rising_edge(clk) then
            hb_counter <= hb_counter + 1;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 6. Audio Level Peak Detector & 6-LED VU Meter
    -- -------------------------------------------------------------------------
    abs_audio <= unsigned(-signed(dac_left(16 downto 0))) when dac_left(17) = '1'
                 else unsigned(dac_left(16 downto 0));

    vu_proc : process(ac97_bitclk, reset_n)
    begin
        if reset_n = '0' then
            peak_level <= (others => '0');
        elsif rising_edge(ac97_bitclk) then
            if sample_tick = '1' then
                if abs_audio > peak_level then
                    peak_level <= abs_audio;
                elsif peak_level > to_unsigned(64, 17) then
                    peak_level <= peak_level - 64;
                end if;
            end if;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- 7. LED Output Assignments
    -- -------------------------------------------------------------------------
    led(0) <= codec_ready;
    led(1) <= hb_counter(25);
    led(2) <= '1' when peak_level > to_unsigned(1024, 17)  else '0';
    led(3) <= '1' when peak_level > to_unsigned(4096, 17)  else '0';
    led(4) <= '1' when peak_level > to_unsigned(16384, 17) else '0';
    led(5) <= '1' when peak_level > to_unsigned(32768, 17) else '0';
    led(6) <= '1' when peak_level > to_unsigned(65536, 17) else '0';
    led(7) <= '1' when peak_level > to_unsigned(98304, 17) else '0';

end architecture Behavioral;
