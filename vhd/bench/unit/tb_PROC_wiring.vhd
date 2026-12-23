-- deps: vhd/PKG.vhd vhd/CPU_PO.vhd vhd/CPU_CSR.vhd vhd/CPU_CND.vhd vhd/CPU_PC.vhd vhd/CPU.vhd vhd/RAM32.vhd vhd/IP_LED.vhd vhd/IP_PIN.vhd vhd/IP_PLIC.vhd vhd/IP_CLINT.vhd vhd/PROC_bus.vhd vhd/sync_debounce.vhd vhd/reset_sync.vhd vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd vhd/PROC.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd xpm=vhd/sim/xpm_mock.vhd
-- =============================================================================
-- tb_PROC_wiring: self-checking bench for the clock, reset and board-input
-- wiring of vhd/PROC.vhd. No other test covers it: tb_autotest instantiates
-- the CPU and the peripherals directly, not PROC, and the unit benches test
-- reset_sync, sync_debounce and the PLIC on their own, not how PROC connects
-- them.
--
-- What it pins (see PROC.vhd):
--   clk_proc = the MMCM's CLKOUT0 through BUFG_proc (100 MHz on the board).
--             It clocks the CPU, the bus, IP_PIN, IP_LED, the PLIC, the CLINT
--             and PS_Link's AXI side (axi_clk), and the reset and input
--             synchronizers and pppp. HDMI_simple takes the board clock
--             (125 MHz) for its own MMCM.
--   rst     = reset button OR MMCM not locked. Asserted at once, released on a
--             clk_proc rising edge, 16 edges later (C_RST_SYNC). It drives the
--             CPU, the bus, IP_PIN, IP_LED, the PLIC, the CLINT and the button
--             debounce (C_PUSH_SYNC).
--   rst_axi = MMCM not locked ONLY, never the button, released the same way
--             (C_RST_AXI_SYNC). It drives PS_Link's axi_rst and HDMI_simple's
--             rst: the DDR reader and the raster always restart together.
--   push    -> 2 flip-flops + debounce (C_PUSH_SYNC) -> IP_PIN and pppp (the
--             PLIC's button interrupt line, one pulse per press);
--   switch  -> 2 flip-flops (C_SWITCH_SYNC) -> IP_PIN and IP_LED.
--
-- Two clocks, as on the board. The MMCM model below makes its own clk_proc
-- (period 10 ns, rising edges at 5.5, 15.5, 25.5... ns) and the bench drives
-- the board clock at 8 ns (125 MHz, edges on whole ns): no board-clock edge
-- ever falls on a clk_proc edge. So a reset synchronizer, an input
-- synchronizer or the pppp edge detector clocked by the board clock instead of
-- clk_proc changes its output between two clk_proc edges, which the monitor
-- reports (checks (a), (b), (c), (f)), and a spied block (see below) whose clk
-- or rst is not the right one is caught by the comparisons of (h).
--
-- How it sees inside PROC. Not with VHDL-2008 external names
-- (<<signal .tb.dut.rst : std_logic>>): GHDL 6.0 compiles them, but the
-- simulation stops at once with "NULL access dereferenced". Instead, the
-- configuration tb_PROC_wiring_cfg below binds some of PROC's components to
-- entities of this file:
--   - MMCME2_BASE_inst -> the clock model above, whose LOCKED output is driven
--     by the bench (lock_ctl), so the bench decides when the MMCM locks;
--   - C_PROC, C_bus, C_LED, C_SWITCH, C_PLIC, C_CLINT, C_HDMI_simple ->
--     "spies": the REAL CPU, PROC_bus, IP_LED, IP_PIN, IP_PLIC, IP_CLINT and
--     HDMI_simple, plus a copy of their clk and rst (and of a few other input
--     ports) into the signals of tb_PROC_wiring_pkg;
--   - C_PS_Link_inst -> a stand-in that drives PS_Link's HDMI outputs like
--     vhd/sim/PS_Link_sim.vhd (which would overwrite sim/vram_writes.txt),
--     holds ddr_busy at '1' (PROC_AXI's store FIFO always full), and copies
--     axi_clk, axi_rst and hdmi_reset_mem. Its explicit port map lists only
--     the ports used here: any port added to PS_Link later is left open;
--   - C_RAM_PROG -> the real RAM32, but 4 KiB instead of 32 KiB, and empty
--     (FILE_PROG "none": the CPU just loops through its error state). The
--     32 KiB RAM needs "--max-stack-alloc=512" at run time (see
--     scripts/run_sim.sh), which scripts/run_unit_tests.sh does not pass.
-- Everything else is PROC's own code. C_RST_SYNC, C_RST_AXI_SYNC, C_PUSH_SYNC
-- and C_SWITCH_SYNC are direct entity instantiations, which a configuration
-- cannot rebind: they are judged by what they drive. Each copy lags its port
-- by a delta cycle or so, in zero time.
--
-- Checks (the first failure stops the bench: "severity error"):
--  (a) power-up: rst is '1' from time 0, before any clock edge, stays '1'
--      until the MMCM locks, and falls ON the 16th clk_proc rising edge after
--      the lock;
--  (b) reset button, pressed between two edges (a 44 ns press, then a 2 ns
--      one that contains no clock edge at all): rst rises at once, in the same
--      instant, and falls on the 16th clk_proc edge after the button release;
--  (c) axi_rst, at PS_Link's port, falls ON the 16th clk_proc edge after the
--      lock and never rises while the MMCM is locked: the button never resets
--      the AXI side. A loss of lock asserts it at once; after re-locking it is
--      released 16 edges later, although the button is still held;
--  (d) HDMI_simple's rst input and hdmi_reset_mem are '1' whenever axi_rst
--      is: the raster cannot start before the DDR reader. reset_mem falls
--      after axi_rst at power-up, and neither rises on a button press;
--  (e) a 12-cycle glitch (debounce: 16 cycles) and a 3 ns glitch on a button
--      give no interrupt; a bouncing press gives exactly one pppp pulse, one
--      clk_proc cycle long (counted as the PLIC samples it, at the clk_proc
--      edges); a bouncing release gives none;
--  (f) the inputs of IP_PIN (pin), IP_LED (switch) and the PLIC (push) only
--      ever change on a clk_proc rising edge: the bench changes push and
--      switch 3 ns after an edge, so a raw (unsynchronized) path shows up at
--      once. A glitch on push never reaches them, and a switch change reaches
--      IP_PIN and IP_LED 2 edges later (2 or 3 accepted), never in the same
--      cycle;
--  (g) at every instant, once a clk_proc edge has sampled rst = '1', IP_PIN
--      reads no button until rst falls (C_PUSH_SYNC is reset by rst). To make
--      this bite, a button is held down across a press of the reset button;
--      once rst falls, the held button comes back after the debounce time
--      (16 to 18 edges), not at once;
--  (h) at every instant: the CPU, the bus, IP_PIN, IP_LED, the PLIC and the
--      CLINT see the same rst (the one whose release (a) and (b) time); they
--      and PS_Link's axi_clk run on clk_proc; HDMI_simple runs on the board
--      clock.
--  (i) at every instant: PROC's MMCM is fed by the board clock and is never
--      held in reset, and PS_Link's hdmi_pixel_clk is HDMI_simple's pixel
--      clock (the read clock of the HDMI FIFO).
--  (j) at every instant: the CPU's mem_busy is '0' whenever its mem_addr is
--      outside the DDR range (0x8000_0000 - 0x8FFF_FFFF), although ddr_busy
--      is always '1': PROC must stall only the stores to the DDR. The CPU
--      fetches through the program RAM all along (it ignores mem_busy there),
--      so this is checked at every address it puts out. With no program, the
--      CPU puts out only 0x0 and about 0x1000: only the lower bound of the DDR
--      decode is exercised, not DDR_HIGH (no slave lies above it).
-- Not checked: C_SWITCH_SYNC's rst (no debounce on the switches, so it is
-- unused) and the reset of the pppp edge detector (rst and rst_axi are both
-- asserted whenever it matters): neither is observable here; C_RAM_PROG's
-- clock; the BUFG (clk_gen and clk_proc carry the same values in simulation);
-- PROC's MMCM settings (the model makes 100 MHz whatever they say); the DDR
-- side of the store back-pressure (mem_busy = ddr_busy for a store to the DDR:
-- the CPU runs no program here, so it never stores; scripts/run_sim.sh checks
-- it, PS_Link_sim stops on a store offered while ddr_busy = '1'); and the
-- board debounce time (1_000_000 cycles; 16 in simulation).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;

package tb_PROC_wiring_pkg is
    constant T_PROC : time := 10 ns;   -- clk_proc period (100 MHz), made by the MMCM model

    -- Driven by the bench: LOCKED of PROC's MMCM
    signal lock_ctl : std_logic := '0';

    -- Driven by the MMCM model: the clock it makes (CLKOUT0, i.e. PROC's
    -- clk_gen, which BUFG_proc turns into clk_proc). The bench's clk_proc.
    signal p_clk_proc : std_logic;

    -- Copied by the entities below, from ports of PROC's sub-blocks
    signal p_clk_pin, p_clk_led, p_clk_plic : std_logic;   -- clk at IP_PIN, IP_LED, IP_PLIC
    signal p_clk_cpu, p_clk_clint, p_clk_bus : std_logic;  -- clk at the CPU, IP_CLINT, PROC_bus
    signal p_axi_clk   : std_logic;              -- PS_Link's axi_clk
    signal p_hdmi_clk  : std_logic;              -- HDMI_simple's clk
    signal p_rst_pin, p_rst_led, p_rst_plic : std_logic;   -- rst at IP_PIN, IP_LED, IP_PLIC
    signal p_rst_cpu, p_rst_clint, p_rst_bus : std_logic;  -- rst at the CPU, IP_CLINT, PROC_bus
    signal p_pin       : w32;                    -- IP_PIN's pin input
    signal p_led_sw    : unsigned(2 downto 0);   -- IP_LED's switch input
    signal p_irq_push  : std_logic;              -- IP_PLIC's push input (pppp)
    signal p_axi_rst   : std_logic;              -- PS_Link's axi_rst
    signal p_reset_mem : std_logic;              -- PS_Link's hdmi_reset_mem
    signal p_hdmi_rst  : std_logic;              -- HDMI_simple's rst
    signal p_mmcm_clkin, p_mmcm_rst : std_logic;  -- CLKIN1 and RST of PROC's MMCM
    signal p_ps_pixclk, p_hdmi_pixclk : std_logic; -- PS_Link's hdmi_pixel_clk, HDMI_simple's out_pixel_clk
    signal p_mem_addr  : waddr;                  -- the CPU's mem_addr output
    signal p_mem_busy  : std_logic;              -- the CPU's mem_busy input
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.tb_PROC_wiring_pkg.all;

-- PROC's MMCM. Unlike vhd/sim/unisim_mock.vhd, which passes CLKIN1 through,
-- every clock output is the model's own free-running clock: period T_PROC,
-- rising edges at 5.5, 15.5, 25.5... ns, never on a board-clock edge (whole
-- ns). LOCKED comes from the bench. Same generics and ports as MMCME2_BASE.
entity tb_PROC_wiring_mmcm is
    generic (
        CLKFBOUT_MULT_F  : real    := 5.0;
        CLKIN1_PERIOD    : real    := 10.0;
        CLKOUT0_DIVIDE_F : real    := 1.0;
        CLKOUT1_DIVIDE   : integer := 1;
        CLKOUT2_DIVIDE   : integer := 1;
        CLKOUT1_PHASE    : real    := 0.0;
        CLKOUT2_PHASE    : real    := 0.0;
        DIVCLK_DIVIDE    : integer := 1;
        REF_JITTER1      : real    := 0.01
    );
    port (
        CLKIN1   : in  std_logic;
        CLKFBIN  : in  std_logic;
        PWRDWN   : in  std_logic;
        RST      : in  std_logic;
        CLKOUT0  : out std_logic;
        CLKOUT1  : out std_logic;
        CLKOUT2  : out std_logic;
        CLKFBOUT : out std_logic;
        LOCKED   : out std_logic
    );
end entity;

architecture model of tb_PROC_wiring_mmcm is
    signal c : std_logic := '0';
begin
    gen : process
    begin
        wait for 0.5 ns;
        loop
            c <= '0';
            wait for T_PROC / 2;
            c <= '1';
            wait for T_PROC / 2;
        end loop;
    end process;

    CLKOUT0    <= c;
    CLKOUT1    <= c;
    CLKOUT2    <= c;
    CLKFBOUT   <= c;
    LOCKED     <= lock_ctl;
    p_clk_proc <= c;
    p_mmcm_clkin <= CLKIN1;
    p_mmcm_rst <= RST;
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.tb_PROC_wiring_pkg.all;

-- Stand-in for PS_Link: drives the HDMI-side outputs like PS_Link_sim (no
-- pixels, reset_mem always acknowledged), keeps ddr_busy at '1' and copies its
-- AXI clock and the two resets.
entity tb_PROC_wiring_pslink is
    port (
        axi_clk            : in  std_logic;
        axi_rst            : in  std_logic;
        hdmi_r             : out std_logic_vector(7 downto 0);
        hdmi_g             : out std_logic_vector(7 downto 0);
        hdmi_b             : out std_logic_vector(7 downto 0);
        hdmi_ddr_valid     : out std_logic;
        hdmi_reset_mem     : in  std_logic;
        hdmi_reset_mem_ack : out std_logic;
        hdmi_pixel_clk     : in  std_logic;
        ddr_busy           : out std_logic
    );
end entity;

architecture stand_in of tb_PROC_wiring_pslink is
begin
    ddr_busy           <= '1';   -- (j): only stores to the DDR may wait on it
    hdmi_r             <= (others => '0');
    hdmi_g             <= (others => '0');
    hdmi_b             <= (others => '0');
    hdmi_ddr_valid     <= '0';
    hdmi_reset_mem_ack <= '1';

    p_axi_clk   <= axi_clk;
    p_axi_rst   <= axi_rst;
    p_reset_mem <= hdmi_reset_mem;
    p_ps_pixclk <= hdmi_pixel_clk;
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real CPU, plus a copy of its clk and rst. Same generics and ports as
-- the CPU component of PKG (including mem_busy, the store back-pressure).
entity tb_PROC_wiring_cpu is
    generic (
        RESET_VECTOR     : waddr   := waddr_zero;
        INTERRUPT_VECTOR : waddr   := waddr_zero;
        mutant           : integer := 0
    );
    port (
        clk         : in  std_logic;
        rst         : in  std_logic;
        irq         : in  std_logic;
        meip        : in  std_logic;
        mtip        : in  std_logic;
        mie         : out w32;
        mip         : out w32;
        mcause      : in  w32;
        mem_addr    : out waddr;
        mem_d_size  : out RF_SIZE_select;
        mem_datain  : in  w32;
        mem_dataout : out w32;
        mem_we      : out std_logic;
        mem_ce      : out std_logic;
        mem_busy    : in  std_logic := '0';
        pout        : out w32;
        pout_valid  : out boolean
    );
end entity;

architecture spy of tb_PROC_wiring_cpu is
begin
    p_clk_cpu  <= clk;
    p_rst_cpu  <= rst;
    p_mem_addr <= mem_addr;
    p_mem_busy <= mem_busy;

    ip : entity work.CPU
        generic map (RESET_VECTOR => RESET_VECTOR, INTERRUPT_VECTOR => INTERRUPT_VECTOR,
                     mutant => mutant)
        port map (clk => clk, rst => rst, irq => irq, meip => meip, mtip => mtip,
                  mie => mie, mip => mip, mcause => mcause, mem_addr => mem_addr,
                  mem_d_size => mem_d_size, mem_datain => mem_datain,
                  mem_dataout => mem_dataout, mem_we => mem_we, mem_ce => mem_ce,
                  mem_busy => mem_busy, pout => pout, pout_valid => pout_valid);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real PROC_bus, plus a copy of its clk and rst.
entity tb_PROC_wiring_bus is
    generic (
        N_SLAVE : integer;
        BASE    : waddr_vec;
        HIGH    : waddr_vec
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        cpu_addr  : in  waddr;
        cpu_size  : in  RF_SIZE_select;
        cpu_datai : out w32;
        cpu_datao : in  w32;
        cpu_ce    : in  std_logic;
        cpu_we    : in  std_logic;
        datai     : in  w32_vec(0 to N_SLAVE-1);
        ce        : out unsigned(0 to N_SLAVE-1);
        we        : out unsigned(0 to N_SLAVE-1)
    );
end entity;

architecture spy of tb_PROC_wiring_bus is
begin
    p_clk_bus <= clk;
    p_rst_bus <= rst;

    ip : entity work.PROC_bus
        generic map (N_SLAVE => N_SLAVE, base => BASE, high => HIGH)
        port map (clk => clk, rst => rst, CPU_addr => cpu_addr, CPU_size => cpu_size,
                  CPU_datao => cpu_datao, CPU_datai => cpu_datai, CPU_ce => cpu_ce,
                  CPU_we => cpu_we, ce => ce, we => we, datai => datai);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real IP_PIN, plus a copy of its clk, rst and pin inputs.
entity tb_PROC_wiring_pin is
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;
        addr  : in  waddr;
        size  : in  RF_SIZE_select;
        datai : in  w32;
        datao : out w32;
        we    : in  std_logic;
        ce    : in  std_logic;
        pin   : in  w32
    );
