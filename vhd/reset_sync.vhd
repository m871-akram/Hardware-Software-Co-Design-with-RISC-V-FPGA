-- Reset synchronizer: rst_out is set at once by rst_in, even with no clock, and
-- released on a clk edge, STAGES edges after rst_in falls, so that every
-- flip-flop of the design leaves reset in the same cycle. 16 stages because AMD
-- asks for at least 16 aclk cycles of reset on AXI IP (PG247, "Resets").
library ieee;
use ieee.std_logic_1164.all;

entity reset_sync is
    generic (
        STAGES : positive := 16     -- at least 2
    );
    port (
        clk     : in  std_logic ;
        rst_in  : in  std_logic ;   -- asynchronous, active high
        rst_out : out std_logic     -- active high
    );
end entity;

architecture RTL of reset_sync is
    -- Power-up value '1': the design starts in reset, whatever rst_in does.
    signal chain_q : std_logic_vector(STAGES-1 downto 0) := (others => '1');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of chain_q : signal is "TRUE";
begin

    assert STAGES >= 2
        report "reset_sync: STAGES must be at least 2 (synchronizer)"
        severity failure;

    chain: process (clk, rst_in)
    begin
        if rst_in = '1' then
            chain_q <= (others => '1');
        elsif rising_edge(clk) then
            chain_q <= chain_q(STAGES-2 downto 0) & '0';
        end if;
    end process chain;

    rst_out <= chain_q(STAGES-1);

end architecture;
