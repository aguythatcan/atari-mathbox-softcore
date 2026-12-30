`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: am2901
// Description:
//   Synthesizable, datasheet-accurate 4-bit Am2901 bit-slice ALU in Verilog.
//   Models the 16x4 dual-port RAM, 4-bit Q register, source operand mux,
//   arithmetic/logic unit with exact carry/overflow, and output/shift mux.
//////////////////////////////////////////////////////////////////////////////////

module am2901 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,       // Clock enable for RAM/Q register writes
    input  wire [3:0] a,        // RAM port A address
    input  wire [3:0] b,        // RAM port B address (read & write)
    input  wire [3:0] d,        // Direct data input
    input  wire [8:0] i,        // Microinstruction: [8:6]=dest, [5:3]=alu, [2:0]=src
    input  wire       c_n,      // Carry in

    // Cascaded shift inputs/outputs (active-high, non-tristate for clean synthesis)
    input  wire       ram0_in,  // Shift-up (left) LSB input to RAM
    input  wire       ram3_in,  // Shift-down (right) MSB input to RAM
    input  wire       qs0_in,   // Shift-up (left) LSB input to Q
    input  wire       qs3_in,   // Shift-down (right) MSB input to Q
    output wire       ram0_out, // F[0] for shift-down cascade
    output wire       ram3_out, // F[3] for shift-up cascade
    output wire       qs0_out,  // Q[0] for shift-down cascade
    output wire       qs3_out,  // Q[3] for shift-up cascade

    output wire [3:0] y,        // Data output
    output wire       g_bar,    // Carry generate (active low)
    output wire       p_bar,    // Carry propagate (active low)
    output reg        ovr,      // Two's-complement overflow
    output reg        c_n4,     // Carry out
    output wire       f_0,      // Zero flag (1 when F == 4'b0000)
    output wire       f3,       // Sign / MSB of F
    output wire       q0        // LSB of Q register
);

    wire [2:0] dest_ctl = i[8:6];
    wire [2:0] alu_ctl  = i[5:3];
    wire [2:0] src_ctl  = i[2:0];

    // 16x4-bit dual-port register file & 4-bit Q register
    reg [3:0] ram [0:15];
    reg [3:0] q_reg;

    wire [3:0] ad = ram[a];
    wire [3:0] bd = ram[b];

    // Source operand multiplexer
    reg [3:0] r;
    reg [3:0] s;

    always @(*) begin
        case (src_ctl)
            3'b000: begin r = ad;      s = q_reg;   end // AQ
            3'b001: begin r = ad;      s = bd;      end // AB
            3'b010: begin r = 4'b0000; s = q_reg;   end // ZQ
            3'b011: begin r = 4'b0000; s = bd;      end // ZB
            3'b100: begin r = 4'b0000; s = ad;      end // ZA
            3'b101: begin r = d;       s = ad;      end // DA
            3'b110: begin r = d;       s = q_reg;   end // DQ
            3'b111: begin r = d;       s = 4'b0000; end // DZ
            default: begin r = 4'b0000; s = 4'b0000; end
        endcase
    end

    // Arithmetic / Logic Unit
    reg [3:0] f;
    reg [3:0] alu_a, alu_b;
    reg       is_arith;
    reg       c3;
    reg [3:0] sum_lo;
    reg [1:0] sum_hi;

    always @(*) begin
        is_arith = 1'b0;
        alu_a    = r;
        alu_b    = s;
        f        = 4'b0000;
        c_n4     = 1'b0;
        ovr      = 1'b0;
        c3       = 1'b0;
        sum_lo   = 4'b0000;
        sum_hi   = 2'b00;

        case (alu_ctl)
            3'b000: begin // ADD: R + S + Cn
                is_arith = 1'b1;
                alu_a    = r;
                alu_b    = s;
            end
            3'b001: begin // SUBR: S - R - 1 + Cn = S + ~R + Cn
                is_arith = 1'b1;
                alu_a    = ~r;
                alu_b    = s;
            end
            3'b010: begin // SUBS: R - S - 1 + Cn = R + ~S + Cn
                is_arith = 1'b1;
                alu_a    = r;
                alu_b    = ~s;
            end
            3'b011: f = r | s;       // OR
            3'b100: f = r & s;       // AND
            3'b101: f = (~r) & s;    // NOTRS
            3'b110: f = r ^ s;       // EXOR
            3'b111: f = ~(r ^ s);    // EXNOR
            default: f = 4'b0000;
        endcase

        if (is_arith) begin
            sum_lo = {1'b0, alu_a[2:0]} + {1'b0, alu_b[2:0]} + {3'b000, c_n};
            c3     = sum_lo[3];
            sum_hi = {1'b0, alu_a[3]} + {1'b0, alu_b[3]} + {1'b0, c3};
            f      = {sum_hi[0], sum_lo[2:0]};
            c_n4   = sum_hi[1];
            ovr    = c3 ^ c_n4;
        end
    end

    // Carry generate / propagate (active low, for optional CLA)
    wire [3:0] g = alu_a & alu_b;
    wire [3:0] p = alu_a | alu_b;
    assign g_bar = ~(g[3] | (p[3] & g[2]) | (p[3] & p[2] & g[1]) | (p[3] & p[2] & p[1] & g[0]));
    assign p_bar = ~(p[3] & p[2] & p[1] & p[0]);

    // Destination & shift register updates
    integer idx;
    always @(posedge clk) begin
        if (!rst_n) begin
            q_reg <= 4'b0000;
            for (idx = 0; idx < 16; idx = idx + 1) begin
                ram[idx] <= 4'b0000;
            end
        end else if (en) begin
            case (dest_ctl)
                3'b000: q_reg <= f;                               // QREG
                3'b001: ;                                         // NOP
                3'b010: ram[b] <= f;                              // RAMA
                3'b011: ram[b] <= f;                              // RAMF
                3'b100: begin                                     // RAMQD (shift down)
                    ram[b] <= {ram3_in, f[3:1]};
                    q_reg  <= {qs3_in, q_reg[3:1]};
                end
                3'b101: ram[b] <= {ram3_in, f[3:1]};              // RAMD (shift down)
                3'b110: begin                                     // RAMQU (shift up)
                    ram[b] <= {f[2:0], ram0_in};
                    q_reg  <= {q_reg[2:0], qs0_in};
                end
                3'b111: ram[b] <= {f[2:0], ram0_in};              // RAMU (shift up)
                default: ;
            endcase
        end
    end

    // Shift cascade outputs
    assign ram0_out = f[0];
    assign ram3_out = f[3];
    assign qs0_out  = q_reg[0];
    assign qs3_out  = q_reg[3];

    // Output mux & status flags
    assign y   = (dest_ctl == 3'b010) ? ad : f;
    assign f_0 = (f == 4'b0000);
    assign f3  = f[3];
    assign q0  = q_reg[0];

endmodule
