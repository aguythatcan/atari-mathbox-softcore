`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: mathbox_top
// Description:
//   Top-level Atari Math Box softcore with 6502-compatible memory-mapped I/O.
//
//   Memory Map (relative to base address, e.g. 0x6000 in Battlezone/Tempest):
//     0x40 (Read)       : Status register ({busy, 7'b0}, bit 7 = 1 while busy)
//     0x60 (Read)       : Result low byte  (mb_result[7:0])
//     0x70 (Read)       : Result high byte (mb_result[15:8])
//     0x80..0x9F (Write): Latch din[7:0] and execute command addr[4:0]
//
//   Internal Datapath:
//     - Four cascaded Am2901 4-bit slices (16-bit ALU + 16x16 dual-port RAM + Q)
//     - 8-bit microcode sequencer with 4-level stack and loop counter
//     - 256 x 38-bit microcode ROM + 32 x 8-bit command jump table
//////////////////////////////////////////////////////////////////////////////////

module mathbox_top #(
    parameter JUMP_HEX_FILE      = "jump_table.hex",
    parameter MICROCODE_HEX_FILE = "microcode.hex"
) (
    input  wire       clk,
    input  wire       rst_n,

    // 6502-compatible host bus interface
    input  wire       cs,      // Chip select (active high)
    input  wire       rw_n,    // 1 = Read, 0 = Write
    input  wire [7:0] addr,    // Offset within Math Box page (0x00..0xFF)
    input  wire [7:0] din,     // Data from 6502
    output reg  [7:0] dout,    // Data to 6502

    // Direct status & debug outputs
    output wire       busy,
    output reg [15:0] mb_result
);

    // Latched 8-bit input operand from 6502 write
    reg [7:0] din_latch;

    // Latched Am2901 status flags (for multi-cycle ops)
    reg       flag_c;
    reg       flag_z;
    reg       flag_n;
    reg       flag_v;

    // Microcode wires
    wire [7:0]  upc;
    wire [7:0]  start_pc;
    wire [37:0] uword;

    wire [8:0]  alu_i      = uword[8:0];
    wire [3:0]  reg_a      = uword[12:9];
    wire [3:0]  reg_b      = uword[16:13];
    wire [1:0]  c_in_mode  = uword[18:17];
    wire [2:0]  shift_mode = uword[21:19];
    wire [1:0]  d_mux      = uword[23:22];
    wire [3:0]  seq_op     = uword[27:24];
    wire [7:0]  imm8       = uword[35:28];
    wire        flag_we    = uword[36];
    wire        res_we     = uword[37];

    // 6502 Write Decode: 0x80..0x9F triggers Math Box command addr[4:0]
    wire is_go_write = cs && !rw_n && (addr[7:5] == 3'b100);
    wire start_now   = is_go_write && !busy;

    always @(posedge clk) begin
        if (!rst_n) begin
            din_latch <= 8'h00;
        end else if (start_now) begin
            din_latch <= din;
        end
    end

    // 6502 Read Decode: 0x40 = status, 0x60 = result lo, 0x70 = result hi
    always @(*) begin
        dout = 8'h00;
        if (cs && rw_n) begin
            case (addr[7:4])
                4'h4:    dout = {busy, 7'b0000000};
                4'h6:    dout = mb_result[7:0];
                4'h7:    dout = mb_result[15:8];
                default: dout = 8'h00;
            endcase
        end
    end

    // Microcode ROM & Jump Table
    mathbox_rom #(
        .JUMP_HEX_FILE      (JUMP_HEX_FILE),
        .MICROCODE_HEX_FILE (MICROCODE_HEX_FILE)
    ) u_rom (
        .cmd_addr (addr[4:0]),
        .start_pc (start_pc),
        .upc      (upc),
        .uword    (uword)
    );

    // Am2901 16-bit datapath signals
    wire [15:0] alu_y;
    wire        c_out;
    wire        ovr;
    wire        f_zero;
    wire        f_neg;
    wire        q0;
    wire        q15;
    wire        ram0;
    wire        ram15;

    // Carry-in multiplexer
    reg c_in;
    always @(*) begin
        case (c_in_mode)
            2'b00: c_in = 1'b0;
            2'b01: c_in = 1'b1;
            2'b10: c_in = flag_c;
            2'b11: c_in = ~flag_c;
        endcase
    end

    // Direct data (D) input multiplexer
    reg [15:0] alu_d;
    always @(*) begin
        case (d_mux)
            2'b00: alu_d = {8'h00, din_latch}; // 6502 din -> low byte
            2'b01: alu_d = {din_latch, 8'h00}; // 6502 din -> high byte
            2'b10: alu_d = {8'h00, imm8};      // ucode imm8 -> low byte
            2'b11: alu_d = {imm8, 8'h00};      // ucode imm8 -> high byte
        endcase
    end

    // Shift cascade multiplexer
    reg ram_lsb_in, ram_msb_in, q_lsb_in, q_msb_in;
    always @(*) begin
        ram_lsb_in = 1'b0;
        ram_msb_in = 1'b0;
        q_lsb_in   = 1'b0;
        q_msb_in   = 1'b0;
        case (shift_mode)
            3'b000: ; // Zero fill
            3'b001: begin // 32-bit arithmetic shift right (RAM:Q >> 1)
                ram_msb_in = f_neg;
                q_msb_in   = ram0;
            end
            3'b010: begin // 32-bit logical shift right (RAM:Q >> 1)
                ram_msb_in = 1'b0;
                q_msb_in   = ram0;
            end
            3'b011: begin // 32-bit shift left with Q[0]=0 (RAM:Q << 1)
                ram_lsb_in = q15;
                q_lsb_in   = 1'b0;
            end
            3'b100: begin // 32-bit shift left with Q[0]=1 (RAM:Q << 1)
                ram_lsb_in = q15;
                q_lsb_in   = 1'b1;
            end
            3'b101: begin // Shift right with flag_c into MSB
                ram_msb_in = flag_c;
                q_msb_in   = ram0;
            end
            3'b110: begin // Shift left with flag_c into LSB
                ram_lsb_in = flag_c;
                q_lsb_in   = flag_c;
            end
            3'b111: begin // Ones fill
                ram_lsb_in = 1'b1;
                ram_msb_in = 1'b1;
                q_lsb_in   = 1'b1;
                q_msb_in   = 1'b1;
            end
        endcase
    end

    // Four cascaded Am2901 4-bit slices
    am2901_16bit u_alu16 (
        .clk        (clk),
        .rst_n      (rst_n),
        .en         (busy),
        .a          (reg_a),
        .b          (reg_b),
        .d          (alu_d),
        .i          (alu_i),
        .c_in       (c_in),
        .ram_lsb_in (ram_lsb_in),
        .ram_msb_in (ram_msb_in),
        .q_lsb_in   (q_lsb_in),
        .q_msb_in   (q_msb_in),
        .y          (alu_y),
        .c_out      (c_out),
        .ovr        (ovr),
        .f_zero     (f_zero),
        .f_neg      (f_neg),
        .q0         (q0),
        .q15        (q15),
        .ram0       (ram0),
        .ram15      (ram15)
    );

    // Microcode Sequencer
    mathbox_sequencer u_seq (
        .clk      (clk),
        .rst_n    (rst_n),
        .start    (start_now),
        .start_pc (start_pc),
        .seq_op   (seq_op),
        .target   (imm8),
        .f_zero   (f_zero),
        .f_neg    (f_neg),
        .c_out    (c_out),
        .q0       (q0),
        .flag_c   (flag_c),
        .upc      (upc),
        .busy     (busy)
    );

    // Status flags & Result latch
    always @(posedge clk) begin
        if (!rst_n) begin
            flag_c    <= 1'b0;
            flag_z    <= 1'b0;
            flag_n    <= 1'b0;
            flag_v    <= 1'b0;
            mb_result <= 16'h0000;
        end else if (busy) begin
            if (flag_we) begin
                flag_c <= c_out;
                flag_z <= f_zero;
                flag_n <= f_neg;
                flag_v <= ovr;
            end
            if (res_we) begin
                mb_result <= alu_y;
            end
        end
    end

endmodule
