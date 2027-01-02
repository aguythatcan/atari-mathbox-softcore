`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: mathbox_mister_test
// Description:
//   On-chip hardware self-test runner and 640x480@60Hz video status generator
//   for MiSTer FPGA. Drives mathbox_top over its 6502 bus through 7 verification
//   tests and renders 7 horizontal status bars on screen:
//     - Green  : Test passed
//     - Red    : Test failed
//     - Yellow : Test running / pending
//////////////////////////////////////////////////////////////////////////////////

module mathbox_mister_test (
    input  wire       clk_sys,   // 50 MHz system clock
    input  wire       reset,     // Active-high reset

    // Video output (640x480 @ 60Hz, 25 MHz pixel clock enable)
    output reg        ce_pix,
    output reg        hsync,
    output reg        vsync,
    output reg        hblank,
    output reg        vblank,
    output reg  [7:0] vga_r,
    output reg  [7:0] vga_g,
    output reg  [7:0] vga_b,

    // Status outputs
    output wire [6:0] test_pass,
    output wire [6:0] test_done,
    output wire       all_passed
);

    // -------------------------------------------------------------------------
    // Math Box Instance (6502-compatible bus)
    // -------------------------------------------------------------------------
    reg        mb_cs;
    reg        mb_rw_n;
    reg  [7:0] mb_addr;
    reg  [7:0] mb_din;
    wire [7:0] mb_dout;
    wire       mb_busy;
    wire [15:0] mb_result_dbg;

    mathbox_top #(
        .JUMP_HEX_FILE      ("microcode/jump_table.hex"),
        .MICROCODE_HEX_FILE ("microcode/microcode.hex")
    ) u_mathbox (
        .clk       (clk_sys),
        .rst_n     (~reset),
        .cs        (mb_cs),
        .rw_n      (mb_rw_n),
        .addr      (mb_addr),
        .din       (mb_din),
        .dout      (mb_dout),
        .busy      (mb_busy),
        .mb_result (mb_result_dbg)
    );

    // -------------------------------------------------------------------------
    // 7-Test Hardware Sequencer
    // -------------------------------------------------------------------------
    reg [6:0] pass_reg;
    reg [6:0] done_reg;
    assign test_pass  = pass_reg;
    assign test_done  = done_reg;
    assign all_passed = (&done_reg) && (&pass_reg);

    localparam [2:0]
        OP_CMD   = 3'd0, // Write command addr[4:0], din[7:0], wait for !busy
        OP_CHECK = 3'd1, // Read 0x60/0x70 over bus, compare against exp_val
        OP_HALT  = 3'd2; // Done

    reg [5:0]  step_idx;
    reg [2:0]  step_op;
    reg [4:0]  step_cmd;
    reg [7:0]  step_data;
    reg [2:0]  step_tid;
    reg [15:0] step_exp;

    // Step ROM table (36 steps covering all 7 tests)
    always @(*) begin
        step_op   = OP_HALT;
        step_cmd  = 5'h00;
        step_data = 8'h00;
        step_tid  = 3'd0;
        step_exp  = 16'h0000;
        case (step_idx)
            // Test 0: Self-Test Signature (0x1F) == 0xA55A
            6'd0:  begin step_op = OP_CMD;   step_cmd = 5'h1F; step_data = 8'h00; end
            6'd1:  begin step_op = OP_CHECK; step_tid = 3'd0;  step_exp  = 16'hA55A; end

            // Test 1: 8.8 Signed Multiply (0x13): 1.5 (0x0180) * -2.5 (0xFD80) = -3.75 (0xFC40)
            6'd2:  begin step_op = OP_CMD;   step_cmd = 5'h00; step_data = 8'h80; end
            6'd3:  begin step_op = OP_CMD;   step_cmd = 5'h01; step_data = 8'h01; end
            6'd4:  begin step_op = OP_CMD;   step_cmd = 5'h02; step_data = 8'h80; end
            6'd5:  begin step_op = OP_CMD;   step_cmd = 5'h03; step_data = 8'hFD; end
            6'd6:  begin step_op = OP_CMD;   step_cmd = 5'h13; step_data = 8'h00; end
            6'd7:  begin step_op = OP_CHECK; step_tid = 3'd1;  step_exp  = 16'hFC40; end

            // Test 2: 8.8 Signed Divide (0x14): 3.0 (0x0300) / 1.5 (0x0180) = 2.0 (0x0200)
            6'd8:  begin step_op = OP_CMD;   step_cmd = 5'h00; step_data = 8'h00; end
            6'd9:  begin step_op = OP_CMD;   step_cmd = 5'h01; step_data = 8'h03; end
            6'd10: begin step_op = OP_CMD;   step_cmd = 5'h02; step_data = 8'h80; end
            6'd11: begin step_op = OP_CMD;   step_cmd = 5'h03; step_data = 8'h01; end
            6'd12: begin step_op = OP_CMD;   step_cmd = 5'h14; step_data = 8'h00; end
            6'd13: begin step_op = OP_CHECK; step_tid = 3'd2;  step_exp  = 16'h0200; end

            // Test 3..5: 2D Rotate & Project (0x11), then read X' (0x15) and Y' (0x16)
            // A=1.0, B=0.5, E=1.0, F=1.0, X=4.0, Y=2.0 -> X'=4.0, Y'=5.0, Y'/X'=1.25
            6'd14: begin step_op = OP_CMD;   step_cmd = 5'h00; step_data = 8'h00; end // R0 lo
            6'd15: begin step_op = OP_CMD;   step_cmd = 5'h01; step_data = 8'h01; end // R0 hi = 0x0100
            6'd16: begin step_op = OP_CMD;   step_cmd = 5'h02; step_data = 8'h80; end // R1 lo
            6'd17: begin step_op = OP_CMD;   step_cmd = 5'h03; step_data = 8'h00; end // R1 hi = 0x0080
            6'd18: begin step_op = OP_CMD;   step_cmd = 5'h04; step_data = 8'h00; end // R2 lo
            6'd19: begin step_op = OP_CMD;   step_cmd = 5'h05; step_data = 8'h01; end // R2 hi = 0x0100
            6'd20: begin step_op = OP_CMD;   step_cmd = 5'h06; step_data = 8'h00; end // R3 lo
            6'd21: begin step_op = OP_CMD;   step_cmd = 5'h07; step_data = 8'h01; end // R3 hi = 0x0100
            6'd22: begin step_op = OP_CMD;   step_cmd = 5'h08; step_data = 8'h00; end // R4 lo
            6'd23: begin step_op = OP_CMD;   step_cmd = 5'h09; step_data = 8'h04; end // R4 hi = 0x0400
            6'd24: begin step_op = OP_CMD;   step_cmd = 5'h0A; step_data = 8'h00; end // R5 lo
            6'd25: begin step_op = OP_CMD;   step_cmd = 5'h0B; step_data = 8'h02; end // R5 hi = 0x0200
            6'd26: begin step_op = OP_CMD;   step_cmd = 5'h11; step_data = 8'h00; end // Rotate + Project
            6'd27: begin step_op = OP_CHECK; step_tid = 3'd3;  step_exp  = 16'h0140; end // Y'/X' = 1.25
            6'd28: begin step_op = OP_CMD;   step_cmd = 5'h15; step_data = 8'h00; end // Read X'
            6'd29: begin step_op = OP_CHECK; step_tid = 3'd4;  step_exp  = 16'h0400; end // X' = 4.0
            6'd30: begin step_op = OP_CMD;   step_cmd = 5'h16; step_data = 8'h00; end // Read Y'
            6'd31: begin step_op = OP_CHECK; step_tid = 3'd5;  step_exp  = 16'h0500; end // Y' = 5.0

            // Test 6: Battlezone Distance (0x1D + 0x1E): (30, 40) -> 51 (0x0033)
            6'd32: begin step_op = OP_CMD;   step_cmd = 5'h08; step_data = 8'd10; end // R4 lo = 10
            6'd33: begin step_op = OP_CMD;   step_cmd = 5'h09; step_data = 8'd0;  end // R4 hi = 0
            6'd34: begin step_op = OP_CMD;   step_cmd = 5'h0C; step_data = 8'd40; end // R6 lo = 40
            6'd35: begin step_op = OP_CMD;   step_cmd = 5'h0D; step_data = 8'd0;  end // R6 hi = 0
            6'd36: begin step_op = OP_CMD;   step_cmd = 5'h0A; step_data = 8'd50; end // R5 lo = 50
            6'd37: begin step_op = OP_CMD;   step_cmd = 5'h0B; step_data = 8'd0;  end // R5 hi = 0
            6'd38: begin step_op = OP_CMD;   step_cmd = 5'h0E; step_data = 8'd10; end // R7 lo = 10
            6'd39: begin step_op = OP_CMD;   step_cmd = 5'h0F; step_data = 8'd0;  end // R7 hi = 0
            6'd40: begin step_op = OP_CMD;   step_cmd = 5'h1D; step_data = 8'h00; end // Vector delta
            6'd41: begin step_op = OP_CMD;   step_cmd = 5'h1E; step_data = 8'h00; end // Hypotenuse
            6'd42: begin step_op = OP_CHECK; step_tid = 3'd6;  step_exp  = 16'd51; end

            default: begin step_op = OP_HALT; end
        endcase
    end

    localparam [2:0]
        ST_INIT       = 3'd0,
        ST_DISPATCH   = 3'd1,
        ST_WAIT_START = 3'd2,
        ST_WAIT_BUSY  = 3'd3,
        ST_READ_LO    = 3'd4,
        ST_READ_HI    = 3'd5,
        ST_DONE       = 3'd6;

    reg [2:0] state;
    reg [3:0] init_cnt;
    reg [7:0] res_lo;

    always @(posedge clk_sys) begin
        if (reset) begin
            state    <= ST_INIT;
            init_cnt <= 4'd0;
            step_idx <= 6'd0;
            pass_reg <= 7'b0000000;
            done_reg <= 7'b0000000;
            mb_cs    <= 1'b0;
            mb_rw_n  <= 1'b1;
            mb_addr  <= 8'h00;
            mb_din   <= 8'h00;
            res_lo   <= 8'h00;
        end else begin
            mb_cs   <= 1'b0;
            mb_rw_n <= 1'b1;

            case (state)
                ST_INIT: begin
                    if (init_cnt == 4'd15)
                        state <= ST_DISPATCH;
                    else
                        init_cnt <= init_cnt + 4'd1;
                end

                ST_DISPATCH: begin
                    case (step_op)
                        OP_CMD: begin
                            mb_cs   <= 1'b1;
                            mb_rw_n <= 1'b0;
                            mb_addr <= {3'b100, step_cmd};
                            mb_din  <= step_data;
                            state   <= ST_WAIT_START;
                        end
                        OP_CHECK: begin
                            // Set up 0x60 read (result low byte)
                            mb_cs   <= 1'b1;
                            mb_rw_n <= 1'b1;
                            mb_addr <= 8'h60;
                            state   <= ST_READ_LO;
                        end
                        default: begin
                            state <= ST_DONE;
                        end
                    endcase
                end

                ST_WAIT_START: begin
                    // One cycle for mathbox_top to latch start_now and assert busy;
                    // drive status read (0x40) so mb_dout is valid in ST_WAIT_BUSY.
                    mb_cs   <= 1'b1;
                    mb_rw_n <= 1'b1;
                    mb_addr <= 8'h40;
                    state   <= ST_WAIT_BUSY;
                end

                ST_WAIT_BUSY: begin
                    // Poll status at 0x40 (mb_dout[7] == mb_busy)
                    mb_cs   <= 1'b1;
                    mb_rw_n <= 1'b1;
                    mb_addr <= 8'h40;
                    if (!mb_dout[7]) begin
                        step_idx <= step_idx + 6'd1;
                        state    <= ST_DISPATCH;
                    end
                end

                ST_READ_LO: begin
                    res_lo  <= mb_dout;
                    mb_cs   <= 1'b1;
                    mb_rw_n <= 1'b1;
                    mb_addr <= 8'h70;
                    state   <= ST_READ_HI;
                end

                ST_READ_HI: begin
                    done_reg[step_tid] <= 1'b1;
                    pass_reg[step_tid] <= ({mb_dout, res_lo} == step_exp);
                    step_idx <= step_idx + 6'd1;
                    state    <= ST_DISPATCH;
                end

                ST_DONE: begin
                    state <= ST_DONE;
                end

                default: state <= ST_DONE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 640x480 @ 60Hz VGA Timing (25 MHz pixel clock from 50 MHz clk_sys)
    // -------------------------------------------------------------------------
    localparam [9:0]
        H_VISIBLE = 10'd640,
        H_FRONT   = 10'd16,
        H_SYNC    = 10'd96,
        H_BACK    = 10'd48,
        H_TOTAL   = 10'd800,
        V_VISIBLE = 10'd480,
        V_FRONT   = 10'd10,
        V_SYNC    = 10'd2,
        V_BACK    = 10'd33,
        V_TOTAL   = 10'd525;

    reg [9:0] h_cnt;
    reg [9:0] v_cnt;

    always @(posedge clk_sys) begin
        if (reset) begin
            ce_pix <= 1'b0;
            h_cnt  <= 10'd0;
            v_cnt  <= 10'd0;
        end else begin
            ce_pix <= ~ce_pix;
            if (ce_pix) begin
                if (h_cnt == H_TOTAL - 10'd1) begin
                    h_cnt <= 10'd0;
                    if (v_cnt == V_TOTAL - 10'd1)
                        v_cnt <= 10'd0;
                    else
                        v_cnt <= v_cnt + 10'd1;
                end else begin
                    h_cnt <= h_cnt + 10'd1;
                end
            end
        end
    end

    // Draw 7 horizontal bars (one per test 0..6)
    // Vertical slots: 48..95, 108..155, 168..215, 228..275, 288..335, 348..395, 408..455
    // Horizontal span: x in [120..519]
    reg [2:0] bar_idx;
    reg       in_bar;

    always @(*) begin
        in_bar  = 1'b0;
        bar_idx = 3'd0;
        if (h_cnt >= 10'd120 && h_cnt < 10'd520) begin
            if      (v_cnt >= 10'd48  && v_cnt < 10'd88)  begin in_bar = 1'b1; bar_idx = 3'd0; end
            else if (v_cnt >= 10'd104 && v_cnt < 10'd144) begin in_bar = 1'b1; bar_idx = 3'd1; end
            else if (v_cnt >= 10'd160 && v_cnt < 10'd200) begin in_bar = 1'b1; bar_idx = 3'd2; end
            else if (v_cnt >= 10'd216 && v_cnt < 10'd256) begin in_bar = 1'b1; bar_idx = 3'd3; end
            else if (v_cnt >= 10'd272 && v_cnt < 10'd312) begin in_bar = 1'b1; bar_idx = 3'd4; end
            else if (v_cnt >= 10'd328 && v_cnt < 10'd368) begin in_bar = 1'b1; bar_idx = 3'd5; end
            else if (v_cnt >= 10'd384 && v_cnt < 10'd424) begin in_bar = 1'b1; bar_idx = 3'd6; end
        end
    end

    always @(posedge clk_sys) begin
        if (reset) begin
            hsync  <= 1'b1;
            vsync  <= 1'b1;
            hblank <= 1'b0;
            vblank <= 1'b0;
            vga_r  <= 8'h00;
            vga_g  <= 8'h00;
            vga_b  <= 8'h00;
        end else if (ce_pix) begin
            hblank <= (h_cnt >= H_VISIBLE);
            vblank <= (v_cnt >= V_VISIBLE);
            hsync  <= ~((h_cnt >= (H_VISIBLE + H_FRONT)) &&
                        (h_cnt <  (H_VISIBLE + H_FRONT + H_SYNC)));
            vsync  <= ~((v_cnt >= (V_VISIBLE + V_FRONT)) &&
                        (v_cnt <  (V_VISIBLE + V_FRONT + V_SYNC)));

            if (h_cnt < H_VISIBLE && v_cnt < V_VISIBLE) begin
                if (in_bar) begin
                    if (!done_reg[bar_idx]) begin
                        // Yellow: running / pending
                        vga_r <= 8'hE0;
                        vga_g <= 8'hC0;
                        vga_b <= 8'h20;
                    end else if (pass_reg[bar_idx]) begin
                        // Green: passed
                        vga_r <= 8'h20;
                        vga_g <= 8'hE0;
                        vga_b <= 8'h40;
                    end else begin
                        // Red: failed
                        vga_r <= 8'hE0;
                        vga_g <= 8'h20;
                        vga_b <= 8'h20;
                    end
                end else begin
                    // Dark slate background
                    vga_r <= 8'h10;
                    vga_g <= 8'h14;
                    vga_b <= 8'h1C;
                end
            end else begin
                vga_r <= 8'h00;
                vga_g <= 8'h00;
                vga_b <= 8'h00;
            end
        end
    end

endmodule
