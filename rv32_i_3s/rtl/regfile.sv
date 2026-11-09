module regfile (
    input  logic        clk,
    input  logic        we,          // Write Enable
    input  logic [4:0]  rs1_addr,    // Source Register 1 Address
    input  logic [4:0]  rs2_addr,    // Source Register 2 Address
    input  logic [4:0]  rd_addr,     // Destination Register Address
    input  logic [31:0] rd_data,     // Data to write
    output logic [31:0] rs1_data,    // Source Register 1 Data Output
    output logic [31:0] rs2_data     // Source Register 2 Data Output
);

    // 32 general-purpose 32-bit registers
    logic [31:0] rf [31:0];

    // Asynchronous Read Port 1 (with x0 hardwired to 0)
    assign rs1_data = (rs1_addr == 5'd0) ? 32'd0 : rf[rs1_addr];

    // Asynchronous Read Port 2 (with x0 hardwired to 0)
    assign rs2_data = (rs2_addr == 5'd0) ? 32'd0 : rf[rs2_addr];

    // Synchronous Write Port (x0 cannot be overwritten)
    always_ff @(posedge clk) begin
        if (we && (rd_addr != 5'd0)) begin
            rf[rd_addr] <= rd_data;
        end
    end

endmodule