end entity;

architecture spy of tb_PROC_wiring_pin is
begin
    p_clk_pin <= clk;
    p_rst_pin <= rst;
    p_pin     <= pin;

    ip : entity work.IP_PIN
        port map (clk => clk, rst => rst, addr => addr, size => size, datai => datai,
                  datao => datao, we => we, ce => ce, pin => pin);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real IP_LED, plus a copy of its clk, rst and switch inputs.
entity tb_PROC_wiring_led is
    port (
        clk    : in  std_logic;
        rst    : in  std_logic;
        addr   : in  waddr;
        size   : in  RF_SIZE_select;
        datai  : in  w32;
        datao  : out w32;
        we     : in  std_logic;
        ce     : in  std_logic;
        led    : out unsigned(3 downto 0);
        switch : in  unsigned(2 downto 0);
        pout   : in  w32
    );
end entity;

architecture spy of tb_PROC_wiring_led is
begin
    p_clk_led <= clk;
    p_rst_led <= rst;
    p_led_sw  <= switch;

    ip : entity work.IP_LED
        port map (clk => clk, rst => rst, addr => addr, size => size, datai => datai,
                  datao => datao, we => we, ce => ce, led => led, switch => switch,
                  pout => pout);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real IP_PLIC, plus a copy of its clk, rst and push inputs.
