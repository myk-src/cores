module decoder (
    input  logic [31:0] inst,
    output logic        reg_write,
    output logic        mem_write,
    output logic        alu_src,
    output logic [3:0]  alu_op,
    output logic [1:0]  wb_sel,
    output logic        branch,
    output logic        jump,
    output logic [31:0] imm_ext
);

    logic [6:0] opcode;
    logic [2:0] funct3;
    logic [6:0] funct7;

    assign opcode = inst[6:0];
    assign funct3 = inst[14:12];
    assign funct7 = inst[31:25];

    // --- RISC-V Major Opcodes ---
    localparam OP_R_TYPE   = 7'b0110011;
    localparam OP_I_TYPE   = 7'b0010011;
    localparam OP_LOAD     = 7'b0000011;
    localparam OP_STORE    = 7'b0100011;
    localparam OP_BRANCH   = 7'b1100011;
    localparam OP_JALR     = 7'b1100111;
    localparam OP_JAL      = 7'b1101111;
    localparam OP_LUI      = 7'b0110111;
    localparam OP_AUIPC    = 7'b0010111;

    always_comb begin
        reg_write = 1'b0;
        mem_write = 1'b0;
        alu_src   = 1'b0;
        alu_op    = 4'b0000;
        wb_sel    = 2'b00;
        branch    = 1'b0;
        jump      = 1'b0;

        case (opcode)
            // Register-Register Operations (R-type)
            OP_R_TYPE: begin
                reg_write = 1'b1;
                alu_src   = 1'b0; // Operand B is register source 2 (rs2)
                wb_sel    = 2'b00; // Write back ALU result

                case (funct3)
                    3'b000: alu_op = (funct7[5]) ? 4'b0001 : 4'b0000; // SUB : ADD
                    3'b001: alu_op = 4'b0010; // SLL
                    3'b010: alu_op = 4'b0011; // SLT
                    3'b011: alu_op = 4'b0100; // SLTU
                    3'b100: alu_op = 4'b0101; // XOR
                    3'b101: alu_op = (funct7[5]) ? 4'b0111 : 4'b0110; // SRA : SRL
                    3'b110: alu_op = 4'b1000; // OR
                    3'b111: alu_op = 4'b1001; // AND
                    default: alu_op = 4'b0000;
                endcase
            end

            // Register-Immediate Operations (I-type)
            OP_I_TYPE: begin
                reg_write = 1'b1;
                alu_src   = 1'b1; // Operand B is Immediate
                wb_sel    = 2'b00; // Write back ALU result

                case (funct3)
                    3'b000: alu_op = 4'b0000; // ADDI
                    3'b001: alu_op = 4'b0010; // SLLI
                    3'b010: alu_op = 4'b0011; // SLTI
                    3'b011: alu_op = 4'b0100; // SLTIU
                    3'b100: alu_op = 4'b0101; // XORI
                    3'b101: alu_op = (funct7[5]) ? 4'b0111 : 4'b0110; // SRAI : SRLI
                    3'b110: alu_op = 4'b1000; // ORI
                    3'b111: alu_op = 4'b1001; // ANDI
                    default: alu_op = 4'b0000;
                endcase
            end
            
            // Memory Load Operations (I-type)
            OP_LOAD: begin
                reg_write = 1'b1;
                alu_src   = 1'b1; // Add offset to base address
                alu_op    = 4'b0000; // ADD for address calculation
                wb_sel    = 2'b01; // Select memory data for write back
            end

            // Memory Store Operations (S-type)
            OP_STORE: begin
                mem_write = 1'b1;
                alu_src   = 1'b1; // Add offset to base address
                alu_op    = 4'b0000; // ADD for address calculation
            end

            // Conditional Branch Operations (B-type)
            OP_BRANCH: begin
                branch    = 1'b1;
                alu_src   = 1'b0; // Compare rs1 and rs2
                
                case (funct3)
                    3'b000: alu_op = 4'b0001; // BEQ (SUB for zero flag)
                    3'b001: alu_op = 4'b1010; // BNE
                    3'b100: alu_op = 4'b0011; // BLT (SLT)
                    3'b101: alu_op = 4'b1011; // BGE
                    3'b110: alu_op = 4'b0100; // BLTU (SLTU)
                    3'b111: alu_op = 4'b1100; // BGEU
                    default: alu_op = 4'b0001;
                endcase
            end

            // Jump and Link Register (JALR)
            OP_JALR: begin
                reg_write = 1'b1;
                alu_src   = 1'b1; 
                alu_op    = 4'b0000; // Target address = rs1 + immediate
                wb_sel    = 2'b10; // Write back PC + 4 (save return address)
                jump      = 1'b1;
            end

            // Jump and Link (JAL)
            OP_JAL: begin
                reg_write = 1'b1;
                wb_sel    = 2'b10; // Write back PC + 4 (save return address)
                jump      = 1'b1;
            end

            // Load Upper Immediate (LUI)
            OP_LUI: begin
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_op    = 4'b1101; // LUI operation (pass immediate directly)
                wb_sel    = 2'b00;
            end

            // Add Upper Immediate to PC (AUIPC)
            OP_AUIPC: begin
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_op    = 4'b1110; // AUIPC operation (PC + immediate)
                wb_sel    = 2'b00;
            end

            // Default case for unhandled instruction types
            default: begin
                // Handle other instruction types as needed
            end
        endcase
    end

    // Immediate Generator (Sign-Extension Unit)
    always_comb begin
        case (opcode)
            // I-Type Immediates (Arithmetic, Loads, JALR)
            OP_I_TYPE, OP_LOAD, OP_JALR: begin
                imm_ext = {{20{inst[31]}}, inst[31:20]};
            end

            // S-Type Immediates (Stores)
            OP_STORE: begin
                imm_ext = {{20{inst[31]}}, inst[31:25], inst[11:7]};
            end

            // B-Type Immediates (Branches) - Includes explicit bit rearrangement & alignment bit 0 = 0
            OP_BRANCH: begin
                imm_ext = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
            end

            // U-Type Immediates (LUI, AUIPC)
            OP_LUI, OP_AUIPC: begin
                imm_ext = {inst[31:12], 12'b0};
            end

            // J-Type Immediates (JAL) - Includes explicit bit rearrangement & alignment bit 0 = 0
            OP_JAL: begin
                imm_ext = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};
            end

            default: imm_ext = 32'h00000000;
        endcase
    end

endmodule