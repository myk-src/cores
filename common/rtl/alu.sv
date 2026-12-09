`include "rv32_defs.svh"

module alu (
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  logic [3:0]  alu_op,
  output logic [31:0] result,
  output logic        zero
);

  logic signed [31:0] a_signed;
  logic signed [31:0] b_signed;

  assign a_signed = $signed(a);
  assign b_signed = $signed(b);

  always_comb begin
    result = 32'b0;

    unique case (alu_op)
      `ALU_ADD:    result = a + b;
      `ALU_SUB:    result = a - b;
      `ALU_SLL:    result = a << b[4:0];
      `ALU_SLT:    result = (a_signed < b_signed) ? 32'd1 : 32'd0;
      `ALU_SLTU:   result = (a < b) ? 32'd1 : 32'd0;
      `ALU_XOR:    result = a ^ b;
      `ALU_SRL:    result = a >> b[4:0];
      `ALU_SRA:    result = $unsigned(a_signed >>> b[4:0]);
      `ALU_OR:     result = a | b;
      `ALU_AND:    result = a & b;
      `ALU_PASS_B: result = b;
      default:     result = 32'b0;
    endcase

    zero = (result == 32'b0);
  end

endmodule
