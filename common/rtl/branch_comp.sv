`include "rv32_defs.svh"

module branch_comp (
  input  logic [31:0] rs1,
  input  logic [31:0] rs2,
  input  logic [2:0]  funct3,
  output logic        taken
);

  logic signed [31:0] rs1_signed;
  logic signed [31:0] rs2_signed;

  assign rs1_signed = $signed(rs1);
  assign rs2_signed = $signed(rs2);

  always_comb begin
    case (funct3)
      `F3_BEQ:  taken = (rs1 == rs2);
      `F3_BNE:  taken = (rs1 != rs2);
      `F3_BLT:  taken = (rs1_signed <  rs2_signed);
      `F3_BGE:  taken = (rs1_signed >= rs2_signed);
      `F3_BLTU: taken = (rs1 <  rs2);
      `F3_BGEU: taken = (rs1 >= rs2);
      default:  taken = 1'b0;
    endcase
  end

endmodule
