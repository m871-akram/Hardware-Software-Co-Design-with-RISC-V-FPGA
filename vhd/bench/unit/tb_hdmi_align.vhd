-- deps: vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd vhd/hdmi/HDMI_AXI_Slave.vhd vhd/hdmi/HDMI_AXI_Master.vhd vhd/hdmi/HDMI_AXI.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
--
-- tb_hdmi_align: does screen column x show framebuffer pixel x?
--
-- Data path under test (all REAL code, wired as in config/ps_link.tcl + PROC.vhd):
--   FIFO model --fifo_dout--> HDMI_AXI (pixel side) --r,g,b,valid/ack--> HDMI_simple
--   (reset synchronizer, HDMI_PC, HDMI_PO, TMDS encoders).
-- The FIFO model behaves like the fifo_generator of the block design: a STANDARD
-- FIFO (not first-word-fall-through), so fifo_dout changes the cycle AFTER
-- fifo_rd_en.  Each 64-bit word holds 2 pixels, little-endian: bits 31..0 = even
-- pixel, bits 63..32 = odd pixel.
--
-- The three serializers inside HDMI_PO are replaced (by the configuration below)
-- with taps that record the 10-bit TMDS characters, and a small HDMI "sink"
-- decodes them: it finds each video period (after the 2-character video guard
-- band), TMDS-decodes every pixel and compares it with the framebuffer.
-- Framebuffer pixel (x, y) is coloured 0x800000 + y*2048 + x, so the decoded
-- colour tells exactly which pixel was shown (bit 23 set: never equal to the
-- pure blue 0x0000FF that HDMI_PO sends when valid = '0').
--
-- Checks:
--   1. every column of every line of frame 1 shows its own pixel, 1280 video
--      characters per line, 720 lines per frame;
--   2. the first lines of frame 2 also line up (exactly 1280*720 pixels were
--      consumed in frame 1, so the stream wraps at the right place);
--   3. underflow: the FIFO is starved in the middle of a line.  HDMI_AXI must drop
--      valid, show nothing it does not have, and then resume with the very next
--      pixel: no pixel lost or repeated.  HDMI_AXI must never read an empty FIFO.
--   4. HDMI reset while the FIFO holds data: in the middle of a video line the
--      HDMI reset (rst) is pulsed for ~20 pixel clocks; the AXI reset stays off.
--      reset_mem flushes the FIFO and the model restarts at framebuffer word 0,
--      so HDMI_AXI must also forget the word it had prefetched: the first video
--      character of the first frame after the restart must be pixel (0,0), and
--      that whole frame must line up again (same checks as 1 and 2).

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;

package tb_hdmi_align_pkg is
    -- 10-bit characters handed to the serializers: ch0 = blue, ch1 = green, ch2 = red.
    signal tap_ch0, tap_ch1, tap_ch2 : tmds_signal;
end package;

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_align_pkg.all;

-- Same ports as OutputSERDES: records the character instead of serializing it.
entity tb_hdmi_align_tap is
    generic (CH : natural);
    port (
        D : in tmds_signal;
        rst : in std_logic;
        clk : in std_logic;
        clk_div : in std_logic;
        q : out std_logic
    );
end entity;

architecture spy of tb_hdmi_align_tap is
begin
    g0 : if CH = 0 generate tap_ch0 <= D; end generate;
    g1 : if CH = 1 generate tap_ch1 <= D; end generate;
    g2 : if CH = 2 generate tap_ch2 <= D; end generate;
    q <= D(0);
end architecture;

-- The real HDMI_simple, with only the three serializers swapped for taps.
configuration tb_hdmi_align_cfg of HDMI_simple is
    for structural
        for C_HDMI_Controller : HDMI_Controller
            use entity work.HDMI_Controller(simple);
            for simple
                for po : HDMI_PO
                    use entity work.HDMI_PO(po);
                    for po
                        for GEN_TMDS_SERDES(0)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_align_tap(spy) generic map (CH => 0);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(1)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_align_tap(spy) generic map (CH => 1);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(2)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_align_tap(spy) generic map (CH => 2);
                            end for;
                        end for;
                    end for;
                end for;
            end for;
        end for;
    end for;
end configuration;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_align_pkg.all;

entity tb_hdmi_align is
end entity;

