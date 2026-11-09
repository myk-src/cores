module imem #(
    parameter int WIDTH = 32
)(
    input  logic [WIDTH-1:0] addr,
    output logic [WIDTH-1:0] inst
);

    // 4KB Instruction Memory (1024 32-bit words)
    logic [WIDTH-1:0] mem [0:1023];

    // Load a hex file on initialization
    initial begin
        $readmemh("program.hex", mem);
    end

    // Word-aligned addressing (ignore bottom 2 bits)
    // Guard against out-of-bounds access
    assign inst = mem[addr[WIDTH-1:2] % 1024];

endmodule