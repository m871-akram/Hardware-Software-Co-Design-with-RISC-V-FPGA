-- Simulation stand-in for the PS_Link block design (Zynq PS + PROC_AXI +
-- HDMI_AXI): logs every DDR write to sim/vram_writes.txt as "ADDR DATA" (hex),
-- with a "FRAME_TICK N" line every TICK_INTERVAL for scripts/render_frames.py.
-- The HDMI side is tied off.
--
-- After every BUSY_EVERY-th write, ddr_busy stays '1' for BUSY_CYCLES cycles to
-- exercise the CPU's store stall. A write offered meanwhile would be lost in
-- hardware, so it stops the simulation.
--
-- The ports must match component PS_Link in PROC.vhd.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity PS_Link is
    generic (
        BUSY_EVERY  : natural := 64;   -- 0: ddr_busy never set
        BUSY_CYCLES : natural := 20
    );
    port (
        -- Zynq DDR / FIXED_IO (left floating)
        DDR_addr          : inout std_logic_vector(14 downto 0);
        DDR_ba            : inout std_logic_vector(2 downto 0);
        DDR_cas_n         : inout std_logic;
        DDR_ck_n          : inout std_logic;
        DDR_ck_p          : inout std_logic;
        DDR_cke           : inout std_logic;
        DDR_cs_n          : inout std_logic;
        DDR_dm            : inout std_logic_vector(3 downto 0);
        DDR_dq            : inout std_logic_vector(31 downto 0);
        DDR_dqs_n         : inout std_logic_vector(3 downto 0);
        DDR_dqs_p         : inout std_logic_vector(3 downto 0);
        DDR_odt           : inout std_logic;
        DDR_ras_n         : inout std_logic;
        DDR_reset_n       : inout std_logic;
        DDR_we_n          : inout std_logic;
        FIXED_IO_ddr_vrn  : inout std_logic;
        FIXED_IO_ddr_vrp  : inout std_logic;
        FIXED_IO_mio      : inout std_logic_vector(53 downto 0);
        FIXED_IO_ps_clk   : inout std_logic;
        FIXED_IO_ps_porb  : inout std_logic;
        FIXED_IO_ps_srstb : inout std_logic;

        -- Pixel RGB output to HDMI encoder (driven to 0 in sim)
        hdmi_r : out std_logic_vector(7 downto 0);
        hdmi_g : out std_logic_vector(7 downto 0);
        hdmi_b : out std_logic_vector(7 downto 0);

        -- AXI / handshake
        axi_clk           : in  std_logic;
        axi_rst           : in  std_logic;
        hdmi_ddr_valid    : out std_logic;
        hdmi_ddr_ack      : in  std_logic;
        hdmi_pixel_clk    : in  std_logic;
        hdmi_reset_mem    : in  std_logic;
        hdmi_reset_mem_ack: out std_logic;

        -- Write port from CPU bus
        ddr_axi_addr : in  std_logic_vector(31 downto 0);
        ddr_din      : in  std_logic_vector(31 downto 0);
        ddr_we       : in  std_logic;
        ddr_busy     : out std_logic   -- '1': a DDR store must wait
    );
end entity PS_Link;

architecture sim of PS_Link is

    -- cut by time: the program does not redraw at a fixed rate
    constant TICK_INTERVAL : time := 4 ms;

    signal busy_q : std_logic := '1';

