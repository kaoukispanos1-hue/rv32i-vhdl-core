"""Unit tests for tools/rvasm.py.

Run:  python3 -m pytest tests/ -q

If GNU binutils for RISC-V are installed (riscv64-unknown-elf-as), every base
instruction below is also cross-checked bit-for-bit against GNU as.
"""
import pathlib
import shutil
import subprocess
import sys

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import rvasm  # noqa: E402

# encodings checked by hand against the RISC-V unprivileged spec
KNOWN = {
    "addi x1, x0, 1": 0x00100093,
    "add x3, x1, x2": 0x002081B3,
    "sub x3, x1, x2": 0x402081B3,
    "lui x5, 0x12345": 0x123452B7,
    "lw x5, -4(x6)": 0xFFC32283,
    "sw x2, 8(x1)": 0x0020A423,
    "srai x1, x2, 3": 0x40315093,
    "ebreak": 0x00100073,
}

BASE = [
    "add a0, a1, a2", "sub t0, t1, t2", "sll s0, s1, s2", "slt a3, a4, a5",
    "sltu a6, a7, s3", "xor s4, s5, s6", "srl s7, s8, s9", "sra s10, s11, t3",
    "or t4, t5, t6", "and ra, sp, gp", "addi a0, a0, -2048", "addi a0, a0, 2047",
    "slti a1, a2, -1", "sltiu a1, a2, 100", "xori a1, a2, -1", "ori a1, a2, 0x7ff",
    "andi a1, a2, 0xff", "slli a0, a0, 31", "srli a0, a0, 1", "srai a0, a0, 17",
    "lb a0, 0(sp)", "lh a0, -2(sp)", "lw a0, 2044(sp)", "lbu a0, 1(t0)",
    "lhu a0, -2048(t0)", "sb a0, -1(sp)", "sh a0, 6(sp)", "sw a0, -2048(sp)",
    "lui a0, 0xfffff", "auipc t1, 0x1", "jalr ra, 8(t0)", "ecall", "ebreak",
]
BRANCH_PROG = """
top:
    beq a0, a1, fwd
    bne a0, a1, top
    blt a0, a1, fwd
    bge a0, a1, top
    bltu a0, a1, fwd
    bgeu a0, a1, top
    jal ra, top
    jal x0, fwd
fwd:
    nop
"""

HAVE_GNU = shutil.which("riscv64-unknown-elf-as") is not None


def gnu_assemble(src, tmp_path):
    s, o, b = tmp_path / "t.S", tmp_path / "t.o", tmp_path / "t.bin"
    s.write_text(src + "\n")
    subprocess.run(["riscv64-unknown-elf-as", "-march=rv32i", "-mabi=ilp32",
                    "-mno-relax", "-o", str(o), str(s)], check=True)
    subprocess.run(["riscv64-unknown-elf-objcopy", "-O", "binary", "-j", ".text",
                    str(o), str(b)], check=True)
    data = b.read_bytes()
    return [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]


@pytest.mark.parametrize("line,word", KNOWN.items())
def test_known_encodings(line, word):
    assert rvasm.assemble(line) == [word]


@pytest.mark.skipif(not HAVE_GNU, reason="riscv64-unknown-elf-as not installed")
def test_base_instructions_match_gnu(tmp_path):
    src = "\n".join(BASE)
    assert rvasm.assemble(src) == gnu_assemble(src, tmp_path)


@pytest.mark.skipif(not HAVE_GNU, reason="riscv64-unknown-elf-as not installed")
def test_branches_and_jumps_match_gnu(tmp_path):
    assert rvasm.assemble(BRANCH_PROG) == gnu_assemble(BRANCH_PROG, tmp_path)


def li_value(words):
    """Emulate lui/addi to get the value an li sequence produces."""
    v = 0
    for w in words:
        op = w & 0x7F
        if op == 0x37:
            v = w & 0xFFFFF000
        elif op == 0x13:
            imm = (w >> 20) - (1 << 12 if w >> 31 else 0)
            src_is_x0 = ((w >> 15) & 0x1F) == 0
            v = ((0 if src_is_x0 else v) + imm) & 0xFFFFFFFF
    return v


@pytest.mark.parametrize("val", [0, 1, -1, 2047, -2048, 2048, 0x800, 0xFFF,
                                 0x12345678, 0x7FFFFFFF, -0x80000000, 0xDEADBEEF])
def test_li_loads_any_32bit_value(val):
    assert li_value(rvasm.assemble(f"li a0, {val}")) == val & 0xFFFFFFFF


def test_errors_are_reported():
    with pytest.raises(rvasm.AsmError):
        rvasm.assemble("addi a0, a0, 5000")        # immediate too large
    with pytest.raises(rvasm.AsmError):
        rvasm.assemble("beq a0, a1, nowhere")      # undefined label
    with pytest.raises(rvasm.AsmError):
        rvasm.assemble("frobnicate a0")            # unknown mnemonic
