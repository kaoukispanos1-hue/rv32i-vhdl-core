-------------------------------------------------------------------------------
-- rv32i_soc.vhd : core + RAM + memory-mapped I/O
--
--   0x0000_0000 .. 0x0000_0FFF   RAM (4 KiB, code + data + stack)
--   0x1000_0000                  LED register   (write, low 10 bits)
--   0x1000_0004                  HEX register   (write, 24 bits -> 6 digits)
--   0x1000_0008                  TOHOST         (write: test result, see README)
--   0x1000_0010                  switches       (read, low 10 bits)
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rv32i_soc is
  generic (
    RAM_ADDR_BITS : positive := 10;
    INIT_FILE     : string   := ""
  );
  port (
    clk, rst     : in  std_logic;
    sw           : in  std_logic_vector(9 downto 0);
    leds         : out std_logic_vector(9 downto 0);
    hex_value    : out std_logic_vector(23 downto 0);
    tohost       : out std_logic_vector(31 downto 0);
    tohost_valid : out std_logic;                    -- 1-cycle pulse on write
    trap         : out std_logic
  );
end entity;

architecture rtl of rv32i_soc is
  signal addr, wdata, rdata, ram_rdata : std_logic_vector(31 downto 0);
  signal be : std_logic_vector(3 downto 0);
  signal we, re, ram_we, is_io : std_logic;
  signal io_rd_sel  : std_logic := '0';
  signal io_rdata   : std_logic_vector(31 downto 0) := (others => '0');
  signal leds_r     : std_logic_vector(9 downto 0)  := (others => '0');
  signal hex_r      : std_logic_vector(23 downto 0) := (others => '0');
  signal tohost_r   : std_logic_vector(31 downto 0) := (others => '0');
  signal tohost_v   : std_logic := '0';
begin
  cpu : entity work.rv32i_core
    port map (clk => clk, rst => rst, mem_addr => addr, mem_wdata => wdata,
              mem_be => be, mem_we => we, mem_re => re, mem_rdata => rdata,
              trap => trap, pc_out => open);

  is_io  <= '1' when addr(31 downto 28) = x"1" else '0';
  ram_we <= we and not is_io;

  ram : entity work.ram_be
    generic map (ADDR_BITS => RAM_ADDR_BITS, INIT_FILE => INIT_FILE)
    port map (clk => clk, addr => addr(RAM_ADDR_BITS+1 downto 2), we => ram_we,
              be => be, wdata => wdata, rdata => ram_rdata);

  io : process(clk)
  begin
    if rising_edge(clk) then
      tohost_v <= '0';
      io_rd_sel <= is_io;                            -- matches RAM read latency
      io_rdata  <= (others => '0');
      if is_io = '1' and addr(7 downto 0) = x"10" then
        io_rdata(9 downto 0) <= sw;
      end if;
      if rst = '1' then
        leds_r <= (others => '0'); hex_r <= (others => '0');
      elsif we = '1' and is_io = '1' then
        case addr(7 downto 0) is
          when x"00"  => leds_r   <= wdata(9 downto 0);
          when x"04"  => hex_r    <= wdata(23 downto 0);
          when x"08"  => tohost_r <= wdata; tohost_v <= '1';
          when others => null;
        end case;
      end if;
    end if;
  end process;

  rdata        <= io_rdata when io_rd_sel = '1' else ram_rdata;
  leds         <= leds_r;
  hex_value    <= hex_r;
  tohost       <= tohost_r;
  tohost_valid <= tohost_v;
end architecture;