entity tb_PROC_wiring_plic is
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;
        meip  : out std_logic;
        uart  : in  std_logic;
        push  : in  std_logic;
        addr  : in  waddr;
        size  : in  RF_SIZE_select;
        datai : in  w32;
        datao : out w32;
        we    : in  std_logic;
        ce    : in  std_logic
    );
end entity;

architecture spy of tb_PROC_wiring_plic is
begin
    p_clk_plic <= clk;
    p_rst_plic <= rst;
    p_irq_push <= push;

    ip : entity work.IP_PLIC
        port map (clk => clk, rst => rst, meip => meip, uart => uart, push => push,
                  addr => addr, size => size, datai => datai, datao => datao,
                  we => we, ce => ce);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

-- The real IP_CLINT, plus a copy of its clk and rst.
entity tb_PROC_wiring_clint is
    port (
        clk    : in  std_logic;
        rst    : in  std_logic;
        irq    : out std_logic;
        mtip   : out std_logic;
        mie    : in  w32;
        mip    : in  w32;
        mcause : out w32;
        addr   : in  waddr;
        size   : in  RF_SIZE_select;
        datai  : in  w32;
        datao  : out w32;
        we     : in  std_logic;
        ce     : in  std_logic
    );
end entity;

architecture spy of tb_PROC_wiring_clint is
begin
    p_clk_clint <= clk;
    p_rst_clint <= rst;

    ip : entity work.IP_CLINT
        port map (clk => clk, rst => rst, irq => irq, mtip => mtip, mie => mie, mip => mip,
                  mcause => mcause, addr => addr, size => size, datai => datai,
                  datao => datao, we => we, ce => ce);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.tb_PROC_wiring_pkg.all;

