-- =============================================================================
-- sync_debounce: brings asynchronous board inputs (push buttons, switches)
-- into the clk domain.
--
--  1. Synchronizer: two flip-flops in series. A signal that changes at a random
--     time relative to clk can leave the first flip-flop metastable (neither 0
--     nor 1) for a short while; the second one gives it a full clock period to
--     settle before any logic sees it (course spec 5.4: every external signal
--     goes through flip-flops before use).
--  2. Debounce (when DEBOUNCE_CYCLES > 0): a mechanical contact bounces for a
--     few ms when pressed or released. An output bit only changes once its
--     synchronized input has held the new value for DEBOUNCE_CYCLES cycles in a
--     row; any bounce back restarts the count. So a bouncing press gives one
--     clean edge, and a glitch shorter than DEBOUNCE_CYCLES gives none.
--
-- Latency: 2 cycles (synchronizer only), or DEBOUNCE_CYCLES + 2 cycles.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity sync_debounce is
    generic (
        WIDTH           : positive := 1 ;
        -- Debounce time in clk cycles; 0 = synchronizer only
        DEBOUNCE_CYCLES : natural  := 0
    );
    port (
        clk  : in  std_logic ;
        rst  : in  std_logic ;  -- synchronous, active high (debounce part only)
        din  : in  std_logic_vector(WIDTH-1 downto 0) ;  -- asynchronous inputs
        dout : out std_logic_vector(WIDTH-1 downto 0)    -- clean, in clk domain
    );
end entity;

architecture RTL of sync_debounce is
    -- Synchronizer flip-flops. No reset on purpose: nothing should sit between
    -- them. ASYNC_REG tells Vivado they form a synchronizer: it places them
    -- next to each other and never optimizes them away.
    signal meta_q, sync_q : std_logic_vector(WIDTH-1 downto 0) := (others => '0');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of meta_q : signal is "TRUE";
    attribute ASYNC_REG of sync_q : signal is "TRUE";

    -- Debounce state: accepted level and, per bit, how long the input has
    -- disagreed with it.
    type count_array is array (0 to WIDTH-1) of natural range 0 to DEBOUNCE_CYCLES;
    signal stable_q : std_logic_vector(WIDTH-1 downto 0) := (others => '0');
    signal count_q  : count_array := (others => 0);
begin

    synchronizer: process (clk)
    begin
        if rising_edge(clk) then
            meta_q <= din;
            sync_q <= meta_q;
        end if;
    end process synchronizer;

    no_debounce: if DEBOUNCE_CYCLES = 0 generate
        dout <= sync_q;
    end generate;

    with_debounce: if DEBOUNCE_CYCLES > 0 generate
        debounce: process (clk)
        begin
            if rising_edge(clk) then
                if rst = '1' then
                    stable_q <= (others => '0');
                    count_q  <= (others => 0);
                else
                    for i in 0 to WIDTH-1 loop
                        if sync_q(i) = stable_q(i) then
                            -- input agrees with the output: nothing to do
                            count_q(i) <= 0;
                        elsif count_q(i) = DEBOUNCE_CYCLES - 1 then
                            -- new level held long enough: accept it
                            stable_q(i) <= sync_q(i);
                            count_q(i)  <= 0;
                        else
                            count_q(i) <= count_q(i) + 1;
                        end if;
                    end loop;
                end if;
            end if;
        end process debounce;

        dout <= stable_q;
    end generate;

end architecture;
