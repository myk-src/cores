module regfile #(
  parameter int DATA_WIDTH  = 32,
  parameter int NUM_REGS    = 32,
  parameter int READ_PORTS  = 2,
  parameter bit ZERO_REG0   = 1'b1, // 1 = Register 0 is hardwired to 0

  // Derived parameter for address width (minimum 1 bit if NUM_REGS == 1)
  parameter int ADDR_WIDTH = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1
) (
  input   logic                   clk,
  input   logic                   rst_n,

  // Write Port
  input   logic                   we,
  input   logic [ADDR_WIDTH-1:0]  waddr,

  // Read Ports
  input   logic [ADDR_WIDTH-1:0]  raddr [READ_PORTS],
  output  logic [ADDR_WIDTH-1:0]  rdata [READ_PORTS],
);

  // Register Array
  logic [DATA_WIDTH-1:0] regs [NUM_REGS];

  // Synchronous Write with active low asynchronous reset
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < NUM_REGS; i++) begin
        regs[i] <= '0;
      end
    end else if (we) begin
      if (!ZERO_REG0 || (waddr != '0)) begin
        regs[waddr] <= wdata;
      end
    end
  end

  // Asynchronous (combinational) read ports
  always_comb begin
    for (int p = 0; p < READ_PORTS; p++) begin
      if (ZERO_REG0 && (raddr[p] == '0)) begin
        rdata[p] = '0;
      end else begin
        rdata[p] = regs[raddr[p]];
      end
    end
  end

endmodule
