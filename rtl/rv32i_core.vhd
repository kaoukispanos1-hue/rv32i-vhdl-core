-------------------------------------------------------------------------------
-- rv32i_core.vhd : multi-cycle RV32I processor (VHDL-93)
--
-- One instruction takes 3 clocks (4 for loads):
--
--   S_FETCH  : put PC on the memory bus, request a read
--   S_DECODE : the synchronous memory returns the word -> latch it into IR
--   S_EXEC   : decode IR, read registers, run the ALU, then either
--                * write back + update PC              (ALU, LUI, AUIPC, jumps)
--                * update PC                           (branches)
--                * drive a write on the bus            (stores)
--                * drive a read on the bus -> S_MEM    (loads)
--   S_MEM    : load data returns -> align, extend, write back
--   S_HALT   : ECALL / EBREAK / illegal opcode. `trap` goes high, core stops.
--
-- Memory bus: word-addressed by mem_addr(31 downto 2), byte enables for
-- stores, read data valid ONE clock after mem_re (like an FPGA block RAM).
-- Misaligned loads/stores are not trapped (the software must keep them
-- aligned, as GCC does by default). FENCE executes as a NOP.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rv32i_pkg.all;

entity rv32i_core is
  generic ( RESET_PC : std_logic_vector(31 downto 0) := x"00000000" );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;                        -- synchronous, active high
    mem_addr  : out std_logic_vector(31 downto 0);
    mem_wdata : out std_logic_vector(31 downto 0);
    mem_be    : out std_logic_vector(3 downto 0);     -- byte enables (stores)
    mem_we    : out std_logic;
    mem_re    : out std_logic;
    mem_rdata : in  std_logic_vector(31 downto 0);
    trap      : out std_logic;
    pc_out    : out std_logic_vector(31 downto 0)     -- for debug / LEDs
  );
end entity;

architecture rtl of rv32i_core is
  type state_t is (S_FETCH, S_DECODE, S_EXEC, S_MEM, S_HALT);
  signal state : state_t := S_FETCH;

  type regfile_t is array (0 to 31) of unsigned(31 downto 0);
  signal regs : regfile_t := (others => (others => '0'));

  signal pc     : unsigned(31 downto 0) := unsigned(RESET_PC);
  signal ir     : std_logic_vector(31 downto 0) := (others => '0');
  signal ld_off : std_logic_vector(1 downto 0) := "00";

  -- decoded fields
  signal opcode  : std_logic_vector(6 downto 0);
  signal funct3  : std_logic_vector(2 downto 0);
  signal f7b5    : std_logic;                         -- ir(30): SUB / SRA select
  signal rd_i    : integer range 0 to 31;
  signal rs1, rs2 : unsigned(31 downto 0);

  -- immediates (raw vectors first: avoids ambiguous concatenations)
  signal imm_b_raw : std_logic_vector(12 downto 0);
  signal imm_j_raw : std_logic_vector(20 downto 0);
  signal imm_s_raw : std_logic_vector(11 downto 0);
  signal imm_i, imm_s, imm_b, imm_u, imm_j : unsigned(31 downto 0);

  signal alu_b, alu_y : unsigned(31 downto 0);
  signal ls_addr      : unsigned(31 downto 0);
  signal br_taken     : boolean;
  signal pc_plus4     : unsigned(31 downto 0);
  signal load_val     : unsigned(31 downto 0);
