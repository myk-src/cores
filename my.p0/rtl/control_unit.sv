`include "rv32_defs.svh"

module control_unit (
  input  logic [6:0] op,
  input  logic [2:0] funct3,
  input  logic       funct7_5,
  output logic       reg_write,
  output logic [2:0] imm_src,
  output logic       alu_src_a,   // 0 = rs1, 1 = PC (AUIPC)
  output logic       alu_src_b,   // 0 = rs2, 1 = imm_ext
  output logic       mem_write,
  output logic [1:0] result_src,
  output logic       branch,
  output logic       jump,
  output logic       jalr,
  output logic [3:0] alu_op
);

  always_comb begin
    reg_write  = 1'b0;
    imm_src    = `IMM_I;
    alu_src_a  = 1'b0;
    alu_src_b  = 1'b0;
    mem_write  = 1'b0;
    result_src = `WB_ALU;
    branch     = 1'b0;
    jump       = 1'b0;
    jalr       = 1'b0;
    alu_op     = `ALU_ADD;

    case (op)
      // Register-Register Operations (R-type)
      `OP_R_TYPE: begin
        reg_write  = 1'b1;
        alu_src_b  = 1'b0;
        result_src = `WB_ALU;

        case (funct3)
          3'b000: alu_op = funct7_5 ? `ALU_SUB : `ALU_ADD;
          3'b001: alu_op = `ALU_SLL;
          3'b010: alu_op = `ALU_SLT;
          3'b011: alu_op = `ALU_SLTU;
          3'b100: alu_op = `ALU_XOR;
          3'b101: alu_op = funct7_5 ? `ALU_SRA : `ALU_SRL;
          3'b110: alu_op = `ALU_OR;
          3'b111: alu_op = `ALU_AND;
        endcase
      end

      // Register-Immediate Operations (I-type)
      `OP_I_TYPE: begin
        reg_write  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_I;
        result_src = `WB_ALU;

        case (funct3)
          3'b000: alu_op = `ALU_ADD;
          3'b001: alu_op = `ALU_SLL;
          3'b010: alu_op = `ALU_SLT;
          3'b011: alu_op = `ALU_SLTU;
          3'b100: alu_op = `ALU_XOR;
          3'b101: alu_op = funct7_5 ? `ALU_SRA : `ALU_SRL;
          3'b110: alu_op = `ALU_OR;
          3'b111: alu_op = `ALU_AND;
        endcase
      end

      // Memory Load Operations (I-type)
      `OP_LOAD: begin
        reg_write  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_I;
        alu_op     = `ALU_ADD;
        result_src = `WB_MEM;
      end

      // Memory Store Operations (S-type)
      `OP_STORE: begin
        mem_write  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_S;
        alu_op     = `ALU_ADD;
      end

      // Conditional Branch Operations (B-type)
      `OP_BRANCH: begin
        branch     = 1'b1;
        imm_src    = `IMM_B;
      end

      // Jump and Link Register (JALR)
      `OP_JALR: begin
        reg_write  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_I;
        alu_op     = `ALU_ADD;
        result_src = `WB_PC4;
        jump       = 1'b1;
        jalr       = 1'b1;
      end

      // Jump and Link (JAL)
      `OP_JAL: begin
        reg_write  = 1'b1;
        imm_src    = `IMM_J;
        result_src = `WB_PC4;
        jump       = 1'b1;
      end

      // Load Upper Immediate (LUI)
      `OP_LUI: begin
        reg_write  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_U;
        alu_op     = `ALU_PASS_B;
        result_src = `WB_ALU;
      end

      // Add Upper Immediate to PC (AUIPC)
      `OP_AUIPC: begin
        reg_write  = 1'b1;
        alu_src_a  = 1'b1;
        alu_src_b  = 1'b1;
        imm_src    = `IMM_U;
        alu_op     = `ALU_ADD;
        result_src = `WB_ALU;
      end

      default: begin
        // Unhandled opcodes act as NOP
      end
    endcase
  end

endmodule
