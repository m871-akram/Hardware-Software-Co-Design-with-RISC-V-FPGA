-- =============================================================================
-- axi_wr_slave_model.vhd  (helper for the unit benches, not a bench itself)
--
-- AXI4 write slave model with protocol checks, used by tb_procaxi_rand and
-- tb_proc_axi_cpu to test vhd/axi/PROC_AXI.vhd.
--
--   * AWREADY / WREADY: '1' on a random PA % / PW % of the cycles, whether
--     VALID is high or not (so READY may come before, with or after VALID),
--     and '0' on every cycle of an optional stall window (repeated every
--     STALL_PERIOD cycles if STALL_PERIOD > 0).
--   * AW and W are independent: they are queued separately and paired in
--     order (AXI4 has no write interleaving). Each pair is one write: a pulse
--     on wr_ev with its address and data.
--   * B: one response per write, in order, BMIN..BMAX cycles after the write,
--     held until BREADY. Every BERR_EVERY-th response is SLVERR.
--   * AXI rule checks, counted in n_viol (AMBA AXI IHI0022):
--       - VALID must stay high, with a stable payload, until its handshake
--         (A3.2.1);
--       - AWVALID / WVALID / ARVALID low during reset (A3.1.2);
--       - no X on the master's VALID/READY outputs;
--       - WLAST = 1 on the only beat of a single-beat burst (A3.4.1).
--   * PROC_AXI requirement checks, counted in n_req:
--       - every AW is one 4-byte INCR beat: AWLEN = 0, AWSIZE = "010",
--         AWBURST = INCR; every W beat has WSTRB = "1111";
--       - BREADY always 1; read channel idle (ARVALID = RREADY = 0);
--       - at most MAX_OUT writes in flight (AW handshakes not yet answered
--         on B).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity axi_wr_slave_model is
    generic (
        NAME        : string   := "slave";
        SEED        : positive := 1;
        PA          : natural  := 100;   -- % of cycles with AWREADY = 1
        PW          : natural  := 100;   -- % of cycles with WREADY = 1
        BMIN        : natural  := 1;     -- B latency after the write, in cycles
        BMAX        : natural  := 1;
        STALL_START : natural  := 0;     -- cycle (counted from reset release)
        STALL_LEN   : natural  := 0;     -- of a window with both READYs low
        STALL_PERIOD: natural  := 0;     -- the window repeats (0: only once)
        BERR_EVERY  : natural  := 0;     -- every n-th write gets SLVERR (0: never)
        MAX_OUT     : natural  := 8      -- bound on writes in flight
    );
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;         -- active high, synchronous

        awaddr  : in  std_logic_vector(31 downto 0);
        awlen   : in  std_logic_vector(7 downto 0);
        awsize  : in  std_logic_vector(2 downto 0);
        awburst : in  std_logic_vector(1 downto 0);
        awvalid : in  std_logic;
        awready : out std_logic := '0';
        wdata   : in  std_logic_vector(31 downto 0);
        wstrb   : in  std_logic_vector(3 downto 0);
        wlast   : in  std_logic;
        wvalid  : in  std_logic;
        wready  : out std_logic := '0';
        bresp   : out std_logic_vector(1 downto 0) := "00";
        bvalid  : out std_logic := '0';
        bready  : in  std_logic;
        arvalid : in  std_logic;
        rready  : in  std_logic;

        -- one pulse per performed write (AW and W paired, in order)
        wr_ev   : out std_logic := '0';
        wr_addr : out std_logic_vector(31 downto 0) := (others => '0');
        wr_data : out std_logic_vector(31 downto 0) := (others => '0');

        -- statistics
        n_aw         : out natural := 0;   -- AW handshakes
        n_w          : out natural := 0;   -- W handshakes
        n_b          : out natural := 0;   -- B handshakes
        n_berr       : out natural := 0;   -- error responses sent
        n_viol       : out natural := 0;   -- AXI rule violations seen
        n_req        : out natural := 0;   -- PROC_AXI requirement mismatches
        max_out_seen : out natural := 0    -- most writes in flight at once
    );
