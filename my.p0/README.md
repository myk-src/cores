# `my.p0` — Combinational Single-Cycle RV32I Core

Baseline single-cycle RV32I processor executing fetch, decode, execute, memory access, and writeback within a single clock cycle (`CPI = 1.00`, `IPC = 1.00`).

## Supported ISA (Full Base RV32I)

- **Register-Register ALU**: `ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND`
- **Register-Immediate ALU**: `ADDI`, `SLTI`, `SLTIU`, `XORI`, `ORI`, `ANDI`, `SLLI`, `SRLI`, `SRAI`
- **Upper Immediate**: `LUI`, `AUIPC`
- **Loads & Stores**: `LB`, `LH`, `LW`, `LBU`, `LHU`, `SB`, `SH`, `SW`
- **Branches**: `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`
- **Jumps**: `JAL`, `JALR`

## Modules Used

- **Core-specific (`my.p0/rtl/`)**: `control_unit.sv`, `top.sv`
- **Shared (`common/rtl/`)**: `mem.sv` (`SYNC_READ=0`), `regfile.sv`, `alu.sv`, `branch_comp.sv`, `imm_gen.sv`, `lsu_align.sv`
- **Shared Header (`common/include/`)**: `rv32_defs.svh`

## Running Tests

```bash
make lint CORE=my.p0
make test CORE=my.p0
```