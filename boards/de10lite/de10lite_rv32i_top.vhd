-------------------------------------------------------------------------------
-- de10lite_rv32i_top.vhd : RV32I SoC on the Terasic DE10-Lite
--   KEY0 = reset (active low button), LEDR = LED register,
--   HEX5..HEX0 = HEX register, SW = switch register, LEDR9 lights on trap.
-- The program comes from rtl/prog_init_pkg.vhd (default: demo/blinky.S).
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity de10lite_rv32i_top is
  port (
    MAX10_CLK1_50 : in  std_logic;
    KEY           : in  std_logic_vector(1 downto 0);
    SW            : in  std_logic_vector(9 downto 0);
    LEDR          : out std_logic_vector(9 downto 0);
    HEX0, HEX1, HEX2, HEX3, HEX4, HEX5 : out std_logic_vector(7 downto 0)
  );
end entity;

architecture rtl of de10lite_rv32i_top is
  signal rst_sync : std_logic_vector(1 downto 0) := "11";
  signal sw_s0, sw_s1 : std_logic_vector(9 downto 0) := (others => '0');
  signal leds : std_logic_vector(9 downto 0);
  signal hexv : std_logic_vector(23 downto 0);
  signal trap : std_logic;
begin
  process(MAX10_CLK1_50)
  begin
    if rising_edge(MAX10_CLK1_50) then
      rst_sync <= rst_sync(0) & (not KEY(0));         -- 2-flop synchroniser
      sw_s0 <= SW; sw_s1 <= sw_s0;
    end if;
  end process;

  soc : entity work.rv32i_soc
    port map (clk => MAX10_CLK1_50, rst => rst_sync(1), sw => sw_s1,
              leds => leds, hex_value => hexv, tohost => open,
              tohost_valid => open, trap => trap);

  LEDR <= (leds(9) or trap) & leds(8 downto 0);

  h0 : entity work.hex7seg port map (hexv(3 downto 0),   '0', HEX0);
  h1 : entity work.hex7seg port map (hexv(7 downto 4),   '0', HEX1);
  h2 : entity work.hex7seg port map (hexv(11 downto 8),  '0', HEX2);
  h3 : entity work.hex7seg port map (hexv(15 downto 12), '0', HEX3);
  h4 : entity work.hex7seg port map (hexv(19 downto 16), '0', HEX4);
  h5 : entity work.hex7seg port map (hexv(23 downto 20), '0', HEX5);
end architecture;
