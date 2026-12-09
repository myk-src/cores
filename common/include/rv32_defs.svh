`ifndef RV32_DEFS_SVH
`define RV32_DEFS_SVH

// -----------------------------------------------------------------------------
// RV32I Major Opcodes (instr[6:0])
// -----------------------------------------------------------------------------
`define OP_R_TYPE   7'b0110011
`define OP_I_TYPE   7'b0010011
`define OP_LOAD     7'b0000011
`define OP_STORE    7'b0100011
`define OP_BRANCH   7'b1100011
`define OP_JALR     7'b1100111
`define OP_JAL      7'b1101111
`define OP_LUI      7'b0110111
`define OP_AUIPC    7'b0010111
`define OP_FENCE    7'b0001111
`define OP_SYSTEM   7'b1110011

// -----------------------------------------------------------------------------
// Branch funct3 Encodings (instr[14:12])
// -----------------------------------------------------------------------------
`define F3_BEQ      3'b000
`define F3_BNE      3'b001
`define F3_BLT      3'b100
`define F3_BGE      3'b101
`define F3_BLTU     3'b110
`define F3_BGEU     3'b111

// -----------------------------------------------------------------------------
// Load / Store funct3 Encodings (instr[14:12])
// -----------------------------------------------------------------------------
`define F3_LB       3'b000
`define F3_LH       3'b001
`define F3_LW       3'b010
`define F3_LBU      3'b100
`define F3_LHU      3'b101

`define F3_SB       3'b000
`define F3_SH       3'b001
`define F3_SW       3'b010

// -----------------------------------------------------------------------------
// Shared ALU Operation Encodings (4-bit)
// -----------------------------------------------------------------------------
`define ALU_ADD     4'b0000
`define ALU_SUB     4'b0001
`define ALU_SLL     4'b0010
`define ALU_SLT     4'b0011
`define ALU_SLTU    4'b0100
`define ALU_XOR     4'b0101
`define ALU_SRL     4'b0110
`define ALU_SRA     4'b0111
`define ALU_OR      4'b1000
`define ALU_AND     4'b1001
`define ALU_PASS_B  4'b1010

// -----------------------------------------------------------------------------
// Immediate Generator Selectors (3-bit)
// -----------------------------------------------------------------------------
`define IMM_I       3'b000
`define IMM_S       3'b001
`define IMM_B       3'b010
`define IMM_U       3'b011
`define IMM_J       3'b100

// -----------------------------------------------------------------------------
// Writeback Result Mux Selectors (2-bit)
// -----------------------------------------------------------------------------
`define WB_ALU      2'b00
`define WB_MEM      2'b01
`define WB_PC4      2'b10

// -----------------------------------------------------------------------------
// Unified Address Map Shared Across All Cores (my.p0 - my.p8)
// -----------------------------------------------------------------------------
`define IMEM_BASE   32'h0000_0000
`define DMEM_BASE   32'h0001_0000
`define TOHOST_ADDR 32'h1000_0000

`endif // RV32_DEFS_SVH
