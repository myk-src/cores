module mem #(
  parameter int    DATA_WIDTH   = 32,
  parameter int    DEPTH        = 4096,
  parameter int    READ_PORTS   = 1,
  parameter bit    SYNC_READ    = 1'b0,  // 0 = combinational read, 1 = synchronous read
  parameter string INIT_FILE    = "",
  parameter string PLUSARG_NAME = "",    // e.g. "IMEM" or "DMEM" for +IMEM=path runtime init
  parameter int    ADDR_WIDTH   = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int    STRB_WIDTH   = DATA_WIDTH / 8
) (
  input  logic                                    clk,
  input  logic                                    we,
  input  logic [STRB_WIDTH-1:0]                   wstrb,
  input  logic [ADDR_WIDTH-1:0]                   waddr,
  input  logic [DATA_WIDTH-1:0]                   din,
  input  logic [READ_PORTS-1:0][ADDR_WIDTH-1:0]   raddr,
  output logic [READ_PORTS-1:0][DATA_WIDTH-1:0]   dout
);

  logic [DATA_WIDTH-1:0] mem_arr [0:DEPTH-1];

  initial begin
    string init_path;
    for (int i = 0; i < DEPTH; i++) begin
      mem_arr[i] = '0;
    end
    init_path = INIT_FILE;
    if (PLUSARG_NAME != "") begin
      void'($value$plusargs({PLUSARG_NAME, "=%s"}, init_path));
    end
    if (init_path != "") begin
      $readmemh(init_path, mem_arr);
    end
  end

  // Synchronous write with byte-lane write strobes
  always_ff @(posedge clk) begin
    if (we) begin
      for (int b = 0; b < STRB_WIDTH; b++) begin
        if (wstrb[b]) begin
          mem_arr[waddr][b*8 +: 8] <= din[b*8 +: 8];
        end
      end
    end
  end

  // Configurable synchronous vs combinational read ports
  generate
    if (SYNC_READ) begin : gen_sync_read
      always_ff @(posedge clk) begin
        for (int p = 0; p < READ_PORTS; p++) begin
          dout[p] <= mem_arr[raddr[p]];
        end
      end
    end else begin : gen_async_read
      always_comb begin
        for (int p = 0; p < READ_PORTS; p++) begin
          dout[p] = mem_arr[raddr[p]];
        end
      end
    end
  endgenerate

endmodule
