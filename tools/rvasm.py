#!/usr/bin/env python3
"""rvasm.py - a small two-pass RV32I assembler (no dependencies).

Enough to write test programs and small demos for the core without a full
GCC toolchain. Output: one 32-bit hex word per line (loads into ram_be.vhd).

Supported:
  * all RV32I base instructions (no CSR instructions)
  * pseudo-instructions: nop li la mv not neg j jr ret call seqz snez
    beqz bnez blez bgez bltz bgtz bgt ble bgtu bleu
  * directives: .word .zero .align (power of two), .equ NAME, value
  * labels, decimal/hex/char immediates, %hi(x) / %lo(x), comments (# ; //)

Usage: python3 rvasm.py prog.S -o prog.hex [--words 1024]
"""
import argparse
import re
import sys

ABI = ["zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2", "s0", "s1",
       "a0", "a1", "a2", "a3", "a4", "a5", "a6", "a7",
       "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9", "s10", "s11",
       "t3", "t4", "t5", "t6"]
REGS = {n: i for i, n in enumerate(ABI)}
REGS.update({f"x{i}": i for i in range(32)})
REGS["fp"] = 8

R_OPS = {  # name: (funct7, funct3)
    "add": (0x00, 0), "sub": (0x20, 0), "sll": (0x00, 1), "slt": (0x00, 2),
    "sltu": (0x00, 3), "xor": (0x00, 4), "srl": (0x00, 5), "sra": (0x20, 5),
    "or": (0x00, 6), "and": (0x00, 7)}
I_ALU = {"addi": 0, "slti": 2, "sltiu": 3, "xori": 4, "ori": 6, "andi": 7}
SHIFTI = {"slli": (0x00, 1), "srli": (0x00, 5), "srai": (0x20, 5)}
LOADS = {"lb": 0, "lh": 1, "lw": 2, "lbu": 4, "lhu": 5}
STORES = {"sb": 0, "sh": 1, "sw": 2}
BRANCHES = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}


class AsmError(Exception):
    pass


def fits_signed(v, bits):
    return -(1 << (bits - 1)) <= v < (1 << (bits - 1))


def hi_lo(v):
    """Split a 32-bit value so that (hi << 12) + sign_extend(lo) == v."""
    v &= 0xFFFFFFFF
    lo = v & 0xFFF
    if lo >= 0x800:
        lo -= 0x1000
    hi = ((v - lo) >> 12) & 0xFFFFF
    return hi, lo


