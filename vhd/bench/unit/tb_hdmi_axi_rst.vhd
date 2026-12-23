-- deps: vhd/reset_sync.vhd vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd vhd/hdmi/HDMI_AXI_Slave.vhd vhd/hdmi/HDMI_AXI_Master.vhd vhd/hdmi/HDMI_AXI.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
-- =============================================================================
-- tb_hdmi_axi_rst: why PROC resets the HDMI DDR reader and the raster
-- TOGETHER, and never on the reset button (the reset policy of PROC.vhd,
-- see C_RST_AXI_SYNC).
--
-- The picture is not framed. The DDR reader (HDMI_AXI) streams framebuffer
-- pixels 0, 1, 2... into a FIFO; the raster (HDMI_simple) takes one pixel per
-- video character. They stay aligned only because both start together, at
-- pixel 0 and at row 0, col 0, and then count the same pixels. If one side
-- restarts and the other does not, the picture stays shifted for good.
--
-- Under test, REAL code: HDMI_AXI with HDMI_AXI_Slave and HDMI_AXI_Master (the
-- DDR reader); HDMI_simple with ClockGenApprox, HDMI_PC (after a reset it
-- waits for reset_mem_ack, i.e. for the flushed FIFO, then starts a frame),
-- HDMI_PO and the TMDS encoders; and two reset_sync, wired like in PROC:
--     rst     = reset_sync(button or not lock)   CPU and peripherals
--     rst_axi = reset_sync(not lock)             PS_Link's axi_rst, HDMI_simple's rst
-- Models:
--   - HDMI_simple's MMCM (inside ClockGenApprox), bound by the configuration
--     below instead of vhd/sim/unisim_mock.vhd (shared with other benches),
--     which ignores RST and locks at 100 ns for good. Like the real MMCME2 it
--     honours RST, and ClockGenApprox drives RST with HDMI_simple's rst, i.e.
--     with rst_axi: while RST = '1' it is unlocked and its output clocks are
--     stopped; it locks LOCK_T after RST falls (2 us, far shorter than a real
--     lock, to keep the run short). Its outputs are the input clock, as in the
--     mock. Case (v) makes it ignore RST;
--   - the FIFO, like fifo_generator_0 in config/ps_link.tcl: independent
--     clocks, standard (not first-word-fall-through), 256 x 64 bits,
--     prog_full from 120 words, reset by hdmi_reset_mem only. Its flags are
--     exact (a real dual-clock FIFO updates them a few cycles late);
--   - the read path to DDR (axi_smc, then the PS HP0 port) as one AXI slave,
--     reset by aresetn like axi_smc: a burst in flight is dropped. The
--     framebuffer pixel p has the colour 0x800000 + p, so a colour tells
--     which pixel it is;
--   - an HDMI "sink": it TMDS-decodes the characters sent to the 3 serializers
--     (taps, as in tb_hdmi_align) and checks that every pixel of every frame
--     is the framebuffer pixel of its row and column.
--
-- Small frames, to keep the run short (a few seconds). The configurations
-- below give HDMI_PO a VIC_Interpreter that returns a 256x24 mode (blanking:
-- 48 columns, 5 lines) instead of 1280x720, and give HDMI_AXI_Slave
-- SCREEN_SIZE_IN_WORDS = 256*24/2 (one 64-bit word holds 2 pixels). Nothing
-- else changes.
--
-- Generic POLICY (the unit runner uses the default, "proc"):
--   "proc"      the policy of PROC.vhd: axi_rst = HDMI_simple's rst = rst_axi
--               (tb_PROC_wiring checks that PROC.vhd is wired so). Cases, in
--               this order:
--               (ii) power-up, in the board's order: PROC's MMCM locks late;
--                    16 clk_proc edges later rst_axi falls, which releases the
--                    DDR reader AND the RST of HDMI_simple's MMCM: that MMCM
--                    locks, and the pixel clock starts, only after the AXI
--                    release (checked). Frames 1 and 2 are aligned;
--               (i)  the reset button (a CPU-only reset) pressed mid-frame while
--                    the picture streams: frames 3 (the press), 4 and 5 are
--                    aligned;
--               (iv) a loss of PROC's lock mid-frame, in the board's order:
--                    rst_axi resets both sides and HDMI_simple's MMCM, so the
--                    pixel clock stops (checked: no edge from 2 pixel periods
--                    after the unlock until the AXI side leaves reset); the
--                    MMCM locks again LOCK_T
--                    after that, and the two frames after the restart are
--                    aligned;
--               (v)  the same loss of lock with HDMI_simple's clock kept
--                    running (its MMCM made to ignore RST, as the unisim mock
--                    does; checked: the clock does run): only HDMI_simple's rst
--                    holds the raster back. The two frames after are aligned.
--                    This is the order the old power-up case (ii) showed while
--                    the bench used the mock: HDMI_simple's clock running before
--                    the AXI side leaves reset. The board never does that (the
--                    MMCM's RST is rst_axi), but the case shows that the
--                    realignment does not depend on the pixel clock stopping.
--   Negative controls; with them some checks must fail:
--   "axi_only"  (iii) the rejected policy: the button also resets the AXI side
--               (axi_rst = rst) but not HDMI_simple: the press leaves the
--               picture misaligned (frames 3 to 5) until something resets
--               both sides again (here the loss of lock of case (iv));
--   "hdmi_free" HDMI_simple's rst tied to '0' (the old wiring), so its MMCM is
--               never reset either and locks at once: the raster starts long
--               before the reader, so frames 1 and 2 are already misaligned.
-- Generic EXPECT_MISALIGNED (default false) turns the bench into a negative
-- control: a failed check is reported as a note, and the bench prints PASS only
-- if the bench's own misalignment check failed on at least one complete frame
-- (24 lines of 256 pixels). vhd/bench/unit/tb_hdmi_axi_rst_neg.vhd runs POLICY = "axi_only"
-- so, which makes the unit runner guard the detector too. By hand, after
-- "bash scripts/run_unit_tests.sh tb_hdmi_axi_rst" (LLVM or GCC GHDL; with
-- mcode use ghdl -r and the runner's flags), e.g.:
--   ghdl_work/unit/tb_hdmi_axi_rst/tb_hdmi_axi_rst -gPOLICY=hdmi_free --assert-level=error
--     (must FAIL), and with -gEXPECT_MISALIGNED=true added (must PASS).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;

package tb_hdmi_axi_rst_pkg is
    -- Frame geometry, used by the VIC_Interpreter model, HDMI_AXI_Slave and the sink
    constant WIDTH           : natural := 256;  -- active pixels per line
    constant HEIGHT          : natural := 24;   -- active lines per frame
    constant H_BLANK         : natural := 48;   -- blanking characters per line
    constant V_BLANK         : natural := 5;    -- blanking lines per frame
    constant WORDS_PER_FRAME : natural := WIDTH * HEIGHT / 2;  -- 64-bit words: 2 pixels each

    -- HDMI_simple's MMCM model: lock time after RST falls
    constant LOCK_T : time := 2 us;

    -- 10-bit characters handed to the serializers: ch0 = blue, ch1 = green, ch2 = red
    signal tap_ch0, tap_ch1, tap_ch2 : tmds_signal;

    -- HDMI_simple's MMCM model: its LOCKED output (copied), and the bench's
    -- switch that makes it ignore RST (case (v))
    signal hdmi_locked     : std_logic;
    signal hdmi_ignore_rst : boolean := false;
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_axi_rst_pkg.all;

-- Same ports as OutputSERDES: records the character instead of serializing it.
entity tb_hdmi_axi_rst_tap is
    generic (CH : natural);
    port (
        D       : in  tmds_signal;
        rst     : in  std_logic;
        clk     : in  std_logic;
        clk_div : in  std_logic;
        q       : out std_logic
    );
end entity;

architecture spy of tb_hdmi_axi_rst_tap is
begin
    g0 : if CH = 0 generate tap_ch0 <= D; end generate;
    g1 : if CH = 1 generate tap_ch1 <= D; end generate;
    g2 : if CH = 2 generate tap_ch2 <= D; end generate;
    q <= D(0);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_axi_rst_pkg.all;

-- Same ports as VIC_Interpreter: whatever the VIC, the small mode, with every
-- field computed the way VIC_Interpreter computes it for the real modes.
entity tb_hdmi_axi_rst_vic is
    port (
        VIC        : in  std_logic_vector(6 downto 0);
        screen_out : out SCREEN_SIZE_DATA
    );
end entity;

architecture small of tb_hdmi_axi_rst_vic is
    constant HSYNC_BEG : integer := 4;
    constant HSYNC_END : integer := 12;
    constant VSYNC_BEG : integer := 0;
    constant VSYNC_END : integer := 1;
    constant MIN_X     : signed(12 downto 0) := to_signed(-H_BLANK, 13);
    constant MIN_Y     : signed(12 downto 0) := to_signed(-V_BLANK, 13);
begin
    screen_out <= (
        width            => WIDTH,
        height           => HEIGHT,
        h_blank          => H_BLANK,
        h_blank_minus_10 => H_BLANK - 10,
        v_blank          => V_BLANK,
        total_width      => WIDTH + H_BLANK,
        total_height     => HEIGHT + V_BLANK,
        hsync_beg        => HSYNC_BEG,
        hsync_end        => HSYNC_END,
        vsync_beg        => VSYNC_BEG,
        vsync_end        => VSYNC_END,
        max_x            => to_signed(WIDTH - 1, 13),
        min_x            => MIN_X,
        max_y            => to_signed(HEIGHT - 1, 13),
        min_y            => MIN_Y,
        min_hsync_x      => MIN_X + HSYNC_BEG,
        max_hsync_x      => MIN_X + HSYNC_END,
        min_vsync_y      => MIN_Y + VSYNC_BEG,
        max_vsync_y      => MIN_Y + VSYNC_END
    );
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.tb_hdmi_axi_rst_pkg.all;

-- HDMI_simple's MMCM (MMCME2_BASE_inst_1 in ClockGenApprox), honouring RST as
-- the real MMCME2 does: while RST is not '0', LOCKED = '0' and every output
-- clock is stopped (held at '0'); LOCK_T after RST falls it locks again. Every
-- output clock is CLKIN1 (no multiplication or division, as in the unisim
-- mock), switched on and off on a falling edge of CLKIN1, so without runt
-- pulses. When the bench sets hdmi_ignore_rst, a locked model ignores RST
-- (stays locked, clocks running), like the unisim mock. Same generics and
-- ports as MMCME2_BASE.
entity tb_hdmi_axi_rst_mmcm is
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

architecture model of tb_hdmi_axi_rst_mmcm is
    signal lk : std_logic := '0';   -- LOCKED
    signal en : std_logic := '0';   -- output clocks running: lk, taken on a falling edge of CLKIN1
begin
    lock_p : process
    begin
        loop
            -- Unlocked: wait until RST has been '0' for LOCK_T
            lk <= '0';
            if RST /= '0' then
                wait until RST = '0';
            end if;
            wait until RST /= '0' for LOCK_T;
            if RST = '0' then
                lk <= '1';
                -- Locked, until RST rises (unless the bench makes it ignore RST)
                loop
                    wait until RST /= '0';
                    exit when not hdmi_ignore_rst;
                end loop;
            end if;
        end loop;
    end process;

    gate : process (CLKIN1)
    begin
        if falling_edge(CLKIN1) then
            en <= lk;
        end if;
    end process;

    CLKOUT0     <= CLKIN1 and en;
    CLKOUT1     <= CLKIN1 and en;
    CLKOUT2     <= CLKIN1 and en;
    CLKFBOUT    <= CLKIN1 and en;
    LOCKED      <= lk;
    hdmi_locked <= lk;
end architecture;


library unisim;
use unisim.vcomponents.all;

-- The real HDMI_simple, with the MMCM model above, the serializers swapped for
-- taps, and the small mode.
configuration tb_hdmi_axi_rst_hdmi_cfg of HDMI_simple is
    for structural
        for C_ClockGen : ClockGenApprox
            use entity work.ClockGenApprox(simple);
            for simple
                for MMCME2_BASE_inst_1 : MMCME2_BASE
                    use entity work.tb_hdmi_axi_rst_mmcm(model);
                end for;
            end for;
        end for;
        for C_HDMI_Controller : HDMI_Controller
            use entity work.HDMI_Controller(simple);
            for simple
                for po : HDMI_PO
                    use entity work.HDMI_PO(po);
                    for po
                        for GEN_TMDS_SERDES(0)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_axi_rst_tap(spy) generic map (CH => 0);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(1)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_axi_rst_tap(spy) generic map (CH => 1);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(2)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_axi_rst_tap(spy) generic map (CH => 2);
                            end for;
                        end for;
                        for C_vic_interpreter : VIC_Interpreter
                            use entity work.tb_hdmi_axi_rst_vic(small);
                        end for;
                    end for;
                end for;
            end for;
        end for;
    end for;
end configuration;


use work.tb_hdmi_axi_rst_pkg.all;

-- The real HDMI_AXI; its slave counts a frame of the small mode.
configuration tb_hdmi_axi_rst_axi_cfg of HDMI_AXI is
    for arch_imp
        for HDMI_AXI_Slave_inst : HDMI_AXI_Slave
            use entity work.HDMI_AXI_Slave
                generic map (
                    SCREEN_SIZE_IN_WORDS => WORDS_PER_FRAME,
                    C_S_AXI_MBURST_LEN   => C_S_AXI_MBURST_LEN,
                    C_S_AXI_DATA_WIDTH   => C_S_AXI_DATA_WIDTH,
                    C_S_AXI_ADDR_WIDTH   => C_S_AXI_ADDR_WIDTH
                );
        end for;
    end for;
end configuration;


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_axi_rst_pkg.all;

entity tb_hdmi_axi_rst is
    generic (
        POLICY            : string  := "proc";  -- "proc", or the negative controls "axi_only", "hdmi_free"
        EXPECT_MISALIGNED : boolean := false    -- negative control: PASS only if a misaligned frame is detected
    );
end entity;

architecture bench of tb_hdmi_axi_rst is
    constant T_AXI   : time := 10 ns;        -- clk_proc = axi_clk, 100 MHz
    constant T_PIX   : time := 13.468 ns;    -- pixel clock, 74.25 MHz (HDMI_simple's clock: the MMCM model passes it through)
    constant LINE_T  : time := (WIDTH + H_BLANK) * T_PIX;
    constant FRAME_T : time := (HEIGHT + V_BLANK) * LINE_T;
    constant SYNC    : natural := 16;        -- STAGES of PROC's reset synchronizers

    -- PROC's MMCM locks long after time 0: with HDMI_simple's rst tied to '0'
    -- ("hdmi_free"), its MMCM locks at LOCK_T and a free-running raster would
    -- already be a third of the way down frame 1 when the DDR reader leaves reset.
    constant T_PROC_LOCK : time := 100 ns + (V_BLANK + HEIGHT / 3) * LINE_T;
    constant T_BUTTON    : time := 3 * LINE_T;   -- how long the reset button is held
    constant T_UNLOCK    : time := 1 us;         -- how long PROC's MMCM loses its lock

    constant BASE_ADDR   : unsigned(31 downto 0) := x"10000000";  -- HDMI_AXI_Slave's framebuffer address
    constant HP0_LATENCY : natural := 12;        -- axi_clk cycles from a read address to its first data
    constant FIFO_DEPTH  : natural := 256;
    constant PROG_FULL   : natural := 120;
    constant MAX_FRAMES  : natural := 16;

    signal axi_clk, pix_in : std_logic := '0';
    signal done : boolean := false;

    -- PROC's reset network (C_RST_SYNC, C_RST_AXI_SYNC)
    signal button        : std_logic := '0';    -- the reset button
    signal proc_lock     : std_logic := '0';    -- PROC's MMCM LOCKED
    signal rst_async     : std_logic;
    signal rst           : std_logic;
    signal rst_axi_async : std_logic;
    signal rst_axi       : std_logic;
    -- What the policy under test connects
    signal axi_rst  : std_logic;                -- PS_Link's axi_rst
    signal hdmi_rst : std_logic;                -- HDMI_simple's rst
    signal aresetn  : std_logic;                -- util_vector_logic_0 = not axi_rst

    -- HDMI_simple <-> HDMI_AXI
    signal pclk : std_logic;
    signal r, g, b : std_logic_vector(7 downto 0);
    signal valid, ack : std_logic;
    signal reset_mem, reset_mem_ack : std_logic;
    signal channel_n, channel_p : std_logic_vector(2 downto 0);
    signal clk_p, clk_n, out_en, scl, sda : std_logic;

    -- Pixel clock watch
    signal pclk_edges  : natural := 0;          -- rising edges of the pixel clock so far
    signal hdmi_lock_t : time    := 0 ns;       -- when HDMI_simple's MMCM last locked

    -- FIFO model
    type fifo_mem_t is array (0 to FIFO_DEPTH - 1) of std_logic_vector(63 downto 0);
    signal f_mem : fifo_mem_t;
    signal f_din, f_dout : std_logic_vector(63 downto 0) := (others => '0');
    signal f_wr_en, f_rd_en : std_logic;
    signal f_empty : std_logic := '1';
    signal f_prog_full, f_valid : std_logic := '0';
    signal wr_ptr, rd_ptr : natural := 0;      -- words written / read since the last FIFO reset
    signal f_overflows : natural := 0;

    -- AXI read channel: HDMI_AXI_Master <-> HP0 model
    signal arid : std_logic_vector(5 downto 0);
    signal araddr : std_logic_vector(31 downto 0);
    signal arlen : std_logic_vector(7 downto 0);
    signal arsize : std_logic_vector(2 downto 0);
    signal arburst : std_logic_vector(1 downto 0);
    signal arlock : std_logic;
    signal arcache, arqos : std_logic_vector(3 downto 0);
    signal arprot : std_logic_vector(2 downto 0);
    signal aruser : std_logic_vector(-1 downto 0);
    constant NO_USER : std_logic_vector(-1 downto 0) := (others => '0');
    signal arvalid, rready : std_logic;
    signal arready, rvalid, rlast : std_logic := '0';
    signal rdata : std_logic_vector(63 downto 0) := (others => '0');
    signal hp0_busy : boolean := false;
    signal s_rdata : std_logic_vector(31 downto 0);

    -- Written by the sink. Frames are numbered from 1 (the first one shown).
    type int_array is array (1 to MAX_FRAMES) of integer;
    signal cur_frame : natural := 0;                  -- frame being shown
    signal cur_line  : integer := -1;                 -- its video line being shown
    signal fr_lines  : int_array := (others => 0);    -- complete video lines
    signal fr_short  : int_array := (others => 0);    -- lines without exactly WIDTH pixels
    signal fr_wrong  : int_array := (others => 0);    -- pixels that are not the right framebuffer pixel
    signal fr_blue   : int_array := (others => 0);    -- of which: blue, "no data" (valid = '0')
    signal fr_first  : int_array := (others => -3);   -- pixel shown at row 0, col 0 (see pixel_name)

    -- Colour of framebuffer pixel p: bit 23 set, so never the "no data" blue
    function colour(p : natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(16#800000# + p, 24));
    end function;

    -- What the sink saw at a position: a framebuffer pixel number, or -1 for the
    -- blue that HDMI_PO sends when valid = '0', -2 for any other colour, -3 for nothing.
    function pixel_name(p : integer) return string is
    begin
        if p >= 0 then
            return "framebuffer pixel " & integer'image(p) & " (row " & integer'image(p / WIDTH) &
                   ", col " & integer'image(p mod WIDTH) & ")";
        elsif p = -1 then
            return "blue (no data)";
        elsif p = -2 then
            return "a colour that is no framebuffer pixel";
        else
            return "nothing";
        end if;
    end function;

    -- The 4 control-period characters (HDMI 1.4 5.4.2)
    function is_ctrl(q : tmds_signal) return boolean is
    begin
        return q = "1101010100" or q = "0010101011" or q = "0101010100" or q = "1010101011";
    end function;

    -- (C1, C0) carried by a control character; on channel 0 that is (VSYNC, HSYNC)
    function ctrl_bits(q : tmds_signal) return std_logic_vector is
        variable c : std_logic_vector(1 downto 0);
    begin
        case q is
            when "1101010100" => c := "00";
            when "0010101011" => c := "01";
            when "0101010100" => c := "10";
            when others => c := "11";
        end case;
        return c;
    end function;

    -- TMDS 8b/10b video decoding (HDMI 1.4 5.4.4.2, the inverse of VideoEncoder)
    function tmds_decode(q : tmds_signal) return std_logic_vector is
        variable d, o : std_logic_vector(7 downto 0);
    begin
        if q(9) = '1' then
            d := not q(7 downto 0);
        else
            d := q(7 downto 0);
        end if;
        o(0) := d(0);
        for i in 1 to 7 loop
            if q(8) = '1' then
                o(i) := d(i) xor d(i - 1);
            else
                o(i) := not (d(i) xor d(i - 1));
            end if;
        end loop;
        return o;
    end function;

    -- A time in whole ns, for messages
    function ns_image(t : time) return string is
    begin
        return integer'image(t / 1 ns) & " ns";
    end function;

    -- Failed checks, so that a run with --assert-level=none still ends in FAIL;
    -- and the complete frames found misaligned (what a negative control expects)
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
    shared variable errors     : counter_t;
    shared variable misaligned : counter_t;

    -- A failed check stops the bench (severity error, --assert-level=error);
    -- in a negative control (EXPECT_MISALIGNED) it is only noted.
    procedure check(cond : boolean; msg : string) is
    begin
        if not cond then
            errors.inc;
            if EXPECT_MISALIGNED then
                report "tb_hdmi_axi_rst: (negative control, failure expected) " & msg severity note;
            else
                report "tb_hdmi_axi_rst: " & msg severity error;
            end if;
        end if;
    end procedure;
begin

    assert POLICY = "proc" or POLICY = "axi_only" or POLICY = "hdmi_free"
        report "tb_hdmi_axi_rst: unknown POLICY """ & POLICY & """ (proc, axi_only or hdmi_free)"
        severity failure;

    axi_clk <= not axi_clk after T_AXI / 2 when not done;
    pix_in  <= not pix_in after T_PIX / 2 when not done;

    ---------------------------------------------------------------------------
    -- PROC's reset network, and what each policy connects
    ---------------------------------------------------------------------------
    rst_async <= button or not proc_lock;
    C_RST_SYNC : entity work.reset_sync
        generic map (STAGES => SYNC)
        port map (clk => axi_clk, rst_in => rst_async, rst_out => rst);

    rst_axi_async <= not proc_lock;
    C_RST_AXI_SYNC : entity work.reset_sync
        generic map (STAGES => SYNC)
        port map (clk => axi_clk, rst_in => rst_axi_async, rst_out => rst_axi);

    axi_rst  <= rst when POLICY = "axi_only" else rst_axi;
    hdmi_rst <= '0' when POLICY = "hdmi_free" else rst_axi;
    aresetn  <= not axi_rst;

    ---------------------------------------------------------------------------
    -- The design: HDMI_simple (raster) and HDMI_AXI (DDR reader)
    ---------------------------------------------------------------------------
    hdmi : configuration work.tb_hdmi_axi_rst_hdmi_cfg
        port map (
            clk => pix_in, rst => hdmi_rst,
            channel_n => channel_n, channel_p => channel_p, clk_p => clk_p, clk_n => clk_n,
            debug_button_1 => '0', debug_button_2 => '0',
            cec => '0', hpd => '1', out_en => out_en, scl => scl, sda => sda,
            r => r, g => g, b => b, valid => valid, ack => ack,
            out_pixel_clk => pclk, reset_mem => reset_mem, reset_mem_ack => reset_mem_ack
        );

    axi : configuration work.tb_hdmi_axi_rst_axi_cfg
        port map (
            r => r, g => g, b => b, valid => valid, ack => ack, pixel_clk => pclk,
            debug0 => open, debug1 => open, debug2 => open, debug3 => open, debug4 => open,
            debug5 => open, debug6 => open, debug7 => open, debug8 => open,
            reset_mem => reset_mem, reset_mem_ack => reset_mem_ack,
            fifo_prog_full => f_prog_full, fifo_valid => f_valid, fifo_empty => f_empty,
            fifo_din => f_din, fifo_wr_en => f_wr_en, fifo_dout => f_dout, fifo_rd_en => f_rd_en,
            -- AXI-Lite slave: not used
            s00_axi_aclk => axi_clk, s00_axi_aresetn => aresetn,
            s00_axi_awaddr => (others => '0'), s00_axi_awprot => "000", s00_axi_awvalid => '0',
            s00_axi_awready => open,
            s00_axi_wdata => (others => '0'), s00_axi_wstrb => "0000", s00_axi_wvalid => '0',
            s00_axi_wready => open,
            s00_axi_bresp => open, s00_axi_bvalid => open, s00_axi_bready => '0',
            s00_axi_araddr => (others => '0'), s00_axi_arprot => "000", s00_axi_arvalid => '0',
            s00_axi_arready => open,
            s00_axi_rdata => s_rdata, s00_axi_rresp => open, s00_axi_rvalid => open, s00_axi_rready => '0',
            -- AXI master: reads the framebuffer through HP0
            m00_axi_aclk => axi_clk, m00_axi_aresetn => aresetn,
            m00_axi_arid => arid, m00_axi_araddr => araddr, m00_axi_arlen => arlen,
            m00_axi_arsize => arsize, m00_axi_arburst => arburst, m00_axi_arlock => arlock,
            m00_axi_arcache => arcache, m00_axi_arprot => arprot, m00_axi_arqos => arqos,
            m00_axi_aruser => aruser, m00_axi_arvalid => arvalid, m00_axi_arready => arready,
            m00_axi_rid => (others => '0'), m00_axi_rdata => rdata, m00_axi_rresp => "00",
            m00_axi_rlast => rlast, m00_axi_ruser => NO_USER, m00_axi_rvalid => rvalid,
            m00_axi_rready => rready
        );

    ---------------------------------------------------------------------------
    -- Pixel clock watch: its edges, and when HDMI_simple's MMCM locks
    ---------------------------------------------------------------------------
    pclk_count : process (pclk)
    begin
        if rising_edge(pclk) then
            pclk_edges <= pclk_edges + 1;
        end if;
    end process;

    lock_watch : process (hdmi_locked)
    begin
        if rising_edge(hdmi_locked) then
            hdmi_lock_t <= now;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- FIFO model. Write side on axi_clk, read side on the pixel clock; standard
    -- mode: the word read appears on dout the cycle after rd_en. hdmi_reset_mem
    -- empties it (asynchronous reset). The flags are exact, without the few
    -- cycles of latency a real dual-clock FIFO adds.
    ---------------------------------------------------------------------------
    fifo_wr : process (axi_clk, reset_mem)
    begin
        if reset_mem = '1' then
            wr_ptr <= 0;
        elsif rising_edge(axi_clk) then
            if f_wr_en = '1' then
                if wr_ptr - rd_ptr < FIFO_DEPTH then
                    f_mem(wr_ptr mod FIFO_DEPTH) <= f_din;
                    wr_ptr <= wr_ptr + 1;
                else
                    f_overflows <= f_overflows + 1;
                end if;
            end if;
        end if;
    end process;

    fifo_rd : process (pclk, reset_mem)
    begin
        if reset_mem = '1' then
            rd_ptr  <= 0;
            f_valid <= '0';
            f_dout  <= (others => '0');
        elsif rising_edge(pclk) then
            f_valid <= '0';
            if f_rd_en = '1' and rd_ptr /= wr_ptr then
                f_dout  <= f_mem(rd_ptr mod FIFO_DEPTH);
                rd_ptr  <= rd_ptr + 1;
                f_valid <= '1';
            end if;
        end if;
    end process;

    f_empty     <= '1' when rd_ptr = wr_ptr else '0';
    f_prog_full <= '1' when wr_ptr - rd_ptr >= PROG_FULL else '0';

    ---------------------------------------------------------------------------
    -- HP0 read slave: the framebuffer in DDR. One burst at a time, its first
    -- data HP0_LATENCY cycles after the address. The 64-bit word at
    -- BASE_ADDR + 8*w holds pixel 2w (bits 31..0) and pixel 2w+1 (bits 63..32).
    -- Reset with the AXI side: a burst in flight is dropped.
    ---------------------------------------------------------------------------
    arready <= '1' when not hp0_busy and aresetn = '1' else '0';

    hp0 : process (axi_clk)
        variable addr      : unsigned(31 downto 0);
        variable left, lat : natural := 0;
        variable w         : natural;
    begin
        if rising_edge(axi_clk) then
            if aresetn = '0' then
                hp0_busy <= false;
                rvalid   <= '0';
                rlast    <= '0';
                left     := 0;
            elsif not hp0_busy and arvalid = '1' and arready = '1' then
                addr := unsigned(araddr);
                left := to_integer(unsigned(arlen)) + 1;
                lat  := HP0_LATENCY;
                hp0_busy <= true;
            elsif hp0_busy then
                if rvalid = '1' and rready = '1' then
                    addr := addr + 8;
                    left := left - 1;
                    if left = 0 then
                        rvalid   <= '0';
                        rlast    <= '0';
                        hp0_busy <= false;
                    end if;
                end if;
                if lat > 0 then
                    lat := lat - 1;
                end if;
                if lat = 0 and left > 0 then
                    w := to_integer((addr - BASE_ADDR) / 8);
                    rdata  <= x"00" & colour(2 * w + 1) & x"00" & colour(2 * w);
                    rvalid <= '1';
                    if left = 1 then
                        rlast <= '1';
                    else
                        rlast <= '0';
                    end if;
                end if;
            end if;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- HDMI sink: finds each video line (2 guard-band characters, then the
    -- pixels) and each frame (a VSYNC before its first line), decodes every
    -- pixel and compares it with the framebuffer pixel of its row and column.
    -- It runs on the pixel clock, so it stops when that clock stops.
    ---------------------------------------------------------------------------
    sink : process (pclk)
        variable in_video   : boolean := false;
        variable guard_run  : natural := 0;
        variable vsync_seen : boolean := false;
        variable frame      : natural := 0;
        variable vline      : integer := -1;
        variable col        : natural := 0;
        variable rgb        : std_logic_vector(23 downto 0);
        variable shown      : integer;
        variable wrong, blue, short : natural := 0;
    begin
        if rising_edge(pclk) and not done then
            if reset_mem = '1' then
                -- HDMI_simple in reset: the line in progress is cut short; the
                -- next frame starts after a VSYNC, as usual.
                in_video := false;
                guard_run := 0;
                vsync_seen := false;
            elsif is_ctrl(tap_ch0) and is_ctrl(tap_ch1) and is_ctrl(tap_ch2) then
                -- control period
                if in_video then
                    in_video := false;
                    if frame >= 1 and frame <= MAX_FRAMES then
                        if col /= WIDTH then
                            short := short + 1;
                            fr_short(frame) <= short;
                        end if;
                        fr_lines(frame) <= vline + 1;
                    end if;
                end if;
                guard_run := 0;
                if ctrl_bits(tap_ch0)(1) = '1' then
                    vsync_seen := true;
                end if;
            elsif not in_video and tap_ch0 = "1011001100" and tap_ch1 = "0100110011"
                  and tap_ch2 = "1011001100" then
                -- video leading guard band
                guard_run := guard_run + 1;
                if guard_run = 2 then
                    in_video := true;
                    col := 0;
                    if vsync_seen then
                        vsync_seen := false;
                        frame := frame + 1;
                        vline := 0;
                        wrong := 0;
                        blue := 0;
                        short := 0;
                        cur_frame <= frame;
                    else
                        vline := vline + 1;
                    end if;
                    cur_line <= vline;
                end if;
            elsif in_video then
                -- one video pixel: ch2 = red, ch1 = green, ch0 = blue
                rgb := tmds_decode(tap_ch2) & tmds_decode(tap_ch1) & tmds_decode(tap_ch0);
                if rgb(23) = '1' then
                    shown := to_integer(unsigned(rgb(22 downto 0)));
                elsif rgb = x"0000FF" then
                    shown := -1;
                else
                    shown := -2;
                end if;
                if frame >= 1 and frame <= MAX_FRAMES then
                    if vline = 0 and col = 0 then
                        fr_first(frame) <= shown;
                    end if;
                    if shown /= vline * WIDTH + col then
                        wrong := wrong + 1;
                        fr_wrong(frame) <= wrong;
                        if shown = -1 then
                            blue := blue + 1;
                            fr_blue(frame) <= blue;
                        end if;
                    end if;
                end if;
                col := col + 1;
            end if;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Stimulus and checks
    ---------------------------------------------------------------------------
    stim : process
        variable f0    : natural;
        variable e0    : natural;
        variable t_rel : time;

        -- Frame f must be complete and show every pixel in its place
        procedure check_frame(f : natural; what : string) is
            variable complete : boolean;
            variable n_err    : natural;
        begin
            complete := fr_lines(f) = HEIGHT and fr_short(f) = 0;
            check(complete,
                  "frame " & integer'image(f) & " (" & what & "): " & integer'image(fr_lines(f)) &
                  " complete lines, " & integer'image(fr_short(f)) & " without " & integer'image(WIDTH) &
                  " pixels; expected " & integer'image(HEIGHT) & " lines of " & integer'image(WIDTH));
            n_err := errors.value;
            check(fr_wrong(f) = 0,
                  "frame " & integer'image(f) & " (" & what & ") is MISALIGNED: row 0, col 0 shows " &
                  pixel_name(fr_first(f)) & "; " & integer'image(fr_wrong(f)) & " of " &
                  integer'image(WIDTH * HEIGHT) & " pixels out of place (" & integer'image(fr_blue(f)) &
                  " of them blue, no data)");
            -- negative control: count the frame only if the check above reported it
            if complete and errors.value > n_err then
                misaligned.inc;
            end if;
            if complete and fr_wrong(f) = 0 then
                report "frame " & integer'image(f) & " (" & what & "): aligned, row 0 col 0 = " &
                       pixel_name(fr_first(f)) & ", all " & integer'image(WIDTH * HEIGHT) & " pixels in place";
            end if;
        end procedure;

        -- Wait (at most 'limit') until the sink starts showing frame f
        procedure wait_frame(f : natural; limit : time) is
        begin
            if cur_frame < f then
                wait until cur_frame = f for limit;
            end if;
            check(cur_frame >= f, "frame " & integer'image(f) & " never started: no video");
        end procedure;
    begin
        report "tb_hdmi_axi_rst: POLICY = " & POLICY & "; " & integer'image(WIDTH) & "x" &
               integer'image(HEIGHT) & " frames of " & ns_image(FRAME_T);
        if EXPECT_MISALIGNED then
            report "tb_hdmi_axi_rst: negative control: failed checks are noted, and the verdict needs a" &
                   " misaligned frame";
        end if;

        -------------------------------------------------------------------
        -- (ii) Power-up, in the board's order: PROC's MMCM locks late; 16
        -- clk_proc edges later rst_axi falls, releasing the DDR reader AND
        -- the RST of HDMI_simple's MMCM, which only then can lock.
        -------------------------------------------------------------------
        wait for T_PROC_LOCK;
        proc_lock <= '1';
        wait until axi_rst = '0' for 1 us;
        t_rel := now;
        report "PROC's MMCM locked at " & ns_image(T_PROC_LOCK) & ", the DDR reader left reset at " &
               ns_image(t_rel);
        if POLICY /= "hdmi_free" then
            check(hdmi_locked = '0' and pclk_edges = 0,
                  "power-up: when the AXI side left reset (" & ns_image(t_rel) & "), HDMI_simple's MMCM" &
                  " was already locked or its pixel clock had run (" & integer'image(pclk_edges) &
                  " edges), although its RST is rst_axi: not the board's order");
            wait until hdmi_locked = '1' for 2 * LOCK_T;
            check(hdmi_locked = '1', "power-up: HDMI_simple's MMCM did not lock after rst_axi fell");
            report "power-up, board order: HDMI_simple's MMCM locked at " & ns_image(now) & ", " &
                   ns_image(now - t_rel) & " after the AXI release; no pixel clock before";
        else
            report "hdmi_free: HDMI_simple's MMCM (RST = its rst = '0') locked at " & ns_image(hdmi_lock_t) &
                   ", its pixel clock ran " & integer'image(pclk_edges) & " edges before the AXI release";
        end if;
        wait_frame(3, 4 * FRAME_T);
        check_frame(1, "first frame after power-up");
        check_frame(2, "second frame after power-up");

        -------------------------------------------------------------------
        -- (i) The reset button (CPU reset), pressed mid-frame while the
        -- picture streams
        -------------------------------------------------------------------
        wait until cur_line = HEIGHT / 2 for FRAME_T;
        report "reset button pressed at " & ns_image(now) & ", frame " & integer'image(cur_frame) &
               " line " & integer'image(cur_line) & ", for " & ns_image(T_BUTTON);
        button <= '1';
        wait for T_BUTTON / 2;
        check(rst = '1', "the reset button did not reset the CPU side (rst = '0')");
        report "during the press: rst = " & std_logic'image(rst) & ", axi_rst = " &
               std_logic'image(axi_rst) & ", HDMI_simple's reset_mem = " & std_logic'image(reset_mem);
        wait for T_BUTTON - T_BUTTON / 2;
        button <= '0';
        wait_frame(6, 4 * FRAME_T);
        check_frame(3, "the reset button was pressed during it");
        check_frame(4, "after the reset button");
        check_frame(5, "after the reset button");

        -------------------------------------------------------------------
        -- (iv) Loss of PROC's lock mid-frame, in the board's order: rst_axi
        -- resets the AXI side, HDMI_simple and HDMI_simple's MMCM (RST), so
        -- the pixel clock stops; it restarts LOCK_T after the AXI release.
        -------------------------------------------------------------------
        wait until cur_line = HEIGHT / 2 for FRAME_T;
        f0 := cur_frame;
        report "PROC's MMCM loses its lock at " & ns_image(now) & ", frame " & integer'image(f0) &
               " line " & integer'image(cur_line) & ", for " & ns_image(T_UNLOCK);
        proc_lock <= '0';
        wait for 2 * T_PIX;                 -- (the model stops the clock within one period)
        e0 := pclk_edges;
        wait for T_UNLOCK / 2 - 2 * T_PIX;
        report "during the loss of lock: rst = " & std_logic'image(rst) & ", axi_rst = " &
               std_logic'image(axi_rst) & ", HDMI_simple's reset_mem = " & std_logic'image(reset_mem) &
               ", its MMCM LOCKED = " & std_logic'image(hdmi_locked);
        wait for T_UNLOCK - T_UNLOCK / 2;
        proc_lock <= '1';
        wait until axi_rst = '0' for 1 us;
        if POLICY /= "hdmi_free" then
            check(pclk_edges = e0, "loss of lock: the pixel clock ran on (" & integer'image(pclk_edges - e0) &
                  " edges) while rst_axi held HDMI_simple's MMCM in reset: not the board's order");
            report "loss of lock, board order: no pixel clock edge from the unlock until the AXI release" &
                   " at " & ns_image(now);
        end if;
        wait_frame(f0 + 3, 5 * FRAME_T);
        report "frame " & integer'image(f0) & " (the loss of lock happened during it): " &
               integer'image(fr_lines(f0)) & " complete lines, not checked";
        check_frame(f0 + 1, "first frame after the loss of lock, pixel clock stopped");
        check_frame(f0 + 2, "second frame after the loss of lock, pixel clock stopped");

        -------------------------------------------------------------------
        -- (v) The same loss of lock with HDMI_simple's clock kept running
        -- (its MMCM ignores RST, like the unisim mock): only HDMI_simple's
        -- rst holds the raster back. The order of the old power-up case.
        -------------------------------------------------------------------
        hdmi_ignore_rst <= true;
        wait until cur_line = HEIGHT / 2 for FRAME_T;
        f0 := cur_frame;
        report "PROC's MMCM loses its lock at " & ns_image(now) & ", frame " & integer'image(f0) &
               " line " & integer'image(cur_line) & ", for " & ns_image(T_UNLOCK) &
               "; HDMI_simple's MMCM now ignores RST";
        proc_lock <= '0';
        wait for 2 * T_PIX;
        e0 := pclk_edges;
        wait for T_UNLOCK / 2 - 2 * T_PIX;
        if POLICY /= "hdmi_free" then
            check(reset_mem = '1' and hdmi_locked = '1',
                  "loss of lock, clock kept running: HDMI_simple's reset_mem = " & std_logic'image(reset_mem) &
                  ", its MMCM LOCKED = " & std_logic'image(hdmi_locked) & "; expected '1' and '1'");
        end if;
        wait for T_UNLOCK - T_UNLOCK / 2;
        proc_lock <= '1';
        wait until axi_rst = '0' for 1 us;
        check(pclk_edges - e0 > (T_UNLOCK / T_PIX) / 2,
              "loss of lock, clock kept running: only " & integer'image(pclk_edges - e0) &
              " pixel clock edges during it: the case is not exercised");
        report "loss of lock, clock kept running: " & integer'image(pclk_edges - e0) &
               " pixel clock edges until the AXI release at " & ns_image(now);
        wait_frame(f0 + 3, 5 * FRAME_T);
        report "frame " & integer'image(f0) & " (the loss of lock happened during it): " &
               integer'image(fr_lines(f0)) & " complete lines, not checked";
        check_frame(f0 + 1, "first frame after the loss of lock, pixel clock running");
        check_frame(f0 + 2, "second frame after the loss of lock, pixel clock running");

        check(f_overflows = 0, "the FIFO overflowed " & integer'image(f_overflows) & " time(s)");
        if EXPECT_MISALIGNED then
            if misaligned.value > 0 then
                report "tb_hdmi_axi_rst: PASS (negative control, POLICY = " & POLICY & "): " &
                       integer'image(misaligned.value) & " complete frame(s) detected MISALIGNED, as this" &
                       " policy must give (" & integer'image(errors.value) & " check(s) failed in all)";
            else
                report "tb_hdmi_axi_rst: FAIL (negative control, POLICY = " & POLICY & "): no complete" &
                       " frame was detected misaligned, so the detector cannot see what this policy breaks" &
                       " (" & integer'image(errors.value) & " check(s) failed)" severity failure;
            end if;
        elsif errors.value = 0 then
            report "tb_hdmi_axi_rst: PASS (POLICY = " & POLICY & ")";
        else
            report "tb_hdmi_axi_rst: FAIL, " & integer'image(errors.value) & " check(s) failed (POLICY = " &
                   POLICY & ")" severity failure;
        end if;
        done <= true;
        std.env.finish;
    end process;

    watchdog : process
    begin
        wait for T_PROC_LOCK + 20 * FRAME_T;
        report "tb_hdmi_axi_rst: timeout" severity failure;
    end process;
end architecture;
