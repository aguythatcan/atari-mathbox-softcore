`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: am2901_16bit
// Description:
//   Four cascaded 4-bit Am2901 bit-slice ALUs forming the 16-bit Atari Math Box
//   arithmetic core (replacing four Atari 137004-001 / Am2901 ICs).
//////////////////////////////////////////////////////////////////////////////////

module am2901_16bit (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,          // Clock enable for RAM/Q writes
    input  wire [3:0]  a,           // Register A address (0..15)
    input  wire [3:0]  b,           // Register B address (0..15)
    input  wire [15:0] d,           // 16-bit direct data input
    input  wire [8:0]  i,           // 9-bit Am2901 microinstruction
    input  wire        c_in,        // Carry in to slice 0
    input  wire        ram_lsb_in,  // Shift-up (left) bit into bit 0 of RAM
    input  wire        ram_msb_in,  // Shift-down (right) bit into bit 15 of RAM
    input  wire        q_lsb_in,    // Shift-up (left) bit into bit 0 of Q
    input  wire        q_msb_in,    // Shift-down (right) bit into bit 15 of Q

    output wire [15:0] y,           // 16-bit ALU output
    output wire        c_out,       // Carry out from slice 3
    output wire        ovr,         // Overflow from slice 3
    output wire        f_zero,      // 1 when all 16 bits of F are 0
    output wire        f_neg,       // F[15] (sign bit)
    output wire        q0,          // Q[0] (LSB of Q)
    output wire        q15,         // Q[15] (MSB of Q)
    output wire        ram0,        // F[0]
    output wire        ram15        // F[15]
);

    wire [3:0] c_chain;
    wire [3:0] f_0_slice;
    wire [3:0] ovr_slice;
    wire [3:0] f3_slice;
    wire [3:0] q0_slice;

    wire [3:0] ram0_out_w, ram3_out_w;
    wire [3:0] qs0_out_w,  qs3_out_w;
    wire [3:0] g_bar_w, p_bar_w;

    // Slice 0: bits [3:0]
    am2901 u_slice0 (
        .clk      (clk),
        .rst_n    (rst_n),
        .en       (en),
        .a        (a),
        .b        (b),
        .d        (d[3:0]),
        .i        (i),
        .c_n      (c_in),
        .ram0_in  (ram_lsb_in),
        .ram3_in  (ram0_out_w[1]),
        .qs0_in   (q_lsb_in),
        .qs3_in   (qs0_out_w[1]),
        .ram0_out (ram0_out_w[0]),
        .ram3_out (ram3_out_w[0]),
        .qs0_out  (qs0_out_w[0]),
        .qs3_out  (qs3_out_w[0]),
        .y        (y[3:0]),
        .g_bar    (g_bar_w[0]),
        .p_bar    (p_bar_w[0]),
        .ovr      (ovr_slice[0]),
        .c_n4     (c_chain[0]),
        .f_0      (f_0_slice[0]),
        .f3       (f3_slice[0]),
        .q0       (q0_slice[0])
    );

    // Slice 1: bits [7:4]
    am2901 u_slice1 (
        .clk      (clk),
        .rst_n    (rst_n),
        .en       (en),
        .a        (a),
        .b        (b),
        .d        (d[7:4]),
        .i        (i),
        .c_n      (c_chain[0]),
        .ram0_in  (ram3_out_w[0]),
        .ram3_in  (ram0_out_w[2]),
        .qs0_in   (qs3_out_w[0]),
        .qs3_in   (qs0_out_w[2]),
        .ram0_out (ram0_out_w[1]),
        .ram3_out (ram3_out_w[1]),
        .qs0_out  (qs0_out_w[1]),
        .qs3_out  (qs3_out_w[1]),
        .y        (y[7:4]),
        .g_bar    (g_bar_w[1]),
        .p_bar    (p_bar_w[1]),
        .ovr      (ovr_slice[1]),
        .c_n4     (c_chain[1]),
        .f_0      (f_0_slice[1]),
        .f3       (f3_slice[1]),
        .q0       (q0_slice[1])
    );

    // Slice 2: bits [11:8]
    am2901 u_slice2 (
        .clk      (clk),
        .rst_n    (rst_n),
        .en       (en),
        .a        (a),
        .b        (b),
        .d        (d[11:8]),
        .i        (i),
        .c_n      (c_chain[1]),
        .ram0_in  (ram3_out_w[1]),
        .ram3_in  (ram0_out_w[3]),
        .qs0_in   (qs3_out_w[1]),
        .qs3_in   (qs0_out_w[3]),
        .ram0_out (ram0_out_w[2]),
        .ram3_out (ram3_out_w[2]),
        .qs0_out  (qs0_out_w[2]),
        .qs3_out  (qs3_out_w[2]),
        .y        (y[11:8]),
        .g_bar    (g_bar_w[2]),
        .p_bar    (p_bar_w[2]),
        .ovr      (ovr_slice[2]),
        .c_n4     (c_chain[2]),
        .f_0      (f_0_slice[2]),
        .f3       (f3_slice[2]),
        .q0       (q0_slice[2])
    );

    // Slice 3: bits [15:12]
    am2901 u_slice3 (
        .clk      (clk),
        .rst_n    (rst_n),
        .en       (en),
        .a        (a),
        .b        (b),
        .d        (d[15:12]),
        .i        (i),
        .c_n      (c_chain[2]),
        .ram0_in  (ram3_out_w[2]),
        .ram3_in  (ram_msb_in),
        .qs0_in   (qs3_out_w[2]),
        .qs3_in   (q_msb_in),
        .ram0_out (ram0_out_w[3]),
        .ram3_out (ram3_out_w[3]),
        .qs0_out  (qs0_out_w[3]),
        .qs3_out  (qs3_out_w[3]),
        .y        (y[15:12]),
        .g_bar    (g_bar_w[3]),
        .p_bar    (p_bar_w[3]),
        .ovr      (ovr_slice[3]),
        .c_n4     (c_chain[3]),
        .f_0      (f_0_slice[3]),
        .f3       (f3_slice[3]),
        .q0       (q0_slice[3])
    );

    assign c_out  = c_chain[3];
    assign ovr    = ovr_slice[3];
    assign f_zero = &f_0_slice;
    assign f_neg  = f3_slice[3];
    assign q0     = q0_slice[0];
    assign q15    = qs3_out_w[3];
    assign ram0   = ram0_out_w[0];
    assign ram15  = ram3_out_w[3];

endmodule
