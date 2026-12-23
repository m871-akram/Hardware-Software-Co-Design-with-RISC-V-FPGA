-- deps: vhd/axi/PROC_AXI.vhd vhd/bench/unit/axi_wr_slave_model.vhd
-- =============================================================================
-- tb_procaxi_rand.vhd -- randomized self-checking bench of vhd/axi/PROC_AXI.vhd
-- (the CPU -> DDR framebuffer store path).
--
-- Nine scenarios run side by side, each with its own PROC_AXI, its own CPU
-- model and its own AXI slave model (axi_wr_slave_model.vhd: random READY,
-- random B latency, protocol checks). The CPU model behaves like the CPU's
-- S_ecriture_Mem state: a store is offered only while busy = '0'
-- (we = pending and not busy), and waits otherwise.
--
-- Each scenario must give, for its 60 stores:
--   * every store written exactly once, in order, at BASE + addr, with its data
--     (the stream of writes seen by the slave is compared with the stream of
--     stores the CPU model issued), and the final memory holds every store;
--   * exactly one AW, one W and one B handshake per store, even after a long
--     quiet period (the old master kept rewriting the last store);
--   * no AXI protocol violation and every PROC_AXI requirement met (single
--     4-byte INCR beat, WSTRB = 1111, BREADY held high, read channel idle,
--     at most 8 writes in flight): see axi_wr_slave_model.vhd.
-- Scenarios 5 and 7 must also drive the store FIFO full (busy seen) and
-- scenario 5 checks the exact depth: 17 stores fit before busy (16 FIFO
-- entries + 1 in the output stage) when the slave accepts nothing.
-- Scenario 7 must reach the bound of 8 writes in flight.
--
-- The sticky BRESP error flag (bresp_error inside PROC_AXI) has no port; it is
-- reported by PROC_AXI itself in simulation (scenario 8 triggers it).
-- =============================================================================

-- ----------------------------------------------------------------------------
-- One scenario: PROC_AXI + CPU model + AXI slave model + checks
-- ----------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity procaxi_scenario is
    generic (
        ID          : natural;
        SEED        : positive;
        PA          : natural;            -- AWREADY probability, %
        PW          : natural;            -- WREADY probability, %
        BMIN, BMAX  : natural;            -- B latency, cycles
        GMIN, GMAX  : natural;            -- idle cycles between two stores
        NST         : natural := 60;      -- number of stores
        STALL_START : natural := 0;       -- slave stall window (both READY low)
        STALL_LEN   : natural := 0;
        BERR_EVERY  : natural := 0;       -- every n-th B is SLVERR
        EXPECT_BUSY : boolean := false;   -- busy must be seen high
        FIRST_FULL  : natural := 0;       -- stores accepted when busy first rises (0: no check)
        EXPECT_MAXO : natural := 0        -- writes in flight that must be reached (0: no check)
    );
    port (
        done : out boolean := false;
        pass : out boolean := false
    );
end entity procaxi_scenario;

