#!/usr/bin/env python3
"""Assemble every tests/asm/*.S program and run it on the core in GHDL.

    python3 tools/run_tests.py            # all programs
    python3 tools/run_tests.py fib sort   # selected programs
    python3 tools/run_tests.py --wave fib # also dump build/fib.ghw
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
SOURCES = ["rtl/rv32i_pkg.vhd", "rtl/prog_init_pkg.vhd", "rtl/rv32i_core.vhd", "rtl/ram_be.vhd",
           "rtl/rv32i_soc.vhd", "tb/tb_soc.vhd", "tb/tb_demo.vhd"]
sys.path.insert(0, str(ROOT / "tools"))
import rvasm  # noqa: E402


def sh(cmd):
    return subprocess.run(cmd, cwd=BUILD, capture_output=True, text=True)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    wave = "--wave" in sys.argv
    BUILD.mkdir(exist_ok=True)
    # 1. analyse + elaborate once (design files are VHDL-93 compatible,
    #    the testbench uses VHDL-2008)
    for src in SOURCES:
        r = sh(["ghdl", "-a", "--std=08", str(ROOT / src)])
        if r.returncode:
            sys.exit(r.stderr)
    for tb in ("tb_soc", "tb_demo"):
        r = sh(["ghdl", "-e", "--std=08", tb])
        if r.returncode:
            sys.exit(r.stderr)

    progs = sorted((ROOT / "tests" / "asm").glob("*.S"))
    if args:
        progs = [p for p in progs if p.stem in args]
    failed = 0
    for p in progs:
        hexfile = BUILD / (p.stem + ".hex")
        words = rvasm.assemble(p.read_text())
        hexfile.write_text("".join(f"{w:08x}\n" for w in words))
        cmd = ["ghdl", "-r", "--std=08", "tb_soc", f"-gPROG={hexfile}",
               "--ieee-asserts=disable-at-0"]
        if wave:
            cmd.append(f"--wave={p.stem}.ghw")
        r = sh(cmd)
        out = r.stdout + r.stderr
        ok = "PASS" in out and r.returncode == 0
        line = next((l for l in out.splitlines() if "PASS" in l or "FAIL" in l), out.strip())
        print(f"{'PASS' if ok else 'FAIL'}  {p.stem:<10} {line.split('):')[-1].strip()}")
        failed += not ok
    if not args:                       # board demo (program from prog_init_pkg)
        # same program as the board, with a 64x shorter delay loop for simulation
        src = (ROOT / "demo" / "blinky.S").read_text()
        src = src.replace(".equ DELAY_SHIFT, 18", ".equ DELAY_SHIFT, 12")
        demo_hex = BUILD / "blinky_sim.hex"
        demo_hex.write_text("".join(f"{w:08x}\n" for w in rvasm.assemble(src)))
        r = sh(["ghdl", "-r", "--std=08", "tb_demo", f"-gPROG={demo_hex}",
                "--ieee-asserts=disable-at-0"])
        ok = "PASS" in r.stdout and r.returncode == 0
        print(f"{'PASS' if ok else 'FAIL'}  {'demo':<10} blinky.S on the SoC, SW=0")
        failed += not ok
        progs.append("demo")
    print(f"\n{len(progs) - failed}/{len(progs)} programs passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
