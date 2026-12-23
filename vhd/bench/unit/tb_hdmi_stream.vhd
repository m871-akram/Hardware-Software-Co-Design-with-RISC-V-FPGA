-- deps: vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
--
-- tb_hdmi_stream: is the encoded HDMI stream well formed?  (HDMI 1.4 §5.2)
--
-- The REAL HDMI_simple runs in 1280x720p60 (VIC 4).  The three serializers inside
-- HDMI_PO are replaced (configuration below) by taps that record the 10-bit TMDS
-- characters, and an HDMI "sink" model parses them like a receiver would:
--
--   control period: 4 control characters; ch0 carries (VSYNC, HSYNC), ch1/ch2 carry CTL0..3
--   preamble:       8 IDENTICAL control characters, CTL = 1000 before video,
--                   CTL = 1010 before a data island (CTL0 first)
--   video period:   2 guard-band characters, then 1280 TMDS pixels
--   data island:    2 guard-band characters, one 32-character packet (TERC4), 2 guard-band characters
--
-- Checks (each category is counted separately in the final summary):
--   PREAMBLE  : every video period and every data island is preceded by exactly
--               8 identical preamble characters with the right CTL value;
--   ISLAND    : guard bands are exactly 2 characters, the packet is 32 TERC4
--               characters, ch0 bit 3 is 0 on packet character 0 only (so the 32
--               characters go out in order), HSYNC/VSYNC stay consistent;
--   INFOFRAME : the packet is the AVI InfoFrame of the default HDMI_AVI record:
--               header HB0..HB2 = 82 02 0D sent in that order, then the header ECC;
--               PB0 = checksum (all bytes sum to 0 mod 256); PB1..PB13 as expected;
--               every ECC byte makes a valid BCH codeword (checked by GF(2) division
--               by g(x) = x^8 + x^7 + x^6 + 1, independent of the encoder's LFSR) and
--               equals the value from an independent Python model
--               (header E4, subpackets BF 17 00 00);
--   TIMING    : the "no collateral change" check.  Positions are pinned to what the
--               design produced BEFORE the fixes: 1280 active / 1650 total characters
--               per line, HSYNC 40 wide, 720 active / 750 total lines, VSYNC 5 lines,
--               AVI data island at the start of vertical blanking.
--               Note: the horizontal porches are 109 (front) and 221 (back) characters,
--               not CEA-861's 110 / 220: HSYNC/VSYNC leave HDMI_PO one character ahead
--               of the data they belong to.  This one-character lead is older than these
--               fixes and is deliberately kept here; it does not affect DE-based sinks.

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;

package tb_hdmi_stream_pkg is
    -- 10-bit characters handed to the serializers: ch0 = blue, ch1 = green, ch2 = red.
    signal tap_ch0, tap_ch1, tap_ch2 : tmds_signal;
end package;

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;
use work.tb_hdmi_stream_pkg.all;

-- Same ports as OutputSERDES: records the character instead of serializing it.
entity tb_hdmi_stream_tap is
    generic (CH : natural);
    port (
        D : in tmds_signal;
        rst : in std_logic;
        clk : in std_logic;
        clk_div : in std_logic;
        q : out std_logic
    );
end entity;

architecture spy of tb_hdmi_stream_tap is
begin
    g0 : if CH = 0 generate tap_ch0 <= D; end generate;
    g1 : if CH = 1 generate tap_ch1 <= D; end generate;
    g2 : if CH = 2 generate tap_ch2 <= D; end generate;
    q <= D(0);
end architecture;

-- The real HDMI_simple, with only the three serializers swapped for taps.
configuration tb_hdmi_stream_cfg of HDMI_simple is
    for structural
        for C_HDMI_Controller : HDMI_Controller
            use entity work.HDMI_Controller(simple);
            for simple
                for po : HDMI_PO
                    use entity work.HDMI_PO(po);
                    for po
                        for GEN_TMDS_SERDES(0)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_stream_tap(spy) generic map (CH => 0);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(1)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_stream_tap(spy) generic map (CH => 1);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(2)
                            for serializer_0 : OutputSERDES
                                use entity work.tb_hdmi_stream_tap(spy) generic map (CH => 2);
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
use work.tb_hdmi_stream_pkg.all;

entity tb_hdmi_stream is
end entity;

architecture bench of tb_hdmi_stream is
    constant T_PIX : time := 13.468 ns;      -- 74.25 MHz pixel clock

    -- Expected stream structure (VIC 4, as produced before the fixes)
    constant H_ACTIVE : natural := 1280;
    constant H_TOTAL : natural := 1650;
    constant H_SYNC : natural := 40;
    -- TODO: known, pre-existing one-character sync lead.  cmd.hsync/vsync go to
    -- the encoders without the 1-cycle delay that data_type_q and ctl_q get in
    -- HDMI_PO, so HSYNC/VSYNC lead the data by one character: hence 109/221
    -- here instead of CEA-861's 110/220 for 720p60.  A future fix registers
    -- hsync/vsync next to ctl_q in HDMI_PO; then H_FP = 110 and H_BP = 220, and
    -- the vertical counts move by one too: V_FP_CHARS = 5 * H_TOTAL + 1 and
    -- V_BP_CHARS = 20 * H_TOTAL + 370 (checked by running this bench with that
    -- change applied).
    constant H_FP : natural := 109;          -- CEA-861: 110 (see header note)
    constant H_BP : natural := 221;          -- CEA-861: 220 (counted up to the first video character)
    constant V_ACTIVE : natural := 720;
    constant V_TOTAL : natural := 750;
    constant V_SYNC_CHARS : natural := 5 * H_TOTAL;           -- VSYNC: 5 lines
    constant V_FP_CHARS : natural := 5 * H_TOTAL;             -- last video character -> VSYNC rises
    constant V_BP_CHARS : natural := 20 * H_TOTAL + 371;      -- VSYNC falls -> first video character
    constant ISLAND_OFFSET : natural := 371;                  -- last video character -> first packet character

    -- Expected AVI InfoFrame (default HDMI_AVI record, independent Python model)
    type byte_array is array (natural range <>) of std_logic_vector(7 downto 0);
    constant EXP_HB : byte_array(0 to 3) := (x"82", x"02", x"0D", x"E4");
    constant EXP_PB : byte_array(0 to 27) := (
        x"2C", x"1C", x"28", x"00", x"04", x"00", x"1E", x"00", x"EF", x"02", x"72", x"01", x"73", x"06",
        others => x"00");
    constant EXP_SP_ECC : byte_array(0 to 3) := (x"BF", x"17", x"00", x"00");

    constant MAX_ERRORS_SHOWN : natural := 40;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal pclk : std_logic;
    signal r, g, b : std_logic_vector(7 downto 0);
    signal ack, reset_mem : std_logic;
    signal channel_n, channel_p : std_logic_vector(2 downto 0);
    signal clk_p, clk_n, out_en, scl, sda : std_logic;
    signal done : boolean := false;

    -- the 4 control-period characters (HDMI 1.4 §5.4.2)
    function is_ctrl(q : tmds_signal) return boolean is
    begin
        return q = "1101010100" or q = "0010101011" or q = "0101010100" or q = "1010101011";
    end function;

    -- (C1, C0) of a control character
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

    -- TERC4 decoding table (HDMI 1.4 §5.4.3); "XXXX" if q is not a TERC4 character
    function terc4(q : tmds_signal) return std_logic_vector is
        variable d : std_logic_vector(3 downto 0);
    begin
        case q is
            when "1010011100" => d := "0000";
            when "1001100011" => d := "0001";
            when "1011100100" => d := "0010";
            when "1011100010" => d := "0011";
            when "0101110001" => d := "0100";
            when "0100011110" => d := "0101";
            when "0110001110" => d := "0110";
            when "0100111100" => d := "0111";
            when "1011001100" => d := "1000";
            when "0100111001" => d := "1001";
            when "0110011100" => d := "1010";
            when "1011000110" => d := "1011";
            when "1010001110" => d := "1100";
            when "1001110001" => d := "1101";
            when "0101100011" => d := "1110";
            when "1011000011" => d := "1111";
            when others => d := "XXXX";
        end case;
        return d;
    end function;

    function is_terc4(q : tmds_signal) return boolean is
    begin
        return terc4(q) /= "XXXX";
    end function;

    -- Remainder of the transmitted bit string divided by g(x) = x^8 + x^7 + x^6 + 1,
    -- first transmitted bit = highest degree.  A valid BCH codeword gives 0.
    function bch_remainder(bits : std_logic_vector) return std_logic_vector is
        variable rem8 : std_logic_vector(7 downto 0) := (others => '0');
        variable top : std_logic;
    begin
        for i in bits'low to bits'high loop       -- bits(bits'low) was sent first
            top := rem8(7);
            rem8 := rem8(6 downto 0) & bits(i);
            if top = '1' then
                rem8 := rem8 xor "11000001";
            end if;
        end loop;
        return rem8;
    end function;

    function hex(v : std_logic_vector) return string is
    begin
        return to_hstring(v);
    end function;
begin
    clk <= not clk after T_PIX / 2 when not done;

    stim : process
    begin
        wait for 507 ns;                      -- MMCM mock locks at 100 ns; release at an arbitrary phase
        rst <= '0';
        wait;
    end process;

    dut : configuration work.tb_hdmi_stream_cfg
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
            valid => '1',
            ack => ack,
            out_pixel_clk => pclk,
            reset_mem => reset_mem,
            reset_mem_ack => '1'
        );

    -- pixel source: a constant colour (pixel content is tb_hdmi_align's job; a
    -- constant keeps this full-frame run fast)
    r <= x"5A";
    g <= x"A5";
    b <= x"3C";

    sink : process (pclk)
        type state_t is (S_CTRL, S_VGUARD, S_VIDEO, S_DGUARD_LEAD, S_PACKET, S_DGUARD_TRAIL);
        type sp_array is array (0 to 3) of std_logic_vector(0 to 63);
        constant C_PRE : natural := 0;
        constant C_ISL : natural := 1;
        constant C_INF : natural := 2;
        constant C_TIM : natural := 3;
        type count_array is array (C_PRE to C_TIM) of natural;
        variable errs : count_array := (others => 0);
        variable shown : natural := 0;
        variable l : line;

        variable st : state_t := S_CTRL;
        variable n : natural := 0;                    -- character number
        variable is_c, is_vg, is_dg, is_t : boolean;
        variable t0, t1, t2 : std_logic_vector(3 downto 0);
        variable ctl, run_ctl : std_logic_vector(3 downto 0) := "0000";   -- CTL3 CTL2 CTL1 CTL0
        variable run : natural := 0;
        variable h, v, prev_h, prev_v : std_logic := '0';
        variable gcount, vcount, pcount : natural := 0;

        -- timing
        variable last_vid : integer := -1;            -- last video character
        variable vstart, prev_vstart, frame_start : integer := -1;
        variable hrise, hfall, vrise, vfall : integer := -1;
        variable frame : natural := 0;                -- 1 = first frame after reset
        variable vline : integer := -1;
        variable vsync_seen : boolean := false;
        variable frame_ended : boolean := false;      -- a frame ended, its data island not seen yet

        -- packet
        variable hdr : std_logic_vector(0 to 31);    -- header bit k = ch0 bit 2 of character k
        variable sp : sp_array;                       -- subpacket s bit m
        variable hb : byte_array(0 to 3);
        variable pb : byte_array(0 to 27);
        variable ecc : byte_array(0 to 3);
        variable sum : unsigned(7 downto 0);

        -- coverage
        variable n_vpre, n_dpre, n_islands, n_lines, n_hsync : natural := 0;

        procedure fail(cat : natural; msg : string) is
        begin
            errs(cat) := errs(cat) + 1;
            if shown < MAX_ERRORS_SHOWN then
                shown := shown + 1;
                write(l, string'("ERROR @char ") & integer'image(n) & ": " & msg);
                writeline(output, l);
            end if;
        end procedure;

        procedure check_preamble(expected : std_logic_vector(3 downto 0); what : string) is
        begin
            if run_ctl /= expected or run /= 8 then
                fail(C_PRE, what & " preamble: " & integer'image(run) & " character(s) with CTL3..0=" &
                     to_string(run_ctl) & " before the guard band, expected exactly 8 with CTL3..0=" &
                     to_string(expected));
            end if;
        end procedure;

        procedure analyse_packet is
        begin
            for i in 0 to 3 loop
                for j in 0 to 7 loop
                    hb(i)(j) := hdr(8 * i + j);
                end loop;
            end loop;
            for s in 0 to 3 loop
                for i in 0 to 6 loop
                    for j in 0 to 7 loop
                        pb(7 * s + i)(j) := sp(s)(8 * i + j);
                    end loop;
                end loop;
                for j in 0 to 7 loop
                    ecc(s)(j) := sp(s)(56 + j);
                end loop;
            end loop;
            -- header: HB0, HB1, HB2 in that order, then its ECC
            for i in 0 to 2 loop
                if hb(i) /= EXP_HB(i) then
                    fail(C_INF, "header byte HB" & integer'image(i) & " = 0x" & hex(hb(i)) &
                         ", expected 0x" & hex(EXP_HB(i)) & "  (received HB0..3 = " & hex(hb(0)) &
                         " " & hex(hb(1)) & " " & hex(hb(2)) & " " & hex(hb(3)) & ")");
                end if;
            end loop;
            if bch_remainder(hdr) /= x"00" then
                fail(C_INF, "header + ECC is not a valid BCH(32,24) codeword (ECC sent: 0x" & hex(hb(3)) & ")");
            end if;
            if hb(3) /= EXP_HB(3) then
                fail(C_INF, "header ECC = 0x" & hex(hb(3)) & ", expected 0x" & hex(EXP_HB(3)));
            end if;
            -- payload
            sum := (others => '0');
            for i in 0 to 2 loop
                sum := sum + unsigned(hb(i));
            end loop;
            for i in 0 to 27 loop
                sum := sum + unsigned(pb(i));
                if pb(i) /= EXP_PB(i) then
                    fail(C_INF, "PB" & integer'image(i) & " = 0x" & hex(pb(i)) & ", expected 0x" & hex(EXP_PB(i)));
                end if;
            end loop;
            if sum /= 0 then
                fail(C_INF, "checksum wrong: HB0..HB2 + PB0..PB27 = 0x" & hex(std_logic_vector(sum)) &
                     " mod 256, must be 0x00");
            end if;
            for s in 0 to 3 loop
                if bch_remainder(sp(s)) /= x"00" then
                    fail(C_INF, "subpacket " & integer'image(s) & " is not a valid BCH(64,56) codeword (ECC sent: 0x" &
                         hex(ecc(s)) & ")");
                end if;
                if ecc(s) /= EXP_SP_ECC(s) then
                    fail(C_INF, "subpacket " & integer'image(s) & " ECC = 0x" & hex(ecc(s)) &
                         ", expected 0x" & hex(EXP_SP_ECC(s)));
                end if;
            end loop;
            n_islands := n_islands + 1;
        end procedure;

        procedure control_char is                     -- bookkeeping for one control-period character
        begin
            ctl := ctrl_bits(tap_ch2) & ctrl_bits(tap_ch1);
            if ctl = run_ctl then
                run := run + 1;
            else
                run_ctl := ctl;
                run := 1;
            end if;
            v := ctrl_bits(tap_ch0)(1);
            h := ctrl_bits(tap_ch0)(0);
            if h = '1' and prev_h = '0' then
                hrise := n;
                if last_vid >= 0 and n - last_vid < H_TOTAL then
                    if n - last_vid - 1 /= H_FP then
                        fail(C_TIM, "horizontal front porch = " & integer'image(n - last_vid - 1) &
                             ", expected " & integer'image(H_FP));
                    end if;
                end if;
            end if;
            if h = '0' and prev_h = '1' then
                hfall := n;
                n_hsync := n_hsync + 1;
                if hfall - hrise /= H_SYNC then
                    fail(C_TIM, "HSYNC width = " & integer'image(hfall - hrise) & ", expected " & integer'image(H_SYNC));
                end if;
            end if;
            if v = '1' and prev_v = '0' then
                vrise := n;
                vsync_seen := true;
                if frame >= 1 and vrise - last_vid /= V_FP_CHARS then
                    fail(C_TIM, "last video character -> VSYNC = " & integer'image(vrise - last_vid) &
                         " characters, expected " & integer'image(V_FP_CHARS));
                end if;
            end if;
            if v = '0' and prev_v = '1' then
                vfall := n;
                if vfall - vrise /= V_SYNC_CHARS then
                    fail(C_TIM, "VSYNC width = " & integer'image(vfall - vrise) & " characters, expected " &
                         integer'image(V_SYNC_CHARS));
                end if;
            end if;
            prev_h := h;
            prev_v := v;
        end procedure;

        procedure sync_bits_in_island(t : std_logic_vector(3 downto 0)) is
        begin
            if t(0) /= prev_h or t(1) /= prev_v then
                fail(C_ISL, "HSYNC/VSYNC inside the data island differ from the control period around it");
            end if;
        end procedure;

        procedure video_start is
        begin
            vstart := n;
            n_lines := n_lines + 1;
            if vsync_seen then
                if frame >= 1 then
                    if vline /= V_ACTIVE - 1 then
                        fail(C_TIM, "frame " & integer'image(frame) & " had " & integer'image(vline + 1) &
                             " video lines, expected " & integer'image(V_ACTIVE));
                    end if;
                    if vstart - frame_start /= V_TOTAL * H_TOTAL then
                        fail(C_TIM, "frame period = " & integer'image(vstart - frame_start) &
                             " characters, expected " & integer'image(V_TOTAL * H_TOTAL));
                    end if;
                    if vstart - vfall /= V_BP_CHARS then
                        fail(C_TIM, "VSYNC end -> first video character = " & integer'image(vstart - vfall) &
                             ", expected " & integer'image(V_BP_CHARS));
                    end if;
                end if;
                vsync_seen := false;
                frame := frame + 1;
                vline := 0;
                frame_start := vstart;
            else
                vline := vline + 1;
                if vstart - prev_vstart /= H_TOTAL then
                    fail(C_TIM, "line period = " & integer'image(vstart - prev_vstart) & ", expected " &
                         integer'image(H_TOTAL));
                end if;
            end if;
            if vstart - hfall /= H_BP then
                fail(C_TIM, "HSYNC end -> first video character (back porch) = " & integer'image(vstart - hfall) &
                     ", expected " & integer'image(H_BP));
            end if;
            prev_vstart := vstart;
        end procedure;
        procedure finish_run is
        begin
            write(l, string'("checked: ") & integer'image(n_vpre) & " video preambles, " &
                  integer'image(n_dpre) & " data-island preambles, " & integer'image(n_islands) &
                  " AVI InfoFrames, " & integer'image(n_lines) & " video lines, " &
                  integer'image(n_hsync) & " HSYNC pulses, " & integer'image(frame) & " frame starts");
            writeline(output, l);
            write(l, string'("errors: PREAMBLE=") & integer'image(errs(C_PRE)) &
                  " ISLAND=" & integer'image(errs(C_ISL)) & " INFOFRAME=" & integer'image(errs(C_INF)) &
                  " TIMING=" & integer'image(errs(C_TIM)));
            writeline(output, l);
            -- the bench must really have looked at a full frame and two data islands
            assert n_lines >= V_ACTIVE + 1 and n_islands >= 2 and n_dpre >= 2 and n_vpre >= V_ACTIVE + 1
                report "tb_hdmi_stream: not enough of the stream was checked" severity failure;
            assert errs(C_PRE) + errs(C_ISL) + errs(C_INF) + errs(C_TIM) = 0
                report "tb_hdmi_stream: stream errors (see above)" severity failure;
            write(l, string'("tb_hdmi_stream: PASS"));
            writeline(output, l);
            std.env.finish;
        end procedure;
    begin
        if rising_edge(pclk) and rst = '0' and not done then
            n := n + 1;
            is_c := is_ctrl(tap_ch0) and is_ctrl(tap_ch1) and is_ctrl(tap_ch2);
            is_vg := tap_ch0 = "1011001100" and tap_ch1 = "0100110011" and tap_ch2 = "1011001100";
            is_dg := tap_ch1 = "0100110011" and tap_ch2 = "0100110011" and is_terc4(tap_ch0)
                     and terc4(tap_ch0)(3 downto 2) = "11";
            is_t := is_terc4(tap_ch0) and is_terc4(tap_ch1) and is_terc4(tap_ch2);

            case st is
                when S_CTRL =>
                    if is_c then
                        control_char;
                    elsif is_vg then
                        check_preamble("0001", "video");
                        n_vpre := n_vpre + 1;
                        st := S_VGUARD;
                        gcount := 1;
                    elsif is_dg then
                        check_preamble("0101", "data island");
                        n_dpre := n_dpre + 1;
                        sync_bits_in_island(terc4(tap_ch0));
                        st := S_DGUARD_LEAD;
                        gcount := 1;
                    else
                        fail(C_ISL, "character that is neither control nor guard band in a control period");
                    end if;

                when S_VGUARD =>
                    if is_vg and gcount = 1 then
                        gcount := 2;
                    elsif is_vg then
                        fail(C_TIM, "more than 2 video guard-band characters");
                    elsif gcount /= 2 then
                        fail(C_TIM, "video guard band is " & integer'image(gcount) & " character(s), expected 2");
                        st := S_CTRL;
                    elsif is_c then
                        fail(C_TIM, "empty video period");
                        st := S_CTRL;
                        control_char;
                    else
                        st := S_VIDEO;
                        vcount := 1;
                        video_start;
                    end if;

                when S_VIDEO =>
                    if is_c then                              -- the video period is over
                        last_vid := n - 1;
                        if vcount /= H_ACTIVE then
                            fail(C_TIM, "video period of " & integer'image(vcount) & " characters, expected " &
                                 integer'image(H_ACTIVE));
                        end if;
                        if frame >= 1 and vline = V_ACTIVE - 1 then
                            frame_ended := true;
                        end if;
                        st := S_CTRL;
                        run := 0;
                        control_char;
                        if frame = 2 then                     -- frame 1 and the start of frame 2 checked
                            done <= true;
                            finish_run;
                        end if;
                    else
                        vcount := vcount + 1;
                    end if;

                when S_DGUARD_LEAD =>
                    if is_dg and gcount = 1 then
                        sync_bits_in_island(terc4(tap_ch0));
                        gcount := 2;
                    elsif is_dg then
                        fail(C_ISL, "leading data-island guard band longer than 2 characters");
                    elsif gcount /= 2 or not is_t then
                        fail(C_ISL, "leading data-island guard band is not followed by a TERC4 packet");
                        st := S_CTRL;
                        run := 0;
                    else
                        st := S_PACKET;
                        pcount := 0;
                        if frame_ended then
                            if n - last_vid /= ISLAND_OFFSET then
                                fail(C_TIM, "last video character -> first packet character = " &
                                     integer'image(n - last_vid) & ", expected " & integer'image(ISLAND_OFFSET));
                            end if;
                            frame_ended := false;
                        end if;
                    end if;
                    if st = S_PACKET then                     -- first packet character
                        t0 := terc4(tap_ch0);
                        t1 := terc4(tap_ch1);
                        t2 := terc4(tap_ch2);
                        if t0(3) /= '0' then
                            fail(C_ISL, "packet character 0 has ch0 bit 3 = 1 (must be 0 on the FIRST character only)");
                        end if;
                        sync_bits_in_island(t0);
                        hdr(0) := t0(2);
                        for s in 0 to 3 loop
                            sp(s)(0) := t1(s);
                            sp(s)(1) := t2(s);
                        end loop;
                        pcount := 1;
                    end if;

                when S_PACKET =>
                    if pcount < 32 then
                        if not is_t then
                            fail(C_ISL, "packet character " & integer'image(pcount) & " is not TERC4");
                            st := S_CTRL;
                            run := 0;
                        else
                            t0 := terc4(tap_ch0);
                            t1 := terc4(tap_ch1);
                            t2 := terc4(tap_ch2);
                            if t0(3) /= '1' then
                                fail(C_ISL, "packet character " & integer'image(pcount) &
                                     " has ch0 bit 3 = 0 (only character 0 may)");
                            end if;
                            sync_bits_in_island(t0);
                            hdr(pcount) := t0(2);
                            for s in 0 to 3 loop
                                sp(s)(2 * pcount) := t1(s);
                                sp(s)(2 * pcount + 1) := t2(s);
                            end loop;
                            pcount := pcount + 1;
                        end if;
                    elsif is_dg then                          -- 32 characters received: trailing guard band
                        sync_bits_in_island(terc4(tap_ch0));
                        analyse_packet;
                        st := S_DGUARD_TRAIL;
                        gcount := 1;
                    else
                        fail(C_ISL, "the 32-character packet is not followed by a guard band");
                        st := S_CTRL;
                        run := 0;
                    end if;

                when S_DGUARD_TRAIL =>
                    if is_dg and gcount = 1 then
                        sync_bits_in_island(terc4(tap_ch0));
                        gcount := 2;
                    elsif is_dg then
                        fail(C_ISL, "trailing data-island guard band longer than 2 characters");
                    else
                        if gcount /= 2 then
                            fail(C_ISL, "trailing data-island guard band is not 2 characters");
                        end if;
                        if not is_c then
                            fail(C_ISL, "data island not followed by a control period");
                        end if;
                        st := S_CTRL;
                        run := 0;
                        if is_c then
                            control_char;
                        end if;
                    end if;
            end case;
        end if;

    end process;

    watchdog : process
    begin
        wait for 40 ms;
        report "TIMEOUT: frame 2 never started (no video?)" severity failure;
        wait;
    end process;
end architecture;