architecture bench of procaxi_scenario is
    constant BASE    : unsigned(31 downto 0) := x"10000000";  -- PROC_AXI default
    constant MAX_OUT : natural := 8;
    constant QUIET   : natural := 400;    -- idle cycles checked after the drain

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal aresetn : std_logic := '0';

    -- CPU side
    signal we, busy : std_logic;
    signal pend     : std_logic := '0';
    signal addr     : std_logic_vector(31 downto 0) := (others => '0');
    signal din      : std_logic_vector(31 downto 0) := (others => '0');

    -- AXI
    signal awaddr, wdata                     : std_logic_vector(31 downto 0);
    signal awlen                             : std_logic_vector(7 downto 0);
    signal awsize                            : std_logic_vector(2 downto 0);
    signal awburst, bresp                    : std_logic_vector(1 downto 0);
    signal wstrb                             : std_logic_vector(3 downto 0);
    signal awvalid, awready, wvalid, wready  : std_logic;
    signal wlast, bvalid, bready             : std_logic;
    signal arvalid, rready                   : std_logic;

    -- slave model outputs
    signal wr_ev                     : std_logic;
    signal wr_addr, wr_data          : std_logic_vector(31 downto 0);
    signal n_aw, n_w, n_b, n_berr    : natural;
    signal n_viol, n_req, max_out_seen : natural;

    -- stores issued by the CPU model, in order
    type slv32_arr is array (0 to 1023) of std_logic_vector(31 downto 0);
    signal st_addr, st_data : slv32_arr;   -- expected AWADDR / WDATA
    signal st_n             : natural := 0;
    signal stall_cycles     : natural := 0;
    signal busy_seen        : boolean := false;
    signal first_full_n     : natural := 0;
    signal cpu_done         : boolean := false;

    -- stream check results
    signal seq_ok, seq_bad, seq_extra : natural := 0;

    function hex (v : std_logic_vector) return string is
        constant H : string(1 to 16) := "0123456789ABCDEF";
        variable s : string(1 to v'length / 4);
        variable n : std_logic_vector(v'length - 1 downto 0) := v;
    begin
        for i in s'range loop
            if is_x(n(n'left - 4 * (i - 1) downto n'left - 4 * (i - 1) - 3)) then
                s(i) := 'X';
            else
                s(i) := H(1 + to_integer(unsigned(n(n'left - 4 * (i - 1) downto n'left - 4 * (i - 1) - 3))));
            end if;
        end loop;
        return s;
    end function;
begin
    clk <= not clk after 5 ns;
    aresetn <= not rst;

    dut : entity work.PROC_AXI
        port map (
            clk  => clk,  rst => rst,
            we   => we,   addr => addr,  din => din,
            busy => busy,
            m_axi_aclk => clk,  m_axi_aresetn => aresetn,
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

    slave : entity work.axi_wr_slave_model
        generic map (
            NAME => "scenario " & integer'image(ID), SEED => SEED,
            PA => PA, PW => PW, BMIN => BMIN, BMAX => BMAX,
            STALL_START => STALL_START, STALL_LEN => STALL_LEN,
            BERR_EVERY => BERR_EVERY, MAX_OUT => MAX_OUT
        )
        port map (
            clk => clk, rst => rst,
            awaddr => awaddr, awlen => awlen, awsize => awsize, awburst => awburst,
            awvalid => awvalid, awready => awready,
            wdata => wdata, wstrb => wstrb, wlast => wlast, wvalid => wvalid, wready => wready,
            bresp => bresp, bvalid => bvalid, bready => bready,
            arvalid => arvalid, rready => rready,
            wr_ev => wr_ev, wr_addr => wr_addr, wr_data => wr_data,
            n_aw => n_aw, n_w => n_w, n_b => n_b, n_berr => n_berr,
            n_viol => n_viol, n_req => n_req, max_out_seen => max_out_seen
        );

    -- CPU model: like S_ecriture_Mem, offer the store only while busy = '0'
    we <= pend and not busy;

    cpu : process (clk)
        variable i    : natural := 0;          -- stores issued
        variable gap  : natural := 3;
        variable p    : std_logic := '0';
        variable c1   : positive := SEED + 11;
        variable c2   : positive := 777;
        variable r    : real;
        variable a    : unsigned(31 downto 0);
        variable armed : boolean := false;   -- busy seen low since reset
    begin
        if rising_edge(clk) then
            if rst = '0' then
                -- (busy is also high during reset and in the first cycle
                -- after it: only a rise after busy was low means "FIFO full")
                if busy = '0' then
                    armed := true;
                elsif armed and not busy_seen then
                    busy_seen    <= true;
                    first_full_n <= i;
                end if;
                if p = '1' then
                    if busy = '0' then
                        -- we = '1' during the cycle that just ended: store taken
                        a := BASE + unsigned(addr);
                        a(1 downto 0) := "00";
                        st_addr(i) <= std_logic_vector(a);
                        st_data(i) <= din;
                        i := i + 1;
                        st_n <= i;
                        p := '0';
                        uniform(c1, c2, r);
                        gap := GMIN + integer(floor(r * real(GMAX - GMIN + 1)));
                    else
                        stall_cycles <= stall_cycles + 1;
                    end if;
                end if;
                if p = '0' and i < NST then
                    if gap = 0 then
                        p    := '1';
                        addr <= std_logic_vector(to_unsigned(4 * i, 32));
                        din  <= std_logic_vector(to_unsigned(16#5A000000# + 7 * i + 1, 32));
                    else
                        gap := gap - 1;
                    end if;
                end if;
                if i = NST then
                    cpu_done <= true;
                end if;
            end if;
            pend <= p;
        end if;
    end process cpu;

    -- Stream check: the k-th write seen by the slave must be the k-th store
    stream : process (clk)
        variable k : natural := 0;
    begin
        if rising_edge(clk) then
            if wr_ev = '1' then
                if k < st_n then
                    if wr_addr = st_addr(k) and wr_data = st_data(k) then
                        seq_ok <= seq_ok + 1;
                    else
                        seq_bad <= seq_bad + 1;
                        if seq_bad < 3 then
                            report "scenario " & integer'image(ID) & ": write " & integer'image(k) &
                                   " is " & hex(wr_addr) & " <- " & hex(wr_data) &
                                   ", expected store " & hex(st_addr(k)) & " <- " & hex(st_data(k))
                                severity warning;
                        end if;
                    end if;
                else
                    seq_extra <= seq_extra + 1;
                    if seq_extra < 3 then
                        report "scenario " & integer'image(ID) & ": extra write " & hex(wr_addr) &
                               " <- " & hex(wr_data) & " (no store left to match)" severity warning;
                    end if;
                end if;
                k := k + 1;
            end if;
        end if;
    end process stream;

    -- Reset, drain, final checks
    ctrl : process
        type mem_t is array (0 to 1023) of integer;
        variable mem     : mem_t := (others => -1);
        variable ok, lost, wrong : natural := 0;
        variable good    : boolean;
        variable t       : natural := 0;
        variable idx     : natural;
        variable dv      : integer;
    begin
        rst <= '1';
        for c in 1 to 5 loop
            wait until rising_edge(clk);
        end loop;
        -- during reset PROC_AXI must not accept stores
        assert busy = '1' report "scenario " & integer'image(ID) & ": busy not high during reset" severity error;
        rst <= '0';

        -- final memory: replay the writes seen by the slave
        loop
            wait until rising_edge(clk);
            if wr_ev = '1' then
                idx := to_integer(unsigned(wr_addr(11 downto 2)));
                dv  := to_integer(unsigned(wr_data(23 downto 0)));
                mem(idx) := dv;
            end if;
            t := t + 1;
            exit when (cpu_done and n_b >= st_n and awvalid = '0' and wvalid = '0') or t > 60000;
        end loop;
        -- quiet period: nothing more may happen on the bus
        for c in 1 to QUIET loop
            wait until rising_edge(clk);
            if wr_ev = '1' then
                idx := to_integer(unsigned(wr_addr(11 downto 2)));
                mem(idx) := to_integer(unsigned(wr_data(23 downto 0)));
            end if;
        end loop;

        for i in 0 to NST - 1 loop
            if mem(i) = 16#000000# + 7 * i + 1 then
                ok := ok + 1;
            elsif mem(i) = -1 then
                lost := lost + 1;
            else
                wrong := wrong + 1;
            end if;
        end loop;

        good := ok = NST and lost = 0 and wrong = 0
                and st_n = NST and seq_ok = NST and seq_bad = 0 and seq_extra = 0
                and n_aw = NST and n_w = NST and n_b = NST
                and n_viol = 0 and n_req = 0 and max_out_seen <= MAX_OUT;
        if EXPECT_BUSY then
            good := good and busy_seen and stall_cycles > 0;
        end if;
        if FIRST_FULL /= 0 then
            good := good and first_full_n = FIRST_FULL;
        end if;
        if EXPECT_MAXO /= 0 then
            good := good and max_out_seen = EXPECT_MAXO;
        end if;
        if BERR_EVERY /= 0 then
            good := good and n_berr > 0;
        end if;

        report "scenario " & integer'image(ID) &
               ": PA=" & integer'image(PA) & " PW=" & integer'image(PW) &
               " B=" & integer'image(BMIN) & ".." & integer'image(BMAX) &
               " gap=" & integer'image(GMIN) & ".." & integer'image(GMAX) &
               " stall=" & integer'image(STALL_LEN) &
               " | stores=" & integer'image(st_n) & "/" & integer'image(NST) &
               " ok=" & integer'image(ok) & " never_written=" & integer'image(lost) &
               " wrong_data=" & integer'image(wrong) &
               " | in-order writes ok=" & integer'image(seq_ok) & " bad=" & integer'image(seq_bad) &
               " extra=" & integer'image(seq_extra) &
               " | AW=" & integer'image(n_aw) & " W=" & integer'image(n_w) & " B=" & integer'image(n_b) &
               " BRESP_err=" & integer'image(n_berr) &
               " | protocol_violations=" & integer'image(n_viol) &
               " requirement_mismatches=" & integer'image(n_req) &
               " max_in_flight=" & integer'image(max_out_seen) &
               " busy_seen=" & boolean'image(busy_seen) &
               " stores_before_first_busy=" & integer'image(first_full_n) &
               " cpu_stall_cycles=" & integer'image(stall_cycles) &
               " => " & boolean'image(good);
        assert good report "scenario " & integer'image(ID) & " FAILED" severity error;
        pass <= good;
        done <= true;
        wait;
    end process ctrl;
end architecture bench;

-- ----------------------------------------------------------------------------
-- Top: all scenarios in parallel
-- ----------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_procaxi_rand is
end entity tb_procaxi_rand;

architecture bench of tb_procaxi_rand is
    type scen_t is record
        seed, pa, pw, bmin, bmax, gmin, gmax : natural;
        stall_start, stall_len, berr_every   : natural;
        expect_busy                          : boolean;
        first_full, expect_maxo              : natural;
    end record;
    type scen_arr is array (natural range <>) of scen_t;
    constant S : scen_arr := (
    --   seed  PA  PW  Bmin Bmax gmin gmax  stall@ len  berr busy  full maxo
        (  7, 100, 100,  40, 120,   5,  30,    0,   0,   0, false,  0, 0),  -- 1 READY at once, slow B
        ( 11,  90,  90,   1,   3,   5,  30,    0,   0,   0, false,  0, 0),  -- 2 READY 90 %, fast B
        ( 13, 100,  40,   5,  40,   5,  30,    0,   0,   0, false,  0, 0),  -- 3 WREADY lags (40 %)
        ( 17, 100, 100,   5,  40,  40,  80,    0,   0,   0, false,  0, 0),  -- 4 stores 40-80 cycles apart
        ( 19, 100, 100,   2,   6,   0,   2,    0, 400,   0, true,  17, 0),  -- 5 long stall: FIFO full
        ( 23,  40, 100,   5,  40,   0,  10,    0,   0,   0, false,  0, 0),  -- 6 AWREADY lags (40 %)
        ( 29, 100, 100, 150, 200,   0,   3,    0,   0,   0, true,   0, 8),  -- 7 slow B: 8 in flight
        ( 31,  70,  70,   1,  20,   0,  15,    0,   0,   7, false,  0, 0),  -- 8 BRESP = SLVERR every 7th
        ( 37,  30,  30,   0,  60,   0,  20,  200, 300,   0, true,   0, 0)   -- 9 random + mid stall
    );
    signal done, pass : boolean_vector(S'range) := (others => false);
begin
    g : for i in S'range generate
        sc : entity work.procaxi_scenario
            generic map (
                ID => i + 1, SEED => S(i).seed, PA => S(i).pa, PW => S(i).pw,
                BMIN => S(i).bmin, BMAX => S(i).bmax, GMIN => S(i).gmin, GMAX => S(i).gmax,
                STALL_START => S(i).stall_start, STALL_LEN => S(i).stall_len,
                BERR_EVERY => S(i).berr_every, EXPECT_BUSY => S(i).expect_busy,
                FIRST_FULL => S(i).first_full, EXPECT_MAXO => S(i).expect_maxo
            )
            port map (done => done(i), pass => pass(i));
    end generate;

    finish : process
        variable all_pass : boolean := true;
    begin
        wait until done = (done'range => true);
        for i in S'range loop
            all_pass := all_pass and pass(i);
        end loop;
        if all_pass then
            report "tb_procaxi_rand: PASS (" & integer'image(S'length) & " scenarios x 60 stores)";
        else
            report "tb_procaxi_rand: at least one scenario FAILED" severity failure;
        end if;
        std.env.finish;
    end process finish;
end architecture bench;
