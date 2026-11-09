module alu (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [3:0]  alu_op,
    output logic [31:0] result,
    output logic        zero
);

    logic signed [31:0] a_signed;
    logic signed [31:0] b_signed;
    assign a_signed = $signed(a);
    assign b_signed = $signed(b);

    always_comb begin
        result = 32'b0;
        
        unique case (alu_op)
            // Arithmetic & Sub-ops
            4'b0000: result = a + b;                                    // ADD / ADDI / Loads / Stores / JALR
            4'b0001: result = a - b;                                    // SUB / BEQ condition check

            // Shifts
            4'b0010: result = a << b[4:0];                              // SLL / SLLI (Shift Left Logical)
            4'b0110: result = a >> b[4:0];                              // SRL / SRLI (Shift Right Logical)
            4'b0111: result = $unsigned($signed(a) >>> b[4:0]);         // SRA / SRAI (Shift Right Arithmetic)

            // Comparisons
            4'b0011: result = (a_signed < b_signed) ? 32'd1 : 32'd0;    // SLT / SLTIs (Signed Comparison)
            4'b0100: result = (a < b) ? 32'd1 : 32'd0;                  // SLTU / SLTIU (Unsigned Comparison)

            // Bitwise Operations
            4'b0101: result = a ^ b;                                    // XOR / XORI
            4'b1000: result = a | b;                                    // OR / ORI
            4'b1001: result = a & b;                                    // AND / ANDI

            // Specialized Branch Condition Evaluators
            // (Used by decoder for clean zero/comparison flags)
            4'b1010: result = (a != b) ? 32'd1 : 32'd0;                 // BNE condition check (not equal)
            4'b1011: result = (a_signed >= b_signed) ? 32'd1 : 32'd0;    // BGE condition check (signed comparison)
            4'b1100: result = (a >= b) ? 32'd1 : 32'd0;                 // BGEU condition check (unsigned comparison)

            // Upper Immediate Pass-Throughs
            4'b1101: result = b;                                        // LUI (Passes immediate directly)
            4'b1110: result = a + b;                                    // AUIPC (PC + Immediate)

            default: result = 32'b0;
        endcase

        // Zero flag asserted if result is all zeros (critical for BEQ/BNE evaluation)
        zero = (result == 32'b0);
    end

endmodule