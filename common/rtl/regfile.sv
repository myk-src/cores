module regfile #(
  parameter int DATA_WIDTH  = 32,
  parameter int NUM_REGS    = 32,
  parameter int READ_PORTS  = 2,
  parameter int WRITE_PORTS = 1,
  parameter bit ZERO_REG0   = 1'b1, // 1 = Register 0 is hardwired to 0
  parameter bit WRITE_FIRST = 1'b0, // 1 = Same-cycle WB->ID internal forwarding (for pipelined cores)
  parameter int ADDR_WIDTH  = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1
) (
  input  logic                                    clk,
  input  logic                                    rst_n,

  // Write Ports (higher index has priority on same-cycle collision)
  input  logic [WRITE_PORTS-1:0]                  we,
  input  logic [WRITE_PORTS-1:0][ADDR_WIDTH-1:0]  waddr,
  input  logic [WRITE_PORTS-1:0][DATA_WIDTH-1:0]  wdata,

  // Read Ports
  input  logic [READ_PORTS-1:0][ADDR_WIDTH-1:0]   raddr,
  output logic [READ_PORTS-1:0][DATA_WIDTH-1:0]   rdata
);

  logic [DATA_WIDTH-1:0] regs [NUM_REGS];

  // Synchronous write with active-low asynchronous reset
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < NUM_REGS; i++) begin
        regs[i] <= '0;
      end
    end else begin
      for (int w = 0; w < WRITE_PORTS; w++) begin
        if (we[w] && (!ZERO_REG0 || (waddr[w] != '0))) begin
          regs[waddr[w]] <= wdata[w];
        end
      end
    end
  end

  // Combinational read ports with optional same-cycle write-first bypass
  always_comb begin
    for (int p = 0; p < READ_PORTS; p++) begin
      if (ZERO_REG0 && (raddr[p] == '0)) begin
        rdata[p] = '0;
      end else begin
        rdata[p] = regs[raddr[p]];
        if (WRITE_FIRST) begin
          for (int w = 0; w < WRITE_PORTS; w++) begin
            if (we[w] && (waddr[w] == raddr[p])) begin
              rdata[p] = wdata[w];
            end
          end
        end
      end
    end
  end

endmodule