begin
  ---------------------------------------------------------------------------
  -- decode (combinational, from the latched instruction register)
  ---------------------------------------------------------------------------
  opcode <= ir(6 downto 0);
  funct3 <= ir(14 downto 12);
  f7b5   <= ir(30);
  rd_i   <= to_integer(unsigned(ir(11 downto 7)));
  rs1    <= regs(to_integer(unsigned(ir(19 downto 15))));
  rs2    <= regs(to_integer(unsigned(ir(24 downto 20))));

  imm_s_raw <= ir(31 downto 25) & ir(11 downto 7);
  imm_b_raw <= ir(31) & ir(7) & ir(30 downto 25) & ir(11 downto 8) & '0';
  imm_j_raw <= ir(31) & ir(19 downto 12) & ir(20) & ir(30 downto 21) & '0';

  imm_i <= unsigned(resize(signed(ir(31 downto 20)), 32));
  imm_s <= unsigned(resize(signed(imm_s_raw), 32));
  imm_b <= unsigned(resize(signed(imm_b_raw), 32));
  imm_u <= unsigned(ir(31 downto 12)) & x"000";
  imm_j <= unsigned(resize(signed(imm_j_raw), 32));

  pc_plus4 <= pc + 4;

  ---------------------------------------------------------------------------
  -- ALU (shared by OP and OP-IMM)
  ---------------------------------------------------------------------------
  alu_b <= rs2 when opcode = OP_REG else imm_i;

  alu : process(funct3, f7b5, opcode, rs1, alu_b)
    variable sh : natural range 0 to 31;
  begin
    sh := to_integer(alu_b(4 downto 0));
    case funct3 is
      when "000" =>
        if opcode = OP_REG and f7b5 = '1' then alu_y <= rs1 - alu_b;   -- SUB
        else alu_y <= rs1 + alu_b; end if;                             -- ADD(I)
      when "001" => alu_y <= shift_left(rs1, sh);                       -- SLL(I)
      when "010" =>                                                     -- SLT(I)
        if signed(rs1) < signed(alu_b) then alu_y <= to_unsigned(1, 32);
        else alu_y <= (others => '0'); end if;
      when "011" =>                                                     -- SLTU / SLTIU
        if rs1 < alu_b then alu_y <= to_unsigned(1, 32);
        else alu_y <= (others => '0'); end if;
      when "100" => alu_y <= rs1 xor alu_b;
      when "101" =>
        if f7b5 = '1' then alu_y <= unsigned(shift_right(signed(rs1), sh)); -- SRA(I)
        else alu_y <= shift_right(rs1, sh); end if;                         -- SRL(I)
      when "110" => alu_y <= rs1 or alu_b;
      when others => alu_y <= rs1 and alu_b;
    end case;
  end process;

  ---------------------------------------------------------------------------
  -- branch comparator
  ---------------------------------------------------------------------------
  with funct3 select br_taken <=
    rs1 = rs2                  when "000",   -- BEQ
    rs1 /= rs2                 when "001",   -- BNE
    signed(rs1) < signed(rs2)  when "100",   -- BLT
    signed(rs1) >= signed(rs2) when "101",   -- BGE
    rs1 < rs2                  when "110",   -- BLTU
    rs1 >= rs2                 when "111",   -- BGEU
    false                      when others;

  ls_addr <= rs1 + imm_s when opcode = OP_STORE else rs1 + imm_i;

  ---------------------------------------------------------------------------
  -- load alignment + sign/zero extension (used in S_MEM)
  ---------------------------------------------------------------------------
  load_align : process(mem_rdata, ld_off, funct3)
    variable w : unsigned(31 downto 0);
  begin
    w := shift_right(unsigned(mem_rdata), 8 * to_integer(unsigned(ld_off)));
    case funct3 is
      when "000"  => load_val <= unsigned(resize(signed(w(7 downto 0)), 32));   -- LB
      when "001"  => load_val <= unsigned(resize(signed(w(15 downto 0)), 32));  -- LH
      when "100"  => load_val <= resize(w(7 downto 0), 32);                     -- LBU
      when "101"  => load_val <= resize(w(15 downto 0), 32);                    -- LHU
      when others => load_val <= w;                                             -- LW
    end case;
  end process;

  ---------------------------------------------------------------------------
  -- memory bus (combinational from state)
  ---------------------------------------------------------------------------
  bus_drv : process(state, pc, opcode, ls_addr, funct3, rs2)
    variable off : natural range 0 to 3;
    variable b8  : std_logic_vector(7 downto 0);
    variable h16 : std_logic_vector(15 downto 0);
  begin
    mem_addr  <= std_logic_vector(pc);
    mem_wdata <= (others => '0');
    mem_be    <= "0000";
    mem_we    <= '0';
    mem_re    <= '0';
    off := to_integer(ls_addr(1 downto 0));
    case state is
      when S_FETCH =>
        mem_re <= '1';
      when S_EXEC =>
        if opcode = OP_LOAD then
          mem_addr <= std_logic_vector(ls_addr);
          mem_re   <= '1';
        elsif opcode = OP_STORE then
          mem_addr <= std_logic_vector(ls_addr);
          mem_we   <= '1';
          case funct3 is
            when "000" =>                                         -- SB
              b8 := std_logic_vector(rs2(7 downto 0));
              mem_wdata <= b8 & b8 & b8 & b8;
              case off is
                when 0 => mem_be <= "0001";
                when 1 => mem_be <= "0010";
                when 2 => mem_be <= "0100";
                when others => mem_be <= "1000";
              end case;
            when "001" =>                                         -- SH
              h16 := std_logic_vector(rs2(15 downto 0));
              mem_wdata <= h16 & h16;
              if ls_addr(1) = '0' then mem_be <= "0011"; else mem_be <= "1100"; end if;
            when others =>                                        -- SW
              mem_wdata <= std_logic_vector(rs2);
              mem_be    <= "1111";
          end case;
        end if;
      when others => null;
    end case;
  end process;

  ---------------------------------------------------------------------------
  -- control FSM + register write-back
  ---------------------------------------------------------------------------
  fsm : process(clk)
    procedure write_rd(v : unsigned(31 downto 0)) is
    begin
      if rd_i /= 0 then regs(rd_i) <= v; end if;        -- x0 stays zero
    end procedure;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= S_FETCH;
        pc    <= unsigned(RESET_PC);
      else
        case state is
          when S_FETCH =>
            state <= S_DECODE;

          when S_DECODE =>
            ir    <= mem_rdata;
            state <= S_EXEC;

          when S_EXEC =>
            state <= S_FETCH;
            pc    <= pc_plus4;                          -- default
            if opcode = OP_LUI then
              write_rd(imm_u);
            elsif opcode = OP_AUIPC then
              write_rd(pc + imm_u);
            elsif opcode = OP_JAL then
              write_rd(pc_plus4);
              pc <= pc + imm_j;
            elsif opcode = OP_JALR then
              write_rd(pc_plus4);
              pc <= (rs1 + imm_i) and x"FFFFFFFE";
            elsif opcode = OP_BRANCH then
              if br_taken then pc <= pc + imm_b; end if;
            elsif opcode = OP_LOAD then
              ld_off <= std_logic_vector(ls_addr(1 downto 0));
              pc     <= pc;                             -- advance in S_MEM
              state  <= S_MEM;
            elsif opcode = OP_STORE or opcode = OP_FENCE then
              null;
            elsif opcode = OP_IMM or opcode = OP_REG then
              write_rd(alu_y);
            else                                        -- SYSTEM or illegal
              pc    <= pc;
              state <= S_HALT;
            end if;

          when S_MEM =>
            write_rd(load_val);
            pc    <= pc_plus4;
            state <= S_FETCH;

          when S_HALT =>
            null;
        end case;
      end if;
    end if;
  end process;

  trap   <= '1' when state = S_HALT else '0';
  pc_out <= std_logic_vector(pc);
end architecture;