begin

    hdmi_r            <= (others => '0');
    hdmi_g            <= (others => '0');
    hdmi_b            <= (others => '0');
    hdmi_ddr_valid    <= '0';
    hdmi_reset_mem_ack <= '1';

    DDR_addr    <= (others => 'Z');
    DDR_ba      <= (others => 'Z');
    DDR_cas_n   <= 'Z';
    DDR_ck_n    <= 'Z';
    DDR_ck_p    <= 'Z';
    DDR_cke     <= 'Z';
    DDR_cs_n    <= 'Z';
    DDR_dm      <= (others => 'Z');
    DDR_dq      <= (others => 'Z');
    DDR_dqs_n   <= (others => 'Z');
    DDR_dqs_p   <= (others => 'Z');
    DDR_odt     <= 'Z';
    DDR_ras_n   <= 'Z';
    DDR_reset_n <= 'Z';
    DDR_we_n    <= 'Z';
    FIXED_IO_ddr_vrn  <= 'Z';
    FIXED_IO_ddr_vrp  <= 'Z';
    FIXED_IO_mio      <= (others => 'Z');
    FIXED_IO_ps_clk   <= 'Z';
    FIXED_IO_ps_porb  <= 'Z';
    FIXED_IO_ps_srstb <= 'Z';

    log_p : process(axi_clk)
        file     f         : text;
        variable fst       : file_open_status;
        variable l         : line;
        variable addr      : unsigned(31 downto 0);
        variable data      : unsigned(31 downto 0);
        variable opened    : boolean := false;
        variable next_tick : time    := TICK_INTERVAL;
        variable tick_num  : integer := 0;
    begin
        if rising_edge(axi_clk) then
            if not opened then
                file_open(fst, f, "sim/vram_writes.txt", write_mode);
                opened := true;
            end if;

            while now >= next_tick loop
                write(l, string'("FRAME_TICK "));
                write(l, tick_num);
                writeline(f, l);
                tick_num  := tick_num + 1;
                next_tick := next_tick + TICK_INTERVAL;
            end loop;

            -- a write offered while busy is lost (busy_p stops on it)
            if ddr_we = '1' and busy_q = '0' then
                addr := unsigned(ddr_axi_addr);
                data := unsigned(ddr_din);

                hwrite(l, std_logic_vector(addr));
                write(l, ' ');
                hwrite(l, std_logic_vector(data));
                writeline(f, l);
            end if;
        end if;
    end process log_p;

    ddr_busy <= busy_q;

    busy_p : process(axi_clk)
        variable n_wr        : natural := 0;    -- DDR writes taken
        variable left        : natural := 0;    -- busy cycles left
        variable n_windows   : natural := 0;    -- busy windows so far
        variable n_waited    : natural := 0;    -- writes made as soon as busy fell
        variable n_lost      : natural := 0;    -- writes offered while busy
        variable prev_busy   : std_logic := '1';
        variable next_report : time := TICK_INTERVAL;
    begin
        if rising_edge(axi_clk) then
            if axi_rst = '1' then
                left := 0;
                busy_q <= '1';                  -- like PROC_AXI in reset
                prev_busy := '1';
            else
                if ddr_we = '1' then
                    if busy_q = '1' then
                        n_lost := n_lost + 1;
                        -- failure: stops the simulation, so scripts/run_sim.sh
                        -- exits non-zero instead of only logging it
                        report "PS_Link_sim: DDR store offered while ddr_busy = '1' (lost in hardware): the CPU must wait"
                            severity failure;
                    else
                        n_wr := n_wr + 1;
                        if prev_busy = '1' and n_windows > 0 then
                            -- the CPU was holding this store until busy fell
                            n_waited := n_waited + 1;
                        end if;
                    end if;
                end if;
                prev_busy := busy_q;
                if left > 0 then
                    left := left - 1;
                end if;
                if ddr_we = '1' and busy_q = '0' and BUSY_EVERY > 0 and n_wr mod BUSY_EVERY = 0 then
                    left := BUSY_CYCLES;
                    n_windows := n_windows + 1;
                end if;
                if left > 0 then
                    busy_q <= '1';
                else
                    busy_q <= '0';
                end if;
            end if;
            if now >= next_report then
                report "PS_Link_sim: " & integer'image(n_wr) & " DDR writes, "
                     & integer'image(n_windows) & " ddr_busy windows, "
                     & integer'image(n_waited) & " stores held until ddr_busy fell, "
                     & integer'image(n_lost) & " lost";
                next_report := next_report + TICK_INTERVAL;
            end if;
        end if;
    end process busy_p;

end architecture sim;
