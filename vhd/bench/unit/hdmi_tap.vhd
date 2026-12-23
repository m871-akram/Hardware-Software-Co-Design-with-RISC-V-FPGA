-- For the HDMI benches: HDMI_simple with its three serializers swapped for taps that
-- copy the 10-bit characters to hdmi_tap_pkg, and the functions to read them.

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;

package hdmi_tap_pkg is
    -- 10-bit characters handed to the serializers: ch0 = blue, ch1 = green, ch2 = red
    signal tap_ch0, tap_ch1, tap_ch2 : tmds_signal;

    -- the 4 control-period characters (HDMI 1.4 §5.4.2)
    function is_ctrl(q : tmds_signal) return boolean;
    -- (C1, C0) carried by a control character; on channel 0 that is (VSYNC, HSYNC)
    function ctrl_bits(q : tmds_signal) return std_logic_vector;
    -- TMDS 8b/10b video decoding (HDMI 1.4 §5.4.4.2, the inverse of VideoEncoder)
    function tmds_decode(q : tmds_signal) return std_logic_vector;
end package;

package body hdmi_tap_pkg is
    function is_ctrl(q : tmds_signal) return boolean is
    begin
        return q = "1101010100" or q = "0010101011" or q = "0101010100" or q = "1010101011";
    end function;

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
end package body;

library ieee;
use ieee.std_logic_1164.all;
use work.HDMI_pkg.all;
use work.hdmi_tap_pkg.all;

-- Same ports as OutputSERDES: records the character instead of serializing it.
entity hdmi_tap is
    generic (CH : natural);
    port (
        D : in tmds_signal;
        rst : in std_logic;
        clk : in std_logic;
        clk_div : in std_logic;
        q : out std_logic
    );
end entity;

architecture spy of hdmi_tap is
begin
    g0 : if CH = 0 generate tap_ch0 <= D; end generate;
    g1 : if CH = 1 generate tap_ch1 <= D; end generate;
    g2 : if CH = 2 generate tap_ch2 <= D; end generate;
    q <= D(0);
end architecture;

-- The real HDMI_simple, with only the three serializers swapped for taps.
configuration hdmi_tap_cfg of HDMI_simple is
    for structural
        for C_HDMI_Controller : HDMI_Controller
            use entity work.HDMI_Controller(simple);
            for simple
                for po : HDMI_PO
                    use entity work.HDMI_PO(po);
                    for po
                        for GEN_TMDS_SERDES(0)
                            for serializer_0 : OutputSERDES
                                use entity work.hdmi_tap(spy) generic map (CH => 0);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(1)
                            for serializer_0 : OutputSERDES
                                use entity work.hdmi_tap(spy) generic map (CH => 1);
                            end for;
                        end for;
                        for GEN_TMDS_SERDES(2)
                            for serializer_0 : OutputSERDES
                                use entity work.hdmi_tap(spy) generic map (CH => 2);
                            end for;
                        end for;
                    end for;
                end for;
            end for;
        end for;
    end for;
end configuration;
