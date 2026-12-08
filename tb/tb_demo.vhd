-------------------------------------------------------------------------------
-- tb_demo.vhd : runs demo/blinky.S (hex file PROG, assembled by run_tests.py with a
-- shorter delay) with SW = 0 and checks
-- that the light walks 1 -> 2 -> ... -> 0x200 and then turns around.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_demo is
  generic ( PROG : string := "" );
end entity;

architecture sim of tb_demo is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal leds : std_logic_vector(9 downto 0);
  signal hexv : std_logic_vector(23 downto 0);
  signal trap : std_logic;
  signal done : boolean := false;
begin
  clk <= not clk after 10 ns when not done;
  dut : entity work.rv32i_soc
    generic map (INIT_FILE => PROG)
    port map (clk => clk, rst => rst, sw => (others => '0'), leds => leds,
              hex_value => hexv, tohost => open, tohost_valid => open, trap => trap);
  process
    variable expect : unsigned(9 downto 0) := to_unsigned(1, 10);
  begin
    wait for 45 ns; rst <= '0';
    for step in 0 to 10 loop                     -- 1,2,4,...,0x200 then 0x100
      wait until unsigned(leds) = expect for 2 ms;
      assert unsigned(leds) = expect
        report "FAIL: LEDs stuck at " & integer'image(to_integer(unsigned(leds)))
        severity failure;
      if step < 9 then expect := shift_left(expect, 1);
      else expect := shift_right(expect, 1); end if;
    end loop;
    assert unsigned(hexv) = 1 report "FAIL: bounce counter should be 1" severity failure;
    report "PASS: light reached LEDR9, turned around, counter = 1";
    done <= true;
    wait;
  end process;
end architecture;
