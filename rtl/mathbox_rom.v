`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module: mathbox_rom
// Description:
//   Atari Math Box Microcode Control Store & 32-entry Command Jump Table.
//   - Jump Table ROM: 32 x 8-bit (maps 6502 command 0x00..0x1F to start uPC)
//   - Microcode PROM: 256 x 38-bit control words
//////////////////////////////////////////////////////////////////////////////////

module mathbox_rom #(
    parameter JUMP_HEX_FILE      = "jump_table.hex",
    parameter MICROCODE_HEX_FILE = "microcode.hex"
) (
    input  wire [4:0]  cmd_addr,
    output wire [7:0]  start_pc,

    input  wire [7:0]  upc,
    output wire [37:0] uword
);

    reg [7:0]  jump_rom [0:31];
    reg [37:0] ucode_rom [0:255];

    initial begin
        $readmemh(JUMP_HEX_FILE, jump_rom);
        $readmemh(MICROCODE_HEX_FILE, ucode_rom);
    end

    assign start_pc = jump_rom[cmd_addr];
    assign uword    = ucode_rom[upc];

endmodule