class Assembler:
    def __init__(self):
        self.symbols = {}

    # ---------------------------------------------------------------- parsing
    def reg(self, tok):
        t = tok.strip().lower()
        if t not in REGS:
            raise AsmError(f"unknown register '{tok}'")
        return REGS[t]

    def value(self, tok, pc=0, need=True):
        t = tok.strip()
        m = re.fullmatch(r"%(hi|lo)\((.+)\)", t)
        if m:
            v = self.value(m.group(2), pc, need)
            hi, lo = hi_lo(v)
            return hi if m.group(1) == "hi" else lo
        if re.fullmatch(r"'.'", t):
            return ord(t[1])
        m = re.fullmatch(r"([A-Za-z_.][\w.]*)\s*([+-])\s*(\w+)", t)
        if m and m.group(1) in self.symbols:
            off = int(m.group(3), 0)
            return self.symbols[m.group(1)] + (off if m.group(2) == "+" else -off)
        try:
            return int(t, 0)
        except ValueError:
            pass
        if t in self.symbols:
            return self.symbols[t]
        if need:
            raise AsmError(f"undefined symbol '{t}'")
        return 0

    @staticmethod
    def split_mem(tok):
        m = re.fullmatch(r"\s*(.*)\(\s*(\w+)\s*\)\s*", tok)
        if not m:
            raise AsmError(f"expected offset(reg), got '{tok}'")
        return (m.group(1) or "0"), m.group(2)

    # --------------------------------------------------------------- encoders
    @staticmethod
    def enc_r(f7, rs2, rs1, f3, rd, op):
        return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op

    @staticmethod
    def enc_i(imm, rs1, f3, rd, op):
        if not fits_signed(imm, 12):
            raise AsmError(f"immediate {imm} does not fit in 12 bits")
        return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op

    @staticmethod
    def enc_s(imm, rs2, rs1, f3):
        if not fits_signed(imm, 12):
            raise AsmError(f"store offset {imm} does not fit in 12 bits")
        imm &= 0xFFF
        return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | \
               ((imm & 0x1F) << 7) | 0x23

    @staticmethod
    def enc_b(off, rs2, rs1, f3):
        if off % 2 or not fits_signed(off, 13):
            raise AsmError(f"branch offset {off} out of range")
        o = off & 0x1FFF
        return (((o >> 12) & 1) << 31) | (((o >> 5) & 0x3F) << 25) | (rs2 << 20) | \
               (rs1 << 15) | (f3 << 12) | (((o >> 1) & 0xF) << 8) | \
               (((o >> 11) & 1) << 7) | 0x63

    @staticmethod
    def enc_u(imm20, rd, op):
        return ((imm20 & 0xFFFFF) << 12) | (rd << 7) | op

    @staticmethod
    def enc_j(off, rd):
        if off % 2 or not fits_signed(off, 21):
            raise AsmError(f"jump offset {off} out of range")
        o = off & 0x1FFFFF
        return (((o >> 20) & 1) << 31) | (((o >> 1) & 0x3FF) << 21) | \
               (((o >> 11) & 1) << 20) | (((o >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F

    # ------------------------------------------------------- pseudo expansion
    def expand(self, mn, ops, pc, final):
        """Return a list of (mnemonic, operands) real instructions."""
        v = lambda t: self.value(t, pc, need=final)
        if mn == "nop":
            return [("addi", ["x0", "x0", "0"])]
        if mn == "li":
            imm = v(ops[1])
            literal = re.fullmatch(r"-?(0x[0-9a-fA-F]+|\d+)|'.'", ops[1].strip())
            if literal and fits_signed(imm, 12):
                return [("addi", [ops[0], "x0", str(imm)])]
            hi, lo = hi_lo(imm)
            seq = [("lui", [ops[0], str(hi)])]
            if lo or not literal:             # symbols: fixed 2-word size in both passes
                seq.append(("addi", [ops[0], ops[0], str(lo)]))
            return seq
        if mn == "la":
            off = v(ops[1]) - pc
            hi, lo = hi_lo(off)
            return [("auipc", [ops[0], str(hi)]), ("addi", [ops[0], ops[0], str(lo)])]
        simple = {
            "mv": lambda: [("addi", [ops[0], ops[1], "0"])],
            "not": lambda: [("xori", [ops[0], ops[1], "-1"])],
            "neg": lambda: [("sub", [ops[0], "x0", ops[1]])],
            "seqz": lambda: [("sltiu", [ops[0], ops[1], "1"])],
            "snez": lambda: [("sltu", [ops[0], "x0", ops[1]])],
            "j": lambda: [("jal", ["x0", ops[0]])],
            "jr": lambda: [("jalr", ["x0", "0(" + ops[0] + ")"])],
            "ret": lambda: [("jalr", ["x0", "0(ra)"])],
            "call": lambda: [("jal", ["ra", ops[0]])],
            "beqz": lambda: [("beq", [ops[0], "x0", ops[1]])],
            "bnez": lambda: [("bne", [ops[0], "x0", ops[1]])],
            "blez": lambda: [("bge", ["x0", ops[0], ops[1]])],
            "bgez": lambda: [("bge", [ops[0], "x0", ops[1]])],
            "bltz": lambda: [("blt", [ops[0], "x0", ops[1]])],
            "bgtz": lambda: [("blt", ["x0", ops[0], ops[1]])],
            "bgt": lambda: [("blt", [ops[1], ops[0], ops[2]])],
            "ble": lambda: [("bge", [ops[1], ops[0], ops[2]])],
            "bgtu": lambda: [("bltu", [ops[1], ops[0], ops[2]])],
            "bleu": lambda: [("bgeu", [ops[1], ops[0], ops[2]])],
        }
        if mn == "jal" and len(ops) == 1:
            return [("jal", ["ra", ops[0]])]
        if mn == "jalr" and len(ops) == 1:
            return [("jalr", ["ra", "0(" + ops[0] + ")"])]
        if mn in simple:
            return simple[mn]()
        return [(mn, ops)]

    def encode(self, mn, ops, pc):
        v = lambda t: self.value(t, pc)
        try:
            if mn in R_OPS:
                f7, f3 = R_OPS[mn]
                return self.enc_r(f7, self.reg(ops[2]), self.reg(ops[1]), f3, self.reg(ops[0]), 0x33)
            if mn in I_ALU:
                return self.enc_i(v(ops[2]), self.reg(ops[1]), I_ALU[mn], self.reg(ops[0]), 0x13)
            if mn in SHIFTI:
                f7, f3 = SHIFTI[mn]
                sh = v(ops[2])
                if not 0 <= sh < 32:
                    raise AsmError("shift amount must be 0..31")
                return self.enc_r(f7, sh, self.reg(ops[1]), f3, self.reg(ops[0]), 0x13)
            if mn in LOADS:
                off, base = self.split_mem(ops[1])
                return self.enc_i(v(off), self.reg(base), LOADS[mn], self.reg(ops[0]), 0x03)
            if mn in STORES:
                off, base = self.split_mem(ops[1])
                return self.enc_s(v(off), self.reg(ops[0]), self.reg(base), STORES[mn])
            if mn in BRANCHES:
                return self.enc_b(v(ops[2]) - pc, self.reg(ops[1]), self.reg(ops[0]), BRANCHES[mn])
            if mn == "lui":
                return self.enc_u(v(ops[1]), self.reg(ops[0]), 0x37)
            if mn == "auipc":
                return self.enc_u(v(ops[1]), self.reg(ops[0]), 0x17)
            if mn == "jal":
                return self.enc_j(v(ops[1]) - pc, self.reg(ops[0]))
            if mn == "jalr":
                if len(ops) == 3:                       # jalr rd, rs1, imm
                    return self.enc_i(v(ops[2]), self.reg(ops[1]), 0, self.reg(ops[0]), 0x67)
                off, base = self.split_mem(ops[1])
                return self.enc_i(v(off), self.reg(base), 0, self.reg(ops[0]), 0x67)
            if mn == "fence":
                return 0x0FF0000F
            if mn == "ecall":
                return 0x00000073
            if mn == "ebreak":
                return 0x00100073
        except IndexError:
            raise AsmError(f"wrong number of operands for '{mn}'")
        raise AsmError(f"unknown instruction '{mn}'")

    # ------------------------------------------------------------- main loop
    @staticmethod
    def clean(src):
        lines = []
        for n, raw in enumerate(src.splitlines(), 1):
            line = re.split(r"#|//|;", raw, maxsplit=1)[0].strip()
            if line:
                lines.append((n, line))
        return lines

    def run_pass(self, lines, final):
        pc = 0
        out = {}
        for n, line in lines:
            try:
                while True:                              # allow "a: b: instr"
                    m = re.match(r"([A-Za-z_.][\w.]*):\s*(.*)", line)
                    if not m:
                        break
                    if not final:
                        if m.group(1) in self.symbols:
                            raise AsmError(f"label '{m.group(1)}' defined twice")
                        self.symbols[m.group(1)] = pc
                    line = m.group(2)
                if not line:
                    continue
                parts = line.split(None, 1)
                mn = parts[0].lower()
                ops = [o.strip() for o in re.split(r",(?![^(]*\))", parts[1])] if len(parts) > 1 else []
                if mn == ".equ" or mn == ".set":
                    self.symbols[ops[0]] = self.value(ops[1])
                elif mn == ".word":
                    for o in ops:
                        if final:
                            out[pc] = self.value(o, pc) & 0xFFFFFFFF
                        pc += 4
                elif mn == ".zero":
                    cnt = self.value(ops[0])
                    if cnt % 4:
                        raise AsmError(".zero size must be a multiple of 4")
                    for _ in range(cnt // 4):
                        out[pc] = 0
                        pc += 4
                elif mn == ".align":
                    a = 1 << self.value(ops[0])
                    while pc % a:
                        out[pc] = 0
                        pc += 4
                elif mn in (".text", ".data", ".globl", ".global", ".section"):
                    pass
                else:
                    for item in self.expand(mn, ops, pc, final):
                        if final:
                            out[pc] = self.encode(item[0], item[1], pc)
                        pc += 4
            except AsmError as e:
                raise AsmError(f"line {n}: {e}  [{line}]") from None
        return out, pc

    def assemble(self, src):
        lines = self.clean(src)
        self.symbols = {}
        _, size1 = self.run_pass(lines, final=False)
        out, size2 = self.run_pass(lines, final=True)
        if size1 != size2:
            raise AsmError("internal error: program size changed between passes")
        return [out.get(a, 0) for a in range(0, size2, 4)]


def assemble(src):
    return Assembler().assemble(src)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("source")
    ap.add_argument("-o", "--output", required=True)
    ap.add_argument("--words", type=int, default=1024, help="RAM size in words")
    ap.add_argument("--vhdl", metavar="PKG.vhd",
                    help="also write a VHDL package (prog_init_pkg) for synthesis")
    a = ap.parse_args()
    try:
        words = assemble(open(a.source).read())
    except AsmError as e:
        sys.exit(f"{a.source}: {e}")
    if len(words) > a.words:
        sys.exit(f"program is {len(words)} words, RAM holds {a.words}")
    with open(a.output, "w") as f:
        for w in words:
            f.write(f"{w:08x}\n")
    if a.vhdl:
        write_vhdl_pkg(words, a.vhdl, a.source)
    print(f"{a.source}: {len(words)} words -> {a.output}")


def write_vhdl_pkg(words, path, source):
    """Program as a VHDL constant: works in every synthesis tool (no file I/O)."""
    body = ",\n".join(f"    {i} => x\"{w:08x}\"" for i, w in enumerate(words))
    with open(path, "w") as f:
        f.write(f"""-- generated by tools/rvasm.py from {source} - do not edit
library ieee;
use ieee.std_logic_1164.all;

package prog_init_pkg is
  type word_array is array (natural range <>) of std_logic_vector(31 downto 0);
  constant PROG_INIT : word_array(0 to {max(len(words), 1) - 1}) := (
{body if words else '    0 => x"00000000"'}
  );
end package;
""")


if __name__ == "__main__":
    main()
