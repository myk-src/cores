`include "imem.sv"
`include "dmem.sv"
`include "regfile.sv"
`include "decoder.sv"
`include "alu.sv"

module top #(
    parameter int WIDTH = 32
)(
    input logic clk, 
    input logic rst_n
);
    // Program Counter
    logic [WIDTH-1:0] pc_curr, pc_next, pc_plus4;
    logic [WIDTH-1:0] inst;


    // Decode Outputs
    logic             reg_write;
    logic             mem_write;
    logic             alu_src;
    logic [3:0]       alu_op;
    logic [1:0]       wb_sel;
    logic             branch;
    logic             jump;
    logic [WIDTH-1:0] imm_ext;

    // Register File Outputs
    logic [WIDTH-1:0] rs1_data, rs2_data;
    logic [WIDTH-1:0] wd_data;

    // ALU Inputs and Outputs
    logic [WIDTH-1:0] alu_b;
    logic [WIDTH-1:0] alu_result;
    logic             alu_zero;

    // Data Memory Outputs
    logic [WIDTH-1:0] mem_r_data;

    // Step 1: Program Counter Register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc_curr <= 32'h00000000;
        else
            pc_curr <= pc_next;
    end

    assign pc_plus4 = pc_curr + 32'd4;

    // Step 2: Instruction Memory
    imem imem (
        .addr(pc_curr),
        .inst(inst)
    );

    // Step 3: Instruction Decode
    decoder u_decoder (
        .inst(inst),
        .reg_write(reg_write),
        .mem_write(mem_write),
        .alu_src(alu_src),
        .alu_op(alu_op),
        .wb_sel(wb_sel),
        .branch(branch),
        .jump(jump),
        .imm_ext(imm_ext)
    );

    // Step 4: Register File
    regfile u_regfile (
        .clk(clk),
        .we(reg_write),
        .rs1_addr(inst[19:15]),
        .rs2_addr(inst[24:20]),
        .rd_addr(inst[11:7]),
        .rd_data(wd_data),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data)
    );

    // Step 5: ALU Operand Mux
    assign alu_b = alu_src ? imm_ext : rs2_data;

    // Step 6: ALU
    alu u_alu (
        .a(rs1_data),
        .b(alu_b),
        .alu_op(alu_op),
        .result(alu_result),
        .zero(alu_zero)
    );

    // Step 7: Data Memory
    dmem u_dmem (
        .clk(clk),
        .we(mem_write),
        .addr(alu_result),
        .w_data(rs2_data),
        .r_data(mem_r_data)
    );

    // Step 8: Write Back Mux
    always_comb begin
        case (wb_sel)
            2'b00:   wd_data = alu_result;
            2'b01:   wd_data = mem_r_data;
            2'b10:   wd_data = pc_plus4;
            default: wd_data = alu_result;
        endcase
    end

    // Step 9: Next PC Logic
    // Simple evaluation: branch taken if `branch` is high and `alu_zero` matches condition (or stubbed)
    assign pc_next = (jump || (branch && alu_zero)) ? (pc_current + imm_ext) : pc_plus_4;

endmodule