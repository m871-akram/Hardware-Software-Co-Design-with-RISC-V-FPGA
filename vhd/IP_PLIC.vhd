library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.PKG.all;


entity IP_PLIC is
    port (
        -- Clock/Reset
        clk   : in  std_logic ;
        rst   : in  std_logic ;

        -- IRQ Interface
        meip  : out std_logic ;
        uart  : in  std_logic ;
        push  : in  std_logic ;

        -- Memory Slave Interface
        addr  : in  waddr ;
        size  : in  RF_SIZE_select ;
        datai : in  w32 ;
        datao : out w32 ;
        we    : in  std_logic ;
        ce    : in  std_logic
    );
end entity;

architecture RTL of IP_PLIC is
    -- Interrupt source IDs (RISC-V PLIC: ID 0 means "no interrupt").
    -- With equal priorities the lowest ID wins, so the UART goes first.
    constant ID_UART : natural := 1 ;
    constant ID_PUSH : natural := 2 ;

    -- Registre du PLIC
    signal PLIC_pending_d, PLIC_pending_q : w32 ;
    signal PLIC_enable_d , PLIC_enable_q  : w32 ;

    -- Previous value of each interrupt line, to detect its rising edge
    signal uart_q, push_q : std_logic ;

    -- ID that a claim read returns: the highest-priority source that is both
    -- pending and enabled, 0 if none. It is computed from pending/enable, not
    -- stored, so it can never disagree with them (or with meip).
    signal claim_id : w32 ;

    signal tmp_datao_d, tmp_datao_q : w32 ;

    signal ADDR_word : waddr ;

    -- Fonction renvoyant la bonne valeur à store suivant si sw, sh ou sb est utilisé
    impure function reg_to_store (PLIC_reg_q : w32)
        return w32 is
        variable res : w32;
    begin
        res := PLIC_reg_q;
        if addr(1) = '0' then
            if addr(0) = '0' then
                case size is
                    when RF_SIZE_word =>
                        res := datai;
                    when RF_SIZE_half =>
                        res( 15 downto 0 ) := datai( 15 downto 0 );
                    when RF_SIZE_byte =>
                        res( 7 downto 0 )  := datai( 7 downto 0 );
                    when others => null;
                end case;
            else
                if size = RF_SIZE_byte then
                    res( 15 downto 8 ) := datai( 7 downto 0 );
                end if;
            end if;
        else
            if addr(0) = '0' then
                case size is
                    when RF_SIZE_half =>
                        res( 31 downto 16 ) := datai( 15 downto 0 );
                    when RF_SIZE_byte =>
                        res( 23 downto 16 ) := datai( 7 downto 0 );
                    when others => null;
                end case;
            else
                if size = RF_SIZE_byte then
                    res( 31 downto 24 ) := datai( 7 downto 0 );
                end if;
            end if;
        end if;
        return res;
    end function reg_to_store;
begin

    ADDR_word <= addr( 31 downto 2 ) & "00"; 
    datao <= tmp_datao_q;

    claim_id <= to_unsigned(ID_UART, 32)
                    when ( PLIC_pending_q(ID_UART) and PLIC_enable_q(ID_UART) ) = '1' else
                to_unsigned(ID_PUSH, 32)
                    when ( PLIC_pending_q(ID_PUSH) and PLIC_enable_q(ID_PUSH) ) = '1' else
                w32_zero;

    -- meip = "a claim would return a source": the two can never disagree, so
    -- the handler always finds something to acknowledge (no trap storm).
    meip <= '1' when claim_id /= 0 else '0';

    synchrone: process (clk)
    begin
        if clk'event and clk = '1' then
            if rst = '1' then
                -- Alors on mets les registres à zéro par défaut
                PLIC_pending_q  <= w32_zero;
                PLIC_enable_q   <= w32_zero;
                tmp_datao_q     <= w32_zero;
                uart_q          <= '0';
                push_q          <= '0';
            else 
                PLIC_pending_q <= PLIC_pending_d( 31 downto 1 ) & '0';
                PLIC_enable_q  <= PLIC_enable_d( 31 downto 1 )  & '0';
                tmp_datao_q    <= tmp_datao_d;
                uart_q         <= uart;
                push_q         <= push;
            end if;
        end if;
    end process synchrone;

    registre: process (all)
    begin
        -- Les registres reprennent la même valeur par défaut
        PLIC_pending_d <= PLIC_pending_q;
        PLIC_enable_d  <= PLIC_enable_q;
        tmp_datao_d    <= tmp_datao_q;

        if ce = '1' then
            case ADDR_word is
                -- Choix du registre :
                when x"0C00_1000" =>
                    -- Registre de pending
                    if we = '1' then
                        PLIC_pending_d <= reg_to_store(PLIC_pending_q);
                    end if;
                    tmp_datao_d <= PLIC_pending_q;

                when x"0C00_2000" =>
                    -- Registre pour enable les interruptions
                    if we = '1' then
                        PLIC_enable_d <= reg_to_store(PLIC_enable_q);
                    end if;
                    tmp_datao_d <= PLIC_enable_q;

                when x"0C20_0004" =>
                    -- Registre claim / complete.
                    -- READ = claim: return the ID and clear its pending bit.
                    -- The CPU keeps ce = '1' for exactly one cycle per load
                    -- (state S_lecture_Mem), so this happens once per read.
                    -- WRITE = complete: accepted and ignored. This PLIC has
                    -- no "in service" state to release; acknowledging here
                    -- too would silently drop an interrupt that arrived
                    -- while the handler was running.
                    if we = '0' then
                        tmp_datao_d <= claim_id;
                        if claim_id = ID_UART then
                            PLIC_pending_d(ID_UART) <= '0';
                        elsif claim_id = ID_PUSH then
                            PLIC_pending_d(ID_PUSH) <= '0';
                        end if;
                    end if;

                when others => null;
            end case;
        end if;

        -- Gateways: a RISING EDGE of a source line sets its pending bit, so
        -- one press is one interrupt however long the line stays high.
        -- Written after the claim: if a new edge arrives in the very cycle
        -- its source is claimed, the set wins and the new event is kept.
        if push = '1' and push_q = '0' then
            PLIC_pending_d(ID_PUSH) <= '1';
        end if;
        if uart = '1' and uart_q = '0' then
            PLIC_pending_d(ID_UART) <= '1';
        end if;

    end process registre;

end architecture;
