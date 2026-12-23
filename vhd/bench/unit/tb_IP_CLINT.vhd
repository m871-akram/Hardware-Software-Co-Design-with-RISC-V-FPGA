-- deps: vhd/PKG.vhd vhd/IP_CLINT.vhd
-- =============================================================================
-- tb_IP_CLINT: self-checking unit bench for the CLINT.
--
-- Checks:
--   1. after reset mtimecmp reads FFFFFFFF_FFFFFFFF and MTIP stays 0
--      (no timer interrupt before software programs the timer);
--   2. mcause holds the RISC-V cause code with bit 31 set:
--      machine external = 0x8000000B, machine timer = 0x80000007;
--      external wins when both are pending and enabled; a pending source
--      that is not enabled in mie is ignored;
--   3. the timer fires when mtime reaches mtimecmp and never before: MTIP
--      is 0 on every cycle while mtime < mtimecmp, and 1 at the latest one
--      cycle after mtime reaches mtimecmp (this registered MTIP: exactly
--      then); writing mtimecmp clears MTIP.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.PKG.all;

entity tb_IP_CLINT is
end entity;

architecture bench of tb_IP_CLINT is
    constant T          : time  := 10 ns;
    constant A_CMP_LO   : waddr := x"0200_4000";
    constant A_CMP_HI   : waddr := x"0200_4004";
    constant A_MTIME_LO : waddr := x"0200_BFF8";

    constant MIP_MTIP   : w32 := x"0000_0080";   -- bit 7
    constant MIP_MEIP   : w32 := x"0000_0800";   -- bit 11

    signal clk    : std_logic := '0';
    signal rst    : std_logic := '1';
    signal done   : boolean   := false;

    signal irq    : std_logic;
    signal mtip   : std_logic;
    signal mie    : w32 := (others => '0');
    signal mip    : w32 := (others => '0');
    signal mcause : w32;
    signal addr   : waddr := (others => '0');
    signal size   : RF_SIZE_select := RF_SIZE_word;
    signal datai  : w32 := (others => '0');
    signal datao  : w32;
    signal we     : std_logic := '0';
    signal ce     : std_logic := '0';
begin

    clk <= not clk after T/2 when not done;

    DUT : entity work.IP_CLINT
        port map (
            clk    => clk,
            rst    => rst,
            irq    => irq,
            mtip   => mtip,
            mie    => mie,
            mip    => mip,
            mcause => mcause,
            addr   => addr,
            size   => size,
            datai  => datai,
            datao  => datao,
            we     => we,
            ce     => ce
        );

    stim : process
        variable now_lo : w32;
        variable mt     : w32;   -- the bench's copy of mtime_q (low half)
        variable cmp    : w32;   -- the programmed mtimecmp (high half 0)
        variable rd     : w32;

        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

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

        -- mie/mip are inputs of the CLINT; irq and mcause are combinational.
        procedure expect_cause (ie, ip : in w32; exp_irq : in std_logic;
                                exp_cause : in w32; msg : in string) is
        begin
            mie <= ie;
            mip <= ip;
            wait for 1 ns;
            assert irq = exp_irq
                report msg & ": irq = " & std_logic'image(irq) severity failure;
            assert mcause = exp_cause
                report msg & ": mcause = 0x" & to_hstring(mcause) &
                       ", expected 0x" & to_hstring(exp_cause)
                severity failure;
        end procedure;
    begin
        -- 1. Reset value of mtimecmp: no timer interrupt at boot --------------
        rst <= '1';
        tick;
        tick;
        rst <= '0';
        for i in 1 to 50 loop
            tick;
            assert mtip = '0'
                report "1: MTIP set " & integer'image(i) & " cycles after reset"
                severity failure;
        end loop;
        expect_read(A_CMP_LO, x"FFFF_FFFF", "1: mtimecmp low after reset");
        expect_read(A_CMP_HI, x"FFFF_FFFF", "1: mtimecmp high after reset");

        -- 2. mcause encoding and priority -------------------------------------
        expect_cause(MIP_MEIP or MIP_MTIP, MIP_MEIP, '1', x"8000_000B",
                     "2: machine external interrupt");
        expect_cause(MIP_MEIP or MIP_MTIP, MIP_MTIP, '1', x"8000_0007",
                     "2: machine timer interrupt");
        expect_cause(MIP_MEIP or MIP_MTIP, MIP_MEIP or MIP_MTIP, '1', x"8000_000B",
                     "2: both pending, external first");
        expect_cause(MIP_MTIP, MIP_MEIP or MIP_MTIP, '1', x"8000_0007",
                     "2: external pending but not enabled");
        expect_cause(MIP_MEIP, MIP_MTIP, '0', x"0000_0000",
                     "2: timer pending but not enabled");
        expect_cause(x"0000_0000", x"0000_0000", '0', x"0000_0000",
                     "2: nothing pending");

        -- 3. The timer fires when mtime reaches mtimecmp, never before --------
        -- Timing of this RTL: bus_read returns the mtime_q of the cycle before
        -- its clock edge, so after it mtime_q = now_lo + 1, and each tick adds
        -- 1 (mt follows it).  mtip_q latches "mtime_q >= mtimecmp_q" of the
        -- cycle before, so MTIP rises one tick after mtime_q = mtimecmp.
        bus_read(A_MTIME_LO, now_lo);
        mt  := now_lo + 1;
        cmp := now_lo + 40;
        bus_write(A_CMP_LO, cmp);           -- high half is still FFFFFFFF: no match yet
        mt  := mt + 1;
        bus_write(A_CMP_HI, x"0000_0000");  -- now mtimecmp = cmp
        mt  := mt + 1;
        -- an interrupt that comes early is a bug: check every single cycle
        while mt < cmp loop
            assert mtip = '0'
                report "3: MTIP set while mtime = mtimecmp - " &
                       integer'image(to_integer(cmp - mt)) & ": the timer fired early"
                severity failure;
            tick;
            mt := mt + 1;
        end loop;
        -- mtime_q = mtimecmp now.  A combinational MTIP would already be 1 (the
        -- spec's "mtime >= mtimecmp"); this registered one is still 0.  One
        -- tick later it must be 1.
        tick;
        mt := mt + 1;
        assert mtip = '1'
            report "3: MTIP still 0 one cycle after mtime reached mtimecmp" severity failure;
        -- the bench's mtime count must match the CLINT's, or the window above
        -- was checked at the wrong place
        bus_read(A_MTIME_LO, rd);
        assert rd = mt
            report "3: bench lost track of mtime: read 0x" & to_hstring(rd) &
                   ", expected 0x" & to_hstring(mt)
            severity failure;
        bus_write(A_CMP_HI, x"FFFF_FFFF");  -- push the deadline away
        tick;
        assert mtip = '0' report "3: writing mtimecmp must clear MTIP" severity failure;

        report "tb_IP_CLINT: PASS";
        done <= true;
        std.env.finish;
    end process;

end architecture;
