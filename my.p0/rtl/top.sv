module top #(
  parameter int DATA_WIDTH = 32,
  parameter int MEM_DEPTH  = 1024,
  parameter int NUM_REGS   = 32,
  parameter int READ_PORTS = 2,
) (
  input  logic                  clk, 
  input  logic                  rst_n,
  output logic [DATA_WIDTH-1:0] pc_out,
  output logic [DATA_WIDTH-1:0] alu_result_out
);
  // Internal datapath signals
  logic [DATA_WIDTH-1:0] pc, pc_next, pc_plus4, pc_target;
  logic [DATA_WIDTH-1:0] instr;
  logic [DATA_WIDTH-1:0] rd1, rd2, imm_ext, src_b, alu_result, read_data, result;


  // Control signals
  logic       pc_src, reg_write, mem_write, alu_src, zero;
  logic       branch, jump;
  logic [1:0] result_src;
  logic [2:0] imm_src;
  logic [4:0] alu_control;

  // 1. Program Counter
  assign pc_plus4  = pc + 32'd4;
  assign pc_target = pc + imm_ext;
  assign pc_next   = pc_src ? pc_target : pc_plus4;
  assign pc_src    = (branch & zero) | jump;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) pc <= 32'b0;
    else        pc <= pc_next;
  end

  // 2. Instruction Memory
  mem #(
    .DATA_WIDTH (DATA_WIDTH),
    .DEPTH      (MEM_DEPTH),
    .INIT_FILE  ("program.mem")
  ) u_imem (
    .clk  (clk),
    .we   (1'b0),
    .addr (pc),
    .din  (1'b0),
    .dout (instr)
  );

  // 3. Instruction Decode
  control_unit u_ctrl (
    .op          (instr[6:0]),
    .funct3      (instr[14:12]),
    .funct7_5    (instr[30]),
    .reg_write   (reg_write),
    .imm_src     (imm_src),
    .alu_src     (alu_src),
    .mem_write   (mem_write),
    .result_src  (result_src),
    .branch      (branch),
    .jump        (jump),
    .alu_control (alu_control)
  );

  // 4. Register File
  regfile #(
    .DATA_WIDTH (DATA_WIDTH),
    .NUM_REGS   (NUM_REGS),
    .READ_PORTS (READ_PORTS),
    .ZERO_REG0  (1'b1)
  ) u_regfile (
    .clk   (clk),
    .rst_n (rst_n),
    .we    (reg_write),
    .waddr (inst[11:7]),
    .wdata (result),
    .raddr ('{inst[19:15], inst[24:20]}),
    .rdata ('{rd1, rd2}),
  );

  // 5. Immediate Generator (Sign-Extension Unit)
  always_comb begin
    case (opcode)
      // I-Type Immediates (Arithmetic, Loads, JALR)
      3'b000:  imm_ext = {{20{instr[31]}}, instr[31:20]};

      // S-Type Immediates (Stores)
      3'b001:  imm_ext = {{20{instr[31]}}, instr[31:25], instr[11:7]};

      // B-Type Immediates (Branches) - Includes explicit bit rearrangement & alignment bit 0 = 0
      3'b010:  imm_ext = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};

      // U-Type Immediates (LUI, AUIPC)
      3'b011:  imm_ext = {instr[31:12], 12'b0};

      // J-Type Immediates (JAL) - Includes explicit bit rearrangement & alignment bit 0 = 0
      3'b100:  imm_ext = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

      default: imm_ext = 32'h00000000;
    endcase
  end


  // 6. ALU Operand Mux
  assign src_b = alu_src ? imm_ext : rd2;

  alu u_alu (
    .a      (rd1),
    .b      (src_b),
    .alu_op (alu_control),
    .result (alu_result),
    .zero   (zero)
  );

  // 7. Data Memory
  mem #(
    .DATA_WIDTH (DATA_WIDTH),
    .DEPTH      (MEM_DEPTH),
  ) u_dmem (
    .clk  (clk),
    .we   (mem_write),
    .addr (alu_result),
    .din  (rd2),
    .dout (read_data)
  );

  // 8. Write Back Mux
  always_comb begin
    case (result_src)
      2'b00:   result = alu_result;
      2'b01:   result = read_data;
      2'b10:   result = pc_plus4;
      default: result = alu_result;
    endcase
  end

  assign pc_out         = pc;
  assign alu_result_out = alu_result;

endmodule
