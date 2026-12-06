-------------------------------------------------------------------------------
-- tb_soc.vhd : runs one program until it writes TOHOST (or times out)
--
--   ghdl -r --std=08 tb_soc -gPROG=build/test.hex
--
-- TOHOST protocol (same idea as the official riscv-tests):
--   1            -> PASS
--   (n << 1) | 1 -> FAIL in sub-test n
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_soc is
  generic ( PROG : string := ""; MAX_CYCLES : natural := 200000 );
end entity;

architecture sim of tb_soc is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal tohost : std_logic_vector(31 downto 0);
  signal tohost_valid, trap : std_logic;
  signal done : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  dut : entity work.rv32i_soc
    generic map (INIT_FILE => PROG)
    port map (clk => clk, rst => rst, sw => "1010101010", leds => open,
              hex_value => open, tohost => tohost, tohost_valid => tohost_valid,
              trap => trap);

  process
    variable cycles : natural := 0;
    variable v : integer;
  begin
    wait for 22 ns; rst <= '0';
    loop
      wait until rising_edge(clk);
      cycles := cycles + 1;
      if tohost_valid = '1' then
        v := to_integer(unsigned(tohost));
        if v = 1 then
          report "PASS (" & integer'image(cycles) & " cycles)";
        else
          report "FAIL: sub-test " & integer'image(v / 2) severity error;
        end if;
        exit;
      end if;
      assert trap = '0' report "FAIL: core trapped (ecall/ebreak/illegal)" severity error;
      exit when trap = '1';
      if cycles = MAX_CYCLES then
        report "FAIL: timeout after " & integer'image(cycles) & " cycles" severity error;
        exit;
      end if;
    end loop;
    done <= true;
    wait;
  end process;
end architecture;
