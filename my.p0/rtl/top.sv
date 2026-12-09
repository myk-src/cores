`include "rv32_defs.svh"

module top #(
  parameter int    DATA_WIDTH   = 32,
  parameter int    IMEM_DEPTH   = 4096,
  parameter int    DMEM_DEPTH   = 4096,
  parameter string IMEM_INIT    = "",
  parameter string DMEM_INIT    = "",
  parameter int    RETIRE_WIDTH = 1
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // Standardized Retire / Commit observability interface
  output logic [RETIRE_WIDTH-1:0]       retire_valid,
  output logic [RETIRE_WIDTH-1:0][31:0] retire_pc,
  output logic [RETIRE_WIDTH-1:0][31:0] retire_instr,
  output logic [RETIRE_WIDTH-1:0]       retire_rd_we,
  output logic [RETIRE_WIDTH-1:0][4:0]  retire_rd_addr,
  output logic [RETIRE_WIDTH-1:0][31:0] retire_rd_wdata,

  // Performance event strobes (single-cycle core has no stalls/flushes/mispredicts)
  output logic                          perf_stall,
  output logic                          perf_flush,
  output logic                          perf_branch,
  output logic                          perf_branch_taken,
  output logic                          perf_branch_mispred,

  // Memory-mapped test termination bus
  output logic                          tohost_we,
  output logic [31:0]                   tohost_wdata
);

  localparam int IMEM_AW = $clog2(IMEM_DEPTH);
  localparam int DMEM_AW = $clog2(DMEM_DEPTH);
  localparam logic [31:0] DMEM_END = `DMEM_BASE + (DMEM_DEPTH * 4);

  // Datapath signals
  logic [DATA_WIDTH-1:0] pc, pc_next, pc_plus4, pc_target, jalr_target;
  logic [DATA_WIDTH-1:0] instr;
  logic [DATA_WIDTH-1:0] rd1, rd2, imm_ext;
  logic [DATA_WIDTH-1:0] src_a, src_b, alu_result;
  logic [DATA_WIDTH-1:0] dmem_raw_rdata, dmem_wdata, load_data, result;
  logic [3:0]            dmem_wstrb;

  // Control signals
  logic       reg_write, mem_write, alu_src_a, alu_src_b;
  logic       branch, branch_taken, jump, jalr, pc_src;
  logic [1:0] result_src;
  logic [2:0] imm_src;
  logic [3:0] alu_op;

  // Address decode signals
  logic                  dmem_hit, dmem_we, alu_zero;
  /* verilator lint_off UNUSEDSIGNAL */
  logic [DATA_WIDTH-1:0] dmem_offset;
  /* verilator lint_on UNUSEDSIGNAL */
  logic [IMEM_AW-1:0]    imem_word_addr;
  logic [DMEM_AW-1:0]    dmem_word_addr;

  // Register file port adapters
  logic [1:0][4:0]            rf_raddr;
  logic [1:0][DATA_WIDTH-1:0] rf_rdata;
  logic [0:0][DATA_WIDTH-1:0] imem_dout;
  logic [0:0][DATA_WIDTH-1:0] dmem_dout;

  // ---------------------------------------------------------------------------
  // 1. Program Counter
  // ---------------------------------------------------------------------------
  assign pc_plus4    = pc + 32'd4;
  assign pc_target   = pc + imm_ext;
  assign jalr_target = {alu_result[31:1], 1'b0};
  assign pc_src      = (branch & branch_taken) | jump;
  assign pc_next     = pc_src ? (jalr ? jalr_target : pc_target) : pc_plus4;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) pc <= `IMEM_BASE;
    else        pc <= pc_next;
  end

  // ---------------------------------------------------------------------------
  // 2. Instruction Memory (Combinational Read)
  // ---------------------------------------------------------------------------
  assign imem_word_addr = pc[IMEM_AW+1:2];

  mem #(
    .DATA_WIDTH   (DATA_WIDTH),
    .DEPTH        (IMEM_DEPTH),
    .READ_PORTS   (1),
    .SYNC_READ    (1'b0),
    .INIT_FILE    (IMEM_INIT),
    .PLUSARG_NAME ("IMEM")
  ) u_imem (
    .clk   (clk),
    .we    (1'b0),
    .wstrb (4'b0000),
    .waddr ('0),
    .din   ('0),
    .raddr (imem_word_addr),
    .dout  (imem_dout)
  );

  assign instr = imem_dout[0];

  // ---------------------------------------------------------------------------
  // 3. Instruction Decode & Control
  // ---------------------------------------------------------------------------
  control_unit u_ctrl (
    .op         (instr[6:0]),
    .funct3     (instr[14:12]),
    .funct7_5   (instr[30]),
    .reg_write  (reg_write),
    .imm_src    (imm_src),
    .alu_src_a  (alu_src_a),
    .alu_src_b  (alu_src_b),
    .mem_write  (mem_write),
    .result_src (result_src),
    .branch     (branch),
    .jump       (jump),
    .jalr       (jalr),
    .alu_op     (alu_op)
  );

  // ---------------------------------------------------------------------------
  // 4. Register File
  // ---------------------------------------------------------------------------
  assign rf_raddr[0] = instr[19:15];
  assign rf_raddr[1] = instr[24:20];

  regfile #(
    .DATA_WIDTH  (DATA_WIDTH),
    .NUM_REGS    (32),
    .READ_PORTS  (2),
    .WRITE_PORTS (1),
    .ZERO_REG0   (1'b1),
    .WRITE_FIRST (1'b0)
  ) u_regfile (
    .clk   (clk),
    .rst_n (rst_n),
    .we    (reg_write),
    .waddr (instr[11:7]),
    .wdata (result),
    .raddr (rf_raddr),
    .rdata (rf_rdata)
  );

  assign rd1 = rf_rdata[0];
  assign rd2 = rf_rdata[1];

  // ---------------------------------------------------------------------------
  // 5. Immediate Generator & Branch Comparator
  // ---------------------------------------------------------------------------
  imm_gen u_imm_gen (
    .instr   (instr),
    .imm_src (imm_src),
    .imm_ext (imm_ext)
  );

  branch_comp u_branch_comp (
    .rs1    (rd1),
    .rs2    (rd2),
    .funct3 (instr[14:12]),
    .taken  (branch_taken)
  );

  // ---------------------------------------------------------------------------
  // 6. Execute (ALU)
  // ---------------------------------------------------------------------------
  assign src_a = alu_src_a ? pc      : rd1;
  assign src_b = alu_src_b ? imm_ext : rd2;

  alu u_alu (
    .a      (src_a),
    .b      (src_b),
    .alu_op (alu_op),
    .result (alu_result),
    .zero   (alu_zero)
  );
  logic _unused_ok;
  assign _unused_ok = &{1'b0, alu_zero};

  // ---------------------------------------------------------------------------
  // 7. Data Memory & Load/Store Sub-Word Alignment
  // ---------------------------------------------------------------------------
  assign tohost_we      = rst_n && mem_write && (alu_result == `TOHOST_ADDR);
  assign tohost_wdata   = rd2;

  assign dmem_hit       = (alu_result >= `DMEM_BASE) && (alu_result < DMEM_END);
  assign dmem_offset    = alu_result - `DMEM_BASE;
  assign dmem_word_addr = dmem_offset[DMEM_AW+1:2];
  assign dmem_we        = mem_write && dmem_hit && !tohost_we;

  lsu_align u_lsu_align (
    .funct3         (instr[14:12]),
    .byte_offset    (alu_result[1:0]),
    .store_data_in  (rd2),
    .store_data_out (dmem_wdata),
    .wstrb          (dmem_wstrb),
    .load_data_in   (dmem_raw_rdata),
    .load_data_out  (load_data)
  );

  mem #(
    .DATA_WIDTH   (DATA_WIDTH),
    .DEPTH        (DMEM_DEPTH),
    .READ_PORTS   (1),
    .SYNC_READ    (1'b0),
    .INIT_FILE    (DMEM_INIT),
    .PLUSARG_NAME ("DMEM")
  ) u_dmem (
    .clk   (clk),
    .we    (dmem_we),
    .wstrb (dmem_wstrb),
    .waddr (dmem_word_addr),
    .din   (dmem_wdata),
    .raddr (dmem_word_addr),
    .dout  (dmem_dout)
  );

  assign dmem_raw_rdata = dmem_hit ? dmem_dout[0] : 32'h0000_0000;

  // ---------------------------------------------------------------------------
  // 8. Writeback Mux
  // ---------------------------------------------------------------------------
  always_comb begin
    case (result_src)
      `WB_ALU: result = alu_result;
      `WB_MEM: result = load_data;
      `WB_PC4: result = pc_plus4;
      default: result = alu_result;
    endcase
  end

  // ---------------------------------------------------------------------------
  // 9. Standardized Retire & Performance Observability Outputs
  // ---------------------------------------------------------------------------
  assign retire_valid[0]    = rst_n;
  assign retire_pc[0]       = pc;
  assign retire_instr[0]    = instr;
  assign retire_rd_we[0]    = rst_n && reg_write && (instr[11:7] != 5'd0);
  assign retire_rd_addr[0]  = instr[11:7];
  assign retire_rd_wdata[0] = result;

  assign perf_stall          = 1'b0;
  assign perf_flush          = 1'b0;
  assign perf_branch         = rst_n && branch;
  assign perf_branch_taken   = rst_n && branch && branch_taken;
  assign perf_branch_mispred = 1'b0;

endmodule
