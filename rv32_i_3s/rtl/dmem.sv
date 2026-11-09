module dmem #(
    parameter int WIDTH = 32
)(
    input  logic             clk,
    input  logic             we,           // Write enable
    input  logic [WIDTH-1:0] addr,         // Byte address from ALU
    input  logic [WIDTH-1:0] w_data,       // Data to write (from rs2)
    output logic [WIDTH-1:0] r_data        // Read data output
);

    // 4KB Data Memory (1024 32-bit words)
    logic [WIDTH-1:0] mem [0:1023];

    // Read logic (combinational or synchronous depending on design choice)
    assign r_data = mem[addr[WIDTH-1:2] % 1024];

    // Write logic (synchronous on rising clock edge)
    always_ff @(posedge clk) begin
        if (we) begin
            mem[addr[WIDTH-1:2] % 1024] <= w_data;
        end
    end

endmodule