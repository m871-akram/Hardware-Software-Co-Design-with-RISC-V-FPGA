-- CPU store path to the DDR framebuffer: every store taken (we = '1' while
-- busy = '0') becomes one AXI4 write of one 32-bit beat, at
-- C_M_AXI_TARGET_SLAVE_BASE_ADDR + addr (word aligned).
--
-- A store goes through an input register (we ends a long combinational path in
-- the CPU, so here it only drives single LUTs) and a 16-entry FIFO. busy counts
-- both, so a store taken while busy = '0' always has a free entry.
--
-- rst and m_axi_aresetn both come from PROC's rst_axi (power-up, clock loss),
-- not from the button: stores already in the FIFO survive a CPU reset.
--
-- Limitation: the store size does not reach this module, so WSTRB is always
-- "1111" and sb/sh to the framebuffer overwrite the whole word.
--
-- Module reference of the PS_Link block design (config/ps_link.tcl): Vivado
-- infers m_axi from the port names, so ports and generics keep their names, and
-- config/open_ps_link_bd.tcl reads the file as plain VHDL, not VHDL-2008.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity PROC_AXI is
	generic (
		-- Parameters of Axi Master Bus Interface M_AXI
		C_M_AXI_TARGET_SLAVE_BASE_ADDR	: std_logic_vector	:= x"10000000";
		C_M_AXI_BURST_LEN	: integer	:= 1;   -- unused: every write is one beat
		C_M_AXI_ID_WIDTH	: integer	:= 1;
		C_M_AXI_ADDR_WIDTH	: integer	:= 32;
		C_M_AXI_DATA_WIDTH	: integer	:= 32;
		C_M_AXI_AWUSER_WIDTH	: integer	:= 0;
		C_M_AXI_ARUSER_WIDTH	: integer	:= 0;
		C_M_AXI_WUSER_WIDTH	: integer	:= 0;
		C_M_AXI_RUSER_WIDTH	: integer	:= 0;
		C_M_AXI_BUSER_WIDTH	: integer	:= 0
	);
	port (
		clk : in std_logic;   -- unused (block design pin): same clock as m_axi_aclk
		rst : in std_logic;   -- active high

		-- CPU store: taken at the rising edge if we = '1' and busy = '0'
		we : in std_logic;
		addr : in std_logic_vector(C_M_AXI_ADDR_WIDTH -1 downto 0);
		din : in std_logic_vector(C_M_AXI_DATA_WIDTH -1 downto 0);
		-- '1': the store FIFO is full (or in reset), hold the store
		busy : out std_logic;

		-- Ports of Axi Master Bus Interface M_AXI
		m_axi_aclk	: in std_logic;
		m_axi_aresetn	: in std_logic;
		m_axi_awid	: out std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
		m_axi_awaddr	: out std_logic_vector(C_M_AXI_ADDR_WIDTH-1 downto 0);
		m_axi_awlen	: out std_logic_vector(7 downto 0);
		m_axi_awsize	: out std_logic_vector(2 downto 0);
		m_axi_awburst	: out std_logic_vector(1 downto 0);
		m_axi_awlock	: out std_logic;
		m_axi_awcache	: out std_logic_vector(3 downto 0);
		m_axi_awprot	: out std_logic_vector(2 downto 0);
		m_axi_awqos	: out std_logic_vector(3 downto 0);
		m_axi_awuser	: out std_logic_vector(C_M_AXI_AWUSER_WIDTH-1 downto 0);
		m_axi_awvalid	: out std_logic;
		m_axi_awready	: in std_logic;
		m_axi_wdata	: out std_logic_vector(C_M_AXI_DATA_WIDTH-1 downto 0);
		m_axi_wstrb	: out std_logic_vector(C_M_AXI_DATA_WIDTH/8-1 downto 0);
		m_axi_wlast	: out std_logic;
		m_axi_wuser	: out std_logic_vector(C_M_AXI_WUSER_WIDTH-1 downto 0);
		m_axi_wvalid	: out std_logic;
		m_axi_wready	: in std_logic;
		m_axi_bid	: in std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
		m_axi_bresp	: in std_logic_vector(1 downto 0);
		m_axi_buser	: in std_logic_vector(C_M_AXI_BUSER_WIDTH-1 downto 0);
		m_axi_bvalid	: in std_logic;
		m_axi_bready	: out std_logic;
		m_axi_arid	: out std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
		m_axi_araddr	: out std_logic_vector(C_M_AXI_ADDR_WIDTH-1 downto 0);
		m_axi_arlen	: out std_logic_vector(7 downto 0);
		m_axi_arsize	: out std_logic_vector(2 downto 0);
		m_axi_arburst	: out std_logic_vector(1 downto 0);
		m_axi_arlock	: out std_logic;
		m_axi_arcache	: out std_logic_vector(3 downto 0);
		m_axi_arprot	: out std_logic_vector(2 downto 0);
		m_axi_arqos	: out std_logic_vector(3 downto 0);
		m_axi_aruser	: out std_logic_vector(C_M_AXI_ARUSER_WIDTH-1 downto 0);
		m_axi_arvalid	: out std_logic;
		m_axi_arready	: in std_logic;
		m_axi_rid	: in std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
		m_axi_rdata	: in std_logic_vector(C_M_AXI_DATA_WIDTH-1 downto 0);
		m_axi_rresp	: in std_logic_vector(1 downto 0);
		m_axi_rlast	: in std_logic;
		m_axi_ruser	: in std_logic_vector(C_M_AXI_RUSER_WIDTH-1 downto 0);
		m_axi_rvalid	: in std_logic;
		m_axi_rready	: out std_logic
	);