-- The real HDMI_simple, plus a copy of its clk and rst inputs.
entity tb_PROC_wiring_hdmi is
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;
        channel_n      : out std_logic_vector(2 downto 0);
        channel_p      : out std_logic_vector(2 downto 0);
        clk_p          : out std_logic;
        clk_n          : out std_logic;
        debug_button_1 : in  std_logic;
        debug_button_2 : in  std_logic;
        cec            : in  std_logic;
        hpd            : in  std_logic;
        out_en         : out std_logic;
        scl            : out std_logic;
        sda            : out std_logic;
        r              : in  std_logic_vector(7 downto 0);
        g              : in  std_logic_vector(7 downto 0);
        b              : in  std_logic_vector(7 downto 0);
        valid          : in  std_logic;
        ack            : out std_logic;
        out_pixel_clk  : out std_logic;
        reset_mem      : out std_logic;
        reset_mem_ack  : in  std_logic
    );
end entity;

architecture spy of tb_PROC_wiring_hdmi is
begin
    p_hdmi_clk <= clk;
    p_hdmi_rst <= rst;
    p_hdmi_pixclk <= out_pixel_clk;

    ip : entity work.HDMI_simple
        port map (clk => clk, rst => rst, channel_n => channel_n, channel_p => channel_p,
                  clk_p => clk_p, clk_n => clk_n, debug_button_1 => debug_button_1,
                  debug_button_2 => debug_button_2, cec => cec, hpd => hpd,
                  out_en => out_en, scl => scl, sda => sda, r => r, g => g, b => b,
                  valid => valid, ack => ack, out_pixel_clk => out_pixel_clk,
                  reset_mem => reset_mem, reset_mem_ack => reset_mem_ack);
end architecture;


library unisim;
use unisim.vcomponents.all;
use work.PKG.all;

-- PROC as on the board, except for the bindings described in the header.
configuration tb_PROC_wiring_cfg of PROC is
    for structural
        for MMCME2_BASE_inst : MMCME2_BASE
            use entity work.tb_PROC_wiring_mmcm(model);
        end for;
        for C_RAM_PROG : RAM32
            use entity work.RAM32(behavioral)
                generic map (MEMORY_SIZE => 4 * 1024, FILE_NAME => "none");
        end for;
        for C_PROC : CPU
            use entity work.tb_PROC_wiring_cpu(spy);
        end for;
        for C_bus : PROC_bus
            use entity work.tb_PROC_wiring_bus(spy);
        end for;
        for C_LED : IP_LED
            use entity work.tb_PROC_wiring_led(spy);
        end for;
        for C_SWITCH : IP_PIN
            use entity work.tb_PROC_wiring_pin(spy);
        end for;
        for C_PLIC : IP_PLIC
            use entity work.tb_PROC_wiring_plic(spy);
        end for;
        for C_CLINT : IP_CLINT
            use entity work.tb_PROC_wiring_clint(spy);
        end for;
        for C_PS_Link_inst : PS_Link
            use entity work.tb_PROC_wiring_pslink(stand_in)
                port map (
                    axi_clk            => axi_clk,
                    axi_rst            => axi_rst,
                    hdmi_r             => hdmi_r,
                    hdmi_g             => hdmi_g,
                    hdmi_b             => hdmi_b,
                    hdmi_ddr_valid     => hdmi_ddr_valid,
                    hdmi_reset_mem     => hdmi_reset_mem,
                    hdmi_reset_mem_ack => hdmi_reset_mem_ack,
                    hdmi_pixel_clk     => hdmi_pixel_clk,
                    ddr_busy           => ddr_busy
                );
        end for;
        for C_HDMI_simple : HDMI_simple
            use entity work.tb_PROC_wiring_hdmi(spy);
        end for;
    end for;
end configuration;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.PKG.all;
use work.tb_PROC_wiring_pkg.all;

entity tb_PROC_wiring is
end entity;

architecture bench of tb_PROC_wiring is
    constant T_BOARD  : time    := 8 ns;    -- board clock (125 MHz), PROC's clk input
    constant T        : time    := T_PROC;  -- clk_proc period: the timeouts below count clk_proc cycles
    constant SYNC     : natural := 16;      -- STAGES of PROC's two reset synchronizers
    constant DEBOUNCE : natural := 16;      -- PROC's DEBOUNCE_CYCLES in simulation (PKG val_simu = 1)

    -- PROC's ports
    signal clk    : std_logic := '0';      -- the board clock
    signal reset  : std_logic := '1';      -- the reset button, held at power-up
    signal switch : unsigned(3 downto 0) := "0000";
    signal push   : unsigned(2 downto 0) := "000";
    signal led    : unsigned(3 downto 0);
    signal channel_n, channel_p : std_logic_vector(2 downto 0);
    signal clk_p, clk_n, out_en, scl, sda : std_logic;
    signal DDR_addr : std_logic_vector(14 downto 0) := (others => 'Z');
    signal DDR_ba : std_logic_vector(2 downto 0) := (others => 'Z');
    signal DDR_cas_n, DDR_ck_n, DDR_ck_p, DDR_cke, DDR_cs_n : std_logic := 'Z';
    signal DDR_dm : std_logic_vector(3 downto 0) := (others => 'Z');
    signal DDR_dq : std_logic_vector(31 downto 0) := (others => 'Z');
    signal DDR_dqs_n, DDR_dqs_p : std_logic_vector(3 downto 0) := (others => 'Z');
    signal DDR_odt, DDR_ras_n, DDR_reset_n, DDR_we_n : std_logic := 'Z';
    signal FIXED_IO_ddr_vrn, FIXED_IO_ddr_vrp : std_logic := 'Z';
    signal FIXED_IO_mio : std_logic_vector(53 downto 0) := (others => 'Z');
    signal FIXED_IO_ps_clk, FIXED_IO_ps_porb, FIXED_IO_ps_srstb : std_logic := 'Z';

    signal done : boolean := false;

    -- Written by the monitor process. clk_proc rising edges are numbered
    -- 1, 2, 3...; an "edge number" below is the number of the last edge at
    -- (or before) the moment it describes.
    signal edge_no         : natural   := 0;     -- clk_proc rising edges so far
    signal rst_at_edge     : std_logic := '1';   -- rst as the last clk_proc edge sampled it
    signal lock_edge       : integer   := -1;    -- edge number when LOCKED last rose
    signal rst_rise_t      : time      := 0 ns;  -- time of the last rise of rst
    signal rst_rel_edge    : integer   := -1;    -- edge number at the last release (fall) of rst
    signal axi_rel_edge    : integer   := -1;    -- same, for axi_rst
    signal rmem_rel_edge   : integer   := -1;    -- same, for hdmi_reset_mem
    signal pin_sw_edge     : integer   := -1;    -- edge number of the last change of IP_PIN's switch bits
    signal led_sw_edge     : integer   := -1;    -- edge number of the last change of IP_LED's switch input
    signal pin_btn_edge    : integer   := -1;    -- edge number of the last change of IP_PIN's button bits
    signal pin_btn_changes : natural   := 0;     -- changes of IP_PIN's button bits (18..16)
    signal pppp_pulses     : natural   := 0;     -- pulses on the PLIC's push input

    -- Failed checks, so that a run with --assert-level=none still ends in FAIL
    type counter_t is protected
        procedure inc;
        impure function value return natural;
    end protected;
    type counter_t is protected body
        variable n : natural := 0;
        procedure inc is
        begin
            n := n + 1;
        end procedure;
        impure function value return natural is
        begin
            return n;
        end function;
    end protected body;
    shared variable errors : counter_t;
    -- (j) instants checked with ddr_busy = '1' and a non-DDR mem_addr
    shared variable busy_checks : counter_t;

    -- A time in ns with one decimal, for messages (clk_proc edges fall on x.5 ns)
    function ns_image(tm : time) return string is
        constant ps : natural := tm / 1 ps;
    begin
        return integer'image(ps / 1000) & "." & integer'image((ps mod 1000) / 100) & " ns";
    end function;

    procedure check(cond : boolean; msg : string) is
    begin
        if not cond then
            errors.inc;
            report "tb_PROC_wiring: " & msg severity error;
        end if;
    end procedure;
