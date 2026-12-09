module mem #(
  parameter int     DATA_WIDTH  = 32,
  parameter int     DEPTH       = 256,
  parameter string  INIT_FILE   = "",
) (
  input   logic                     clk,
  input   logic                     we,
  input   logic [$clog2(DEPTH)-1:0] addr,
  input   logic [DATA_WIDTH-1:0]    din,
  output  logic [DATA_WIDTH-1:0]    dout
);

  logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

  initial begin
    if (INIT_FILE != "") begin
      $readmemh(INIT_FILE, mem);
    end
  end

  always_ff @(posedge clk) begin
    if (we) begin
      mem[addr] <= din;
    end
    dout <= mem[addr];
  end

endmodule
