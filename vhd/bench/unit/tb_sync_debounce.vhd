-- deps: vhd/sync_debounce.vhd
-- =============================================================================
-- tb_sync_debounce: self-checking unit bench for the button/switch input
-- conditioner (2-flip-flop synchronizer + debounce).
--
-- The input changes are deliberately NOT aligned with the clock, as on the
-- board. Checks:
--   1. a glitch one cycle shorter than the debounce time gives no edge;
--   2. a bouncing press gives exactly one clean rising edge, and only once
--      the input has been stable for the whole debounce time;
--   3. a short drop while the button is held gives no falling edge;
--   4. a bouncing release gives exactly one clean falling edge;
--   5. synchronizer only (DEBOUNCE_CYCLES = 0): the output follows the input
--      exactly 2 clock edges later and nothing is filtered;
--   6. reset forces the debounced output to 0 (button "not pressed").
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tb_sync_debounce is
end entity;

architecture bench of tb_sync_debounce is
    constant T  : time    := 10 ns;
    constant DB : natural := 20;      -- debounce time of the DUT, in cycles

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal done  : boolean   := false;

    -- A push button: synchronized and debounced
    signal btn     : std_logic_vector(0 downto 0) := "0";
    signal btn_db  : std_logic_vector(0 downto 0);
    -- Switches: synchronized only
    signal sw      : std_logic_vector(1 downto 0) := "00";
    signal sw_sync : std_logic_vector(1 downto 0);

    signal rises, falls : natural := 0;       -- edges seen on btn_db
    signal last_rise    : time    := 0 ns;
    signal last_fall    : time    := 0 ns;
begin

    clk <= not clk after T/2 when not done;

    DUT_BTN : entity work.sync_debounce
        generic map (WIDTH => 1, DEBOUNCE_CYCLES => DB)
        port map (clk => clk, rst => rst, din => btn, dout => btn_db);

    DUT_SW : entity work.sync_debounce
        generic map (WIDTH => 2, DEBOUNCE_CYCLES => 0)
        port map (clk => clk, rst => rst, din => sw, dout => sw_sync);

    edge_count : process (btn_db)
    begin
        if rising_edge(btn_db(0)) then
            rises     <= rises + 1;
            last_rise <= now;
        elsif falling_edge(btn_db(0)) then
            falls     <= falls + 1;
            last_fall <= now;
        end if;
    end process;

    stim : process
        variable t_stable : time;

        procedure cycles (n : in natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        -- Drive the button for 'n' clock periods, off the clock grid.
        procedure drive (v : in std_logic; n : in natural) is
        begin
            btn(0) <= v;
            wait for n * T;
        end procedure;
    begin
        rst <= '1';
        cycles(3);
        wait for 3 ns;                -- inputs move 3 ns after an edge
        rst <= '0';
        cycles(5);
        wait for 3 ns;

        -- 1. Glitch of DB-1 cycles: filtered ------------------------------------
        drive('1', DB - 1);
        drive('0', 3 * DB);
        assert rises = 0 and btn_db = "0"
            report "1: a glitch shorter than the debounce time must give no edge"
            severity failure;

        -- 2. Bouncing press: one clean edge --------------------------------------
        drive('1', 3);
        drive('0', 2);
        drive('1', 5);
        drive('0', 1);
        drive('1', 7);
        drive('0', 4);
        t_stable := now;              -- from here the contact stays closed
        drive('1', 3 * DB);
        assert rises = 1
            report "2: a bouncing press gave " & integer'image(rises) &
                   " rising edges, expected 1"
            severity failure;
        assert btn_db = "1" report "2: button not seen as pressed" severity failure;
        assert last_rise >= t_stable + DB * T
            report "2: press accepted before the input was stable for DB cycles"
            severity failure;
        assert last_rise <= t_stable + (DB + 4) * T
            report "2: press accepted too late" severity failure;

        -- 3. Short drop while held: no falling edge ----------------------------
        drive('0', DB - 1);
        drive('1', 3 * DB);
        assert falls = 0 and btn_db = "1"
            report "3: a short drop while held must give no falling edge"
            severity failure;

        -- 4. Bouncing release: one clean falling edge -----------------------------
        drive('0', 2);
        drive('1', 3);
        drive('0', 1);
        drive('1', 4);
        t_stable := now;
        drive('0', 3 * DB);
        assert falls = 1 and rises = 1 and btn_db = "0"
            report "4: a bouncing release must give exactly one falling edge (falls = " &
                   integer'image(falls) & ", rises = " & integer'image(rises) & ")"
            severity failure;
        assert last_fall >= t_stable + DB * T
            report "4: release accepted before the input was stable for DB cycles"
            severity failure;

        -- 5. Synchronizer only: 2-edge latency, no filtering -----------------------
        wait until rising_edge(clk);
        wait for 3 ns;
        sw <= "01";
        wait until rising_edge(clk);  -- edge 1: first flip-flop
        wait for 1 ns;
        assert sw_sync = "00" report "5: output moved after 1 edge" severity failure;
        wait until rising_edge(clk);  -- edge 2: second flip-flop
        wait for 1 ns;
        assert sw_sync = "01" report "5: output must follow after 2 edges" severity failure;
        wait for 2 ns;
        sw <= "11";                   -- one-cycle pulse on bit 1: sampled by
        wait for T;                   -- exactly one edge (edge 3)
        sw <= "01";
        wait until rising_edge(clk);  -- edge 4: reaches the output
        wait for 1 ns;
        assert sw_sync = "11" report "5: a one-cycle pulse must pass" severity failure;
        wait until rising_edge(clk);  -- edge 5
        wait for 1 ns;
        assert sw_sync = "01" report "5: ... and last one cycle" severity failure;

        -- 6. Reset clears the debounced output -------------------------------------
        drive('1', 3 * DB);
        assert btn_db = "1" and rises = 2 report "6: second press not seen" severity failure;
        rst <= '1';
        cycles(2);
        wait for 1 ns;
        assert btn_db = "0" report "6: reset must clear the debounced output" severity failure;
        rst <= '0';
        cycles(DB + 5);
        assert btn_db = "1" report "6: a button held through reset is seen after DB cycles"
            severity failure;

        report "tb_sync_debounce: PASS";
        done <= true;
        std.env.finish;
    end process;

end architecture;