begin

    clk <= not clk after T_BOARD / 2 when not done;   -- rising edges at 4, 12, 20... ns

    DUT : configuration work.tb_PROC_wiring_cfg
        generic map (FILE_PROG => "none", mutant => 0)
        port map (clk => clk, reset => reset, switch => switch, push => push, led => led,
                  channel_n => channel_n, channel_p => channel_p, clk_p => clk_p, clk_n => clk_n,
                  cec => '0', hpd => '0', out_en => out_en, scl => scl, sda => sda,
                  DDR_addr => DDR_addr, DDR_ba => DDR_ba, DDR_cas_n => DDR_cas_n, DDR_ck_n => DDR_ck_n,
                  DDR_ck_p => DDR_ck_p, DDR_cke => DDR_cke, DDR_cs_n => DDR_cs_n, DDR_dm => DDR_dm,
                  DDR_dq => DDR_dq, DDR_dqs_n => DDR_dqs_n, DDR_dqs_p => DDR_dqs_p, DDR_odt => DDR_odt,
                  DDR_ras_n => DDR_ras_n, DDR_reset_n => DDR_reset_n, DDR_we_n => DDR_we_n,
                  FIXED_IO_ddr_vrn => FIXED_IO_ddr_vrn, FIXED_IO_ddr_vrp => FIXED_IO_ddr_vrp,
                  FIXED_IO_mio => FIXED_IO_mio, FIXED_IO_ps_clk => FIXED_IO_ps_clk,
                  FIXED_IO_ps_porb => FIXED_IO_ps_porb, FIXED_IO_ps_srstb => FIXED_IO_ps_srstb);

    ---------------------------------------------------------------------------
    -- Monitor: numbers the clk_proc edges, notes when things change, and
    -- checks the rules that must hold at every instant.
    ---------------------------------------------------------------------------
    monitor : process
        variable n         : natural := 0;      -- clk_proc rising edges so far
        variable t_edge    : time    := 0 ns;   -- time of the last one
        variable prev_pin  : w32     := (others => '0');
        variable n_btn     : natural := 0;
        variable n_pulses  : natural := 0;
        variable pulse_at  : natural := 0;      -- edge number of the first edge that sampled the last pppp pulse
        variable pppp_high : boolean := false;  -- the last edge sampled pppp = '1'
    begin
        wait on p_clk_proc, lock_ctl, p_rst_pin, p_axi_rst, p_hdmi_rst, p_reset_mem,
                p_pin, p_led_sw, p_irq_push;

        if now > 0 ns then                      -- (time 0: initial values settling)
            if rising_edge(p_clk_proc) then
                n := n + 1;
                t_edge := now;
                edge_no <= n;
                -- What the flip-flops sample at this edge: the signals still
                -- have their values from before the edge (whatever this edge
                -- changes comes a few delta cycles later).
                rst_at_edge <= p_rst_pin;
                -- (e) pppp as the PLIC samples it. Counted here, at the
                -- edges, not on its events: when rst clears push_sync and the
                -- edge detector on the same edge, pppp glitches for a few delta
                -- cycles in zero time, which no flip-flop ever sees.
                if p_irq_push = '1' and not pppp_high then
                    pppp_high := true;
                    n_pulses := n_pulses + 1;
                    pppp_pulses <= n_pulses;
                    pulse_at := n;
                elsif p_irq_push /= '1' and pppp_high then
                    pppp_high := false;
                    check(n = pulse_at + 1, "a pppp pulse lasted " & integer'image(n - pulse_at) &
                          " clk_proc cycles, expected 1");
                end if;
            end if;
            if rising_edge(lock_ctl) then
                lock_edge <= n;
            end if;

            -- (a)(b)(c) A reset is always released ON a clk_proc rising edge.
            if rising_edge(p_rst_pin) then
                rst_rise_t <= now;
            end if;
            if falling_edge(p_rst_pin) then
                check(now = t_edge, "rst released at " & ns_image(now) &
                      ", between two clk_proc edges: it is not released through the synchronizer" &
                      " clocked by clk_proc");
                rst_rel_edge <= n;
            end if;
            if falling_edge(p_axi_rst) then
                check(now = t_edge, "axi_rst released at " & ns_image(now) &
                      ", between two clk_proc edges: it is not released through the synchronizer" &
                      " clocked by clk_proc");
                axi_rel_edge <= n;
            end if;
            if falling_edge(p_reset_mem) then
                rmem_rel_edge <= n;
            end if;

            -- (c)(d) While the MMCM is locked, nothing resets the AXI/HDMI side.
            if rising_edge(p_axi_rst) and lock_ctl = '1' then
                check(false, "axi_rst (PS_Link) rose at " & ns_image(now) & " while the MMCM was locked:" &
                      " the reset button must not reset the AXI side (DDR reader out of step with the raster)");
            end if;
            if rising_edge(p_hdmi_rst) and lock_ctl = '1' then
                check(false, "HDMI_simple's rst rose at " & ns_image(now) & " while the MMCM was locked:" &
                      " the reset button must not reset the HDMI side");
            end if;
            if rising_edge(p_reset_mem) and lock_ctl = '1' then
                check(false, "hdmi_reset_mem rose at " & ns_image(now) & " while the MMCM was locked:" &
                      " the reset button must not restart the HDMI stream");
            end if;

            -- (f) The inputs of IP_PIN, IP_LED and the PLIC come out of
            -- flip-flops clocked by clk_proc: they can only change on its edges.
            if p_pin'event then
                check(now = t_edge, "IP_PIN's pin input changed at " & ns_image(now) &
                      ", between two clk_proc edges: a raw (unsynchronized) board input, or a" &
                      " synchronizer not clocked by clk_proc, reaches IP_PIN");
                if p_pin(18 downto 16) /= prev_pin(18 downto 16) then
                    n_btn := n_btn + 1;
                    pin_btn_changes <= n_btn;
                    pin_btn_edge <= n;
                end if;
                if p_pin(3 downto 0) /= prev_pin(3 downto 0) then
                    pin_sw_edge <= n;
                end if;
            end if;
            if p_led_sw'event then
                check(now = t_edge, "IP_LED's switch input changed at " & ns_image(now) &
                      ", between two clk_proc edges: the raw switches, or a synchronizer not" &
                      " clocked by clk_proc, reach IP_LED");
                led_sw_edge <= n;
            end if;
            -- (f) pppp, the PLIC's push input
            if p_irq_push'event then
                check(now = t_edge, "the PLIC's push input (pppp) changed at " & ns_image(now) &
                      ", between two clk_proc edges: it is computed from the raw buttons, or not" &
                      " clocked by clk_proc");
            end if;
        end if;
        prev_pin := p_pin;
    end process;

    -- Rules on values, checked once all the delta cycles of an instant are
    -- over (postponed): a signal may lag another one by a few deltas in zero
    -- time without breaking them.
    values : postponed process
    begin
        wait on p_clk_proc, clk, p_clk_pin, p_clk_led, p_clk_plic, p_clk_cpu, p_clk_clint, p_clk_bus,
                p_axi_clk, p_hdmi_clk, p_rst_pin, p_rst_led, p_rst_plic, p_rst_cpu, p_rst_clint,
                p_rst_bus, p_axi_rst, p_hdmi_rst, p_reset_mem, p_pin, rst_at_edge,
                p_mmcm_clkin, p_mmcm_rst, p_ps_pixclk, p_hdmi_pixclk, p_mem_addr, p_mem_busy;
        if now > 0 ns then
            -- (h) one rst for the whole CPU side
            check(p_rst_led = p_rst_pin and p_rst_plic = p_rst_pin and p_rst_cpu = p_rst_pin and
                  p_rst_clint = p_rst_pin and p_rst_bus = p_rst_pin,
                  "at " & ns_image(now) & " the CPU-side blocks do not all see rst: IP_PIN = " &
                  to_string(p_rst_pin) & ", IP_LED = " & to_string(p_rst_led) & ", PLIC = " &
                  to_string(p_rst_plic) & ", CPU = " & to_string(p_rst_cpu) & ", CLINT = " &
                  to_string(p_rst_clint) & ", bus = " & to_string(p_rst_bus) &
                  " (each must be rst: the button or the MMCM not locked, released by C_RST_SYNC)");
            -- (h) one clock for the CPU side and the AXI side; the board clock for HDMI_simple
            check(p_clk_pin = p_clk_proc and p_clk_led = p_clk_proc and p_clk_plic = p_clk_proc and
                  p_clk_cpu = p_clk_proc and p_clk_clint = p_clk_proc and p_clk_bus = p_clk_proc and
                  p_axi_clk = p_clk_proc,
                  "at " & ns_image(now) & " a block that must run on clk_proc does not: clk_proc = " &
                  to_string(p_clk_proc) & ", clk at IP_PIN = " & to_string(p_clk_pin) & ", IP_LED = " &
                  to_string(p_clk_led) & ", PLIC = " & to_string(p_clk_plic) & ", CPU = " &
                  to_string(p_clk_cpu) & ", CLINT = " & to_string(p_clk_clint) & ", bus = " &
                  to_string(p_clk_bus) & ", PS_Link's axi_clk = " & to_string(p_axi_clk));
            check(p_hdmi_clk = clk,
                  "at " & ns_image(now) & " HDMI_simple's clk (" & to_string(p_hdmi_clk) &
                  ") is not the board clock (" & to_string(clk) & "): its MMCM (ClockGenApprox)" &
                  " expects 125 MHz");
            check(p_mmcm_clkin = clk and p_mmcm_rst = '0', "at " & ns_image(now) &
                  " PROC's MMCM is not fed by the board clock, or is held in reset");
            check(p_ps_pixclk = p_hdmi_pixclk, "at " & ns_image(now) &
                  " PS_Link's hdmi_pixel_clk is not HDMI_simple's pixel clock");
            -- (j) ddr_busy is '1' all along: only an address in the DDR may see it
            if not is_X(p_mem_addr) and
               (unsigned(p_mem_addr) < x"8000_0000" or unsigned(p_mem_addr) > x"8FFF_FFFF") then
                busy_checks.inc;
                check(p_mem_busy = '0', "at " & ns_image(now) & " the CPU's mem_busy = '" &
                      to_string(p_mem_busy) & "' for mem_addr = 0x" & to_hstring(p_mem_addr) &
                      ", outside the DDR: PROC must pass ddr_busy on for DDR addresses only");
            end if;
            -- (d) the raster is held in reset whenever the DDR reader is
            if p_axi_rst = '1' then
                check(p_hdmi_rst = '1', "at " & ns_image(now) & " axi_rst = '1' but HDMI_simple's rst = '" &
                      to_string(p_hdmi_rst) & "': the raster runs while the DDR reader is in reset");
                check(p_reset_mem = '1', "at " & ns_image(now) & " axi_rst = '1' but hdmi_reset_mem = '" &
                      to_string(p_reset_mem) & "': the raster runs while the DDR reader is in reset");
            end if;
            -- (g) a clk_proc edge that sampled rst = '1' clears the debounced buttons
            if rst_at_edge = '1' then
                check(p_pin(18 downto 16) = "000",
                      "at " & ns_image(now) & " IP_PIN reads buttons " & to_string(p_pin(18 downto 16)) &
                      " although the last clk_proc edge saw rst = '1': the button debounce" &
                      " (C_PUSH_SYNC) is not reset by rst");
            end if;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Stimulus and the checks of each step
    ---------------------------------------------------------------------------
    stim : process
        variable t0 : time;
        variable n0 : integer;

        -- Wait for n clk_proc rising edges, then 3 ns: every change the bench
        -- makes is 3 ns after a clk_proc edge, never on one.
        procedure wait_edges(n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(p_clk_proc);
            end loop;
            wait for 3 ns;
        end procedure;

        -- Drive the buttons to v for n clk_proc cycles
        procedure buttons(v : unsigned(2 downto 0); n : natural) is
        begin
            push <= v;
            wait_edges(n);
        end procedure;

        -- Wait (at most 'limit') until the given reset is '0', then 1 ns, so
        -- that the monitor's notes are up to date.
        procedure wait_release(signal r : std_logic; limit : time) is
        begin
            if r /= '0' then
                wait until r = '0' for limit;
            end if;
            wait for 1 ns;
        end procedure;

        -- Reset r must now be '0', released ON clk_proc edge number
        -- from_edge + SYNC (rel_edge: the monitor's note of its last release).
        procedure check_release(r : std_logic; rel_edge, from_edge : integer; what : string) is
        begin
            if r /= '0' then
                check(false, what & ": still '1' " & integer'image(SYNC + 4) &
                      " edges later, expected its release on edge " & integer'image(SYNC));
            elsif rel_edge <= from_edge then
                check(false, what & ": not released, it was already '0' before");
            else
                check(rel_edge - from_edge = SYNC, what & ": released on clk_proc edge " &
                      integer'image(rel_edge - from_edge) & ", expected " & integer'image(SYNC));
            end if;
        end procedure;

        variable btn0, pulses0 : natural;
    begin
        -------------------------------------------------------------------
        -- (a)(c)(d) Power-up. The button is held at first, the MMCM is not
        -- locked: everything must be in reset before the first clock edge.
        -------------------------------------------------------------------
        wait for 1 ns;
        check(p_rst_pin = '1', "rst is '" & to_string(p_rst_pin) & "' at 1 ns: not in reset at power-up");
        check(p_axi_rst = '1', "axi_rst (PS_Link) is '" & to_string(p_axi_rst) &
              "' at 1 ns: the AXI side is not held in reset at power-up");
        check(p_hdmi_rst = '1', "HDMI_simple's rst is '" & to_string(p_hdmi_rst) &
              "' at 1 ns: HDMI is not held in reset at power-up");
        check(p_reset_mem = '1', "hdmi_reset_mem is '" & to_string(p_reset_mem) & "' at 1 ns");

        wait_edges(3);
        reset <= '0';                           -- button released before the lock
        wait_edges(8);
        check(p_rst_pin = '1' and rst_rel_edge = -1,
              "rst was released before the MMCM locked (the button alone was released)");
        check(p_axi_rst = '1' and axi_rel_edge = -1, "axi_rst was released before the MMCM locked");

        lock_ctl <= '1';                        -- 3 ns after an edge
        report "MMCM locked at " & ns_image(now);
        wait_release(p_rst_pin, (SYNC + 4) * T);
        wait_release(p_axi_rst, 4 * T);
        check_release(p_rst_pin, rst_rel_edge, lock_edge, "rst, after the MMCM locked");
        check_release(p_axi_rst, axi_rel_edge, lock_edge, "axi_rst (PS_Link), after the MMCM locked");
        report "power-up: rst released on edge " & integer'image(rst_rel_edge - lock_edge) &
               " after the lock, axi_rst on edge " & integer'image(axi_rel_edge - lock_edge);

        -- (d) the raster leaves reset after the DDR reader
        wait_release(p_reset_mem, 10 * T);
        check(p_reset_mem = '0', "hdmi_reset_mem still '1' 10 edges after axi_rst fell");
        check(rmem_rel_edge > axi_rel_edge,
              "hdmi_reset_mem released on edge " & integer'image(rmem_rel_edge) &
              ", not after axi_rst (edge " & integer'image(axi_rel_edge) & ")");
        report "power-up: hdmi_reset_mem released " & integer'image(rmem_rel_edge - axi_rel_edge) &
               " edges after axi_rst";

        -------------------------------------------------------------------
        -- (b)(c)(d) Reset button: a 44 ns press, between two edges
        -------------------------------------------------------------------
        wait_edges(5);
        t0 := now;
        reset <= '1';
        wait until p_rst_pin = '1' for T;
        check(p_rst_pin = '1' and now = t0, "the reset button did not assert rst at once (pressed at " &
              ns_image(t0) & ", rst = '1' at " & ns_image(now) & ")");
        wait for 44 ns - (now - t0);
        n0 := edge_no;
        reset <= '0';                           -- 3 ns before a clk_proc edge
        wait for 1 ns;
        check(p_rst_pin = '1', "rst released as soon as the button was (asynchronously)");
        wait_release(p_rst_pin, (SYNC + 4) * T);
        check_release(p_rst_pin, rst_rel_edge, n0, "rst, after a 44 ns press of the reset button");
        check(p_axi_rst = '0' and p_hdmi_rst = '0' and p_reset_mem = '0',
              "the reset button reset the AXI/HDMI side");

        -- A 2 ns press that contains no clk_proc edge at all
        wait_edges(5);
        t0 := now;
        reset <= '1';
        wait for 2 ns;
        n0 := edge_no;
        reset <= '0';
        wait for 1 ns;
        check(rst_rise_t = t0, "a 2 ns press of the reset button did not assert rst at once");
        wait_release(p_rst_pin, (SYNC + 4) * T);
        check_release(p_rst_pin, rst_rel_edge, n0, "rst, after a 2 ns press of the reset button");
        report "reset button: rst asserted at once, released on edge " & integer'image(SYNC) &
               " after the release; axi_rst untouched";

        -------------------------------------------------------------------
        -- (e)(f) Buttons
        -------------------------------------------------------------------
        wait_edges(5);
        btn0 := pin_btn_changes;
        pulses0 := pppp_pulses;

        -- A glitch shorter than the debounce time, then one between two edges
        buttons("010", DEBOUNCE - 4);
        buttons("000", 40);
        push <= "001";
        wait for 3 ns;
        push <= "000";
        wait_edges(40);
        check(pin_btn_changes = btn0, "a button glitch reached IP_PIN");
        check(pppp_pulses = pulses0, "a button glitch gave " & integer'image(pppp_pulses - pulses0) &
              " button interrupt(s) (pppp pulses), expected none");

        -- A bouncing press: exactly one interrupt
        buttons("010", 3); buttons("000", 2); buttons("010", 5);
        buttons("000", 4); buttons("010", 7); buttons("000", 1);
        buttons("010", 80);
        check(pppp_pulses = pulses0 + 1, "a bouncing press gave " & integer'image(pppp_pulses - pulses0) &
              " pppp pulses, expected 1");
        check(pin_btn_changes = btn0 + 1 and p_pin(18 downto 16) = "010",
              "IP_PIN does not show exactly one clean press of button 1 (buttons = " &
              to_string(p_pin(18 downto 16)) & ")");

        -- A bouncing release: no interrupt
        buttons("000", 2); buttons("010", 3); buttons("000", 80);
        check(pppp_pulses = pulses0 + 1, "a bouncing release gave a pppp pulse");
        check(pin_btn_changes = btn0 + 2 and p_pin(18 downto 16) = "000",
              "IP_PIN does not show exactly one clean release of button 1");

        -- A clean press and release of button 2
        buttons("100", 80);
        buttons("000", 80);
        check(pppp_pulses = pulses0 + 2, "a press of button 2 did not give exactly one pppp pulse");
        check(pin_btn_changes = btn0 + 4, "IP_PIN did not show the press and release of button 2");

        -- A clean press and release of button 0: every button must reach the
        -- button interrupt (pppp), not only buttons 1 and 2
        buttons("001", 80);
        buttons("000", 80);
        check(pppp_pulses = pulses0 + 3, "a press of button 0 did not give exactly one pppp pulse");
        check(pin_btn_changes = btn0 + 6, "IP_PIN did not show the press and release of button 0");
        report "buttons: glitches filtered, " & integer'image(pppp_pulses - pulses0) &
               " pppp pulses for 3 presses (one bouncing)";

        -------------------------------------------------------------------
        -- (g) A button held down across a press of the reset button. The
        -- button debounce (C_PUSH_SYNC, a direct entity instantiation: no spy
        -- possible) must be reset by rst like the rest of the CPU side: IP_PIN
        -- reads no button from the first clk_proc edge after rst rises (its
        -- reset is synchronous) until rst falls; the postponed process checks
        -- this at every instant. Then the held button must come back only
        -- after a full debounce time.
        -------------------------------------------------------------------
        wait_edges(5);
        buttons("001", DEBOUNCE + 8);
        check(p_pin(18 downto 16) = "001", "button 0, held for " & integer'image(DEBOUNCE + 8) &
              " cycles, does not show on IP_PIN");
        reset <= '1';
        wait_edges(2);
        check(p_rst_pin = '1' and p_pin(18 downto 16) = "000",
              "button 0 held during a press of the reset button: IP_PIN reads buttons " &
              to_string(p_pin(18 downto 16)) & " while rst = '" & to_string(p_rst_pin) &
              "', expected 000 (C_PUSH_SYNC must be reset by rst, not by rst_axi)");
        wait_edges(SYNC);
        n0 := edge_no;
        reset <= '0';
        wait_release(p_rst_pin, (SYNC + 4) * T);
        check_release(p_rst_pin, rst_rel_edge, n0, "rst, after a press of the reset button with a button held");
        check(p_pin(18 downto 16) = "000", "IP_PIN reads button 0 as soon as rst falls: the debounce did" &
              " not restart from its reset");
        wait until p_pin(18 downto 16) = "001" for (DEBOUNCE + 6) * T;
        wait for 1 ns;
        check(p_pin(18 downto 16) = "001" and pin_btn_edge - rst_rel_edge >= DEBOUNCE and
              pin_btn_edge - rst_rel_edge <= DEBOUNCE + 2,
              "the held button 0 came back on IP_PIN " & integer'image(pin_btn_edge - rst_rel_edge) &
              " edges after rst fell (buttons = " & to_string(p_pin(18 downto 16)) & "), expected " &
              integer'image(DEBOUNCE) & " to " & integer'image(DEBOUNCE + 2));
        report "button held across a reset: IP_PIN read 000 while rst = '1'; the button came back " &
               integer'image(pin_btn_edge - rst_rel_edge) & " edges after rst fell";
        buttons("000", DEBOUNCE + 8);
        check(p_pin(18 downto 16) = "000", "IP_PIN does not show the release of button 0");

        -------------------------------------------------------------------
        -- (f) Switches: 2 flip-flops, so 2 edges of latency (2 or 3 accepted)
        -------------------------------------------------------------------
        n0 := edge_no;
        switch <= "1010";
        wait until p_pin(3 downto 0) = "1010" and p_led_sw = "010" for 6 * T;
        wait for 1 ns;
        check(p_pin(3 downto 0) = "1010" and p_led_sw = "010",
              "a switch change did not reach IP_PIN and IP_LED");
        check(pin_sw_edge - n0 >= 2 and pin_sw_edge - n0 <= 3,
              "a switch change reached IP_PIN " & integer'image(pin_sw_edge - n0) & " edge(s) later, expected 2 or 3");
        check(led_sw_edge - n0 >= 2 and led_sw_edge - n0 <= 3,
              "a switch change reached IP_LED " & integer'image(led_sw_edge - n0) & " edge(s) later, expected 2 or 3");
        report "switches: IP_PIN sees a change " & integer'image(pin_sw_edge - n0) &
               " edges later, IP_LED " & integer'image(led_sw_edge - n0) & " edges later";
        wait_edges(5);
        n0 := edge_no;
        switch <= "0101";
        wait until p_pin(3 downto 0) = "0101" and p_led_sw = "101" for 6 * T;
        wait for 1 ns;
        check(p_pin(3 downto 0) = "0101" and p_led_sw = "101" and
              pin_sw_edge - n0 >= 2 and pin_sw_edge - n0 <= 3 and
              led_sw_edge - n0 >= 2 and led_sw_edge - n0 <= 3,
              "a second switch change did not reach IP_PIN and IP_LED 2 or 3 edges later");

        -------------------------------------------------------------------
        -- (c)(d) Loss of lock, with the reset button held: both sides reset
        -- at once; after re-locking, axi_rst follows the lock alone.
        -------------------------------------------------------------------
        wait_edges(5);
        reset <= '1';
        wait_edges(3);
        t0 := now;
        lock_ctl <= '0';
        wait until p_axi_rst = '1' for T;
        check(p_axi_rst = '1' and now = t0, "axi_rst not asserted at once when the MMCM lost its lock");
        wait for 1 ns;
        check(p_hdmi_rst = '1' and p_reset_mem = '1', "HDMI not reset when the MMCM lost its lock");
        wait_edges(10);
        n0 := edge_no;
        lock_ctl <= '1';
        wait_release(p_axi_rst, (SYNC + 4) * T);
        check_release(p_axi_rst, axi_rel_edge, n0, "axi_rst, after re-locking with the reset button held");
        check(p_rst_pin = '1', "rst released while the reset button is still held");
        wait_edges(5);
        n0 := edge_no;
        reset <= '0';
        wait_release(p_rst_pin, (SYNC + 4) * T);
        check_release(p_rst_pin, rst_rel_edge, n0, "rst, after the reset button was released");
        report "loss of lock: both sides reset at once; axi_rst released " & integer'image(SYNC) &
               " edges after re-locking, rst " & integer'image(SYNC) & " edges after the button";

        wait_edges(5);
        check(busy_checks.value >= 100, "(j) checked only " & integer'image(busy_checks.value) &
              " instants with a non-DDR mem_addr: the CPU did not fetch as expected");
        report "store back-pressure: mem_busy stayed '0' at " & integer'image(busy_checks.value) &
               " instants with a non-DDR mem_addr while ddr_busy = '1'";
        if errors.value = 0 then
            report "tb_PROC_wiring: PASS";
        else
            report "tb_PROC_wiring: FAIL, " & integer'image(errors.value) & " check(s) failed" severity failure;
        end if;
        done <= true;
        std.env.finish;
    end process;

    watchdog : process
    begin
        wait for 100 us;
        report "tb_PROC_wiring: timeout" severity failure;
    end process;
end architecture;
