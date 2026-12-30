`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Testbench: tb_mathbox
// Description:
//   Exercises the Atari Math Box softcore (mathbox_top) over its 6502
//   memory-mapped bus: register writes, busy polling at 0x40, result reads
//   at 0x60/0x70, 8.8 multiply, 8.8 divide, 2D rotate & project, and
//   Battlezone distance approximation.
//////////////////////////////////////////////////////////////////////////////////

module tb_mathbox;

    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    reg         cs = 1'b0;
    reg         rw_n = 1'b1;
    reg  [7:0]  addr = 8'h00;
    reg  [7:0]  din = 8'h00;
    wire [7:0]  dout;
    wire        busy;
    wire [15:0] mb_result;

    always #5 clk = ~clk;

    mathbox_top #(
        .JUMP_HEX_FILE      ("microcode/jump_table.hex"),
        .MICROCODE_HEX_FILE ("microcode/microcode.hex")
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .cs        (cs),
        .rw_n      (rw_n),
        .addr      (addr),
        .din       (din),
        .dout      (dout),
        .busy      (busy),
        .mb_result (mb_result)
    );

    integer errors = 0;

    task mb_write_cmd(input [4:0] cmd, input [7:0] data);
        begin
            @(negedge clk);
            cs   = 1'b1;
            rw_n = 1'b0;
            addr = {3'b100, cmd}; // 0x80 + cmd
            din  = data;
            @(posedge clk); #1;
            @(negedge clk);
            cs   = 1'b0;
            rw_n = 1'b1;

            // Poll status at 0x40 until busy clears
            while (busy) begin
                @(posedge clk); #1;
            end
        end
    endtask

    task mb_write_reg16(input [2:0] reg_idx, input [15:0] val);
        begin
            mb_write_cmd({1'b0, reg_idx, 1'b0}, val[7:0]);
            mb_write_cmd({1'b0, reg_idx, 1'b1}, val[15:8]);
        end
    endtask

    task mb_read_result(output [15:0] res);
        reg [7:0] lo, hi;
        begin
            @(negedge clk);
            cs = 1'b1; rw_n = 1'b1; addr = 8'h60;
            #1; lo = dout;
            addr = 8'h70;
            #1; hi = dout;
            cs = 1'b0;
            res = {hi, lo};
        end
    endtask

    task check_res(input [15:0] exp, input [255:0] label);
        reg [15:0] got;
        begin
            mb_read_result(got);
            if (got !== exp) begin
                $display("[FAIL] %0s: got 0x%04h, expected 0x%04h", label, got, exp);
                errors = errors + 1;
            end else begin
                $display("[PASS] %0s = 0x%04h", label, got);
            end
        end
    endtask

    initial begin
        #25 rst_n = 1'b1;
        #20;

        // 1. Self-test signature (cmd 0x1F)
        mb_write_cmd(5'h1F, 8'h00);
        check_res(16'hA55A, "Self-Test 0x1F");

        // 2. 8.8 Signed Multiply (cmd 0x13): 1.5 (0x0180) * -2.5 (0xFD80) = -3.75 (0xFC40)
        mb_write_reg16(3'd0, 16'h0180);
        mb_write_reg16(3'd1, 16'hFD80);
        mb_write_cmd(5'h13, 8'h00);
        check_res(16'hFC40, "Mul 1.5 * -2.5");

        // 3. 8.8 Signed Divide (cmd 0x14): 3.0 (0x0300) / 1.5 (0x0180) = 2.0 (0x0200)
        mb_write_reg16(3'd0, 16'h0300);
        mb_write_reg16(3'd1, 16'h0180);
        mb_write_cmd(5'h14, 8'h00);
        check_res(16'h0200, "Div 3.0 / 1.5");

        // 4. 2D Rotate & Project (cmd 0x11)
        mb_write_reg16(3'd0, 16'h0100); // A = 1.0
        mb_write_reg16(3'd1, 16'h0080); // B = 0.5
        mb_write_reg16(3'd2, 16'h0100); // E = 1.0
        mb_write_reg16(3'd3, 16'h0100); // F = 1.0
        mb_write_reg16(3'd4, 16'h0400); // X = 4.0
        mb_write_reg16(3'd5, 16'h0200); // Y = 2.0
        mb_write_cmd(5'h11, 8'h00);
        check_res(16'h0140, "Rotate+Project Y'/X'");
        mb_write_cmd(5'h15, 8'h00);
        check_res(16'h0400, "Read X'");
        mb_write_cmd(5'h16, 8'h00);
        check_res(16'h0500, "Read Y'");

        // 5. Battlezone Distance Approximation (cmd 0x1D + 0x1E): (30, 40) -> 51
        mb_write_reg16(3'd4, 16'd10);
        mb_write_reg16(3'd6, 16'd40);
        mb_write_reg16(3'd5, 16'd50);
        mb_write_reg16(3'd7, 16'd10);
        mb_write_cmd(5'h1D, 8'h00);
        mb_write_cmd(5'h1E, 8'h00);
        check_res(16'd51, "Battlezone Distance");

        if (errors == 0)
            $display("tb_mathbox: ALL TESTS PASSED");
        else
            $display("tb_mathbox: %0d ERRORS", errors);
        $finish;
    end

endmodule
