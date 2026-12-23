-- deps: vhd/PKG.vhd vhd/CPU_CND.vhd vhd/CPU_CSR.vhd vhd/CPU_PO.vhd vhd/CPU_PC.vhd vhd/CPU.vhd vhd/PROC_bus.vhd vhd/axi/PROC_AXI.vhd vhd/bench/unit/axi_wr_slave_model.vhd
-- The real CPU stores to the DDR through the real PROC_AXI and is reset while it
-- runs. As in PROC.vhd, the reset button resets the CPU but not PROC_AXI: every
-- store PROC_AXI took must still be written once, and the store the CPU was holding
-- must never be issued.
--
-- The program stores word k of run r (r = number of CPU resets so far, read at
-- 0x3000_0000) as (r << 16) | k, at 0x8000_0000 + r * 4096 + 4 * k, so each store
-- tells its place in the sequence. The slave stalls 500 cycles out of 1000: the
-- FIFO fills and the CPU waits in S_ecriture_Mem.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.PKG.all;

entity tb_proc_axi_cpu is
end entity tb_proc_axi_cpu;

architecture bench of tb_proc_axi_cpu is
    constant AXI_BASE : unsigned(31 downto 0) := x"10000000";   -- PROC_AXI default
    constant DDR_BASE : waddr := X"8000_0000";
    constant DDR_HIGH : waddr := X"8FFF_FFFF";

    type rom_t is array (0 to 15) of w32;
    constant PROG : rom_t := (
        X"300000b7",   -- 1000  lui  x1, 0x30000
        X"0000a183",   -- 1004  lw   x3, 0(x1)       r = RUNID
        X"00c19213",   -- 1008  slli x4, x3, 12
        X"800002b7",   -- 100C  lui  x5, 0x80000
        X"004282b3",   -- 1010  add  x5, x5, x4      0x8000_0000 + r * 4096
        X"01019313",   -- 1014  slli x6, x3, 16
        X"00000393",   -- 1018  addi x7, x0, 0       k = 0
        X"00736433",   -- 101C  loop: or x8, x6, x7  (r << 16) | k
        X"0082a023",   -- 1020  sw   x8, 0(x5)
        X"00428293",   -- 1024  addi x5, x5, 4
        X"00138393",   -- 1028  addi x7, x7, 1
        X"ff1ff06f",   -- 102C  j    loop
        others => X"00000000");

    signal clk     : std_logic := '0';
    signal cpu_rst : std_logic := '1';
    signal axi_rst : std_logic := '1';
    signal aresetn : std_logic;

    -- CPU bus
    signal mem_addr    : waddr;
    signal mem_d_size  : RF_SIZE_select;
    signal mem_datain  : w32;
    signal mem_dataout : w32;
    signal mem_we      : std_logic;
    signal mem_ce      : std_logic;
    signal mem_busy    : std_logic;
    signal bus_ce, bus_we : unsigned(0 to 2);
    signal bus_datai      : w32_vec(0 to 2);

    -- PROC_AXI
    signal we, busy     : std_logic;
    signal ddr_addr     : std_logic_vector(31 downto 0);
    signal ddr_din      : std_logic_vector(31 downto 0);
    signal awaddr, wdata                    : std_logic_vector(31 downto 0);
    signal awlen                            : std_logic_vector(7 downto 0);
    signal awsize                           : std_logic_vector(2 downto 0);
    signal awburst, bresp                   : std_logic_vector(1 downto 0);
    signal wstrb                            : std_logic_vector(3 downto 0);
    signal awvalid, awready, wvalid, wready : std_logic;
    signal wlast, bvalid, bready            : std_logic;
    signal arvalid, rready                  : std_logic;

    -- slave model
    signal wr_ev                  : std_logic;
    signal wr_addr, wr_data       : std_logic_vector(31 downto 0);
    signal n_aw, n_w, n_b, n_berr : natural;
    signal n_viol, n_req, max_out : natural;

    -- bookkeeping
    signal n_resets   : natural := 0;          -- CPU resets applied (RUNID)
    type slv32_arr is array (0 to 8191) of std_logic_vector(31 downto 0);
    signal st_addr, st_data : slv32_arr;       -- stores taken, expected on AXI
    signal st_n       : natural := 0;
    signal n_lost     : natural := 0;          -- stores offered while busy
    signal n_run_err  : natural := 0;          -- per-run sequence errors
    signal seq_ok, seq_bad, seq_extra : natural := 0;
    signal store_at_reset_edge : boolean := false;   -- step 3 did what it says
    signal runs_with_stores    : natural := 0;
