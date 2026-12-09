module control_unit (
  input logic [6:0] op,
  input logic [2:0] funct3,
  input logic   funct7_5,
  output  logic   reg_write,
  output  logic [1:0] imm_src,
  output  logic   alu_src,
  output  logic   mem_write,
  output  logic [1:0] result_src,
  output  logic   branch,
  output  logic   jump,
  output  logic [4:0] alu_op
);

  // --- RISC-V Major Opcodes ---
  localparam OP_R_TYPE   = 7'b0110011;
  localparam OP_I_TYPE   = 7'b0010011;
  localparam OP_LOAD     = 7'b0000011;
  localparam OP_STORE    = 7'b0100011;
  localparam OP_BRANCH   = 7'b1100011;
  localparam OP_JALR     = 7'b1100111;
  localparam OP_JAL    = 7'b1101111;
  localparam OP_LUI    = 7'b0110111;
  localparam OP_AUIPC    = 7'b0010111;

  always_comb begin
    reg_write = 1'b0;
    imm_src   = 2'b00;
    alu_src   = 1'b0;
    mem_write = 1'b0;
    result_src  = 2'b00;
    branch    = 1'b0;
    jump    = 1'b0;
    alu_op    = 4'b0000;

    case (op)
      // Register-Register Operations (R-type)
      OP_R_TYPE: begin
        reg_write = 1'b1;
        alu_src   = 1'b0;   // Operand B is register source 2 (rs2)
        result_src  = 2'b00;  // Write back ALU result

        case (funct3)
          3'b000  : alu_op = funct7_5 ? 4'b0001 : 4'b0000; // SUB : ADD
          3'b001  : alu_op = 4'b0010; // SLL
          3'b010  : alu_op = 4'b0011; // SLT
          3'b011  : alu_op = 4'b0100; // SLTU
          3'b100  : alu_op = 4'b0101; // XOR
          3'b101  : alu_op = funct7_5 ? 4'b0111 : 4'b0110; // SRA : SRL
          3'b110  : alu_op = 4'b1000; // OR
          3'b111  : alu_op = 4'b1001; // AND
          default : alu_op = 4'b0000;
        endcase
      end

      // Register-Immediate Operations (I-type)
      OP_I_TYPE: begin
        reg_write = 1'b1;
        alu_src   = 1'b1;   // Operand B is Immediate
        result_src  = 2'b00;  // Write back ALU result
        imm_src   = 3'b000;

        case (funct3)
          3'b000: alu_op = 4'b0000; // ADDI
          3'b001: alu_op = 4'b0010; // SLLI
          3'b010: alu_op = 4'b0011; // SLTI
          3'b011: alu_op = 4'b0100; // SLTIU
          3'b100: alu_op = 4'b0101; // XORI
          3'b101: alu_op = funct7_5 ? 4'b0111 : 4'b0110; // SRAI : SRLI
          3'b110: alu_op = 4'b1000; // ORI
          3'b111: alu_op = 4'b1001; // ANDI
          default: alu_op = 4'b0000;
        endcase
      end
      
      // Memory Load Operations (I-type)
      OP_LOAD: begin
        reg_write = 1'b1;
        alu_src   = 1'b1; // Add offset to base address
        alu_op    = 4'b0000; // ADD for address calculation
        result_src  = 2'b01; // Select memory data for write back
        imm_src   = 3'b000;
      end

      // Memory Store Operations (S-type)
      OP_STORE: begin
        mem_write = 1'b1;
        alu_src   = 1'b1;   // Add offset to base address
        alu_op    = 4'b0000;  // ADD for address calculation
        imm_src   = 3'b001;
      end

      // Conditional Branch Operations (B-type)
      OP_BRANCH: begin
        branch    = 1'b1;
        alu_src   = 1'b0; // Compare rs1 and rs2
        imm_src   = 3'b010;
        
        case (funct3)
          3'b000: alu_op = 4'b0001; // BEQ (SUB for zero flag)
          3'b001: alu_op = 4'b1010; // BNE
          3'b100: alu_op = 4'b0011; // BLT (SLT)
          3'b101: alu_op = 4'b1011; // BGE
          3'b110: alu_op = 4'b0100; // BLTU (SLTU)
          3'b111: alu_op = 4'b1100; // BGEU
          default: alu_op = 4'b0001;
        endcase
      end

      // Jump and Link Register (JALR)
      OP_JALR: begin
        reg_write = 1'b1;
        alu_src   = 1'b1; 
        alu_op    = 4'b0000; // Target address = rs1 + immediate
        result_src  = 2'b10;   // Write back PC + 4 (save return address)
        jump    = 1'b1;
        imm_src   = 3'b000;
      end

      // Jump and Link (JAL)
      OP_JAL: begin
        reg_write = 1'b1;
        result_src  = 2'b10; // Write back PC + 4 (save return address)
        jump    = 1'b1;
        imm_src   = 3'b100;
      end

      // Load Upper Immediate (LUI)
      OP_LUI: begin
        reg_write = 1'b1;
        alu_src   = 1'b1;
        alu_op    = 4'b1101; // LUI operation (pass immediate directly)
        result_src  = 2'b00;
        imm_src   = 3'b011;
      end

      // Add Upper Immediate to PC (AUIPC)
      OP_AUIPC: begin
        reg_write = 1'b1;
        alu_src   = 1'b1;
        alu_op    = 4'b1110; // AUIPC operation (PC + immediate)
        result_src  = 2'b00;
        imm_src   = 3'b011;
      end

      // Default case for unhandled instruction types
      default: begin
        // Handle other instruction types as needed
      end
    endcase
  end

endmodule
