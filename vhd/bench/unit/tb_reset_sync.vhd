-- deps: vhd/reset_sync.vhd
-- =============================================================================
-- tb_reset_sync: self-checking unit bench for the reset synchronizer
-- (asynchronous assertion, synchronous de-assertion).
--
-- Checks:
--   1. power-up: the reset is active before the clock runs, even with
--      rst_in = 0 (the MMCM is not locked yet);
--   2. once the clock runs, the reset is released exactly STAGES rising
--      edges later, on a rising edge (default STAGES = 16, the PROC value);
--   3. rst_in asserts the reset at once, with the clock STOPPED;
--   4. releasing rst_in between two edges releases the reset exactly
--      STAGES edges later, on a rising edge;
--   5. a 2 ns pulse on rst_in still gives a full STAGES-edge reset;
--   6. re-asserting rst_in during the countdown restarts it: no early release;
--   7. exactly one release per reset (no glitch on rst_out).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tb_reset_sync is
end entity;

architecture bench of tb_reset_sync is
    constant T : time     := 10 ns;
    constant N : positive := 4;          -- STAGES of the main DUT

    signal clk       : std_logic := '0';
    signal clk_on    : boolean   := false;   -- clock stopped at power-up
    signal done      : boolean   := false;
    signal rst_in    : std_logic := '0';
    signal rst_out   : std_logic;             -- STAGES = N
    signal rst_out16 : std_logic;             -- default STAGES (as in PROC)
    signal edges     : natural   := 0;        -- rising clock edges so far
    signal releases  : natural   := 0;        -- falling edges of rst_out
begin

    clk <= not clk after T/2 when clk_on and not done else '0';

    DUT : entity work.reset_sync
        generic map (STAGES => N)
        port map (clk => clk, rst_in => rst_in, rst_out => rst_out);

    DUT16 : entity work.reset_sync
        port map (clk => clk, rst_in => rst_in, rst_out => rst_out16);

    count_edges : process (clk)
    begin
        if rising_edge(clk) then
            edges <= edges + 1;
        end if;
    end process;

    count_releases : process (rst_out)
    begin
        if falling_edge(rst_out) then
            releases <= releases + 1;
        end if;
    end process;

    stim : process
        variable e0 : natural;

        -- Wait for r to fall; it must fall exactly n rising edges after e_start,
        -- in the same simulation instant as a rising edge of clk.
        procedure expect_release (signal r : in std_logic; n : in natural;
                                  e_start : in natural; msg : in string) is
        begin
            wait until r = '0' for (n + 5) * T;
            assert r = '0' report msg & ": reset never released" severity failure;
            assert edges - e_start = n
                report msg & ": released after " & integer'image(edges - e_start) &
                       " edges, expected " & integer'image(n)
                severity failure;
            assert clk = '1' and clk'last_event = 0 ns
                report msg & ": release not aligned with a rising clock edge"
                severity failure;
        end procedure;
    begin
        -- 1. Power-up ----------------------------------------------------------
        wait for 1 ns;
        assert rst_out = '1' and rst_out16 = '1'
            report "1: reset must be active at power-up, before any clock edge"
            severity failure;

        -- 2. The clock starts: release after STAGES edges -----------------------
        e0 := edges;
        clk_on <= true;
        expect_release(rst_out,   N,  e0, "2: power-up release (STAGES = 4)");
        expect_release(rst_out16, 16, e0, "2: power-up release (default STAGES)");

        -- 3. Asynchronous assertion, clock stopped -------------------------------
        clk_on <= false;
        wait for 7 ns;
        rst_in <= '1';
        wait for 1 ns;
        assert rst_out = '1' and rst_out16 = '1'
            report "3: rst_in must assert the reset at once, with no clock edge"
            severity failure;
        wait for 50 ns;
        assert rst_out = '1' and rst_out16 = '1'
            report "3: reset must hold while rst_in = 1" severity failure;

        -- 4. Synchronous release, rst_in released between two edges ---------------
        clk_on <= true;
        for i in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;
        wait for 3 ns;
        e0 := edges;
        rst_in <= '0';
        expect_release(rst_out,   N,  e0, "4: release (STAGES = 4)");
        expect_release(rst_out16, 16, e0, "4: release (default STAGES)");

        -- 5. A 2 ns pulse gives a full reset ---------------------------------------
        wait until rising_edge(clk);
        wait for 2 ns;
        rst_in <= '1';
        wait for 1 ns;
        assert rst_out = '1' report "5: a short pulse must assert the reset at once"
            severity failure;
        wait for 1 ns;
        e0 := edges;
        rst_in <= '0';
        expect_release(rst_out, N, e0, "5: release after a 2 ns pulse");

        -- 6. Re-assertion during the countdown restarts it ---------------------------
        wait until rising_edge(clk);
        wait for 3 ns;
        rst_in <= '1';
        wait for T;
        rst_in <= '0';                -- first release ...
        wait until rising_edge(clk);
        wait until rising_edge(clk);  -- ... 2 edges into the countdown (< STAGES)
        wait for 3 ns;
        rst_in <= '1';                -- ... reset again
        wait for 2 ns;
        e0 := edges;
        rst_in <= '0';
        expect_release(rst_out, N, e0, "6: countdown restarts from the last release");

        -- 7. One release per reset -----------------------------------------------------
        wait for 5 * T;
        assert releases = 4
            report "7: rst_out was released " & integer'image(releases) &
                   " times, expected 4 (a glitch released it early)"
            severity failure;

        report "tb_reset_sync: PASS";
        done <= true;
        std.env.finish;
    end process;

end architecture;
