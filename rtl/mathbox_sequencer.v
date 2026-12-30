`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: mathbox_sequencer
// Description:
//   Microprogram sequencer for the Atari Math Box softcore.
//   Combines an 8-bit uPC (cf. dual 74LS161 / Am2909), a 4-level subroutine
//   return stack (cf. Am2909), a 5-bit loop counter for 16-bit iterative
//   multiply/divide, and conditional branch logic driven by Am2901 flags.
//////////////////////////////////////////////////////////////////////////////////

module mathbox_sequencer (
    input  wire       clk,
    input  wire       rst_n,

    // Start trigger from 6502 bus interface
    input  wire       start,
    input  wire [7:0] start_pc,

    // Microcode sequencer fields
    input  wire [3:0] seq_op,
    input  wire [7:0] target,

    // Live Am2901 flags
    input  wire       f_zero,
    input  wire       f_neg,
    input  wire       c_out,
    input  wire       q0,
    input  wire       flag_c,

    output reg  [7:0] upc,
    output reg        busy
);

    // Sequencer opcodes
    localparam [3:0]
        SEQ_NEXT    = 4'h0,
        SEQ_DONE    = 4'h1,
        SEQ_JMP     = 4'h2,
        SEQ_CALL    = 4'h3,
        SEQ_RET     = 4'h4,
        SEQ_LOAD_LC = 4'h5,
        SEQ_DJNZ    = 4'h6,
        SEQ_JZ      = 4'h7,
        SEQ_JNZ     = 4'h8,
        SEQ_JNEG    = 4'h9,
        SEQ_JPOS    = 4'hA,
        SEQ_JC      = 4'hB,
        SEQ_JNC     = 4'hC,
        SEQ_JQ0     = 4'hD,
        SEQ_JNQ0    = 4'hE,
        SEQ_JFLGC   = 4'hF;

    // 4-level Am2909-style LIFO return stack
    reg [7:0] stack [0:3];
    reg [1:0] sp;
    reg [4:0] loop_cnt;

    wire [7:0] upc_plus_1 = upc + 8'd1;

    always @(posedge clk) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            upc      <= 8'h00;
            sp       <= 2'd0;
            loop_cnt <= 5'd0;
            stack[0] <= 8'h00;
            stack[1] <= 8'h00;
            stack[2] <= 8'h00;
            stack[3] <= 8'h00;
        end else if (!busy) begin
            if (start) begin
                busy <= 1'b1;
                upc  <= start_pc;
                sp   <= 2'd0;
            end
        end else begin
            case (seq_op)
                SEQ_NEXT: begin
                    upc <= upc_plus_1;
                end
                SEQ_DONE: begin
                    busy <= 1'b0;
                    upc  <= 8'h00;
                end
                SEQ_JMP: begin
                    upc <= target;
                end
                SEQ_CALL: begin
                    stack[sp] <= upc_plus_1;
                    sp        <= sp + 2'd1;
                    upc       <= target;
                end
                SEQ_RET: begin
                    sp  <= sp - 2'd1;
                    upc <= stack[sp - 2'd1];
                end
                SEQ_LOAD_LC: begin
                    loop_cnt <= target[4:0];
                    upc      <= upc_plus_1;
                end
                SEQ_DJNZ: begin
                    if (loop_cnt != 5'd0) begin
                        loop_cnt <= loop_cnt - 5'd1;
                        upc      <= target;
                    end else begin
                        upc      <= upc_plus_1;
                    end
                end
                SEQ_JZ:    upc <= f_zero  ? target : upc_plus_1;
                SEQ_JNZ:   upc <= !f_zero ? target : upc_plus_1;
                SEQ_JNEG:  upc <= f_neg   ? target : upc_plus_1;
                SEQ_JPOS:  upc <= !f_neg  ? target : upc_plus_1;
                SEQ_JC:    upc <= c_out   ? target : upc_plus_1;
                SEQ_JNC:   upc <= !c_out  ? target : upc_plus_1;
                SEQ_JQ0:   upc <= q0      ? target : upc_plus_1;
                SEQ_JNQ0:  upc <= !q0     ? target : upc_plus_1;
                SEQ_JFLGC: upc <= flag_c  ? target : upc_plus_1;
                default:   upc <= upc_plus_1;
            endcase
        end
    end

endmodule
