# Atari Math Box Softcore (Am2901 Bit-Slice)

# Screenshot from HTML Demo:

<img width="594" height="671" alt="image" src="https://github.com/user-attachments/assets/9bf049ad-a10c-44f5-b63d-63f81869682a" />


A synthesizable Verilog softcore of the **Atari Math Box** coprocessor (used in *Battlezone*, *Red Baron*, and *Tempest*), built around four cascaded **Am2901** 4-bit bit-slice ALUs, a microprogram sequencer, and a `256 x 38-bit` microcode control store.

> **Note on Microcode:** The microcode in `microcode/mathbox.uasm` is a **clean-room implementation** of the Atari Math Box operations (`0x00`–`0x1F`), not a bit-for-bit dump of the original Atari `036175`–`036180` bipolar PROMs.

## Directory Structure

- `rtl/`
  - `am2901.v` — Synthesizable, datasheet-accurate 4-bit Am2901 bit-slice ALU (16x4 dual-port RAM, Q register, source/ALU/dest muxes, exact carry and overflow).
  - `am2901_16bit.v` — Four cascaded `am2901` slices forming the 16-bit Math Box datapath (replacing Atari's four `137004-001` ICs).
  - `mathbox_sequencer.v` — 8-bit microprogram counter, 4-level subroutine stack, 5-bit loop counter, and conditional branch logic.
  - `mathbox_rom.v` — `32 x 8-bit` command jump table + `256 x 38-bit` microcode PROM.
  - `mathbox_top.v` — Top-level softcore with 6502-compatible memory-mapped bus interface.
- `microcode/`
  - `mathbox.uasm` — Clean-room microcode implementing all 32 Math Box commands (`0x00`–`0x1F`).
  - `mathbox_asm.py` — Microcode assembler + cycle-accurate Python hardware simulator.
  - `jump_table.hex` / `microcode.hex` — Assembled ROM images for `$readmemh`.
- `sim/`
  - `tb_am2901.v` — Unit testbench for the 16-bit Am2901 core.
  - `tb_mathbox.v` — System testbench for `mathbox_top` over the 6502 bus.

## 6502 Memory Map (`mathbox_top`)

Relative to the Math Box base address (e.g., `0x6000` in *Battlezone* / *Tempest*):

| Offset | R/W | Function |
| :--- | :--- | :--- |
| `0x40` | Read | Status (`bit 7 = busy`, `1` while computing, `0` when done) |
| `0x60` | Read | Result Low Byte (`mb_result[7:0]`) |
| `0x70` | Read | Result High Byte (`mb_result[15:8]`) |
| `0x80`–`0x9F` | Write | Latch `din[7:0]` and execute command `addr[4:0]` (`0x00`–`0x1F`) |

## Supported Commands (`0x00`–`0x1F`)

- `0x00`–`0x10`: Load low/high bytes of internal 16-bit registers `R0`–`R8` and update `mb_result`.
- `0x11`: **2D Rotate & Perspective Project** — $X' = (AX - BY) \gg 8 + E$, $Y' = (BX + AY) \gg 8 + F$, `result` $= (Y' \ll 8) / X'$.
- `0x12`: **Partial Rotate & Project** — computes $Y'$ and $(Y' \ll 8) / X'$.
- `0x13`: **8.8 Fixed-Point Signed Multiply** — $(R0 \times R1) \gg 8$.
- `0x14`: **8.8 Fixed-Point Signed Divide** — $(R0 \ll 8) / R1$.
- `0x15`–`0x1A`: Read `X'` (`R8`), `Y'` (`R9`), `R0`, `R1`, `R4`, `R5` into `mb_result`.
- `0x1B`: **Signed Absolute Value** — $|R0|$.
- `0x1C`: **Point Clip / Window Test** — checks $|R4| \le R6$ and $|R5| \le R7$.
- `0x1D`: **2D Vector Delta** — $R8 = |R6 - R4|$, $R9 = |R7 - R5|$.
- `0x1E`: **Battlezone Hypotenuse Approximation** — $\max(R8, R9) + \frac{3}{8}\min(R8, R9)$.
- `0x1F`: **Self-Test Signature** — returns `0xA55A`.

## Running Tests

Using `make` (with Python 3 and Icarus Verilog):

```sh
make test
```

Or manually:

```sh
python microcode/mathbox_asm.py --test
iverilog -g2012 -Wall -o sim/tb_am2901.vvp rtl/am2901.v rtl/am2901_16bit.v sim/tb_am2901.v && vvp sim/tb_am2901.vvp
iverilog -g2012 -Wall -o sim/tb_mathbox.vvp rtl/am2901.v rtl/am2901_16bit.v rtl/mathbox_sequencer.v rtl/mathbox_rom.v rtl/mathbox_top.v sim/tb_mathbox.v && vvp sim/tb_mathbox.vvp
```

## References & Acknowledgements

- AMD Am2901 Four-Bit Bipolar Microprocessor Slice datasheet & architecture.
- Reference `AM2901` (VHDL) and `am2900-verilog` (Verilog) open-source implementations consulted during design.
- Atari *Battlezone* / *Tempest* Math Box hardware documentation and MAME `mathbox.cpp` architectural references.
- Made in Antigravity
- Demo made in Claude

## License

MIT License — see [LICENSE](LICENSE).
