-- deps: vhd/PKG.vhd vhd/IP_PLIC.vhd
-- =============================================================================
-- tb_IP_PLIC: self-checking unit bench for the PLIC claim/complete logic.
--
-- The bench drives the PLIC's bus port exactly like the CPU does: one bus
-- access lasts one clock cycle (CPU states S_lecture_Mem / S_ecriture_Mem),
-- and the read data comes back on datao the cycle after. Because it controls
-- every cycle, it can make a button press land in the very cycle of a claim
-- read, which an autotest can only hit by chance.
--
-- Checks:
--   A. a claim READ returns the source ID and acknowledges it, exactly once;
--   B. a WRITE to claim/complete is ignored (standard "read claim ... write
--      complete" handlers must not acknowledge twice);
--   C. a press in the same cycle as a claim read is kept and stays claimable
--      (the old PLIC lost track of it: pending = 1, claim = 0, MEIP stuck);
--   D. a long press pulse (the autotest testbench holds it 15 cycles) is one
--      interrupt, even if it is claimed while the line is still high;
--   E. a source that is not enabled is pending but cannot be claimed;
--   F. software writes to the pending register stay consistent with claim;
--   G. priority: UART (ID 1) is claimed before the buttons (ID 2).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.PKG.all;

entity tb_IP_PLIC is
end entity;

architecture bench of tb_IP_PLIC is
    constant T         : time  := 10 ns;
    constant A_PENDING : waddr := x"0C00_1000";
    constant A_ENABLE  : waddr := x"0C00_2000";
    constant A_CLAIM   : waddr := x"0C20_0004";

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal done  : boolean   := false;

    signal meip  : std_logic;
    signal uart  : std_logic := '0';
    signal push  : std_logic := '0';
    signal addr  : waddr := (others => '0');
    signal size  : RF_SIZE_select := RF_SIZE_word;
    signal datai : w32 := (others => '0');
    signal datao : w32;
    signal we    : std_logic := '0';
    signal ce    : std_logic := '0';
begin

    clk <= not clk after T/2 when not done;

    DUT : entity work.IP_PLIC
        port map (
            clk   => clk,
            rst   => rst,
            meip  => meip,
            uart  => uart,
            push  => push,
            addr  => addr,
            size  => size,
            datai => datai,
            datao => datao,
            we    => we,
            ce    => ce
        );

    stim : process
        variable v : w32;

        -- Inputs change 1 ns after a rising edge and are sampled at the next one.
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        -- One-cycle bus read. The PLIC registers its answer on the edge that
        -- ends the access, so datao is read right after that edge.
        procedure bus_read (a : in waddr; d : out w32) is
        begin
            addr <= a;
            we   <= '0';
            ce   <= '1';
            tick;
            ce   <= '0';
            d    := datao;
        end procedure;

        procedure bus_write (a : in waddr; d : in w32) is
        begin
            addr  <= a;
            datai <= d;
            we    <= '1';
            ce    <= '1';
            tick;
            ce    <= '0';
            we    <= '0';
        end procedure;

        procedure expect_read (a : in waddr; expected : in w32; msg : in string) is
            variable got : w32;
        begin
            bus_read(a, got);
            assert got = expected
                report msg & ": read 0x" & to_hstring(got) &
                       ", expected 0x" & to_hstring(expected)
                severity failure;
        end procedure;

        procedure expect_meip (expected : in std_logic; msg : in string) is
        begin
            assert meip = expected
                report msg & ": meip = " & std_logic'image(meip) &
                       ", expected " & std_logic'image(expected)
                severity failure;
        end procedure;

        -- A press as PROC delivers it: push high for 'len' cycles.
        procedure press (len : in positive := 1) is
        begin
            push <= '1';
            for i in 1 to len loop
                tick;
            end loop;
            push <= '0';
            tick;
        end procedure;
    begin
        -- Reset ---------------------------------------------------------------
        rst <= '1';
        tick;
        tick;
        rst <= '0';
        tick;
        expect_meip('0', "reset");
        expect_read(A_PENDING, x"0000_0000", "reset: pending");
        expect_read(A_CLAIM,   x"0000_0000", "reset: claim");

        -- A. A claim read acknowledges, exactly once ---------------------------
        bus_write(A_ENABLE, x"0000_0004");
        press;
        expect_meip('1', "A: a press raises meip");
        expect_read(A_PENDING, x"0000_0004", "A: pending after a press");
        expect_read(A_CLAIM,   x"0000_0002", "A: first claim read returns ID 2");
        expect_meip('0', "A: the claim read acknowledged it");
        expect_read(A_CLAIM,   x"0000_0000", "A: second claim read (already claimed)");
        expect_read(A_PENDING, x"0000_0000", "A: pending after the claim");

        -- B. Writes to claim/complete are ignored ------------------------------
        press;
        bus_write(A_CLAIM, x"0000_0002");
        bus_write(A_CLAIM, x"0000_0000");
        expect_meip('1', "B: a complete write must not acknowledge");
        expect_read(A_PENDING, x"0000_0004", "B: still pending after the writes");
        expect_read(A_CLAIM,   x"0000_0002", "B: claim read after the writes");
        expect_read(A_CLAIM,   x"0000_0000", "B: claimed once");

        -- C. A press in the very cycle of the claim read -----------------------
        press;                           -- press 1 is pending
        addr <= A_CLAIM;                 -- claim read of press 1 ...
        we   <= '0';
        ce   <= '1';
        push <= '1';                     -- ... while press 2 arrives
        tick;
        ce   <= '0';
        push <= '0';
        v    := datao;
        assert v = x"0000_0002"
            report "C: the claim read returns press 1: 0x" & to_hstring(v)
            severity failure;
        tick;
        expect_meip('1', "C: press 2 must stay pending");
        expect_read(A_PENDING, x"0000_0004", "C: pending for press 2");
        expect_read(A_CLAIM,   x"0000_0002",
                    "C: press 2 must be claimable (a stale claim register reads 0 here, MEIP stuck)");
        expect_meip('0', "C: everything claimed");
        expect_read(A_CLAIM,   x"0000_0000", "C: nothing left");

        -- D. A 15-cycle pulse is one press, even if claimed while still high ---
        push <= '1';
        tick;
        tick;
        tick;
        expect_read(A_CLAIM, x"0000_0002", "D: claim during the pulse");
        for i in 1 to 10 loop
            tick;
        end loop;
        push <= '0';
        tick;
        tick;
        expect_meip('0', "D: one press, one interrupt");
        expect_read(A_CLAIM,   x"0000_0000", "D: no second claim for the same press");
        expect_read(A_PENDING, x"0000_0000", "D: nothing pending");

        -- E. A disabled source is pending but not claimable --------------------
        bus_write(A_ENABLE, x"0000_0000");
        press;
        expect_meip('0', "E: a disabled source does not raise meip");
        expect_read(A_PENDING, x"0000_0004", "E: but it is pending");
        expect_read(A_CLAIM,   x"0000_0000", "E: a disabled source cannot be claimed");
        expect_read(A_PENDING, x"0000_0004", "E: the claim read left it pending");
        bus_write(A_ENABLE, x"0000_0004");
        expect_meip('1', "E: enabling it raises meip");
        expect_read(A_CLAIM,   x"0000_0002", "E: now it can be claimed");
        expect_meip('0', "E: claimed");

        -- F. Software writes to the pending register ---------------------------
        bus_write(A_PENDING, x"0000_0004");
        expect_meip('1', "F: a software-set pending bit raises meip");
        expect_read(A_CLAIM,   x"0000_0002", "F: and is claimable");
        bus_write(A_PENDING, x"0000_0004");
        bus_write(A_PENDING, x"0000_0000");
        expect_meip('0', "F: a software clear drops meip");
        expect_read(A_CLAIM,   x"0000_0000", "F: nothing to claim");

        -- G. Priority: lowest ID first (UART = 1, buttons = 2) -----------------
        bus_write(A_ENABLE, x"0000_0006");
        uart <= '1';
        push <= '1';
        tick;
        uart <= '0';
        push <= '0';
        tick;
        expect_read(A_CLAIM, x"0000_0001", "G: UART (ID 1) first");
        expect_read(A_CLAIM, x"0000_0002", "G: then the buttons (ID 2)");
        expect_read(A_CLAIM, x"0000_0000", "G: then nothing");
        expect_meip('0', "G: all claimed");

        report "tb_IP_PLIC: PASS";
        done <= true;
        std.env.finish;
    end process;

end architecture;
