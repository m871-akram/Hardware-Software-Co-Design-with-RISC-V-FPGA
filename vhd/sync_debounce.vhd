-- Brings asynchronous board inputs into the clk domain (course §5.4): two
-- flip-flops, then, if DEBOUNCE_CYCLES > 0, a debounce: an output bit changes
-- once its input has held the new value for DEBOUNCE_CYCLES cycles in a row.
-- Latency: 2 cycles, plus DEBOUNCE_CYCLES.
library ieee;
use ieee.std_logic_1164.all;

entity sync_debounce is
    generic (
        WIDTH           : positive := 1 ;
        -- 0 = synchronizer only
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
    -- No reset: nothing may sit between the two flip-flops. ASYNC_REG makes Vivado
    -- place them together and never optimize them away.
    signal meta_q, sync_q : std_logic_vector(WIDTH-1 downto 0) := (others => '0');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of meta_q : signal is "TRUE";
    attribute ASYNC_REG of sync_q : signal is "TRUE";

    -- Accepted level and, per bit, for how long the input has disagreed with it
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
                            count_q(i) <= 0;
                        elsif count_q(i) = DEBOUNCE_CYCLES - 1 then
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
