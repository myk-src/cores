`include "rv32_defs.svh"

module lsu_align (
  input  logic [2:0]  funct3,
  input  logic [1:0]  byte_offset,

  // Store path: CPU rs2 -> aligned memory write data + byte strobes
  input  logic [31:0] store_data_in,
  output logic [31:0] store_data_out,
  output logic [3:0]  wstrb,

  // Load path: raw 32-bit memory word -> sign/zero-extended CPU word
  input  logic [31:0] load_data_in,
  output logic [31:0] load_data_out
);

  logic [7:0]  selected_byte;
  logic [15:0] selected_half;

  // ---------------------------------------------------------------------------
  // Store alignment & byte-strobe generation
  // ---------------------------------------------------------------------------
  always_comb begin
    store_data_out = store_data_in;
    wstrb          = 4'b0000;

    case (funct3)
      `F3_SB: begin
        store_data_out = {4{store_data_in[7:0]}};
        wstrb          = 4'b0001 << byte_offset;
      end
      `F3_SH: begin
        store_data_out = {2{store_data_in[15:0]}};
        wstrb          = byte_offset[1] ? 4'b1100 : 4'b0011;
      end
      `F3_SW: begin
        store_data_out = store_data_in;
        wstrb          = 4'b1111;
      end
      default: begin
        store_data_out = store_data_in;
        wstrb          = 4'b0000;
      end
    endcase
  end

  // ---------------------------------------------------------------------------
  // Load extraction & sign/zero extension
  // ---------------------------------------------------------------------------
  always_comb begin
    case (byte_offset)
      2'b00: selected_byte = load_data_in[7:0];
      2'b01: selected_byte = load_data_in[15:8];
      2'b10: selected_byte = load_data_in[23:16];
      2'b11: selected_byte = load_data_in[31:24];
    endcase

    selected_half = byte_offset[1] ? load_data_in[31:16] : load_data_in[15:0];

    case (funct3)
      `F3_LB:  load_data_out = {{24{selected_byte[7]}}, selected_byte};
      `F3_LH:  load_data_out = {{16{selected_half[15]}}, selected_half};
      `F3_LW:  load_data_out = load_data_in;
      `F3_LBU: load_data_out = {24'b0, selected_byte};
      `F3_LHU: load_data_out = {16'b0, selected_half};
      default: load_data_out = load_data_in;
    endcase
  end

endmodule