end PROC_AXI;

architecture rtl of PROC_AXI is

	-- log2 of a power of two (bytes per beat -> AxSIZE, address LSBs)
	function log2 (x : positive) return natural is
		variable v : positive := x;
		variable n : natural  := 0;
	begin
		while v > 1 loop
			v := v / 2;
			n := n + 1;
		end loop;
		return n;
	end function log2;

	-- name of a write response, for the simulation messages
	function resp_name (r : std_logic_vector(1 downto 0)) return string is
	begin
		case r is
			when "00"   => return "OKAY";
			when "01"   => return "EXOKAY";
			when "10"   => return "SLVERR";
			when "11"   => return "DECERR";
			when others => return "invalid";
		end case;
	end function resp_name;

	constant FIFO_DEPTH      : natural := 16;  -- store FIFO entries
	constant MAX_OUTSTANDING : natural := 8;   -- one sw every 5 cycles at 40 cycles of latency

	constant ADDR_LSB  : natural := log2(C_M_AXI_DATA_WIDTH / 8);   -- 2
	constant AXI_SIZE  : std_logic_vector(2 downto 0) :=
		std_logic_vector(to_unsigned(ADDR_LSB, 3));                  -- "010": 4 bytes
	constant AXI_INCR  : std_logic_vector(1 downto 0) := "01";
	constant AXI_CACHE : std_logic_vector(3 downto 0) := "0010";     -- normal, non-cacheable
	constant RESP_OKAY : std_logic_vector(1 downto 0) := "00";

	subtype addr_t is std_logic_vector(C_M_AXI_ADDR_WIDTH-1 downto 0);
	subtype data_t is std_logic_vector(C_M_AXI_DATA_WIDTH-1 downto 0);
	type addr_mem_t is array (0 to FIFO_DEPTH-1) of addr_t;
	type data_mem_t is array (0 to FIFO_DEPTH-1) of data_t;

	-- input register: the store taken at the last rising edge
	signal in_valid  : std_logic := '0';
	signal in_addr   : addr_t := (others => '0');
	signal in_data   : data_t := (others => '0');

	-- store FIFO (storage has no reset: it maps to LUT RAM)
	signal fifo_addr : addr_mem_t;
	signal fifo_data : data_mem_t;
	signal wr_ptr    : natural range 0 to FIFO_DEPTH-1 := 0;
	signal rd_ptr    : natural range 0 to FIFO_DEPTH-1 := 0;
	signal count     : natural range 0 to FIFO_DEPTH := 0;
	signal full_q    : std_logic := '1';   -- busy: '1' until the first reset is over

	-- output stage: the write on the AW and W channels
	signal awvalid_q : std_logic := '0';
	signal wvalid_q  : std_logic := '0';
	signal awaddr_q  : addr_t := (others => '0');
	signal wdata_q   : data_t := (others => '0');

	-- B channel
	signal outstanding : natural range 0 to MAX_OUTSTANDING := 0;
	signal bresp_error : std_logic := '0';  -- sticky, no port: a write got SLVERR/DECERR/EXOKAY

	signal reset_i    : std_logic;
	signal accept     : std_logic;   -- a CPU store is taken at this edge
	signal push       : std_logic;   -- a store enters the FIFO at this edge
	signal stage_free : std_logic;   -- AW and W both done (or done at this edge)
	signal pop        : std_logic;   -- the oldest store goes to the output stage
	signal b_hs       : std_logic;   -- a write response is taken at this edge

