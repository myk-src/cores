# Cores — RISC-V Processor Architecture Progression (SystemVerilog)

A progressive series of 9 RISC-V processor implementations in SystemVerilog (`my.p0` through `my.p8`), sharing a single parameterized RTL library (`common/`) and a unified verification & performance-benchmarking harness (`tests/`).

## Processor Roadmap

| Folder | Core | Key Microarchitectural Focus |
|---|---|---|
| `my.p0` | **1: Combinational Single-Cycle RV32I** | Baseline RV32I datapath, CPI = 1.00 reference |
| `my.p1` | **2: 3-Stage Collapsed Pipeline** | IF / ID+EX / MEM+WB pipeline registers & branch flush |
| `my.p2` | **3: Classic 5-Stage Pipeline with Interlocks** | IF/ID/EX/MEM/WB + hazard detection stalls |
| `my.p3` | **4: Hardware Forwarding Unit** | EX/MEM & MEM/WB bypass paths (only load-use stalls remain) |
| `my.p4` | **5: Multi-Cycle RV32M Extension** | Iterative/pipelined Multiplier & Divider + functional-unit stalls |
| `my.p5` | **6: Branch Prediction** | BTB & 2-bit / GShare direction predictor + mispredict recovery |
| `my.p6` | **7: CSRs & Trap Handling (Zicsr)** | `mstatus`/`mtvec`/`mepc`/`mcause`/`mcycle`/`minstret`, exceptions & `mret` |
| `my.p7` | **8: TCM & Bus Interface** | Tightly Coupled Memory + AXI-Lite / Wishbone bus with wait states |
| `my.p8` | **9: In-Order Dual-Issue Superscalar** | 2-wide fetch/decode/issue/retire (`RETIRE_WIDTH=2`), IPC > 1.0 |

---

## Repository Structure

```text
cores/
├── Makefile                    # Unified lint / test / compare / clean entry points
├── common/
│   ├── common.f                # Library search path (-y common/rtl +libext+.sv) & +incdir+common/include
│   ├── include/
│   │   └── rv32_defs.svh       # Header-only ISA opcodes, ALU ops, immediate selectors, memory map
│   └── rtl/                    # Reusable modules compiled externally (no SV module imports)
│       ├── alu.sv
│       ├── branch_comp.sv
│       ├── imm_gen.sv
│       ├── lsu_align.sv
│       ├── mem.sv              # Parameterized: SYNC_READ, READ_PORTS, byte wstrb, +IMEM/+DMEM init
│       └── regfile.sv          # Parameterized: READ_PORTS, WRITE_PORTS, WRITE_FIRST, ZERO_REG0
├── my.p0/                      # Each core has core.json, files.f, and rtl/*.sv
│   ├── core.json
│   ├── files.f
│   └── rtl/
│       ├── control_unit.sv
│       └── top.sv
└── tests/                      # Shared across all cores (my.p0 - my.p8)
    ├── tb/core_tb.sv           # Single SystemVerilog testbench with metrics & trace
    ├── common/                 # Shared link.ld & test_macros.h
    ├── suites/
    │   ├── rv32i/              # 8 directed ISA & hazard torture suites
    │   └── benchmarks/         # Algorithmic benchmarks (fib, sum_array, bubblesort, ilp_streams)
    └── runner/run_tests.py     # Builds core once with Verilator, runs tests, prints & saves metrics
```

### How Common Modules Are Compiled (No Module `import`)

- **Shared RTL modules** live in `common/rtl/` and are resolved automatically via `-f common/common.f` (`-y common/rtl +libext+.sv`). Only modules instantiated by a core are compiled.
- **Shared constants** live in `common/include/rv32_defs.svh` and are included via `` `include "rv32_defs.svh" `` where needed.

---

## Unified Memory Map & Standardized `top` Contract

Every core (`my.p0`–`my.p8`) shares the same address map so identical test binaries run across both Harvard (`my.p0`–`my.p6`) and unified-bus/TCM (`my.p7`–`my.p8`) architectures:

| Address Range | Region |
|---|---|
| `0x0000_0000 – 0x0000_3FFF` | Instruction Memory (`.text`, 16 KB) |
| `0x0001_0000 – 0x0001_3FFF` | Data Memory (`.rodata`, `.data`, `.bss`, stack, 16 KB) |
| `0x1000_0000` | Memory-mapped `TOHOST` (`1` = PASS, non-1 = FAIL code) |

Every core's `rtl/top.sv` exposes the standardized observability ports (`retire_*`, `perf_*`, `tohost_*`, parameterized by `RETIRE_WIDTH`) so `tests/tb/core_tb.sv` works unchanged across all 9 cores.

---

## Toolchain Setup

### Ubuntu / Debian
```bash
sudo apt-get install verilator gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf make python3
```

### NixOS / Home Manager
Add the following to your `home.packages` (in `home.nix`):
```nix
home.packages = with pkgs; [
  verilator
  gnumake
  python3
  # RISC-V bare-metal cross-compiler (provides riscv32-none-elf-gcc & objcopy; auto-detected by run_tests.py)
  pkgsCross.riscv32-embedded.buildPackages.gcc
  # Optional waveform viewers for VCD=1 debugging:
  # surfer
  # gtkwave
];
```
*(If you prefer a 64-bit toolchain capable of `-march=rv32i -mabi=ilp32`, `pkgsCross.riscv64-embedded.buildPackages.gcc` also works automatically, or set `RISCV_PREFIX=...`.)*

---

## Usage

```bash
# Lint a core (Verilator -Wall)
make lint CORE=my.p0

# Run all suites & benchmarks for a core and print performance metrics
make test CORE=my.p0

# Run a single suite
make test CORE=my.p0 SUITE=rv32i
make test CORE=my.p0 SUITE=benchmarks

# Debug a single test with commit trace and VCD waveform
make test CORE=my.p0 TEST=08_hazards TRACE=1 VCD=1

# Compare saved metrics across all tested cores (my.p0 vs my.p1 vs ...)
make compare

# Clean build artifacts
make clean
```

### Adding a New Core (e.g., `my.p1`)

1. Create `my.p1/core.json`, `my.p1/files.f`, and `my.p1/rtl/top.sv` (plus core-specific RTL).
2. Run `make lint CORE=my.p1` and `make test CORE=my.p1`.
3. Run `make compare` to see side-by-side CPI, IPC, stall %, flush %, and branch accuracy against previous cores.