architecture bench of tb_hdmi_align is
    constant T_PIX : time := 13.468 ns;      -- 74.25 MHz pixel clock
    constant WIDTH : natural := 1280;
    constant HEIGHT : natural := 720;
    constant PIXELS_PER_FRAME : natural := WIDTH * HEIGHT;
    constant WORDS_PER_FRAME : natural := PIXELS_PER_FRAME / 2;
    constant FIFO_DEPTH : natural := 256;
    constant MAX_ERRORS_SHOWN : natural := 12;

    signal clk : std_logic := '0';           -- board clock; the MMCM mock passes it through
    signal rst : std_logic := '1';
    signal axi_resetn : std_logic := '0';
    signal pclk : std_logic;                 -- pixel clock coming out of HDMI_simple

    signal r, g, b : std_logic_vector(7 downto 0);
    signal valid, ack : std_logic;
    signal reset_mem, reset_mem_ack : std_logic;

    -- FIFO model <-> HDMI_AXI
    signal f_dout : std_logic_vector(63 downto 0) := (others => '0');
    signal f_rd_en, f_empty, f_valid, f_prog_full : std_logic;
    signal starve : boolean := false;        -- stop refilling the FIFO (underflow test)
    signal f_count : natural := 0;           -- words in the FIFO model
    signal hdmi_reset : boolean := false;    -- the checker asks for an HDMI reset (check 4)

    signal channel_n, channel_p : std_logic_vector(2 downto 0);
    signal clk_p, clk_n, out_en, scl, sda : std_logic;

    signal done : boolean := false;
    signal errors : natural := 0;             -- written by the checker only
    signal fifo_bad_reads : natural := 0;     -- reads of an empty FIFO by HDMI_AXI
    signal fifo_flushes : natural := 0;       -- resets that threw away FIFO data

    -- AXI tie-offs
    signal s_rdata : std_logic_vector(31 downto 0);
    signal m_araddr : std_logic_vector(31 downto 0);

    -- colour of framebuffer pixel number p (p = y*WIDTH + x)
    function pixel_colour(p : natural) return std_logic_vector is
        variable x, y : natural;
    begin
        x := p mod WIDTH;
        y := p / WIDTH;
        return std_logic_vector(to_unsigned(16#800000# + y * 2048 + x, 24));
    end function;

    -- 64-bit FIFO word number w: pixel 2w in bits 31..0, pixel 2w+1 in bits 63..32
    function fifo_word(w : natural) return std_logic_vector is
    begin
        return x"00" & pixel_colour(2 * w + 1) & x"00" & pixel_colour(2 * w);
    end function;

    -- the 4 control-period characters (HDMI 1.4 §5.4.2)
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

    -- TMDS 8b/10b video decoding (HDMI 1.4 §5.4.4.2, the inverse of VideoEncoder)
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

    function hex24(v : std_logic_vector(23 downto 0)) return string is
    begin
        return to_hstring(v);
    end function;

    -- prefix of the messages of check 4 (frames are counted again from 1)
    function phase_tag(phase : natural) return string is
    begin
        if phase = 4 then
            return "after the HDMI reset: ";
        end if;
        return "";
    end function;
begin
    clk <= not clk after T_PIX / 2 when not done;

    stim : process
    begin
        rst <= '1';
        axi_resetn <= '0';
        wait for 300 ns;
        axi_resetn <= '1';
        wait for 207 ns;                      -- release at an arbitrary phase
        rst <= '0';
        -- check 4: HDMI reset in the middle of a frame, when the checker asks
        -- for it; the AXI reset (axi_resetn) is not touched
        wait until hdmi_reset;
        rst <= '1';
        wait for 20 * T_PIX + 5 ns;           -- ~20 pixel clocks, released between two edges
        rst <= '0';
        wait;
    end process;

    dut : configuration work.tb_hdmi_align_cfg
        port map (
            clk => clk,
            rst => rst,
            channel_n => channel_n,
            channel_p => channel_p,
            clk_p => clk_p,
            clk_n => clk_n,
            debug_button_1 => '0',
            debug_button_2 => '0',
            cec => '0',
            hpd => '1',
            out_en => out_en,
            scl => scl,
            sda => sda,
            r => r,
            g => g,
            b => b,
            valid => valid,
            ack => ack,
            out_pixel_clk => pclk,
            reset_mem => reset_mem,
            reset_mem_ack => reset_mem_ack
        );

    axi : entity work.HDMI_AXI
        port map (
            r => r,
            g => g,
            b => b,
            valid => valid,
            ack => ack,
            pixel_clk => pclk,
            debug0 => open, debug1 => open, debug2 => open, debug3 => open, debug4 => open,
            debug5 => open, debug6 => open, debug7 => open, debug8 => open,
            reset_mem => reset_mem,
            reset_mem_ack => reset_mem_ack,
            fifo_prog_full => f_prog_full,
            fifo_valid => f_valid,
            fifo_empty => f_empty,
            fifo_din => open,                 -- the FIFO model is filled by the bench
            fifo_wr_en => open,
            fifo_dout => f_dout,
            fifo_rd_en => f_rd_en,
            s00_axi_aclk => clk,                  -- (AXI side unused: any clock will do)
            s00_axi_aresetn => axi_resetn,
            s00_axi_awaddr => (others => '0'),
            s00_axi_awprot => (others => '0'),
            s00_axi_awvalid => '0',
            s00_axi_awready => open,
            s00_axi_wdata => (others => '0'),
            s00_axi_wstrb => (others => '0'),
            s00_axi_wvalid => '0',
            s00_axi_wready => open,
            s00_axi_bresp => open,
            s00_axi_bvalid => open,
            s00_axi_bready => '0',
            s00_axi_araddr => (others => '0'),
            s00_axi_arprot => (others => '0'),
            s00_axi_arvalid => '0',
            s00_axi_arready => open,
            s00_axi_rdata => s_rdata,
            s00_axi_rresp => open,
            s00_axi_rvalid => open,
            s00_axi_rready => '0',
            m00_axi_aclk => clk,
            m00_axi_aresetn => axi_resetn,
            m00_axi_arid => open,
            m00_axi_araddr => m_araddr,
            m00_axi_arlen => open,
            m00_axi_arsize => open,
            m00_axi_arburst => open,
            m00_axi_arlock => open,
            m00_axi_arcache => open,
            m00_axi_arprot => open,
            m00_axi_arqos => open,
            m00_axi_aruser => open,
            m00_axi_arvalid => open,
            m00_axi_arready => '0',           -- the AXI master is never served
            m00_axi_rid => (others => '0'),
            m00_axi_rdata => (others => '0'),
            m00_axi_rresp => (others => '0'),
            m00_axi_rlast => '0',
            m00_axi_ruser => (others => '0'),
            m00_axi_rvalid => '0',
            m00_axi_rready => open
        );

    -- Standard-mode FIFO model, read side on the pixel clock.  reset_mem flushes it
    -- and restarts the "DDR reader" at the first framebuffer word, like the real
    -- FIFO reset + HDMI_AXI_Master restart.
    fifo_model : process (pclk)
        type mem_t is array (0 to FIFO_DEPTH - 1) of std_logic_vector(63 downto 0);
        variable mem : mem_t;
        variable rd_ptr, wr_ptr, count : natural := 0;
        variable next_word : natural := 0;
        variable bad_reads : natural := 0;
        variable flushes : natural := 0;
    begin
        if rising_edge(pclk) then
            f_valid <= '0';
            if reset_mem = '1' then
                if count > 0 then
                    flushes := flushes + 1;       -- data thrown away (check 4)
                    fifo_flushes <= flushes;
                end if;
                rd_ptr := 0;
                wr_ptr := 0;
                count := 0;
                next_word := 0;
                f_dout <= (others => '0');
            else
                -- read port: the word appears on dout one cycle after rd_en
                if f_rd_en = '1' then
                    if count > 0 then
                        f_dout <= mem(rd_ptr);
                        f_valid <= '1';
                        rd_ptr := (rd_ptr + 1) mod FIFO_DEPTH;
                        count := count - 1;
                    else
                        -- a real fifo_generator ignores this read (underflow)
                        bad_reads := bad_reads + 1;
                        fifo_bad_reads <= bad_reads;
                    end if;
                end if;
                -- write port: the DDR reader keeps the FIFO filled (1 word per cycle max)
                if count < FIFO_DEPTH - 56 and not starve then
                    mem(wr_ptr) := fifo_word(next_word);
                    wr_ptr := (wr_ptr + 1) mod FIFO_DEPTH;
                    count := count + 1;
                    next_word := (next_word + 1) mod WORDS_PER_FRAME;
                end if;
            end if;
            if count = 0 then
                f_empty <= '1';
            else
                f_empty <= '0';
            end if;
            if count >= 120 then
                f_prog_full <= '1';
            else
                f_prog_full <= '0';
            end if;
            f_count <= count;
        end if;
    end process;

    -- HDMI sink model + checker
    sink : process (pclk)
        variable l : line;
        variable in_video : boolean := false;
        variable guard_run : natural := 0;
        variable vsync_seen : boolean := false;
        variable frame : natural := 0;          -- 1 = first frame after reset
        variable vline : integer := -1;          -- video line inside the frame
        variable col : natural := 0;
        variable rgb : std_logic_vector(23 downto 0);
        variable got, want : natural;
        variable err : natural := 0;
        variable checked : natural := 0;
        -- 0 = alignment, 1 = starving, 2 = after starving, 3 = waiting for the
        -- middle of a line to reset the HDMI, 4 = alignment after the reset
        variable phase : natural := 0;
        variable starve_cycles : natural := 0;
        variable last_p : integer := -1;          -- last pixel number shown (underflow phase)
        variable blue_chars : natural := 0;
        variable lines_after : natural := 0;

        procedure fail(msg : string) is
        begin
            err := err + 1;
            if err <= MAX_ERRORS_SHOWN then
                write(l, string'("ERROR: ") & msg);
                writeline(output, l);
            end if;
        end procedure;
    begin
        if rising_edge(pclk) and rst = '0' and not done then
            if is_ctrl(tap_ch0) and is_ctrl(tap_ch1) and is_ctrl(tap_ch2) then
                -- control period
                if in_video then
                    in_video := false;
                    if col /= WIDTH then
                        fail(phase_tag(phase) & "frame " & integer'image(frame) & " line " & integer'image(vline) &
                             ": " & integer'image(col) & " video characters, expected " & integer'image(WIDTH));
                    end if;
                    if phase = 2 then
                        lines_after := lines_after + 1;
                    end if;
                end if;
                guard_run := 0;
                if ctrl_bits(tap_ch0)(1) = '1' then
                    vsync_seen := true;
                end if;
            elsif not in_video and tap_ch0 = "1011001100" and tap_ch1 = "0100110011" and tap_ch2 = "1011001100" then
                -- video leading guard band
                guard_run := guard_run + 1;
                if guard_run = 2 then
                    in_video := true;
                    col := 0;
                    if vsync_seen then
                        if frame >= 1 and vline /= HEIGHT - 1 then
                            fail(phase_tag(phase) & "frame " & integer'image(frame) & " had " & integer'image(vline + 1) &
                                 " video lines, expected " & integer'image(HEIGHT));
                        end if;
                        vsync_seen := false;
                        frame := frame + 1;
                        vline := 0;
                    else
                        vline := vline + 1;
                    end if;
                    if frame = 2 and vline = 1 and phase = 0 then
                        phase := 1;                      -- start starving the FIFO
                        starve <= true;
                        write(l, string'("alignment checked on ") & integer'image(checked) &
                              string'(" pixels; now starving the FIFO"));
                        writeline(output, l);
                    end if;
                    if frame = 2 and vline = 1 and phase = 4 then
                        write(l, string'("after the HDMI reset: alignment checked on ") & integer'image(checked) &
                              string'(" pixels"));
                        writeline(output, l);
                        errors <= err;
                        done <= true;
                    end if;
                end if;
            elsif in_video then
                -- one video pixel: ch2 = red, ch1 = green, ch0 = blue
                rgb := tmds_decode(tap_ch2) & tmds_decode(tap_ch1) & tmds_decode(tap_ch0);
                if phase = 0 or phase = 4 then
                    want := vline * WIDTH + col;
                    if phase = 4 and checked = 0 then
                        write(l, string'("after the HDMI reset: the first video character is 0x") & hex24(rgb) &
                              string'(" (pixel (0,0) is 0x") & hex24(pixel_colour(0)) & string'(")"));
                        writeline(output, l);
                    end if;
                    if rgb /= pixel_colour(want) and err >= MAX_ERRORS_SHOWN then
                        err := err + 1;                  -- (do not build messages nobody reads)
                    elsif rgb /= pixel_colour(want) then
                        if rgb(23) = '1' then
                            got := to_integer(unsigned(rgb(20 downto 11))) * WIDTH + to_integer(unsigned(rgb(10 downto 0)));
                            fail(phase_tag(phase) & "frame " & integer'image(frame) & " line " & integer'image(vline) &
                                 " column " & integer'image(col) & " shows pixel (x=" &
                                 integer'image(got mod WIDTH) & ", y=" & integer'image(got / WIDTH) &
                                 "), expected (x=" & integer'image(col) & ", y=" & integer'image(vline) & ")");
                        else
                            fail(phase_tag(phase) & "frame " & integer'image(frame) & " line " & integer'image(vline) &
                                 " column " & integer'image(col) & " shows colour 0x" & hex24(rgb) &
                                 ", not a framebuffer pixel; expected (x=" & integer'image(col) &
                                 ", y=" & integer'image(vline) & ")");
                        end if;
                    end if;
                    checked := checked + 1;
                    last_p := want;
                else
                    -- underflow phase: blue = "no data yet"; real pixels must follow each other
                    if rgb = x"0000FF" then
                        blue_chars := blue_chars + 1;
                    elsif rgb(23) = '1' then
                        got := to_integer(unsigned(rgb(20 downto 11))) * WIDTH + to_integer(unsigned(rgb(10 downto 0)));
                        if got /= (last_p + 1) mod PIXELS_PER_FRAME and err >= MAX_ERRORS_SHOWN then
                            err := err + 1;
                        elsif got /= (last_p + 1) mod PIXELS_PER_FRAME then
                            fail("after the FIFO ran dry: pixel " & integer'image(got) & " follows pixel " &
                                 integer'image(last_p) & " (lost or repeated pixels)");
                        end if;
                        last_p := got;
                    else
                        fail("after the FIFO ran dry: unexpected colour 0x" & hex24(rgb));
                    end if;
                end if;
                col := col + 1;
            end if;

            -- starve for ~2.5 lines, then let the FIFO refill
            if phase = 1 then
                starve_cycles := starve_cycles + 1;
                if starve_cycles = 4000 then
                    starve <= false;
                    phase := 2;
                end if;
            end if;

            if phase = 2 and lines_after = 4 then
                write(l, string'("underflow phase: ") & integer'image(blue_chars) &
                      string'(" blue characters while the FIFO was empty"));
                writeline(output, l);
                if blue_chars = 0 then
                    fail("the FIFO never ran dry: the underflow test did not test anything");
                end if;
                phase := 3;
            end if;

            -- check 4: reset the HDMI in the middle of the next video line, while
            -- the FIFO holds data and HDMI_AXI holds a prefetched word (valid)
            if phase = 3 and in_video and col = WIDTH / 2 then
                write(l, string'("now resetting the HDMI in the middle of a line (FIFO: ") &
                      integer'image(f_count) & string'(" words, valid = ") & std_logic'image(valid) &
                      string'(")"));
                writeline(output, l);
                if f_count = 0 or valid /= '1' then
                    fail("no data in the FIFO or in HDMI_AXI at the HDMI reset: check 4 would not test anything");
                end if;
                hdmi_reset <= true;
                phase := 4;
                -- the video restarts with a new frame: forget the current one
                in_video := false;
                guard_run := 0;
                vsync_seen := false;
                frame := 0;
                vline := -1;
                checked := 0;
            end if;
        end if;
    end process;

    finish : process
        variable l : line;
    begin
        wait until done for 60 ms;
        if not done then
            report "TIMEOUT: the checks did not complete (no video?)" severity failure;
        end if;
        assert fifo_bad_reads = 0
            report "HDMI_AXI read the FIFO " & integer'image(fifo_bad_reads) &
                   " time(s) while it was empty (underflow read)" severity failure;
        assert fifo_flushes >= 1
            report "the HDMI reset never flushed a FIFO holding data: check 4 did not test anything"
            severity failure;
        assert errors = 0
            report "tb_hdmi_align: " & integer'image(errors) & " error(s)" severity failure;
        write(l, string'("tb_hdmi_align: PASS"));
        writeline(output, l);
        std.env.finish;
    end process;
end architecture;
