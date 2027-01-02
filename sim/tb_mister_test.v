`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Testbench: tb_mister_test
// Description:
//   Verifies the MiSTer on-chip 7-test runner (mathbox_mister_test) and checks
//   that all 7 tests pass and produce green VGA bars (R=0x20, G=0xE0, B=0x40).
//////////////////////////////////////////////////////////////////////////////////

module tb_mister_test;

    reg clk_sys = 1'b0;
    reg reset   = 1'b1;

    wire       ce_pix, hsync, vsync, hblank, vblank;
    wire [7:0] vga_r, vga_g, vga_b;
    wire [6:0] test_pass, test_done;
    wire       all_passed;

    always #10 clk_sys = ~clk_sys; // 50 MHz

    mathbox_mister_test dut (
        .clk_sys    (clk_sys),
        .reset      (reset),
        .ce_pix     (ce_pix),
        .hsync      (hsync),
        .vsync      (vsync),
        .hblank     (hblank),
        .vblank     (vblank),
        .vga_r      (vga_r),
        .vga_g      (vga_g),
        .vga_b      (vga_b),
        .test_pass  (test_pass),
        .test_done  (test_done),
        .all_passed (all_passed)
    );

    integer cycles = 0;
    integer green_pixels = 0;

    initial begin
        #100 reset = 1'b0;

        // Wait until all 7 tests complete (or timeout)
        while ((test_done !== 7'b1111111) && (cycles < 50000)) begin
            @(posedge clk_sys);
            cycles = cycles + 1;
        end

        if (test_done !== 7'b1111111) begin
            $display("[FAIL] Timeout waiting for 7 tests: done=%b pass=%b", test_done, test_pass);
            $finish;
        end

        $display("[INFO] 7 tests finished in %0d cycles: done=%b pass=%b all_passed=%b",
                 cycles, test_done, test_pass, all_passed);

        if (!all_passed) begin
            $display("[FAIL] Not all tests passed! pass=%b", test_pass);
            $finish;
        end

        // Sample 1 full video frame (800*525*2 = 840,000 sys clocks) to confirm green bars
        repeat (840000) begin
            @(posedge clk_sys);
            if (ce_pix && !hblank && !vblank) begin
                if (vga_r == 8'h20 && vga_g == 8'hE0 && vga_b == 8'h40)
                    green_pixels = green_pixels + 1;
            end
        end

        if (green_pixels == 0) begin
            $display("[FAIL] No green bar pixels detected!");
        end else begin
            $display("[PASS] Observed %0d green bar pixels (expected 7*400*40 = 112000)", green_pixels);
            $display("tb_mister_test: ALL TESTS PASSED");
        end
        $finish;
    end

endmodule