end entity axi_wr_slave_model;

architecture model of axi_wr_slave_model is
begin

    slave : process (clk)
        constant QN : natural := 4096;
        type slv32_q is array (0 to QN-1) of std_logic_vector(31 downto 0);
        type nat_q   is array (0 to QN-1) of natural;
        type resp_q  is array (0 to QN-1) of std_logic_vector(1 downto 0);
        variable awq, wq        : slv32_q;
        variable awh, awt       : natural := 0;    -- AW queue head / tail
        variable wh, wt         : natural := 0;    -- W queue head / tail
        variable bt_q           : nat_q;           -- B: earliest cycle
        variable br_q           : resp_q;          -- B: response
        variable bh, bt         : natural := 0;    -- B queue head / tail
        variable cyc            : natural := 0;    -- cycles since reset release
        variable rst_edges      : natural := 0;
        variable s1             : positive := SEED;
        variable s2             : positive := 1 + (SEED * 7919) mod 2147483000;
        variable r              : real;
        variable awr, wr, bv    : std_logic := '0';   -- driven READY / BVALID
        variable p_awv, p_awr   : std_logic := '0';
        variable p_wv, p_wr     : std_logic := '0';
        variable p_awaddr       : std_logic_vector(31 downto 0);
        variable p_awlen        : std_logic_vector(7 downto 0);
        variable p_awsize       : std_logic_vector(2 downto 0);
        variable p_awburst      : std_logic_vector(1 downto 0);
        variable p_wdata        : std_logic_vector(31 downto 0);
        variable p_wstrb        : std_logic_vector(3 downto 0);
        variable p_wlast        : std_logic;
        variable c_aw, c_w, c_b : natural := 0;
        variable c_berr, c_viol : natural := 0;
        variable c_req          : natural := 0;
        variable c_wr           : natural := 0;
        variable outst, maxo    : natural := 0;
        variable stall          : boolean;

        procedure viol (msg : string) is
        begin
            c_viol := c_viol + 1;
            if c_viol <= 5 then
                report NAME & ": AXI VIOLATION: " & msg severity warning;
            end if;
        end procedure;

        procedure req (msg : string) is
        begin
            c_req := c_req + 1;
            if c_req <= 5 then
                report NAME & ": requirement not met: " & msg severity warning;
            end if;
        end procedure;
    begin
        if rising_edge(clk) then
            wr_ev <= '0';

            if rst = '1' then
                -- AXI: VALIDs low during reset (checked from the 2nd reset edge,
                -- the master's own synchronous reset needs one edge)
                rst_edges := rst_edges + 1;
                if rst_edges >= 2 and (awvalid /= '0' or wvalid /= '0' or arvalid /= '0') then
                    viol("AWVALID/WVALID/ARVALID not low during reset");
                end if;
                awr := '0'; wr := '0'; bv := '0';
                p_awv := '0'; p_wv := '0';
                cyc := 0;
            else
                cyc := cyc + 1;

                -- (1) the master's outputs must be clean and the read side idle
                if is_x(awvalid) or is_x(wvalid) or is_x(bready) or is_x(arvalid) or is_x(rready) then
                    viol("X on a VALID/READY output of the master");
                end if;
                if arvalid /= '0' or rready /= '0' then
                    req("read channel not idle (ARVALID or RREADY high)");
                end if;
                if bready /= '1' then
                    req("BREADY not held high");
                end if;

                -- (2) VALID held, payload stable, until the handshake
                if p_awv = '1' and p_awr = '0' then
                    if awvalid /= '1' then
                        viol("AWVALID dropped before AWREADY");
                    elsif awaddr /= p_awaddr or awlen /= p_awlen or awsize /= p_awsize or awburst /= p_awburst then
                        viol("AW payload changed while AWVALID waited for AWREADY");
                    end if;
                end if;
                if p_wv = '1' and p_wr = '0' then
                    if wvalid /= '1' then
                        viol("WVALID dropped before WREADY");
                    elsif wdata /= p_wdata or wstrb /= p_wstrb or wlast /= p_wlast then
                        viol("W payload changed while WVALID waited for WREADY");
                    end if;
                end if;

                -- (3) handshakes of this edge (awr/wr/bv = values of the cycle)
                if awvalid = '1' and awr = '1' then
                    if awlen /= x"00" or awsize /= "010" or awburst /= "01" then
                        req("AW not a single 4-byte INCR beat (AWLEN/AWSIZE/AWBURST)");
                    end if;
                    awq(awt mod QN) := awaddr;
                    awt := awt + 1;
                    c_aw := c_aw + 1;
                    outst := outst + 1;
                    if outst > maxo then
                        maxo := outst;
                    end if;
                    if outst > MAX_OUT then
                        req("more than " & integer'image(MAX_OUT) & " writes in flight");
                    end if;
                end if;
                if wvalid = '1' and wr = '1' then
                    if wlast /= '1' then
                        viol("WLAST = 0 on a single-beat write");
                    end if;
                    if wstrb /= "1111" then
                        req("WSTRB /= 1111");
                    end if;
                    wq(wt mod QN) := wdata;
                    wt := wt + 1;
                    c_w := c_w + 1;
                end if;
                if bv = '1' and bready = '1' then
                    c_b := c_b + 1;
                    if outst > 0 then
                        outst := outst - 1;
                    end if;
                    bv := '0';
                end if;

                -- (4) pair AW with W, in order: one write per pair
                if awh < awt and wh < wt then
                    wr_ev   <= '1';
                    wr_addr <= awq(awh mod QN);
                    wr_data <= wq(wh mod QN);
                    awh := awh + 1;
                    wh  := wh + 1;
                    c_wr := c_wr + 1;
                    uniform(s1, s2, r);
                    bt_q(bt mod QN) := cyc + BMIN + integer(floor(r * real(BMAX - BMIN + 1)));
                    if BERR_EVERY > 0 and c_wr mod BERR_EVERY = 0 then
                        br_q(bt mod QN) := "10";      -- SLVERR
                    else
                        br_q(bt mod QN) := "00";      -- OKAY
                    end if;
                    bt := bt + 1;
                end if;

                -- (5) next B response (held until BREADY)
                if bv = '0' and bh < bt then
                    if bt_q(bh mod QN) <= cyc then
                        bv := '1';
                        bresp <= br_q(bh mod QN);
                        if br_q(bh mod QN) /= "00" then
                            c_berr := c_berr + 1;
                        end if;
                        bh := bh + 1;
                    end if;
                end if;

                -- (6) remember this cycle (VALID, READY, payload) for check (2)
                p_awv := awvalid;  p_awr := awr;
                p_awaddr := awaddr;  p_awlen := awlen;  p_awsize := awsize;  p_awburst := awburst;
                p_wv := wvalid;    p_wr := wr;
                p_wdata := wdata;  p_wstrb := wstrb;  p_wlast := wlast;

                -- (7) READY for the next cycle
                if STALL_LEN = 0 or cyc < STALL_START then
                    stall := false;
                elsif STALL_PERIOD = 0 then
                    stall := cyc < STALL_START + STALL_LEN;
                else
                    stall := (cyc - STALL_START) mod STALL_PERIOD < STALL_LEN;
                end if;
                uniform(s1, s2, r);
                if not stall and r * 100.0 < real(PA) then awr := '1'; else awr := '0'; end if;
                uniform(s1, s2, r);
                if not stall and r * 100.0 < real(PW) then wr := '1'; else wr := '0'; end if;
            end if;

            awready <= awr;
            wready  <= wr;
            bvalid  <= bv;
            n_aw    <= c_aw;
            n_w     <= c_w;
            n_b     <= c_b;
            n_berr  <= c_berr;
            n_viol  <= c_viol;
            n_req   <= c_req;
            max_out_seen <= maxo;
        end if;
    end process slave;

end architecture model;
