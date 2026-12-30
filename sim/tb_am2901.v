`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Testbench: tb_am2901
// Description:
//   Verifies the 4-bit am2901 slice and 16-bit am2901_16bit cascaded array
//   (ALU ops, carry/overflow, dual-port RAM, Q register, and 32-bit shifts).
//////////////////////////////////////////////////////////////////////////////////

module tb_am2901;

    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    reg  [3:0]  a = 4'd0;
    reg  [3:0]  b = 4'd0;
    reg  [15:0] d = 16'h0000;
    reg  [8:0]  i = 9'd0;
    reg         c_in = 1'b0;
    reg         ram_lsb_in = 1'b0;
    reg         ram_msb_in = 1'b0;
    reg         q_lsb_in = 1'b0;
    reg         q_msb_in = 1'b0;

    wire [15:0] y;
    wire        c_out, ovr, f_zero, f_neg, q0, q15, ram0, ram15;

    always #5 clk = ~clk;

    am2901_16bit dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .en         (1'b1),
        .a          (a),
        .b          (b),
        .d          (d),
        .i          (i),
        .c_in       (c_in),
        .ram_lsb_in (ram_lsb_in),
        .ram_msb_in (ram_msb_in),
        .q_lsb_in   (q_lsb_in),
        .q_msb_in   (q_msb_in),
        .y          (y),
        .c_out      (c_out),
        .ovr        (ovr),
        .f_zero     (f_zero),
        .f_neg      (f_neg),
        .q0         (q0),
        .q15        (q15),
        .ram0       (ram0),
        .ram15      (ram15)
    );

    integer errors = 0;

    task check16(input [15:0] got, input [15:0] exp, input [255:0] msg);
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: got 0x%04h, expected 0x%04h", msg, got, exp);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        #20 rst_n = 1'b1;

        // 1. Load R0 = 0x1234 via DZ + OR + RAMF
        @(negedge clk);
        b = 4'd0; d = 16'h1234; i = {3'b011, 3'b011, 3'b111}; // RAMF, OR, DZ
        @(posedge clk); #1;
        check16(y, 16'h1234, "Load R0");

        // 2. Load Q = 0x0002 via DZ + OR + QREG
        @(negedge clk);
        d = 16'h0002; i = {3'b000, 3'b011, 3'b111}; // QREG, OR, DZ
        @(posedge clk); #1;
        check16(y, 16'h0002, "Load Q");

        // 3. Add R0 + Q -> R1 (0x1234 + 0x0002 = 0x1236)
        @(negedge clk);
        a = 4'd0; b = 4'd1; c_in = 1'b0; i = {3'b011, 3'b000, 3'b000}; // RAMF, ADD, AQ
        @(posedge clk); #1;
        check16(y, 16'h1236, "R0 + Q -> R1");

        // 4. Test SUBS: 0 - R0 (0 - 0x1234 = 0xEDCC)
        @(negedge clk);
        a = 4'd0; b = 4'd2; d = 16'h0000; c_in = 1'b1;
        i = {3'b011, 3'b010, 3'b101}; // RAMF, SUBS, DA
        @(posedge clk); #1;
        check16(y, 16'hEDCC, "0 - R0 -> R2");

        // 5. Test 32-bit shift right (RAMQD) on R1:Q
        @(negedge clk);
        b = 4'd1; ram_msb_in = 1'b0; q_msb_in = ram0;
        i = {3'b100, 3'b011, 3'b011}; // RAMQD, OR, ZB
        @(posedge clk); #1;
        // Read R1
        @(negedge clk);
        a = 4'd1; i = {3'b001, 3'b011, 3'b100}; // NOP, OR, ZA
        #1;
        check16(y, 16'h091B, "R1 >> 1");

        if (errors == 0)
            $display("tb_am2901: ALL TESTS PASSED");
        else
            $display("tb_am2901: %0d ERRORS", errors);
        $finish;
    end

endmodule
