-- deps: vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
--
-- Does HDMI_simple come out of reset cleanly, whenever its asynchronous reset is
-- released? One net resets HDMI_PC, HDMI_PO, the TMDS encoders and the OSERDESE2:
-- it must fall on a pixel_clk edge, so that they all leave reset together (UG471:
-- OSERDESE2 RST is released synchronously to CLKDIV). The bench watches a copy of
-- that net, reset_mem.
--
-- RTL simulation has no wire delays, so it hides the failure. In silicon, a release
-- inside the setup window of an edge can reach HDMI_PC on that edge and HDMI_PO on
-- the next one: HDMI_PC's first countdown load is lost and no video comes for 2^32
-- cycles (58 s). tb_hdmi_reset_po adds that skew to the real HDMI_PO.

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;

-- Same ports as HDMI_PO: the real HDMI_PO with a worst-case reset-skew model.
entity tb_hdmi_reset_po is
    generic (T_SETUP : time := 0.5 ns);
    port (
        pixel_clk : in std_logic;
        tmds_clk : in std_logic;
        rst : in std_logic;
        cmd : in HDMI_PO_cmd;
        status : out HDMI_PO_status;
        channel : out std_logic_vector(2 downto 0);
        r : in std_logic_vector(7 downto 0);
        g : in std_logic_vector(7 downto 0);
        b : in std_logic_vector(7 downto 0);
        valid : in std_logic;
        ack : out std_logic
    );
end entity;

architecture skew of tb_hdmi_reset_po is
    signal rst_seen : std_logic := '1';       -- the reset as HDMI_PO's flip-flops see it
begin
    model : process
    begin
        if rst /= '0' then
            rst_seen <= '1';                   -- assertion: immediate
            wait until rst = '0';
        end if;
        -- release: if a clock edge comes less than T_SETUP after it, that edge
        -- still sees the reset (the wait returns on that edge); otherwise the
        -- release is seen on the next edge, like everywhere else.
        wait until rising_edge(pixel_clk) for T_SETUP;
        rst_seen <= '0';
        wait until rst = '1';
    end process;

    po : entity work.HDMI_PO(po)
        port map (
            pixel_clk => pixel_clk,
            tmds_clk => tmds_clk,
            rst => rst_seen,
            cmd => cmd,
            status => status,
            channel => channel,
            r => r,
            g => g,
            b => b,
            valid => valid,
            ack => ack
        );
end architecture;

-- The real HDMI_simple, with HDMI_PO wrapped by the skew model.
configuration tb_hdmi_reset_cfg of HDMI_simple is
    for structural
        for C_HDMI_Controller : HDMI_Controller
            use entity work.HDMI_Controller(simple);
            for simple
                for po : HDMI_PO
                    use entity work.tb_hdmi_reset_po(skew);
                end for;
            end for;
        end for;
    end for;
end configuration;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.HDMI_pkg.all;

entity tb_hdmi_reset is
end entity;

architecture bench of tb_hdmi_reset is
    constant T_PIX : time := 13.468 ns;       -- 74.25 MHz pixel clock
    constant H_ACTIVE : natural := 1280;
    constant H_TOTAL : natural := 1650;
    constant FRAME_CYCLES : natural := 750 * H_TOTAL;

    -- release times, relative to a rising pixel_clk edge (T_PIX = 13.468 ns);
    -- the last two are inside the 0.5 ns setup window of the next edge
    type time_array is array (natural range <>) of time;
    constant RELEASE_AFTER_EDGE : time_array := (0.3 ns, 3.4 ns, 6.7 ns, 10.1 ns, 13.268 ns, 13.068 ns);

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal pclk : std_logic;
    signal ack, reset_mem : std_logic;

    signal edges : natural := 0;              -- rising pixel_clk edges so far
    signal last_edge : time := 0 ns;          -- time of the last rising edge
    signal run_len : natural := 0;            -- current run of consecutive ack = '1'
    signal lines_seen : natural := 0;         -- completed runs of exactly H_ACTIVE acks
    signal last_line_edge : natural := 0;     -- edge count when the last line completed
    signal bad_runs : natural := 0;           -- ack runs that are not H_ACTIVE long