begin
    clk <= not clk after 5 ns;
    aresetn <= not axi_rst;

    C_CPU : CPU
        generic map (
            RESET_VECTOR     => X"0000_1000",
            INTERRUPT_VECTOR => X"0000_2FFC"
        )
        port map (
            clk => clk, rst => cpu_rst,
            irq => '0', meip => '0', mtip => '0', mie => open, mip => open,
            mcause => w32_zero,
            mem_addr => mem_addr, mem_d_size => mem_d_size,
            mem_datain => mem_datain, mem_dataout => mem_dataout,
            mem_we => mem_we, mem_ce => mem_ce, mem_busy => mem_busy,
            pout => open, pout_valid => open
        );

    C_BUS : PROC_bus
        generic map (
            N_SLAVE => 3,
            -- Slave     ROM            RUNID          DDR
            BASE => ( X"0000_1000", X"3000_0000", DDR_BASE),
            HIGH => ( X"0000_1FFF", X"3000_0003", DDR_HIGH)
        )
        port map (
            clk => clk, rst => cpu_rst,
            cpu_addr => mem_addr, cpu_size => mem_d_size,
            cpu_datai => mem_datain, cpu_datao => mem_dataout,
            cpu_ce => mem_ce, cpu_we => mem_we,
            datai => bus_datai, ce => bus_ce, we => bus_we
        );

    rom : process (clk)
    begin
        if rising_edge(clk) then
            if bus_ce(0) = '1' then
                bus_datai(0) <= PROG(to_integer(mem_addr(5 downto 2)));
            end if;
        end if;
    end process rom;

    runid : process (clk)
    begin
        if rising_edge(clk) then
            if bus_ce(1) = '1' then
                bus_datai(1) <= to_unsigned(n_resets, 32);
            end if;
        end if;
    end process runid;

    bus_datai(2) <= w32_zero;   -- the DDR is write-only, as in PROC

    -- DDR store path, as in PROC
    we       <= bus_we(2);
    ddr_addr <= "0000" & std_logic_vector(mem_addr(27 downto 0));
    ddr_din  <= std_logic_vector(mem_dataout);
    mem_busy <= busy when mem_addr >= DDR_BASE and mem_addr <= DDR_HIGH else '0';

    C_AXI : entity work.PROC_AXI
        port map (
            clk => clk, rst => axi_rst,
            we => we, addr => ddr_addr, din => ddr_din, busy => busy,
            m_axi_aclk => clk, m_axi_aresetn => aresetn,
            m_axi_awid => open, m_axi_awaddr => awaddr, m_axi_awlen => awlen,
            m_axi_awsize => awsize, m_axi_awburst => awburst, m_axi_awlock => open,
            m_axi_awcache => open, m_axi_awprot => open, m_axi_awqos => open,
            m_axi_awuser => open, m_axi_awvalid => awvalid, m_axi_awready => awready,
            m_axi_wdata => wdata, m_axi_wstrb => wstrb, m_axi_wlast => wlast,
            m_axi_wuser => open, m_axi_wvalid => wvalid, m_axi_wready => wready,
            m_axi_bid => "0", m_axi_bresp => bresp, m_axi_buser => (others => '0'),
            m_axi_bvalid => bvalid, m_axi_bready => bready,
            m_axi_arid => open, m_axi_araddr => open, m_axi_arlen => open,
            m_axi_arsize => open, m_axi_arburst => open, m_axi_arlock => open,
            m_axi_arcache => open, m_axi_arprot => open, m_axi_arqos => open,
            m_axi_aruser => open, m_axi_arvalid => arvalid, m_axi_arready => '0',
            m_axi_rid => "0", m_axi_rdata => (others => '0'), m_axi_rresp => "00",
            m_axi_rlast => '0', m_axi_ruser => (others => '0'), m_axi_rvalid => '0',
            m_axi_rready => rready
        );

    C_SLAVE : entity work.axi_wr_slave_model
        generic map (
            NAME => "tb_proc_axi_cpu", SEED => 5, PA => 60, PW => 60,
            BMIN => 5, BMAX => 30,
            STALL_START => 150, STALL_LEN => 500, STALL_PERIOD => 1000,
            MAX_OUT => 8
        )
        port map (
            clk => clk, rst => axi_rst,
            awaddr => awaddr, awlen => awlen, awsize => awsize, awburst => awburst,
            awvalid => awvalid, awready => awready,
            wdata => wdata, wstrb => wstrb, wlast => wlast, wvalid => wvalid, wready => wready,
            bresp => bresp, bvalid => bvalid, bready => bready,
            arvalid => arvalid, rready => rready,
            wr_ev => wr_ev, wr_addr => wr_addr, wr_data => wr_data,
            n_aw => n_aw, n_w => n_w, n_b => n_b, n_berr => n_berr,
            n_viol => n_viol, n_req => n_req, max_out_seen => max_out
        );

    -- Stores taken by PROC_AXI (CPU side), and the per-run sequence
    cpu_side : process (clk)
        variable i      : natural := 0;
        variable last_r : integer := -1;
        variable last_k : integer := -1;
        variable r, k   : integer;
        variable a      : unsigned(31 downto 0);
        variable exp_a  : unsigned(31 downto 0);
    begin
        if rising_edge(clk) then
            if axi_rst = '0' and we = '1' then
                if busy = '1' then
                    n_lost <= n_lost + 1;
                    report "store offered while busy = '1': LOST" severity error;
                else
                    -- the store enters the FIFO at this edge
                    a := AXI_BASE + unsigned(ddr_addr);
                    a(1 downto 0) := "00";
                    st_addr(i) <= std_logic_vector(a);
                    st_data(i) <= ddr_din;
                    i := i + 1;
                    st_n <= i;
                    if cpu_rst = '1' then
                        store_at_reset_edge <= true;
                    end if;
                    -- per-run sequence: (r, k) = (last_r, last_k + 1),
                    -- or a later run starting again at k = 0
                    r := to_integer(mem_dataout(31 downto 16));
                    k := to_integer(mem_dataout(15 downto 0));
                    exp_a := DDR_BASE + to_unsigned(r * 4096 + 4 * k, 32);
                    if not ((r = last_r and k = last_k + 1) or (r > last_r and k = 0))
                       or r > n_resets or mem_addr /= exp_a then
                        n_run_err <= n_run_err + 1;
                        report "store out of sequence: run " & integer'image(r) & " word " &
                               integer'image(k) & " at " & to_hstring(std_logic_vector(mem_addr)) &
                               " after run " & integer'image(last_r) & " word " & integer'image(last_k)
                            severity error;
                    end if;
                    if r /= last_r then
                        runs_with_stores <= runs_with_stores + 1;
                    end if;
                    last_r := r;
                    last_k := k;
                end if;
            end if;
        end if;
    end process cpu_side;

    -- Writes seen on AXI: exactly the stores taken, in order
    axi_side : process (clk)
        variable k : natural := 0;
    begin
        if rising_edge(clk) then
            if wr_ev = '1' then
                if k < st_n then
                    if wr_addr = st_addr(k) and wr_data = st_data(k) then
                        seq_ok <= seq_ok + 1;
                    else
                        seq_bad <= seq_bad + 1;
                        report "AXI write " & integer'image(k) & " is " & to_hstring(wr_addr) & " <- " &
                               to_hstring(wr_data) & ", expected " & to_hstring(st_addr(k)) & " <- " & to_hstring(st_data(k))
                            severity error;
                    end if;
                else
                    seq_extra <= seq_extra + 1;
                    report "extra AXI write " & to_hstring(wr_addr) & " <- " & to_hstring(wr_data) severity error;
                end if;
                k := k + 1;
            end if;
        end if;
    end process axi_side;

    scenario : process
        variable stalled_at_reset   : natural := 0;   -- steps 1 and 5 did what they say
        variable pending_at_reset   : natural := 0;   -- step 2 did what it says
        variable ok                 : boolean;
        variable t                  : natural;

        procedure cycles (n : natural) is
        begin
            for c in 1 to n loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        -- wait (at most 20000 cycles) until the CPU has been waiting on a
        -- store for 3 cycles: FIFO full, store held in S_ecriture_Mem
        procedure wait_stalled is
            variable n : natural := 0;
        begin
            for c in 1 to 20000 loop
                wait until rising_edge(clk);
                if mem_busy = '1' then n := n + 1; else n := 0; end if;
                exit when n = 3;
            end loop;
            assert n = 3 report "the CPU never waited on a full FIFO" severity error;
        end procedure;

        -- CPU reset for n cycles (from the next edge); PROC_AXI is NOT reset
        procedure cpu_reset (n : natural) is
        begin
            cpu_rst <= '1';
            n_resets <= n_resets + 1;
            cycles(n);
            cpu_rst <= '0';
        end procedure;
    begin
        -- power-up: CPU and PROC_AXI reset together, released together
        cycles(10);
        cpu_rst <= '0';
        axi_rst <= '0';

        -- 1. reset while the CPU waits on a store, FIFO full
        wait_stalled;
        if busy = '1' and mem_busy = '1' then stalled_at_reset := stalled_at_reset + 1; end if;
        cpu_reset(4);

        -- 2. reset while the FIFO holds stores but is not full
        for c in 1 to 20000 loop
            wait until rising_edge(clk);
            exit when busy = '0' and st_n >= n_aw + 3 and runs_with_stores = 2;
        end loop;
        if busy = '0' and st_n >= n_aw + 3 then pending_at_reset := pending_at_reset + 1; end if;
        cpu_reset(3);

        -- 3. reset in the very cycle the CPU issues its store: the CPU waits,
        --    busy falls just after an edge, the CPU raises we in that cycle,
        --    and the reset arrives in the same cycle (asynchronous button)
        wait_stalled;
        wait until busy = '0';
        wait for 1 ns;
        assert we = '1' report "expected the CPU to issue its store now" severity error;
        cpu_reset(2);

        -- 4. reset at an arbitrary time
        cycles(377);
        cpu_reset(1);

        -- 5. 1-cycle reset while the CPU waits, FIFO full
        wait_stalled;
        if busy = '1' and mem_busy = '1' then stalled_at_reset := stalled_at_reset + 1; end if;
        cpu_reset(1);

        -- last run, then hold the CPU in reset and let the FIFO drain
        cycles(3000);
        cpu_rst <= '1';
        t := 0;
        loop
            wait until rising_edge(clk);
            t := t + 1;
            exit when (n_b >= st_n and awvalid = '0' and wvalid = '0') or t > 50000;
        end loop;
        cycles(400);   -- quiet: nothing more may be written

        ok := n_lost = 0 and n_run_err = 0
              and seq_ok = st_n and seq_bad = 0 and seq_extra = 0
              and n_aw = st_n and n_w = st_n and n_b = st_n
              and n_viol = 0 and n_req = 0 and max_out <= 8
              and stalled_at_reset = 2 and pending_at_reset = 1
              and store_at_reset_edge and n_resets = 5 and runs_with_stores = 6
              and st_n > 100;
        if ok then
            report "tb_proc_axi_cpu: PASS";
        else
            report "tb_proc_axi_cpu: FAILED, CPU resets=" & integer'image(n_resets) &
                   " runs with stores=" & integer'image(runs_with_stores) &
                   " | stores taken=" & integer'image(st_n) &
                   " offered while busy (lost)=" & integer'image(n_lost) &
                   " out of sequence=" & integer'image(n_run_err) &
                   " | AXI writes in order=" & integer'image(seq_ok) &
                   " wrong=" & integer'image(seq_bad) & " extra=" & integer'image(seq_extra) &
                   " | AW=" & integer'image(n_aw) & " W=" & integer'image(n_w) & " B=" & integer'image(n_b) &
                   " | protocol_violations=" & integer'image(n_viol) &
                   " requirement_mismatches=" & integer'image(n_req) &
                   " max_in_flight=" & integer'image(max_out) &
                   " | resets while waiting on a full FIFO=" & integer'image(stalled_at_reset) &
                   " with stores queued=" & integer'image(pending_at_reset) &
                   " in a store cycle=" & boolean'image(store_at_reset_edge)
                severity failure;
        end if;
        std.env.finish;
    end process scenario;

end architecture bench;