begin

	reset_i <= rst or not m_axi_aresetn;

	-- full_q is '1' in reset, so no store is taken then
	accept <= we and not full_q;
	push   <= in_valid;

	stage_free <= (not awvalid_q or m_axi_awready) and (not wvalid_q or m_axi_wready);

	pop <= '1' when stage_free = '1' and count /= 0 and outstanding < MAX_OUTSTANDING
	       else '0';

	b_hs <= m_axi_bvalid;   -- BREADY is always '1'

	storage : process (m_axi_aclk)
	begin
		if rising_edge(m_axi_aclk) then
			if accept = '1' then
				in_addr <= addr;
				in_data <= din;
			end if;
			if push = '1' then
				fifo_addr(wr_ptr) <= in_addr;
				fifo_data(wr_ptr) <= in_data;
			end if;
		end if;
	end process storage;

	control : process (m_axi_aclk)
		variable n : natural range 0 to FIFO_DEPTH;
		variable a : unsigned(C_M_AXI_ADDR_WIDTH-1 downto 0);
	begin
		if rising_edge(m_axi_aclk) then
			if reset_i = '1' then
				in_valid    <= '0';
				wr_ptr      <= 0;
				rd_ptr      <= 0;
				count       <= 0;
				full_q      <= '1';
				awvalid_q   <= '0';
				wvalid_q    <= '0';
				outstanding <= 0;
				bresp_error <= '0';
			else
				in_valid <= accept;

				-- FIFO pointers and fill level (push implies count < FIFO_DEPTH)
				n := count;
				if push = '1' then
					if wr_ptr = FIFO_DEPTH-1 then wr_ptr <= 0; else wr_ptr <= wr_ptr + 1; end if;
					n := n + 1;
				end if;
				if pop = '1' then
					if rd_ptr = FIFO_DEPTH-1 then rd_ptr <= 0; else rd_ptr <= rd_ptr + 1; end if;
					n := n - 1;
				end if;
				count <= n;
				-- busy for the next cycle: 16 stores in FIFO + input register
				-- (n + accept, as accept = '1' implies n <= 15). Written so
				-- that we only meets the last LUT, not an adder.
				if n = FIFO_DEPTH or (n = FIFO_DEPTH-1 and accept = '1') then
					full_q <= '1';
				else
					full_q <= '0';
				end if;

				-- IHI0022 A3.2.1: a VALID and its payload hold until READY. AWADDR and
				-- WDATA change only on a load, which needs both channels free.
				if pop = '1' then
					a := resize(unsigned(C_M_AXI_TARGET_SLAVE_BASE_ADDR), C_M_AXI_ADDR_WIDTH)
					     + unsigned(fifo_addr(rd_ptr));
					a(ADDR_LSB-1 downto 0) := (others => '0');
					awaddr_q  <= std_logic_vector(a);
					wdata_q   <= fifo_data(rd_ptr);
					awvalid_q <= '1';
					wvalid_q  <= '1';
				else
					if m_axi_awready = '1' then
						awvalid_q <= '0';
					end if;
					if m_axi_wready = '1' then
						wvalid_q <= '0';
					end if;
				end if;

				if pop = '1' and b_hs = '0' then
					outstanding <= outstanding + 1;
				elsif pop = '0' and b_hs = '1' and outstanding /= 0 then
					outstanding <= outstanding - 1;
				end if;
				if b_hs = '1' and m_axi_bresp /= RESP_OKAY then
					bresp_error <= '1';
				end if;
			end if;
		end if;
	end process control;

	busy <= full_q;

	-- Write address channel: one 4-byte INCR beat per write
	m_axi_awid    <= (others => '0');
	m_axi_awaddr  <= awaddr_q;
	m_axi_awlen   <= (others => '0');
	m_axi_awsize  <= AXI_SIZE;
	m_axi_awburst <= AXI_INCR;
	m_axi_awlock  <= '0';
	m_axi_awcache <= AXI_CACHE;
	m_axi_awprot  <= "000";
	m_axi_awqos   <= "0000";
	m_axi_awuser  <= (others => '1');
	m_axi_awvalid <= awvalid_q;

	-- Write data channel: the only beat is the last one
	m_axi_wdata   <= wdata_q;
	m_axi_wstrb   <= (others => '1');
	m_axi_wlast   <= '1';
	m_axi_wuser   <= (others => '0');
	m_axi_wvalid  <= wvalid_q;

	-- Write response channel
	m_axi_bready  <= '1';

	-- Read channels: not used
	m_axi_arid    <= (others => '0');
	m_axi_araddr  <= (others => '0');
	m_axi_arlen   <= (others => '0');
	m_axi_arsize  <= AXI_SIZE;
	m_axi_arburst <= AXI_INCR;
	m_axi_arlock  <= '0';
	m_axi_arcache <= AXI_CACHE;
	m_axi_arprot  <= "000";
	m_axi_arqos   <= "0000";
	m_axi_aruser  <= (others => '1');
	m_axi_arvalid <= '0';
	m_axi_rready  <= '0';

	-- synthesis translate_off
	sim_checks : process (m_axi_aclk)
		-- Reference model of the sticky flag: true from the first non-OKAY
		-- response on, until the next reset.
		variable seen_err : boolean := false;
	begin
		if rising_edge(m_axi_aclk) then
			if reset_i = '1' then
				seen_err := false;
			else
				-- one cycle late: bresp_error is a register
				assert seen_err = (bresp_error = '1')
					report "PROC_AXI: bresp_error does not match the write responses seen so far"
					severity error;
				assert not (we = '1' and full_q = '1')
					report "PROC_AXI: store offered while busy = '1' (FIFO full): it is LOST. "
					     & "The CPU must hold its store while busy is high."
					severity error;
				if b_hs = '1' and m_axi_bresp /= RESP_OKAY then
					report "PROC_AXI: write response " & resp_name(m_axi_bresp)
					     & " instead of OKAY (the sticky flag bresp_error is set from the next cycle)"
						severity warning;
					seen_err := true;
				end if;
				assert not (b_hs = '1' and outstanding = 0)
					report "PROC_AXI: write response received with no write in flight"
					severity warning;
			end if;
		end if;
	end process sim_checks;
	-- synthesis translate_on

end rtl;
