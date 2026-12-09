`include "rv32_defs.svh"

module imm_gen (
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] instr,
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [2:0]  imm_src,
  output logic [31:0] imm_ext
);

  always_comb begin
    case (imm_src)
      // I-Type (Arithmetic Imm, Loads, JALR)
      `IMM_I:  imm_ext = {{20{instr[31]}}, instr[31:20]};

      // S-Type (Stores)
      `IMM_S:  imm_ext = {{20{instr[31]}}, instr[31:25], instr[11:7]};

      // B-Type (Branches) - bit 0 is always 0
      `IMM_B:  imm_ext = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};

      // U-Type (LUI, AUIPC)
      `IMM_U:  imm_ext = {instr[31:12], 12'b0};

      // J-Type (JAL) - bit 0 is always 0
      `IMM_J:  imm_ext = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

      default: imm_ext = 32'h0000_0000;
    endcase
  end

endmodule
