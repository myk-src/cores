`timescale 1ns/1ps
`include "rv32_defs.svh"

`ifndef RETIRE_WIDTH
  `define RETIRE_WIDTH 1
`endif

module core_tb;

  localparam int RETIRE_W = `RETIRE_WIDTH;

  logic                        clk;
  logic                        rst_n;

  logic [RETIRE_W-1:0]         retire_valid;
  logic [RETIRE_W-1:0][31:0]   retire_pc;
  logic [RETIRE_W-1:0][31:0]   retire_instr;
  logic [RETIRE_W-1:0]         retire_rd_we;
  logic [RETIRE_W-1:0][4:0]    retire_rd_addr;
  logic [RETIRE_W-1:0][31:0]   retire_rd_wdata;

  logic                        perf_stall;
  logic                        perf_flush;
  logic                        perf_branch;
  logic                        perf_branch_taken;
  logic                        perf_branch_mispred;

  logic                        tohost_we;
  logic [31:0]                 tohost_wdata;

  // DUT instantiation (standardized contract across my.p0 - my.p8)
  top #(
    .DATA_WIDTH   (32),
    .IMEM_DEPTH   (4096),
    .DMEM_DEPTH   (4096),
    .RETIRE_WIDTH (RETIRE_W)
  ) u_dut (
    .clk                 (clk),
    .rst_n               (rst_n),
    .retire_valid        (retire_valid),
    .retire_pc           (retire_pc),
    .retire_instr        (retire_instr),
    .retire_rd_we        (retire_rd_we),
    .retire_rd_addr      (retire_rd_addr),
    .retire_rd_wdata     (retire_rd_wdata),
    .perf_stall          (perf_stall),
    .perf_flush          (perf_flush),
    .perf_branch         (perf_branch),
    .perf_branch_taken   (perf_branch_taken),
    .perf_branch_mispred (perf_branch_mispred),
    .tohost_we           (tohost_we),
    .tohost_wdata        (tohost_wdata)
  );

  // 100 MHz clock (10 ns period)
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // Counters & metrics
  longint unsigned cycles;
  longint unsigned instret;
  longint unsigned stall_cycles;
  longint unsigned flush_cycles;
  longint unsigned branches;
  longint unsigned branches_taken;
  longint unsigned branch_mispreds;

  // Dynamic instruction mix counters
  longint unsigned mix_alu;
  longint unsigned mix_load;
  longint unsigned mix_store;
  longint unsigned mix_branch;
  longint unsigned mix_jump;
  longint unsigned mix_upper;
  longint unsigned mix_muldiv;
  longint unsigned mix_csr;
  longint unsigned mix_other;

  // Runtime plusargs
  int unsigned max_cycles;
  bit          trace_en;
  string       vcd_path;

  string       status_str;
  logic [31:0] exit_code;

  /* verilator lint_off UNUSEDSIGNAL */
  task automatic classify_instr(input logic [31:0] insn);
  /* verilator lint_on UNUSEDSIGNAL */
    logic [6:0] op;
    logic [6:0] funct7;
    op     = insn[6:0];
    funct7 = insn[31:25];
    case (op)
      `OP_R_TYPE: begin
        if (funct7 == 7'b0000001) mix_muldiv++;
        else                      mix_alu++;
      end
      `OP_I_TYPE:  mix_alu++;
      `OP_LOAD:    mix_load++;
      `OP_STORE:   mix_store++;
      `OP_BRANCH:  mix_branch++;
      `OP_JAL,
      `OP_JALR:    mix_jump++;
      `OP_LUI,
      `OP_AUIPC:   mix_upper++;
      `OP_SYSTEM:  mix_csr++;
      default:     mix_other++;
    endcase
  endtask

  task automatic emit_metrics();
    $display(
      "METRICS_JSON: {\"status\":\"%s\",\"exit_code\":%0d,\"cycles\":%0d,\"instret\":%0d,\"stall_cycles\":%0d,\"flush_cycles\":%0d,\"branches\":%0d,\"branches_taken\":%0d,\"branch_mispreds\":%0d,\"mix\":{\"alu\":%0d,\"load\":%0d,\"store\":%0d,\"branch\":%0d,\"jump\":%0d,\"upper\":%0d,\"muldiv\":%0d,\"csr\":%0d,\"other\":%0d}}",
      status_str, exit_code, cycles, instret, stall_cycles, flush_cycles,
      branches, branches_taken, branch_mispreds,
      mix_alu, mix_load, mix_store, mix_branch, mix_jump, mix_upper, mix_muldiv, mix_csr, mix_other
    );
  endtask

  initial begin
    max_cycles = 50000;
    trace_en   = 1'b0;
    vcd_path   = "";

    void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
    void'($value$plusargs("TRACE=%d", trace_en));
    if ($value$plusargs("VCD=%s", vcd_path) && (vcd_path != "")) begin
      $dumpfile(vcd_path);
      $dumpvars(0, core_tb);
    end

    cycles          = 0;
    instret         = 0;
    stall_cycles    = 0;
    flush_cycles    = 0;
    branches        = 0;
    branches_taken  = 0;
    branch_mispreds = 0;

    mix_alu         = 0;
    mix_load        = 0;
    mix_store       = 0;
    mix_branch      = 0;
    mix_jump        = 0;
    mix_upper       = 0;
    mix_muldiv      = 0;
    mix_csr         = 0;
    mix_other       = 0;

    status_str      = "TIMEOUT";
    exit_code       = 32'hFFFF_FFFF;

    // Reset sequence
    rst_n = 1'b0;
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;

    // Main simulation loop
    while (cycles < longint'(max_cycles)) begin
      @(posedge clk);
      cycles++;

      if (perf_stall)          stall_cycles++;
      if (perf_flush)          flush_cycles++;
      if (perf_branch)         branches++;
      if (perf_branch_taken)   branches_taken++;
      if (perf_branch_mispred) branch_mispreds++;

      for (int lane = 0; lane < RETIRE_W; lane++) begin
        if (retire_valid[lane]) begin
          instret++;
          classify_instr(retire_instr[lane]);
          if (trace_en) begin
            if (retire_rd_we[lane]) begin
              $display("[cyc=%0d lane=%0d] pc=0x%08h instr=0x%08h  x%02d <= 0x%08h",
                       cycles, lane, retire_pc[lane], retire_instr[lane],
                       retire_rd_addr[lane], retire_rd_wdata[lane]);
            end else begin
              $display("[cyc=%0d lane=%0d] pc=0x%08h instr=0x%08h",
                       cycles, lane, retire_pc[lane], retire_instr[lane]);
            end
          end
        end
      end

      if (tohost_we) begin
        exit_code = tohost_wdata;
        if (tohost_wdata == 32'd1) begin
          status_str = "PASS";
        end else begin
          status_str = "FAIL";
        end
        emit_metrics();
        $finish;
      end
    end

    // Timed out
    emit_metrics();
    $finish;
  end

endmodule