begin
    clk <= not clk after T_PIX / 2;

    dut : configuration work.tb_hdmi_reset_cfg
        port map (
            clk => clk,
            rst => rst,
            channel_n => open, channel_p => open, clk_p => open, clk_n => open,
            debug_button_1 => '0',
            debug_button_2 => '0',
            cec => '0',
            hpd => '1',
            out_en => open, scl => open, sda => open,
            r => x"40",
            g => x"80",
            b => x"C0",
            valid => '1',
            ack => ack,
            out_pixel_clk => pclk,
            reset_mem => reset_mem,
            reset_mem_ack => '1'
        );

    -- edge counter and video-line detector (a video line = H_ACTIVE consecutive acks)
    monitor : process (pclk)
    begin
        if rising_edge(pclk) then
            edges <= edges + 1;
            last_edge <= now;
            if ack = '1' then
                run_len <= run_len + 1;
            else
                if run_len = H_ACTIVE then
                    lines_seen <= lines_seen + 1;
                    last_line_edge <= edges;
                elsif run_len /= 0 then
                    bad_runs <= bad_runs + 1;
                end if;
                run_len <= 0;
            end if;
        end if;
    end process;

    stim : process
        variable errors : natural := 0;
        variable e0, lines0 : natural;
        variable t_rel : time;
        variable first_line_edge : natural;

        procedure fail(msg : string) is
        begin
            errors := errors + 1;
            report "ERROR: " & msg;
        end procedure;
    begin
        wait for 250 ns;                       -- MMCM mock locks at 100 ns
        for t in RELEASE_AFTER_EDGE'range loop
            -- 1. assert the reset at an arbitrary moment between two edges
            wait until rising_edge(clk);
            wait for 5.1 ns;
            rst <= '1';
            wait for 1 ps;
            if reset_mem /= '1' then
                fail("trial " & integer'image(t) & ": the reset was not asserted immediately (it waited for a clock edge)");
            end if;
            for i in 1 to 20 loop
                wait until rising_edge(clk);
            end loop;

            -- 2. release it RELEASE_AFTER_EDGE(t) after a rising edge
            wait for RELEASE_AFTER_EDGE(t);
            rst <= '0';
            t_rel := now;
            e0 := edges;
            lines0 := lines_seen;
            wait until reset_mem = '0' for 20 * T_PIX;
            if reset_mem /= '0' then
                fail("trial " & integer'image(t) & ": the HDMI reset was not released within 20 cycles");
            else
                if now /= last_edge then
                    fail("trial " & integer'image(t) & ": the HDMI reset was released " &
                         time'image(now - t_rel) & " after rst, between two pixel_clk edges " &
                         "(not synchronous to pixel_clk)");
                end if;
                if edges - e0 < 2 then
                    fail("trial " & integer'image(t) & ": the HDMI reset was released after " &
                         integer'image(edges - e0) & " pixel_clk edge(s); a 2-flop synchronizer needs at least 2");
                end if;
            end if;

            -- 3. video within one frame, then a second line one line period later
            wait until lines_seen = lines0 + 1 for FRAME_CYCLES * T_PIX;
            if lines_seen = lines0 then
                fail("trial " & integer'image(t) & " (release " & time'image(RELEASE_AFTER_EDGE(t)) &
                     " after an edge): no video line within one frame of the reset release");
            else
                first_line_edge := last_line_edge;
                wait until lines_seen = lines0 + 2 for 2 * H_TOTAL * T_PIX;
                if lines_seen /= lines0 + 2 then
                    fail("trial " & integer'image(t) & ": the second video line did not follow");
                elsif last_line_edge - first_line_edge /= H_TOTAL then
                    fail("trial " & integer'image(t) & ": line period " &
                         integer'image(last_line_edge - first_line_edge) & ", expected " & integer'image(H_TOTAL));
                end if;
            end if;
        end loop;

        if bad_runs /= 0 then
            fail(integer'image(bad_runs) & " run(s) of pixel requests that were not " &
                 integer'image(H_ACTIVE) & " long");
        end if;
        assert errors = 0 report "tb_hdmi_reset: " & integer'image(errors) & " error(s)" severity failure;
        report "tb_hdmi_reset: PASS";
        std.env.finish;
    end process;
end architecture;
