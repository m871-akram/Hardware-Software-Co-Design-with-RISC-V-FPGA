-- =============================================================================
-- reset_sync: reset synchronizer, "asynchronous assertion, synchronous
-- de-assertion".
--
-- rst_in (the reset button, or the MMCM not locked yet) is asynchronous to
-- clk. Every flip-flop of the chain is preset by rst_in directly, so the reset
-- takes effect at once, even if clk is not running. When rst_in goes away, a
-- '0' enters the chain at each rising edge, so rst_out falls exactly STAGES
-- edges later, ON a clock edge: every flip-flop of the design leaves reset in
-- the same cycle, with a full period of setup time. Released asynchronously,
-- some flip-flops could see the release in one cycle and others in the next,
-- and a state machine could start in an illegal state.
--
-- The first two flip-flops are the synchronizer proper (the first one can go
-- metastable when rst_in is released close to an edge). The others hold the
-- reset longer: AMD asks for at least 16 cycles of aclk on AXI IP such as the
-- SmartConnect (PG247, "Resets"), hence the default.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity reset_sync is
    generic (
        STAGES : positive := 16     -- clk edges from rst_in release to rst_out release (>= 2)
    );
    port (
        clk     : in  std_logic ;
        rst_in  : in  std_logic ;   -- asynchronous, active high
        rst_out : out std_logic     -- active high: set at once, released on a clk edge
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
