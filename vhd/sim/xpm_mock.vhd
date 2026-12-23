-- Simulation stand-ins for the Xilinx XPM memories (library xpm).
library ieee;
use ieee.std_logic_1164.all;

package vcomponents is

    component XPM_MEMORY_SPRAM is
        generic (
            MEMORY_SIZE         : integer := 2048;
            MEMORY_PRIMITIVE    : string  := "auto";
            MEMORY_INIT_FILE    : string  := "none";
            MEMORY_OPTIMIZATION : string  := "true";
            USE_MEM_INIT        : integer := 1;
            ECC_MODE            : string  := "no_ecc";
            ADDR_WIDTH_A        : integer := 6;
            BYTE_WRITE_WIDTH_A  : integer := 32;
            WRITE_DATA_WIDTH_A  : integer := 32;
            READ_DATA_WIDTH_A   : integer := 32;
            WRITE_MODE_A        : string  := "read_first";
            READ_LATENCY_A      : integer := 2
        );
        port (
            clkA           : in  std_logic;
            rstA           : in  std_logic;
            sleep          : in  std_logic;
            addrA          : in  std_logic_vector(ADDR_WIDTH_A-1 downto 0);
            enA            : in  std_logic;
            weA            : in  std_logic_vector(WRITE_DATA_WIDTH_A/BYTE_WRITE_WIDTH_A-1 downto 0);
            dinA           : in  std_logic_vector(WRITE_DATA_WIDTH_A-1 downto 0);
            doutA          : out std_logic_vector(READ_DATA_WIDTH_A-1 downto 0);
            regceA         : in  std_logic;
            sbiterrA       : out std_logic;
            dbiterrA       : out std_logic;
            injectsbiterrA : in  std_logic;
            injectdbiterrA : in  std_logic
        );
    end component XPM_MEMORY_SPRAM;

end package vcomponents;


-- read_first, 1 cycle of latency, byte write enables: the configuration of RAM32.vhd.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;
use std.textio.all;

entity XPM_MEMORY_SPRAM is
    generic (
        MEMORY_SIZE         : integer := 2048;
        MEMORY_PRIMITIVE    : string  := "auto";
        MEMORY_INIT_FILE    : string  := "none";
        MEMORY_OPTIMIZATION : string  := "true";
        USE_MEM_INIT        : integer := 1;
        ECC_MODE            : string  := "no_ecc";
        ADDR_WIDTH_A        : integer := 6;
        BYTE_WRITE_WIDTH_A  : integer := 32;
        WRITE_DATA_WIDTH_A  : integer := 32;
        READ_DATA_WIDTH_A   : integer := 32;
        WRITE_MODE_A        : string  := "read_first";
        READ_LATENCY_A      : integer := 2
    );
    port (
        clkA           : in  std_logic;
        rstA           : in  std_logic;
        sleep          : in  std_logic;
        addrA          : in  std_logic_vector(ADDR_WIDTH_A-1 downto 0);
        enA            : in  std_logic;
        weA            : in  std_logic_vector(WRITE_DATA_WIDTH_A/BYTE_WRITE_WIDTH_A-1 downto 0);
        dinA           : in  std_logic_vector(WRITE_DATA_WIDTH_A-1 downto 0);
        doutA          : out std_logic_vector(READ_DATA_WIDTH_A-1 downto 0);
        regceA         : in  std_logic;
        sbiterrA       : out std_logic;
        dbiterrA       : out std_logic;
        injectsbiterrA : in  std_logic;
        injectdbiterrA : in  std_logic
    );
end entity XPM_MEMORY_SPRAM;

architecture sim of XPM_MEMORY_SPRAM is

    constant DEPTH   : integer := MEMORY_SIZE / WRITE_DATA_WIDTH_A;
    constant N_BYTES : integer := WRITE_DATA_WIDTH_A / BYTE_WRITE_WIDTH_A;

    type mem_t is array (0 to DEPTH-1) of std_logic_vector(WRITE_DATA_WIDTH_A-1 downto 0);

    -- hread, not an integer read: words >= 0x80000000 would overflow. The FFFFFFFF
    -- that ends a section in a .mem file (bin/objtomem.awk) is stored like any word.
    -- mem_v is 256 KB: run with ghdl -r ... --max-stack-alloc=512.
    impure function load_mem(fname : string) return mem_t is
        variable mem_v    : mem_t := (others => (others => '0'));
        file     f        : text;
        variable l        : line;
        variable st       : file_open_status;
        variable cur_idx  : integer := 0;
        variable addr_slv : std_logic_vector(31 downto 0);
        variable data_slv : std_logic_vector(WRITE_DATA_WIDTH_A-1 downto 0);
        variable ch       : character;
        variable good     : boolean;
    begin
        if fname = "none" or fname = "" or USE_MEM_INIT = 0 then
            return mem_v;
        end if;

        file_open(st, f, fname, read_mode);
        if st /= open_ok then
            report "XPM_MEMORY_SPRAM: cannot open " & fname severity warning;
            return mem_v;
        end if;

        while not endfile(f) loop
            readline(f, l);
            next when l'length = 0;

            if l(l'left) = '@' then
                read(l, ch);
                hread(l, addr_slv, good);
                if good then
                    cur_idx := to_integer(unsigned(addr_slv));
                end if;
            else
                hread(l, data_slv, good);
                if good then
                    if cur_idx >= 0 and cur_idx < DEPTH then
                        mem_v(cur_idx) := data_slv;
                    end if;
                    cur_idx := cur_idx + 1;
                end if;
            end if;
        end loop;

        file_close(f);
        return mem_v;
    end function;

    signal mem  : mem_t := load_mem(MEMORY_INIT_FILE);
    signal dout : std_logic_vector(READ_DATA_WIDTH_A-1 downto 0) := (others => '0');

begin

    sbiterrA <= '0';
    dbiterrA <= '0';
    doutA    <= dout;

    rw_p : process(clkA)
        variable idx : integer;
    begin
        if rising_edge(clkA) then
            if enA = '1' then
                idx := to_integer(unsigned(addrA));
                dout <= mem(idx);
                for b in 0 to N_BYTES-1 loop
                    if weA(b) = '1' then
                        mem(idx)(b * BYTE_WRITE_WIDTH_A + BYTE_WRITE_WIDTH_A - 1
                                 downto b * BYTE_WRITE_WIDTH_A)
                            <= dinA(b * BYTE_WRITE_WIDTH_A + BYTE_WRITE_WIDTH_A - 1
                                    downto b * BYTE_WRITE_WIDTH_A);
                    end if;
                end loop;
            end if;
        end if;
    end process rw_p;

end architecture sim;
