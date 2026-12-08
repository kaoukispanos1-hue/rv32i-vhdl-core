# rv32i-vhdl-core

A small, readable **RISC-V RV32I processor in VHDL**, with its own assembler,
self-checking test programs and a DE10-Lite board top level.
Written as a learning and portfolio project: the goal is a core that is easy
to read end to end (about 300 lines of RTL), fully tested in simulation, and
a solid base for pipelining, caches or custom instructions later.

[![CI](https://github.com/kaoukispanos1-hue/rv32i-vhdl-core/actions/workflows/ci.yml/badge.svg)](https://github.com/kaoukispanos1-hue/rv32i-vhdl-core/actions/workflows/ci.yml)

## Status (honest)

| Part | State |
|---|---|
| RV32I base ISA (37 instructions, no CSRs) | done, passes all 6 test programs in GHDL |
| Assembler `tools/rvasm.py` | done, 23 unit tests, base instructions match GNU `as` bit for bit |
| SoC: 4 KiB RAM + LEDs / HEX / switches / TOHOST | done, simulated |
| DE10-Lite top + demo program | simulated (`tb_demo`), VHDL-93 clean; **not yet compiled in Quartus or run on the board** |
| ECALL / EBREAK / illegal opcode | halt the core (`trap` = 1), no exception handling |
| Misaligned accesses | not trapped (software must keep them aligned) |

## Architecture

Multi-cycle, no pipeline: **3 clocks per instruction, 4 for loads**. Simple to
reason about, maps onto block RAM with a synchronous read port.

```mermaid
stateDiagram-v2
    [*] --> FETCH
    FETCH --> DECODE: mem read PC
    DECODE --> EXEC: IR := mem_rdata
    EXEC --> FETCH: ALU / branch / jump / store
    EXEC --> MEM: load
    MEM --> FETCH: write back load data
    EXEC --> HALT: ecall / ebreak / illegal
```

```
            +-----------------------------------------------+
            |                 rv32i_core                    |
 mem_rdata->|  IR --> decode --> regfile (32x32) --> ALU ---|--> mem_addr / wdata / be
            |   ^                     |             branch  |
            |   +---- PC <-- next-PC logic <--------+       |
            +-----------------------------------------------+
                     |                       |
               ram_be (4 KiB)        memory-mapped I/O (0x1000_00xx)
```

Memory map (`rtl/rv32i_soc.vhd`):

| Address | Use |
|---|---|
| `0x0000_0000`-`0x0000_0FFF` | RAM: code, data, stack |
| `0x1000_0000` | LEDs (write, 10 bits) |
| `0x1000_0004` | HEX displays (write, 24 bits) |
| `0x1000_0008` | TOHOST: `1` = pass, `(n<<1)\|1` = fail in sub-test n |
| `0x1000_0010` | switches (read) |

## Repository layout

```
rtl/        rv32i_core.vhd  ram_be.vhd  rv32i_soc.vhd  rv32i_pkg.vhd  prog_init_pkg.vhd (generated)
tb/         tb_soc.vhd (runs one program)  tb_demo.vhd (board demo)
tools/      rvasm.py (assembler)  run_tests.py (assemble + simulate everything)
tests/asm/  alu  branch  loadstore  jump  fib  sort   (self-checking programs)
tests/      test_rvasm.py (pytest)
demo/       blinky.S (board demo)
boards/de10lite/  top level, .qpf/.qsf/.sdc
```

## How to run

Requirements: [GHDL](https://ghdl.github.io/ghdl/) 4.x, Python 3.9+, pytest.
Optional: `binutils-riscv64-unknown-elf` (lets the tests compare against GNU as).

```bash
python3 -m pytest tests -q          # assembler unit tests
python3 tools/run_tests.py          # every program on the core + board demo
python3 tools/run_tests.py fib      # one program
python3 tools/run_tests.py --wave fib   # also writes build/fib.ghw (open in GTKWave / Surfer)
```

Results from the last run (GHDL 4.1, Ubuntu 24.04):

```
PASS  alu        PASS (259 cycles)
PASS  branch     PASS (181 cycles)
PASS  fib        PASS (65119 cycles)      recursive fib(15) = 610
PASS  jump       PASS (141 cycles)
PASS  loadstore  PASS (179 cycles)
PASS  sort       PASS (7156 cycles)       bubble sort of 16 words
PASS  demo       blinky.S on the SoC, SW=0
7/7 programs passed
```

### On the DE10-Lite (untested so far)

1. `python3 tools/rvasm.py demo/blinky.S -o build/blinky.hex --vhdl rtl/prog_init_pkg.vhd`
2. Open `boards/de10lite/de10lite_rv32i.qpf` in Quartus Prime Lite, compile, program.
3. Expected: a light bouncing across LEDR, the bounce count on HEX, SW sets the speed,
   KEY0 resets. LEDR9 stays on if the core traps.

Write your own program, assemble it with `--vhdl rtl/prog_init_pkg.vhd`, recompile.
(`tb_demo` assembles `demo/blinky.S` itself, so the tests pass whatever program is in `prog_init_pkg.vhd`.)

## Design notes

- **Why multi-cycle?** A synchronous block RAM returns data one clock after the
  address. Fetch -> decode -> execute as separate states makes that latency
  explicit, and there are no hazards to handle. A 5-stage pipeline is the
  natural next step (see roadmap).
- **Immediates** are built from raw `std_logic_vector` slices first, then
  `resize(signed(...))`. Writing `signed(a & b)` directly is ambiguous in VHDL.
- **x0** is never written (`write_rd` checks `rd /= 0`), so reads return zero for free.
- **Program loading** uses a generated VHDL constant for synthesis
  (`prog_init_pkg.vhd`) and a hex file read with `std.textio` for simulation,
  so every test program runs without re-analysing the design.

## How to extend this (step by step)

1. **Add a test first.** Copy `tests/asm/alu.S`, write the instructions and the
   expected values, run `python3 tools/run_tests.py yourtest`. Watch it fail.
2. **Count cycles.** Add a `cycle` counter at `0x1000_0020` in `rv32i_soc.vhd`,
   read it from a program, and measure CPI for `fib`.
3. **Add the M extension** (`mul`, `div`): new opcodes in `rv32i_core.vhd` under
   `OP_REG` with `funct7 = 0000001`, a multi-cycle divider state, and new
   encodings in `rvasm.py` (`R_OPS`). Test against the GNU assembler.
4. **Add a UART** (reuse the one from the `vhdl-serial-ip` repo) as an I/O
   register, then print "hello" from assembly.
5. **Pipeline it** (IF/ID/EX/MEM/WB) with forwarding and a load-use stall. Keep
   the same SoC and tests: if all programs still pass, the pipeline is right.
6. **Run real C code:** install a RISC-V GCC, link at address 0 with a 4 KiB
   linker script, convert the binary to hex with `objcopy -O verilog` or a short script.

## Roadmap

- [ ] Compile in Quartus, report Fmax and resource use on the MAX 10
- [ ] Run on the DE10-Lite
- [ ] M extension
- [ ] UART + `printf` from C
- [ ] 5-stage pipeline, then compare CPI and Fmax with this version
- [ ] Run the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) (rv32ui)

## References

- The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA
- D. Harris and S. Harris, *Digital Design and Computer Architecture, RISC-V Edition*

## License

MIT, see [LICENSE](LICENSE).
