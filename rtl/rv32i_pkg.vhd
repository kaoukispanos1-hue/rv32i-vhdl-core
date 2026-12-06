-------------------------------------------------------------------------------
-- rv32i_pkg.vhd : opcode constants shared by the core
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

package rv32i_pkg is
  constant OP_LUI    : std_logic_vector(6 downto 0) := "0110111";
  constant OP_AUIPC  : std_logic_vector(6 downto 0) := "0010111";
  constant OP_JAL    : std_logic_vector(6 downto 0) := "1101111";
  constant OP_JALR   : std_logic_vector(6 downto 0) := "1100111";
  constant OP_BRANCH : std_logic_vector(6 downto 0) := "1100011";
  constant OP_LOAD   : std_logic_vector(6 downto 0) := "0000011";
  constant OP_STORE  : std_logic_vector(6 downto 0) := "0100011";
  constant OP_IMM    : std_logic_vector(6 downto 0) := "0010011";
  constant OP_REG    : std_logic_vector(6 downto 0) := "0110011";
  constant OP_FENCE  : std_logic_vector(6 downto 0) := "0001111";
  constant OP_SYSTEM : std_logic_vector(6 downto 0) := "1110011";
end package;
